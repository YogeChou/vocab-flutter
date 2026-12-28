import 'dart:convert';
import 'dart:typed_data';

import 'package:vocab/fsrs/fsrs.dart';
import 'package:vocab/fsrs/settings_store.dart';
import 'package:vocab/models/vocab_card.dart';

/// Full-deck backup: card content, FSRS state, every review log, and settings.
///
/// Format matches the Swift `ProgressBackup` so iOS / Flutter can interchange:
/// ```
/// {
///   "format": "vocab-progress-backup",
///   "version": 1,
///   "exportedAt": "…ISO-8601…",
///   "settings": { …SettingsSnapshot… },
///   "cards": [ { content…, "schedule": {…}, "reviews": […]} ]
/// }
/// ```
abstract final class ProgressBackup {
  static const formatName = 'vocab-progress-backup';
  static const currentVersion = 1;

  static bool looksLikeBackup(List<int> bytes) {
    try {
      final decoded = jsonDecode(utf8.decode(bytes));
      if (decoded is! Map) return false;
      return decoded['format'] == formatName;
    } on Object {
      return false;
    }
  }

  /// Build a pretty-printed UTF-8 JSON backup.
  static Uint8List make({
    required List<VocabCard> cards,
    required SettingsSnapshot settings,
    DateTime? exportedAt,
  }) {
    final sorted = [...cards]..sort((a, b) {
        final byExpr = a.expression.compareTo(b.expression);
        if (byExpr != 0) return byExpr;
        return a.displayReading.compareTo(b.displayReading);
      });

    final document = <String, Object?>{
      'format': formatName,
      'version': currentVersion,
      'exportedAt': _isoString(exportedAt ?? DateTime.now().toUtc()),
      'settings': settings.toJson(),
      'cards': [for (final card in sorted) _encodeCard(card)],
    };

    const encoder = JsonEncoder.withIndent('  ');
    return Uint8List.fromList(utf8.encode(encoder.convert(document)));
  }

  static ProgressBackupDocument decode(List<int> bytes) {
    if (bytes.isEmpty) {
      throw ProgressBackupException.emptyFile();
    }
    final Object? raw;
    try {
      raw = jsonDecode(utf8.decode(bytes));
    } on Object catch (e) {
      throw ProgressBackupException.badJson('$e');
    }
    if (raw is! Map) {
      throw ProgressBackupException.notABackup();
    }
    final map = Map<String, dynamic>.from(raw);
    if (map['format'] != formatName) {
      throw ProgressBackupException.notABackup();
    }
    final version = map['version'] as int? ?? 0;
    if (version <= 0 || version > currentVersion) {
      throw ProgressBackupException.unsupportedVersion(version);
    }
    return ProgressBackupDocument.fromJson(map);
  }

  static Map<String, Object?> _encodeCard(VocabCard card) {
    final reviews = [...card.logs]
      ..sort((a, b) => a.reviewedAt.compareTo(b.reviewedAt));
    return {
      'expression': card.expression,
      'reading': card.displayReading,
      'furiganaMarkup': card.furiganaMarkup,
      'meaning': card.meaning,
      'exampleJapanese': card.exampleJapanese,
      'exampleMarkup': card.exampleMarkup,
      'exampleMeaning': card.exampleMeaning,
      'partOfSpeech': card.partOfSpeech,
      'tags': card.tags,
      'note': card.note,
      'createdAt': _isoString(card.createdAt.toUtc()),
      'schedule': {
        'state': card.state.value,
        'step': card.step,
        'stability': card.stability,
        'difficulty': card.difficulty,
        'due': _isoString(card.due.toUtc()),
        'lastReview':
            card.lastReview == null ? null : _isoString(card.lastReview!.toUtc()),
        'introducedAt': card.introducedAt == null
            ? null
            : _isoString(card.introducedAt!.toUtc()),
        'reps': card.reps,
        'lapses': card.lapses,
        'diagnosis': card.diagnosisRaw,
        'isDifficult': card.isDifficult,
      },
      'reviews': [
        for (final log in reviews)
          {
            'rating': log.rating.value,
            'reviewedAt': _isoString(log.reviewedAt.toUtc()),
            'elapsedDays': log.elapsedDays,
            'scheduledInterval': log.scheduledInterval,
            'retrievabilityBefore': log.retrievabilityBefore,
            'stabilityBefore': log.stabilityBefore,
            'stateAfter': log.stateAfter.value,
            'stabilityAfter': log.stabilityAfter,
            'difficultyAfter': log.difficultyAfter,
          },
      ],
    };
  }

  static String _isoString(DateTime date) {
    final utc = date.toUtc();
    final ms = utc.millisecond.toString().padLeft(3, '0');
    final base = utc.toIso8601String();
    // Prefer fractional-seconds form when present; Dart already includes them.
    if (base.contains('.')) return base;
    return '${base.substring(0, base.length - 1)}.$ms'
        'Z';
  }
}

