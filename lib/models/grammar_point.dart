import 'dart:convert';

import 'package:vocab/models/vocab_card.dart';
import 'package:vocab/models/vocab_tags.dart';

/// Accent colour used for grammar highlights / connection tails.
const grammarAccent = 0xFFBF8CFF;

/// Full payload that may live in a 文型 card's `note` field.
class GrammarPayload {
  const GrammarPayload({
    required this.point,
    this.comparisonSets = const [],
    this.allPoints = const [],
  });

  final GrammarPoint point;
  final List<ComparisonSet> comparisonSets;
  final List<GrammarPoint> allPoints;

  ComparisonSet? setById(String id) {
    for (final set in comparisonSets) {
      if (set.id == id) return set;
    }
    return null;
  }

  GrammarPoint? pointById(String id) {
    for (final p in allPoints) {
      if (p.id == id) return p;
    }
    return null;
  }

  /// Parse from a card tagged 文型. Returns null when the note is not grammar JSON.
  static GrammarPayload? tryFromCard(VocabCard card) {
    if (!isGrammarTagged(card)) return null;
    return tryParse(card.note, expression: card.expression);
  }

  static bool isGrammarTagged(VocabCard card) {
    final key = VocabTags.identity('文型');
    return card.groupingTags.any((t) => VocabTags.identity(t) == key);
  }

  static GrammarPayload? tryParse(String raw, {String? expression}) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty || (!trimmed.startsWith('{') && !trimmed.startsWith('['))) {
      return null;
    }
    Object? decoded;
    try {
      decoded = jsonDecode(trimmed);
    } catch (_) {
      return null;
    }
    if (decoded is! Map) return null;
    final map = Map<String, dynamic>.from(decoded);

    final sets = <ComparisonSet>[];
    final setsRaw = map['comparisonSets'];
    if (setsRaw is List) {
      for (final item in setsRaw) {
        if (item is Map) {
          sets.add(ComparisonSet.fromJson(Map<String, dynamic>.from(item)));
        }
      }
    }

    final points = <GrammarPoint>[];
    final pointsRaw = map['grammarPoints'];
    if (pointsRaw is List) {
      for (final item in pointsRaw) {
        if (item is Map) {
          points.add(GrammarPoint.fromJson(Map<String, dynamic>.from(item)));
        }
      }
    }

    GrammarPoint? point;
    if (map.containsKey('pattern') && map.containsKey('usages')) {
      point = GrammarPoint.fromJson(map);
      if (!points.any((p) => p.id == point!.id)) {
        points.insert(0, point);
      }
    } else if (map['grammarPoint'] is Map) {
      point = GrammarPoint.fromJson(
        Map<String, dynamic>.from(map['grammarPoint'] as Map),
      );
      if (!points.any((p) => p.id == point!.id)) {
        points.insert(0, point);
      }
    } else if (points.isNotEmpty) {
      point = _matchPoint(points, expression);
    }

    if (point == null) return null;
    return GrammarPayload(
      point: point,
      comparisonSets: sets,
      allPoints: points,
    );
  }

  static GrammarPoint? _matchPoint(List<GrammarPoint> points, String? expression) {
    if (points.isEmpty) return null;
    if (expression == null || expression.trim().isEmpty) return points.first;
    final needle = _normalizePattern(expression);
    for (final p in points) {
      if (_normalizePattern(p.pattern) == needle) return p;
      if (p.id == expression.trim()) return p;
    }
    for (final p in points) {
      final pat = _normalizePattern(p.pattern);
      if (needle.contains(pat) || pat.contains(needle)) return p;
    }
    return points.first;
  }

  static String _normalizePattern(String value) {
    return value
        .trim()
        .replaceAll('〜', '')
        .replaceAll('～', '')
        .replaceAll('~', '')
        .replaceAll(' ', '');
  }
}

class GrammarPoint {
  const GrammarPoint({
    required this.id,
    required this.pattern,
    this.level,
    this.registerTags = const [],
    this.shortGloss,
    this.description,
    this.connection,
    this.usages = const [],
    this.examples = const [],
    this.commonMistakes = const [],
    this.comparisons = const [],
    this.comparisonSetIds = const [],
    this.relatedWords = const [],
  });

  final String id;
  final String pattern;
  final String? level;
  final List<String> registerTags;
  final String? shortGloss;
  final String? description;
  final GrammarConnection? connection;
  final List<GrammarUsage> usages;
  final List<GrammarExample> examples;
  final List<GrammarMistake> commonMistakes;
  final List<GrammarComparison> comparisons;
  final List<String> comparisonSetIds;
  final List<GrammarRelatedWord> relatedWords;

