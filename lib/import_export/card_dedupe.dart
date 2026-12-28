import 'package:vocab/models/vocab_tags.dart';

/// Shared duplicate identity for import / deck merge.
///
/// 文型 cards ignore reading and treat `〜ために` / `ために` / `～ために` as the same.
abstract final class CardDedupe {
  /// Primary key used by [VocabCard] / [ImportedCard].
  static String key({
    required String expression,
    required String reading,
    List<String> tags = const [],
    String note = '',
    String partOfSpeech = '',
  }) {
    if (isGrammarContent(
      expression: expression,
      tags: tags,
      note: note,
      partOfSpeech: partOfSpeech,
    )) {
      return grammarKey(expression);
    }
    return '${expression.trim()}\u0001${reading.trim()}';
  }

  /// Stable key for a grammar pattern (`g:ために`).
  static String grammarKey(String expression) =>
      'g:${normalizeGrammarPattern(expression)}';

  /// Strip leading/trailing wave dashes and spaces so variants collide.
  static String normalizeGrammarPattern(String expression) {
    var text = expression.trim();
    text = text.replaceAll(RegExp(r'^[〜～~]+'), '');
    text = text.replaceAll(RegExp(r'[〜～~]+$'), '');
    return text.replaceAll(RegExp(r'\s+'), '');
  }

  static bool isGrammarContent({
    required String expression,
    List<String> tags = const [],
    String note = '',
    String partOfSpeech = '',
  }) {
    final grammarId = VocabTags.identity('文型');
    if (tags.any((t) {
      final name = VocabTags.components(t).$2;
      return VocabTags.identity(name) == grammarId ||
          VocabTags.identity(t) == grammarId;
    })) {
      return true;
    }
    if (VocabTags.identity(partOfSpeech.trim()) == grammarId) return true;
    final trimmedNote = note.trim();
    if (trimmedNote.startsWith('{') &&
        (trimmedNote.contains('"pattern"') ||
            trimmedNote.contains('"grammarPoints"') ||
            trimmedNote.contains('"usages"'))) {
      return true;
    }
    return false;
  }

  /// Extra keys an existing deck card should answer to during import lookup.
  ///
  /// Lets a plain `〜ために` card match a later 文型 import even before tags settle.
  static Set<String> lookupKeys({
    required String expression,
    required String reading,
    List<String> tags = const [],
    String note = '',
    String partOfSpeech = '',
  }) {
    final keys = <String>{
      key(
        expression: expression,
        reading: reading,
        tags: tags,
        note: note,
        partOfSpeech: partOfSpeech,
      ),
    };
    final normalized = normalizeGrammarPattern(expression);
    if (normalized.isNotEmpty &&
        (isGrammarContent(
              expression: expression,
              tags: tags,
              note: note,
              partOfSpeech: partOfSpeech,
            ) ||
            _looksLikePatternExpression(expression))) {
      keys.add(grammarKey(expression));
      // Also accept the raw expression forms that older builds used.
      keys.add('${expression.trim()}\u0001');
      keys.add('$normalized\u0001');
      if (expression.trim() != normalized) {
        keys.add('${expression.trim()}\u0001${reading.trim()}');
      }
    }
    return keys;
  }

  static bool _looksLikePatternExpression(String expression) {
    final trimmed = expression.trim();
    if (trimmed.isEmpty) return false;
    return RegExp(r'^[〜～~]').hasMatch(trimmed) ||
        RegExp(r'[〜～~]$').hasMatch(trimmed);
  }
}