class ProgressBackupDocument {
  ProgressBackupDocument({
    required this.format,
    required this.version,
    required this.exportedAt,
    this.settings,
    required this.cards,
  });

  final String format;
  final int version;
  final DateTime exportedAt;
  final SettingsSnapshot? settings;
  final List<ProgressBackupCard> cards;

  factory ProgressBackupDocument.fromJson(Map<String, dynamic> json) {
    final settingsRaw = json['settings'];
    final cardsRaw = json['cards'];
    return ProgressBackupDocument(
      format: json['format'] as String? ?? '',
      version: json['version'] as int? ?? 0,
      exportedAt: _parseDate(json['exportedAt']) ?? DateTime.now().toUtc(),
      settings: settingsRaw is Map
          ? SettingsSnapshot.fromJson(Map<String, dynamic>.from(settingsRaw))
          : null,
      cards: cardsRaw is List
          ? [
              for (final row in cardsRaw)
                if (row is Map)
                  ProgressBackupCard.fromJson(Map<String, dynamic>.from(row)),
            ]
          : const [],
    );
  }
}

class ProgressBackupCard {
  ProgressBackupCard({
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
    this.createdAt,
    required this.schedule,
    List<ProgressBackupReview>? reviews,
  })  : tags = tags ?? [],
        reviews = reviews ?? [];

  final String expression;
  final String reading;
  final String furiganaMarkup;
  final String meaning;
  final String exampleJapanese;
  final String exampleMarkup;
  final String exampleMeaning;
  final String partOfSpeech;
  final List<String> tags;
  final String note;
  final DateTime? createdAt;
  final ProgressBackupSchedule schedule;
  final List<ProgressBackupReview> reviews;

  factory ProgressBackupCard.fromJson(Map<String, dynamic> json) {
    final scheduleRaw = json['schedule'];
    final reviewsRaw = json['reviews'];
    final tagsRaw = json['tags'];
    return ProgressBackupCard(
      expression: '${json['expression'] ?? ''}',
      reading: '${json['reading'] ?? ''}',
      furiganaMarkup: '${json['furiganaMarkup'] ?? ''}',
      meaning: '${json['meaning'] ?? ''}',
      exampleJapanese: '${json['exampleJapanese'] ?? ''}',
      exampleMarkup: '${json['exampleMarkup'] ?? ''}',
      exampleMeaning: '${json['exampleMeaning'] ?? ''}',
      partOfSpeech: '${json['partOfSpeech'] ?? ''}',
      tags: tagsRaw is List
          ? [for (final t in tagsRaw) '$t'.trim()].where((t) => t.isNotEmpty).toList()
          : const [],
      note: '${json['note'] ?? ''}',
      createdAt: _parseDate(json['createdAt']),
      schedule: scheduleRaw is Map
          ? ProgressBackupSchedule.fromJson(Map<String, dynamic>.from(scheduleRaw))
          : ProgressBackupSchedule.fresh(),
      reviews: reviewsRaw is List
          ? [
              for (final row in reviewsRaw)
                if (row is Map)
                  ProgressBackupReview.fromJson(Map<String, dynamic>.from(row)),
            ]
          : const [],
    );
  }

  VocabCard toVocabCard() {
    final card = VocabCard(
      expression: expression.trim(),
      reading: reading.trim(),
      furiganaMarkup: furiganaMarkup.trim(),
      meaning: meaning.trim(),
      exampleJapanese: exampleJapanese.trim(),
      exampleMarkup: exampleMarkup.trim(),
      exampleMeaning: exampleMeaning.trim(),
      partOfSpeech: partOfSpeech.trim(),
      tags: [
        for (final t in tags)
          if (t.trim().isNotEmpty) t.trim(),
      ],
      note: note.trim(),
      due: schedule.due,
      createdAt: createdAt ?? DateTime.now(),
      state: FSRSState.fromValue(schedule.state) ?? FSRSState.learning,
      step: schedule.step,
      stability: schedule.stability,
      difficulty: schedule.difficulty,
      lastReview: schedule.lastReview,
      introducedAt: schedule.introducedAt,
      reps: schedule.reps < 0 ? 0 : schedule.reps,
      lapses: schedule.lapses < 0 ? 0 : schedule.lapses,
      diagnosisRaw: schedule.diagnosis,
      isDifficult: schedule.isDifficult,
    );

    final sorted = [...reviews]..sort((a, b) => a.reviewedAt.compareTo(b.reviewedAt));
    card.logs = [
      for (final review in sorted)
        ReviewLog(
          rating: Rating.fromValue(review.rating) ?? Rating.good,
          reviewedAt: review.reviewedAt,
          elapsedDays: review.elapsedDays < 0 ? 0 : review.elapsedDays,
          scheduledInterval:
              review.scheduledInterval < 0 ? 0 : review.scheduledInterval,
          retrievabilityBefore: review.retrievabilityBefore,
          stabilityBefore: review.stabilityBefore,
          stateAfter: FSRSState.fromValue(review.stateAfter) ?? FSRSState.learning,
          stabilityAfter: review.stabilityAfter,
          difficultyAfter: review.difficultyAfter,
        ),
    ];
    return card;
  }
}