  /// Separate usage cards (ために-style) vs one combined list (ている-style).
  bool get usesSeparateUsageCards =>
      usages.any((u) => (u.note != null && u.note!.trim().isNotEmpty) ||
          (u.connectionLabel != null && u.connectionLabel!.trim().isNotEmpty));

  factory GrammarPoint.fromJson(Map<String, dynamic> json) {
    return GrammarPoint(
      id: '${json['id'] ?? ''}',
      pattern: '${json['pattern'] ?? ''}',
      level: _nullableString(json['level']),
      registerTags: _stringList(json['registerTags']),
      shortGloss: _nullableString(json['shortGloss']),
      description: _nullableString(json['description']),
      connection: json['connection'] is Map
          ? GrammarConnection.fromJson(
              Map<String, dynamic>.from(json['connection'] as Map),
            )
          : null,
      usages: _mapList(json['usages'], GrammarUsage.fromJson),
      examples: _mapList(json['examples'], GrammarExample.fromJson),
      commonMistakes: _mapList(json['commonMistakes'], GrammarMistake.fromJson),
      comparisons: _mapList(json['comparisons'], GrammarComparison.fromJson),
      comparisonSetIds: _stringList(json['comparisonSetIds']),
      relatedWords: _mapList(json['relatedWords'], GrammarRelatedWord.fromJson),
    );
  }
}

class GrammarConnection {
  const GrammarConnection({
    this.slots = const [],
    this.tail = '',
  });

  final List<String> slots;
  final String tail;

  factory GrammarConnection.fromJson(Map<String, dynamic> json) {
    return GrammarConnection(
      slots: _stringList(json['slots']),
      tail: '${json['tail'] ?? ''}',
    );
  }
}

class GrammarUsage {
  const GrammarUsage({
    required this.id,
    required this.title,
    this.connectionLabel,
    this.hint,
    this.note,
    this.badge,
    this.example,
  });

  final String id;
  final String title;
  final String? connectionLabel;
  final String? hint;
  final String? note;
  final GrammarUsageBadge? badge;
  final GrammarExample? example;

  factory GrammarUsage.fromJson(Map<String, dynamic> json) {
    return GrammarUsage(
      id: '${json['id'] ?? ''}',
      title: '${json['title'] ?? ''}',
      connectionLabel: _nullableString(json['connectionLabel']),
      hint: _nullableString(json['hint']),
      note: _nullableString(json['note']),
      badge: json['badge'] is Map
          ? GrammarUsageBadge.fromJson(
              Map<String, dynamic>.from(json['badge'] as Map),
            )
          : null,
      example: json['example'] is Map
          ? GrammarExample.fromJson(
              Map<String, dynamic>.from(json['example'] as Map),
            )
          : null,
    );
  }
}

class GrammarUsageBadge {
  const GrammarUsageBadge({this.pos, this.note});

  final String? pos;
  final String? note;

  factory GrammarUsageBadge.fromJson(Map<String, dynamic> json) {
    return GrammarUsageBadge(
      pos: _nullableString(json['pos']),
      note: _nullableString(json['note']),
    );
  }
}

class GrammarExample {
  const GrammarExample({this.jp = '', this.zh = ''});

  final String jp;
  final String zh;

  factory GrammarExample.fromJson(Map<String, dynamic> json) {
    return GrammarExample(
      jp: '${json['jp'] ?? ''}',
      zh: '${json['zh'] ?? ''}',
    );
  }
}

class GrammarMistake {
  const GrammarMistake({
    this.wrong = '',
    this.correct = '',
    this.note = '',
  });

  final String wrong;
  final String correct;
  final String note;

  factory GrammarMistake.fromJson(Map<String, dynamic> json) {
    return GrammarMistake(
      wrong: '${json['wrong'] ?? ''}',
      correct: '${json['correct'] ?? ''}',
      note: '${json['note'] ?? ''}',
    );
  }
}

class GrammarComparison {
  const GrammarComparison({
    this.targetId,
    this.targetPattern = '',
    this.selfLabel,
    this.selfExample,
    this.targetLabel,
    this.targetExample,
    this.keyDifference,
  });

  final String? targetId;
  final String targetPattern;
  final String? selfLabel;
  final String? selfExample;
  final String? targetLabel;
  final String? targetExample;
  final String? keyDifference;

  factory GrammarComparison.fromJson(Map<String, dynamic> json) {
    return GrammarComparison(
      targetId: _nullableString(json['targetId']),
      targetPattern: '${json['targetPattern'] ?? ''}',
      selfLabel: _nullableString(json['selfLabel']),
      selfExample: _nullableString(json['selfExample']),
      targetLabel: _nullableString(json['targetLabel']),
      targetExample: _nullableString(json['targetExample']),
      keyDifference: _nullableString(json['keyDifference']),
    );
  }
}

