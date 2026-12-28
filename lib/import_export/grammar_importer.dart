import 'dart:convert';

import 'package:vocab/import_export/card_importer.dart';
import 'package:vocab/models/grammar_point.dart';
import 'package:vocab/models/vocab_tags.dart';

/// Converts the 文型 catalog JSON (`grammarPoints` / `comparisonSets`) into cards.
abstract final class GrammarImporter {
  /// True when [decoded] is a grammar catalog or a list/object of grammar points.
  static bool looksLike(Object? decoded) {
    if (decoded is Map) {
      if (decoded['grammarPoints'] is List) return true;
      return _looksLikePoint(decoded);
    }
    if (decoded is List && decoded.isNotEmpty) {
      final maps = decoded.whereType<Map>().toList();
      if (maps.isEmpty) return false;
      return maps.every(_looksLikePoint);
    }
    return false;
  }

  /// Parse a decoded JSON value into importable 文型 cards.
  ///
  /// Supported shapes:
  /// - `{ "grammarPoints": [...], "comparisonSets": [...] }`
  /// - `[ { pattern, usages, ... }, ... ]`
  /// - `{ pattern, usages, ... }` (single point)
  static List<ImportedCard> parseDecoded(Object? decoded) {
    if (decoded == null) {
      throw const ImportError(ImportErrorCode.noCardsFound, '找不到 grammarPoints。');
    }

    final pointMaps = <Map<String, dynamic>>[];
    var setMaps = <Map<String, dynamic>>[];

    if (decoded is Map) {
      final root = Map<String, dynamic>.from(decoded);
      final pointsRaw = root['grammarPoints'];
      if (pointsRaw is List) {
        for (final item in pointsRaw) {
          if (item is Map) {
            pointMaps.add(Map<String, dynamic>.from(item));
          }
        }
        final setsRaw = root['comparisonSets'];
        if (setsRaw is List) {
          for (final item in setsRaw) {
            if (item is Map) {
              setMaps.add(Map<String, dynamic>.from(item));
            }
          }
        }
      } else if (_looksLikePoint(root)) {
        pointMaps.add(root);
        final nested = root['comparisonSets'];
        if (nested is List) {
          for (final item in nested) {
            if (item is Map) {
              setMaps.add(Map<String, dynamic>.from(item));
            }
          }
        }
      }
    } else if (decoded is List) {
      for (final item in decoded) {
        if (item is Map && _looksLikePoint(item)) {
          pointMaps.add(Map<String, dynamic>.from(item));
        }
      }
    }

    if (pointMaps.isEmpty) {
      throw const ImportError(
        ImportErrorCode.noCardsFound,
        '文型 JSON 裡沒有可用的 grammarPoints（需要 pattern）。',
      );
    }

    final cards = <ImportedCard>[];
    for (final pointMap in pointMaps) {
      final card = _cardFromPoint(
        pointMap: pointMap,
        allPointMaps: pointMaps,
        setMaps: setMaps,
      );
      if (card != null) cards.add(card);
    }

    if (cards.isEmpty) {
      throw const ImportError(
        ImportErrorCode.noCardsFound,
        '文型 JSON 讀得到資料，但沒有有效的 pattern。',
      );
    }
    return cards;
  }

  static ImportedCard? _cardFromPoint({
    required Map<String, dynamic> pointMap,
    required List<Map<String, dynamic>> allPointMaps,
    required List<Map<String, dynamic>> setMaps,
  }) {
    final pattern = '${pointMap['pattern'] ?? ''}'.trim();
    if (pattern.isEmpty) return null;

    final point = GrammarPoint.fromJson(pointMap);
    final example = _primaryExample(point);
    final (jpPlain, jpMarkup, zh) = _exampleFields(example);

    final tags = <String>{
      '文型',
      if (point.level != null && point.level!.trim().isNotEmpty) point.level!.trim(),
      ...point.registerTags.map((t) => t.trim()).where((t) => t.isNotEmpty),
      ..._extraTags(pointMap),
    };

    final siblingMaps = _siblingPoints(pointMap, point, allPointMaps);
    final relevantSets = _setsFor([pointMap, ...siblingMaps], setMaps);
    // Keep note self-contained but avoid embedding the entire catalog (and
    // never create a map graph that jsonEncode would see as a cycle).
    final noteMap = <String, dynamic>{
      for (final entry in pointMap.entries)
        if (entry.key != 'grammarPoints' && entry.key != 'comparisonSets')
          entry.key: entry.value,
      if (relevantSets.isNotEmpty) 'comparisonSets': relevantSets,
      if (siblingMaps.isNotEmpty) 'grammarPoints': siblingMaps,
    };

    return ImportedCard(
      expression: pattern,
      meaning: (point.shortGloss ?? '').trim(),
      exampleJapanese: jpPlain,
      exampleMarkup: jpMarkup,
      exampleMeaning: zh,
      partOfSpeech: '文型',
      tags: VocabTags.normalized(tags.toList()),
      note: const JsonEncoder.withIndent('  ').convert(noteMap),
    );
  }

