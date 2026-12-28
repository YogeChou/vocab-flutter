import 'dart:convert';
import 'dart:math';

import 'package:vocab/furigana/furigana_parser.dart';
import 'package:vocab/fsrs/fsrs.dart';
import 'package:vocab/import_export/card_dedupe.dart';
import 'package:vocab/models/card_diagnosis.dart';
import 'package:vocab/models/vocab_tags.dart';

/// One vocabulary card: content + FSRS scheduling state.
class VocabCard implements VocabCardGrouping {
  VocabCard({
    this.id,
    required this.expression,
    this.reading = '',
    this.furiganaMarkup = '',
    this.meaning = '',
    this.exampleJapanese = '',
    this.exampleMarkup = '',
    this.exampleMeaning = '',
    this.partOfSpeech = '',
    List<String>? tags,
    this.note = '',
    this.groupingIndex = '',
    this.searchBlob = '',
    this.kanaOrder = '',
    DateTime? createdAt,
    double? deckOrder,
    this.state = FSRSState.learning,
    this.step = 0,
    this.stability,
    this.difficulty,
    DateTime? due,
    this.lastReview,
    this.introducedAt,
    this.reps = 0,
    this.lapses = 0,
    this.diagnosisRaw = '',
    this.isDifficult = false,
    List<ReviewLog>? logs,
  })  : tags = tags ?? [],
        createdAt = createdAt ?? DateTime.now(),
        deckOrder = deckOrder ?? Random().nextDouble(),
        due = due ?? DateTime.now(),
        logs = logs ?? [];

  int? id;
  String expression;
  String reading;
  String furiganaMarkup;
  String meaning;
  String exampleJapanese;
  String exampleMarkup;
  String exampleMeaning;
  String partOfSpeech;
  List<String> tags;
  String note;
  String groupingIndex;
  String searchBlob;
  String kanaOrder;
  DateTime createdAt;
  double deckOrder;

  FSRSState state;
  int? step;
  double? stability;
  double? difficulty;
  DateTime due;
  DateTime? lastReview;
  DateTime? introducedAt;
  int reps;
  int lapses;
  String diagnosisRaw;
  bool isDifficult;
  List<ReviewLog> logs;

  bool get isNew => lastReview == null;
  bool get isDue => !due.isAfter(DateTime.now());
  bool get hasExample =>
      exampleJapanese.isNotEmpty || exampleMarkup.isNotEmpty;

  FSRSMemory get memory => FSRSMemory(
        state: state,
        step: step,
        stability: stability,
        difficulty: difficulty,
        due: due,
        lastReview: lastReview,
      );

  set memory(FSRSMemory m) {
    state = m.state;
    step = m.step;
    stability = m.stability;
    difficulty = m.difficulty;
    due = m.due;
    lastReview = m.lastReview;
  }

  String get displayReading {
    if (reading.isNotEmpty) return reading;
    if (furiganaMarkup.isNotEmpty) {
      return FuriganaParser.kanaReading(furiganaMarkup);
    }
    return '';
  }

  String get dedupeKey => CardDedupe.key(
        expression: expression,
        reading: displayReading,
        tags: tags,
        note: note,
        partOfSpeech: partOfSpeech,
      );

  /// All identities this card should match during import duplicate checks.
  Set<String> get dedupeLookupKeys => CardDedupe.lookupKeys(
        expression: expression,
        reading: displayReading,
        tags: tags,
        note: note,
        partOfSpeech: partOfSpeech,
      );

  static final _kanji = RegExp(r'\p{Script=Han}', unicode: true);

  /// The kanji of the word in order: 受け入れる → 受入. Empty for kana words.
  String get kanjiKey =>
      _kanji.allMatches(expression).map((m) => m.group(0)).join();

  List<FuriganaSegment> get segments => FuriganaParser.segments(
        expression: expression,
        reading: reading.isEmpty ? null : reading,
        markup: furiganaMarkup.isEmpty ? null : furiganaMarkup,
      );

  List<FuriganaSegment> get exampleSegments {
    final sentence = exampleJapanese.isEmpty
        ? FuriganaParser.plainText(exampleMarkup)
        : exampleJapanese;
    if (sentence.isEmpty) return [];
    return FuriganaParser.segments(
      expression: sentence,
      reading: null,
      markup: exampleMarkup.isEmpty ? null : exampleMarkup,
    );
  }

  List<VocabTagBadge> get tagBadges {
    final badges = <VocabTagBadge>[];
    for (final stored in tags) {
      if (VocabTags.isRemovedDomain(stored)) continue;
      final parts = VocabTags.components(stored);
      badges.add(VocabTagBadge(name: parts.$2, kind: parts.$1));
    }
    for (final option in VocabTags.matchedOptionsIn(partOfSpeech)) {
      final key = VocabTags.identity(option.name);
      if (badges.any((b) => VocabTags.identity(b.name) == key)) continue;
      badges.add(VocabTagBadge(name: option.name, kind: option.kind));
    }
    return VocabTags.sortedBadges(badges);
  }