class GrammarRelatedWord {
  const GrammarRelatedWord({
    this.wordId,
    required this.surface,
    this.pos,
  });

  final String? wordId;
  final String surface;
  final String? pos;

  factory GrammarRelatedWord.fromJson(Map<String, dynamic> json) {
    return GrammarRelatedWord(
      wordId: _nullableString(json['wordId']),
      surface: '${json['surface'] ?? ''}',
      pos: _nullableString(json['pos']),
    );
  }
}

class ComparisonSet {
  const ComparisonSet({
    required this.id,
    required this.title,
    this.intro,
    this.items = const [],
    this.mistakes = const [],
  });

  final String id;
  final String title;
  final String? intro;
  final List<ComparisonSetItem> items;
  final List<GrammarMistake> mistakes;

  factory ComparisonSet.fromJson(Map<String, dynamic> json) {
    return ComparisonSet(
      id: '${json['id'] ?? ''}',
      title: '${json['title'] ?? ''}',
      intro: _nullableString(json['intro']),
      items: _mapList(json['items'], ComparisonSetItem.fromJson),
      mistakes: _mapList(json['mistakes'], GrammarMistake.fromJson),
    );
  }
}

class ComparisonSetItem {
  const ComparisonSetItem({
    this.grammarId,
    required this.pattern,
    this.difference,
    this.example,
  });

  final String? grammarId;
  final String pattern;
  final String? difference;
  final String? example;

  factory ComparisonSetItem.fromJson(Map<String, dynamic> json) {
    return ComparisonSetItem(
      grammarId: _nullableString(json['grammarId']),
      pattern: '${json['pattern'] ?? ''}',
      difference: _nullableString(json['difference']),
      example: _nullableString(json['example']),
    );
  }
}

// ---------------------------------------------------------------------------
// Markup: [[highlight]] and {kanji|ruby}
// ---------------------------------------------------------------------------

class GrammarTextSpan {
  const GrammarTextSpan({
    required this.text,
    this.ruby,
    this.highlight = false,
  });

  final String text;
  final String? ruby;
  final bool highlight;
}

/// Parse grammar markup into display spans.
List<GrammarTextSpan> parseGrammarMarkup(String source) {
  if (source.isEmpty) return const [];
  final spans = <GrammarTextSpan>[];
  final highlightRe = RegExp(r'\[\[(.+?)\]\]');
  var cursor = 0;
  for (final match in highlightRe.allMatches(source)) {
    if (match.start > cursor) {
      spans.addAll(_parseRubySpans(source.substring(cursor, match.start)));
    }
    for (final inner in _parseRubySpans(match.group(1)!)) {
      spans.add(GrammarTextSpan(
        text: inner.text,
        ruby: inner.ruby,
        highlight: true,
      ));
    }
    cursor = match.end;
  }
  if (cursor < source.length) {
    spans.addAll(_parseRubySpans(source.substring(cursor)));
  }
  return spans;
}

List<GrammarTextSpan> _parseRubySpans(String source) {
  if (source.isEmpty) return const [];
  final spans = <GrammarTextSpan>[];
  final rubyRe = RegExp(r'\{([^|{}]+)\|([^{}]+)\}');
  var cursor = 0;
  for (final match in rubyRe.allMatches(source)) {
    if (match.start > cursor) {
      spans.add(GrammarTextSpan(text: source.substring(cursor, match.start)));
    }
    spans.add(GrammarTextSpan(
      text: match.group(1)!,
      ruby: match.group(2),
    ));
    cursor = match.end;
  }
  if (cursor < source.length) {
    spans.add(GrammarTextSpan(text: source.substring(cursor)));
  }
  return spans;
}

String stripGrammarMarkup(String source) {
  return parseGrammarMarkup(source).map((s) => s.text).join();
}

String? _nullableString(Object? value) {
  if (value == null) return null;
  final text = '$value'.trim();
  return text.isEmpty ? null : text;
}

List<String> _stringList(Object? value) {
  if (value is! List) return const [];
  return [
    for (final item in value)
      if ('$item'.trim().isNotEmpty) '$item'.trim(),
  ];
}

List<T> _mapList<T>(
  Object? value,
  T Function(Map<String, dynamic>) fromJson,
) {
  if (value is! List) return const [];
  final out = <T>[];
  for (final item in value) {
    if (item is Map) {
      out.add(fromJson(Map<String, dynamic>.from(item)));
    }
  }
  return out;
}