  static List<String> _extraTags(Map<String, dynamic> pointMap) {
    final raw = pointMap['tags'];
    if (raw is! List) return const [];
    return [
      for (final item in raw)
        if ('$item'.trim().isNotEmpty) '$item'.trim(),
    ];
  }

  /// Only the sets these points link to; the screens look sets up by id.
  static List<Map<String, dynamic>> _setsFor(
    List<Map<String, dynamic>> points,
    List<Map<String, dynamic>> setMaps,
  ) {
    final wanted = {
      for (final point in points)
        if (point['comparisonSetIds'] case final List ids)
          for (final id in ids) '$id'.trim(),
    };
    return [
      for (final set in setMaps)
        if (wanted.contains('${set['id'] ?? ''}')) set,
    ];
  }

  /// Current point plus comparison targets, each without nested catalogs.
  static List<Map<String, dynamic>> _siblingPoints(
    Map<String, dynamic> pointMap,
    GrammarPoint point,
    List<Map<String, dynamic>> allPointMaps,
  ) {
    final wanted = <String>{
      '${pointMap['id'] ?? ''}',
      for (final comparison in point.comparisons)
        if (comparison.targetId != null && comparison.targetId!.isNotEmpty)
          comparison.targetId!,
    }..removeWhere((id) => id.isEmpty);

    Map<String, dynamic> scrub(Map<String, dynamic> raw) => {
          for (final entry in raw.entries)
            if (entry.key != 'grammarPoints' && entry.key != 'comparisonSets')
              entry.key: entry.value,
        };

    if (wanted.isEmpty) return [scrub(pointMap)];

    final out = <Map<String, dynamic>>[];
    final seen = <String>{};
    for (final raw in allPointMaps) {
      final id = '${raw['id'] ?? ''}';
      if (!wanted.contains(id) || !seen.add(id)) continue;
      out.add(scrub(raw));
    }
    if (out.isEmpty) out.add(scrub(pointMap));
    return out;
  }

  static GrammarExample? _primaryExample(GrammarPoint point) {
    if (point.examples.isNotEmpty) return point.examples.first;
    for (final usage in point.usages) {
      final example = usage.example;
      if (example != null && example.jp.trim().isNotEmpty) return example;
    }
    return null;
  }

  /// Returns (plain JP, Anki-style markup, ZH).
  static (String, String, String) _exampleFields(GrammarExample? example) {
    if (example == null) return ('', '', '');
    final raw = example.jp.trim();
    if (raw.isEmpty) return ('', '', example.zh.trim());
    final markup = toAnkiFuriganaMarkup(raw);
    final plain = stripGrammarMarkup(raw);
    return (plain, markup == plain ? '' : markup, example.zh.trim());
  }

  /// `{漢字|かんじ}` → `漢字[かんじ]`, and strips `[[highlight]]`.
  static String toAnkiFuriganaMarkup(String source) {
    var text = source.replaceAllMapped(
      RegExp(r'\[\[(.+?)\]\]'),
      (m) => m.group(1)!,
    );
    text = text.replaceAllMapped(
      RegExp(r'\{([^|{}]+)\|([^{}]+)\}'),
      (m) => '${m.group(1)}[${m.group(2)}]',
    );
    return text;
  }

  static bool _looksLikePoint(Map map) {
    final pattern = '${map['pattern'] ?? ''}'.trim();
    if (pattern.isEmpty) return false;
    // Vocab-card rows use expression/word; grammar points use pattern.
    if (map.containsKey('expression') || map.containsKey('word')) return false;
    return map.containsKey('usages') ||
        map.containsKey('connection') ||
        map.containsKey('shortGloss') ||
        map.containsKey('id');
  }
}