  List<String> get displayTags => tagBadges.map((b) => b.name).toList();

  @override
  List<String> get groupingTags {
    final fromTags =
        tags.map(VocabTags.groupKeyFor).whereType<String>();
    final fromSpeech = VocabTags.matchedOptionsIn(partOfSpeech)
        .map((o) => o.group)
        .whereType<String>();
    return VocabTags.orderedGroupKeys([...fromTags, ...fromSpeech]);
  }

  CardVerdict? get leechVerdict {
    if (!isDifficult) return null;
    final verdict = CardVerdict.values
        .where((v) => v.name == diagnosisRaw)
        .firstOrNull;
    if (verdict == null || !verdict.needsAttention) return null;
    return verdict;
  }

  int get queuePriority {
    if (isNew) return 2;
    switch (state) {
      case FSRSState.learning:
      case FSRSState.relearning:
        return 0;
      case FSRSState.review:
        return 1;
    }
  }

  void refreshSearchIndexes() {
    final groups = groupingTags;
    groupingIndex = '\u0001${groups.join('\u0001')}\u0001';
    final parts = [
      expression,
      reading,
      displayReading,
      meaning,
      partOfSpeech,
      ...displayTags,
      ...groups,
    ];
    searchBlob = parts.map(_fold).join('\n');
    final source = displayReading.isEmpty ? expression : displayReading;
    kanaOrder = _gojuonKey(source);
  }

  void refreshDiagnosis() {
    final report = CardDiagnoser.report(
      DiagnosisCardInput(
        stability: stability ?? 0,
        difficulty: difficulty ?? 0,
        logs: [
          for (final log in logs)
            DiagnosisReviewLog(
              reviewedAt: log.reviewedAt,
              rating: log.rating,
              retrievabilityBefore: log.retrievabilityBefore,
            ),
        ],
      ),
    );
    if (!report.needsAttention) return;
    diagnosisRaw = report.verdict.name;
    isDifficult = true;
  }

  void clearDiagnosis() {
    diagnosisRaw = '';
    isDifficult = false;
  }

  /// Apply a rating; returns the new log (caller persists both).
  ReviewLog apply({
    required Rating rating,
    required FSRSScheduler scheduler,
    DateTime? now,
  }) {
    final when = now ?? DateTime.now();
    final stabilityBefore = memory.stability;
    final outcome = scheduler.review(memory, rating: rating, now: when);

    final log = ReviewLog(
      rating: rating,
      reviewedAt: when,
      elapsedDays: outcome.elapsedDays,
      scheduledInterval: outcome.interval,
      retrievabilityBefore: outcome.retrievabilityBefore,
      stabilityBefore: stabilityBefore,
      stateAfter: outcome.memory.state,
      stabilityAfter: outcome.memory.stability ?? 0,
      difficultyAfter: outcome.memory.difficulty ?? 0,
      cardId: id,
    );

    introducedAt ??= when;
    reps += 1;
    if (outcome.isLapse) lapses += 1;
    memory = outcome.memory;
    logs = [...logs, log];
    refreshDiagnosis();
    return log;
  }

  Map<String, Object?> toMap() {
    return {
      if (id != null) 'id': id,
      'expression': expression,
      'reading': reading,
      'furigana_markup': furiganaMarkup,
      'meaning': meaning,
      'example_japanese': exampleJapanese,
      'example_markup': exampleMarkup,
      'example_meaning': exampleMeaning,
      'part_of_speech': partOfSpeech,
      'tags_json': jsonEncode(tags),
      'note': note,
      'grouping_index': groupingIndex,
      'search_blob': searchBlob,
      'kana_order': kanaOrder,
      'created_at': _localIso(createdAt),
      'deck_order': deckOrder,
      ...scheduleMap(),
    };
  }

  /// FSRS and diagnosis columns only.
  Map<String, Object?> scheduleMap() => {
        'state_raw': state.value,
        'step': step,
        'stability': stability,
        'difficulty': difficulty,
        'due': _localIso(due),
        'last_review': lastReview == null ? null : _localIso(lastReview!),
        'introduced_at': introducedAt == null ? null : _localIso(introducedAt!),
        'reps': reps,
        'lapses': lapses,
        'diagnosis_raw': diagnosisRaw,
        'is_difficult': isDifficult ? 1 : 0,
      };