class ProgressBackupSchedule {
  ProgressBackupSchedule({
    required this.state,
    this.step,
    this.stability,
    this.difficulty,
    required this.due,
    this.lastReview,
    this.introducedAt,
    this.reps = 0,
    this.lapses = 0,
    this.diagnosis = '',
    this.isDifficult = false,
  });

  final int state;
  final int? step;
  final double? stability;
  final double? difficulty;
  final DateTime due;
  final DateTime? lastReview;
  final DateTime? introducedAt;
  final int reps;
  final int lapses;
  final String diagnosis;
  final bool isDifficult;

  factory ProgressBackupSchedule.fresh() => ProgressBackupSchedule(
        state: FSRSState.learning.value,
        step: 0,
        due: DateTime.now(),
      );

  factory ProgressBackupSchedule.fromJson(Map<String, dynamic> json) {
    return ProgressBackupSchedule(
      state: json['state'] as int? ?? 0,
      step: json['step'] as int?,
      stability: (json['stability'] as num?)?.toDouble(),
      difficulty: (json['difficulty'] as num?)?.toDouble(),
      due: _parseDate(json['due']) ?? DateTime.now(),
      lastReview: _parseDate(json['lastReview']),
      introducedAt: _parseDate(json['introducedAt']),
      reps: json['reps'] as int? ?? 0,
      lapses: json['lapses'] as int? ?? 0,
      diagnosis: '${json['diagnosis'] ?? ''}',
      isDifficult: json['isDifficult'] as bool? ?? false,
    );
  }
}

class ProgressBackupReview {
  ProgressBackupReview({
    required this.rating,
    required this.reviewedAt,
    this.elapsedDays = 0,
    this.scheduledInterval = 0,
    this.retrievabilityBefore = 0,
    this.stabilityBefore,
    this.stateAfter = 0,
    this.stabilityAfter = 0,
    this.difficultyAfter = 0,
  });

  final int rating;
  final DateTime reviewedAt;
  final int elapsedDays;
  final double scheduledInterval;
  final double retrievabilityBefore;
  final double? stabilityBefore;
  final int stateAfter;
  final double stabilityAfter;
  final double difficultyAfter;

  factory ProgressBackupReview.fromJson(Map<String, dynamic> json) {
    return ProgressBackupReview(
      rating: json['rating'] as int? ?? 3,
      reviewedAt: _parseDate(json['reviewedAt']) ?? DateTime.now(),
      elapsedDays: json['elapsedDays'] as int? ?? 0,
      scheduledInterval: (json['scheduledInterval'] as num?)?.toDouble() ?? 0,
      retrievabilityBefore:
          (json['retrievabilityBefore'] as num?)?.toDouble() ?? 0,
      stabilityBefore: (json['stabilityBefore'] as num?)?.toDouble(),
      stateAfter: json['stateAfter'] as int? ?? 0,
      stabilityAfter: (json['stabilityAfter'] as num?)?.toDouble() ?? 0,
      difficultyAfter: (json['difficultyAfter'] as num?)?.toDouble() ?? 0,
    );
  }
}

class ProgressBackupRestoreSummary {
  ProgressBackupRestoreSummary({
    required this.cardCount,
    required this.reviewCount,
    required this.restoredSettings,
  });

  final int cardCount;
  final int reviewCount;
  final bool restoredSettings;
}

class ProgressBackupException implements Exception {
  ProgressBackupException._(this.message);
  factory ProgressBackupException.emptyFile() =>
      ProgressBackupException._('檔案是空的。');
  factory ProgressBackupException.badJson(String detail) =>
      ProgressBackupException._('備份 JSON 格式有問題：$detail');
  factory ProgressBackupException.notABackup() => ProgressBackupException._(
        '這不是學習進度備份檔。請用設定頁的「匯入學習進度」選擇完整備份，或到單字庫匯入一般單字檔。',
      );
  factory ProgressBackupException.unsupportedVersion(int version) =>
      ProgressBackupException._('不支援的備份版本（$version）。請用較新的 App 開啟。');
  factory ProgressBackupException.unreadable() =>
      ProgressBackupException._('無法讀取檔案內容，請確認檔案是 UTF-8 編碼。');

  final String message;

  @override
  String toString() => message;
}

DateTime? _parseDate(Object? raw) {
  if (raw == null) return null;
  if (raw is DateTime) return raw.toUtc();
  final text = '$raw'.trim();
  if (text.isEmpty) return null;
  return DateTime.tryParse(text)?.toUtc();
}