  factory VocabCard.fromMap(Map<String, Object?> map, {List<ReviewLog>? logs}) {
    final tagsRaw = map['tags_json'] as String? ?? '[]';
    List<String> tags;
    try {
      tags = (jsonDecode(tagsRaw) as List).map((e) => '$e').toList();
    } catch (_) {
      tags = [];
    }
    return VocabCard(
      id: map['id'] as int?,
      expression: map['expression'] as String? ?? '',
      reading: map['reading'] as String? ?? '',
      furiganaMarkup: map['furigana_markup'] as String? ?? '',
      meaning: map['meaning'] as String? ?? '',
      exampleJapanese: map['example_japanese'] as String? ?? '',
      exampleMarkup: map['example_markup'] as String? ?? '',
      exampleMeaning: map['example_meaning'] as String? ?? '',
      partOfSpeech: map['part_of_speech'] as String? ?? '',
      tags: tags,
      note: map['note'] as String? ?? '',
      groupingIndex: map['grouping_index'] as String? ?? '',
      searchBlob: map['search_blob'] as String? ?? '',
      kanaOrder: map['kana_order'] as String? ?? '',
      createdAt: DateTime.tryParse(map['created_at'] as String? ?? '') ??
          DateTime.now(),
      deckOrder: (map['deck_order'] as num?)?.toDouble() ?? 0,
      state: FSRSState.fromValue(map['state_raw'] as int? ?? 0) ??
          FSRSState.learning,
      step: map['step'] as int?,
      stability: (map['stability'] as num?)?.toDouble(),
      difficulty: (map['difficulty'] as num?)?.toDouble(),
      due: DateTime.tryParse(map['due'] as String? ?? '') ?? DateTime.now(),
      lastReview: DateTime.tryParse(map['last_review'] as String? ?? ''),
      introducedAt: DateTime.tryParse(map['introduced_at'] as String? ?? ''),
      reps: map['reps'] as int? ?? 0,
      lapses: map['lapses'] as int? ?? 0,
      diagnosisRaw: map['diagnosis_raw'] as String? ?? '',
      isDifficult: (map['is_difficult'] as int? ?? 0) == 1,
      logs: logs,
    );
  }

  static String _fold(String text) => text.toLowerCase();

  static String _gojuonKey(String text) {
    final buf = StringBuffer();
    for (final rune in text.trim().runes) {
      var v = rune;
      if (v >= 0x30A1 && v <= 0x30F6) v -= 0x60;
      buf.writeCharCode(v);
    }
    return buf.toString();
  }
}

/// SQL compares dates as text, so a UTC value must not be stored beside local ones.
String _localIso(DateTime date) => date.toLocal().toIso8601String();

/// One answered review.
class ReviewLog {
  ReviewLog({
    this.id,
    this.cardId,
    required this.rating,
    required this.reviewedAt,
    this.elapsedDays = 0,
    this.scheduledInterval = 0,
    this.retrievabilityBefore = 0,
    this.stabilityBefore,
    required this.stateAfter,
    this.stabilityAfter = 0,
    this.difficultyAfter = 0,
  });

  int? id;
  int? cardId;
  Rating rating;
  DateTime reviewedAt;
  int elapsedDays;
  double scheduledInterval;
  double retrievabilityBefore;
  double? stabilityBefore;
  FSRSState stateAfter;
  double stabilityAfter;
  double difficultyAfter;

  bool get wasCorrect => rating != Rating.again;

  Map<String, Object?> toMap() => {
        if (id != null) 'id': id,
        'card_id': cardId,
        'rating_raw': rating.value,
        'reviewed_at': _localIso(reviewedAt),
        'elapsed_days': elapsedDays,
        'scheduled_interval': scheduledInterval,
        'retrievability_before': retrievabilityBefore,
        'stability_before': stabilityBefore,
        'state_after_raw': stateAfter.value,
        'stability_after': stabilityAfter,
        'difficulty_after': difficultyAfter,
      };

  factory ReviewLog.fromMap(Map<String, Object?> map) => ReviewLog(
        id: map['id'] as int?,
        cardId: map['card_id'] as int?,
        rating: Rating.fromValue(map['rating_raw'] as int? ?? 3) ?? Rating.good,
        reviewedAt:
            DateTime.tryParse(map['reviewed_at'] as String? ?? '') ??
                DateTime.now(),
        elapsedDays: map['elapsed_days'] as int? ?? 0,
        scheduledInterval:
            (map['scheduled_interval'] as num?)?.toDouble() ?? 0,
        retrievabilityBefore:
            (map['retrievability_before'] as num?)?.toDouble() ?? 0,
        stabilityBefore: (map['stability_before'] as num?)?.toDouble(),
        stateAfter: FSRSState.fromValue(map['state_after_raw'] as int? ?? 0) ??
            FSRSState.learning,
        stabilityAfter: (map['stability_after'] as num?)?.toDouble() ?? 0,
        difficultyAfter: (map['difficulty_after'] as num?)?.toDouble() ?? 0,
      );
}
