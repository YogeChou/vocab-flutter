import 'dart:convert';
import 'dart:typed_data';

import 'package:vocab/furigana/furigana_parser.dart';
import 'package:vocab/import_export/card_dedupe.dart';
import 'package:vocab/import_export/csv_parser.dart';
import 'package:vocab/import_export/grammar_importer.dart';
import 'package:vocab/models/vocab_tags.dart';

// ---------------------------------------------------------------------------
// Plain card content (maps to lib/models/vocab_card.dart when added).
// ---------------------------------------------------------------------------

/// Mutable card fields used by import merge helpers (no persistence layer).
class VocabCardData {
  VocabCardData({
    this.expression = '',
    this.reading = '',
    this.furiganaMarkup = '',
    this.meaning = '',
    this.exampleJapanese = '',
    this.exampleMarkup = '',
    this.exampleMeaning = '',
    this.partOfSpeech = '',
    List<String>? tags,
    this.note = '',
    this.due,
    this.groupingIndex = '',
  }) : tags = tags ?? [];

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
  DateTime? due;

  /// See VocabCard.groupingIndex — used to decide when to refresh indexes.
  String groupingIndex;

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

  Set<String> get dedupeLookupKeys => CardDedupe.lookupKeys(
        expression: expression,
        reading: displayReading,
        tags: tags,
        note: note,
        partOfSpeech: partOfSpeech,
      );

  List<String> get groupingTags {
    final fromTags = tags.map(VocabTags.groupKeyFor).whereType<String>();
    final fromSpeech =
        VocabTags.matchedOptionsIn(partOfSpeech).map((o) => o.group).whereType<String>();
    return VocabTags.orderedGroupKeys([...fromTags, ...fromSpeech]);
  }
}

// ---------------------------------------------------------------------------
// Parsed card
// ---------------------------------------------------------------------------

/// A card as read from a file, before it becomes a [VocabCardData].
class ImportedCard {
  ImportedCard({
    this.expression = '',
    this.reading = '',
    this.furiganaMarkup = '',
    this.meaning = '',
    this.exampleJapanese = '',
    this.exampleMarkup = '',
    this.exampleMeaning = '',
    this.partOfSpeech = '',
    List<String>? tags,
    this.note = '',
    String? id,
  })  : tags = tags ?? [],
        id = id ?? ImportedCard._nextId();

  static var _idSeq = 0;
  static String _nextId() => 'imported-${++_idSeq}';

  final String id;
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

  bool get isValid => expression.trim().isNotEmpty;

  String get effectiveReading {
    if (reading.isNotEmpty) return reading;
    if (furiganaMarkup.isNotEmpty) {
      return FuriganaParser.kanaReading(furiganaMarkup);
    }
    return '';
  }

  String get dedupeKey => CardDedupe.key(
        expression: expression,
        reading: effectiveReading,
        tags: tags,
        note: note,
        partOfSpeech: partOfSpeech,
      );

  /// Copy content onto [card], leaving scheduling state untouched.
  /// Blank fields are ignored. Returns whether anything changed.
  bool applyContent(VocabCardData card) {
    var changed = false;

    bool set(String Function(VocabCardData) get, void Function(VocabCardData, String) put, String value) {
      final trimmed = value.trim();
      if (trimmed.isEmpty || get(card) == trimmed) return false;
      put(card, trimmed);
      return true;
    }

    if (set((c) => c.expression, (c, v) => c.expression = v, expression)) changed = true;
    if (set((c) => c.reading, (c, v) => c.reading = v, reading)) changed = true;
    if (set((c) => c.furiganaMarkup, (c, v) => c.furiganaMarkup = v, furiganaMarkup)) {
      changed = true;
    }
    if (set((c) => c.meaning, (c, v) => c.meaning = v, meaning)) changed = true;
    if (set((c) => c.exampleJapanese, (c, v) => c.exampleJapanese = v, exampleJapanese)) {
      changed = true;
    }
    if (set((c) => c.exampleMarkup, (c, v) => c.exampleMarkup = v, exampleMarkup)) {
      changed = true;
    }
    if (set((c) => c.exampleMeaning, (c, v) => c.exampleMeaning = v, exampleMeaning)) {
      changed = true;
    }
    if (set((c) => c.partOfSpeech, (c, v) => c.partOfSpeech = v, partOfSpeech)) {
      changed = true;
    }
    if (set((c) => c.note, (c, v) => c.note = v, note)) changed = true;

    final incomingTags = tags.map((t) => t.trim()).where((t) => t.isNotEmpty).toList();
    if (incomingTags.isNotEmpty && !_listEquals(card.tags, incomingTags)) {
      card.tags = List<String>.from(incomingTags);
      changed = true;
    }

  // TODO: when VocabCard.refreshSearchIndexes exists, call it when
  // `changed || card.groupingIndex.isEmpty`.
    return changed;
  }

  VocabCardData makeCard({DateTime? due}) {
    final now = due ?? DateTime.now();
    return VocabCardData(
      expression: expression.trim(),
      reading: reading.trim(),
      furiganaMarkup: furiganaMarkup.trim(),
      meaning: meaning.trim(),
      exampleJapanese: exampleJapanese.trim(),
      exampleMarkup: exampleMarkup.trim(),
      exampleMeaning: exampleMeaning.trim(),
      partOfSpeech: partOfSpeech.trim(),
      tags: tags.map((t) => t.trim()).where((t) => t.isNotEmpty).toList(),
      note: note.trim(),
      due: now,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ImportedCard &&
          id == other.id &&
          expression == other.expression &&
          dedupeKey == other.dedupeKey;

  @override
  int get hashCode => Object.hash(id, dedupeKey);
}

bool _listEquals<T>(List<T> a, List<T> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

// ---------------------------------------------------------------------------
// Errors
// ---------------------------------------------------------------------------

enum ImportErrorCode {
  unreadableText,
  emptyFile,
  badJSON,
  noCardsFound,
  downloadFailed,
}

class ImportError implements Exception {
  const ImportError(this.code, [this.detail = '']);

  final ImportErrorCode code;
  final String detail;

  static const noWordsMessage =
      '檔案裡找不到任何單字。請確認至少有一個欄位是單字本身（expression / word / 單字）。';

  String get message {
    switch (code) {
      case ImportErrorCode.unreadableText:
        return '無法讀取檔案內容，請確認檔案是 UTF-8 編碼。';
      case ImportErrorCode.emptyFile:
        return '檔案是空的。';
      case ImportErrorCode.badJSON:
        return 'JSON 格式有問題：$detail';
      case ImportErrorCode.noCardsFound:
        return detail.isEmpty ? noWordsMessage : detail;
      case ImportErrorCode.downloadFailed:
        return detail;
    }
  }

  @override
  String toString() => message;
}

// ---------------------------------------------------------------------------
// Duplicate handling
// ---------------------------------------------------------------------------

enum DuplicateStrategy {
  skip,
  updateContent,
  insertAnyway;

  String get label {
    switch (this) {
      case DuplicateStrategy.skip:
        return '略過';
      case DuplicateStrategy.updateContent:
        return '更新內容';
      case DuplicateStrategy.insertAnyway:
        return '一併新增';
    }
  }

  String get explanation {
    switch (this) {
      case DuplicateStrategy.skip:
        return '重複的單字完全不動，只加入新的字。';
      case DuplicateStrategy.updateContent:
        return '重複的單字會更新成檔案裡的內容（意思、例句、標籤…），但背誦進度完全保留。適合在電腦上改好內容再同步回來。';
      case DuplicateStrategy.insertAnyway:
        return '重複的單字會再加一張新卡片。通常只有同形不同義的字才需要。';
    }
  }
}

// ---------------------------------------------------------------------------
// Summary
// ---------------------------------------------------------------------------

class ImportSummary {
  int inserted = 0;
  int updated = 0;
  int unchanged = 0;
  int skippedDuplicates = 0;
  int skippedInvalid = 0;

  int get total =>
      inserted + updated + unchanged + skippedDuplicates + skippedInvalid;

  bool get didChangeAnything => inserted > 0 || updated > 0;
}

// ---------------------------------------------------------------------------
// Importer
// ---------------------------------------------------------------------------

enum _ImportedField {
  expression,
  reading,
  furiganaMarkup,
  meaning,
  exampleJapanese,
  exampleMarkup,
  exampleMeaning,
  partOfSpeech,
  note,
}

abstract final class CardImporter {
  static String normalizeKey(String key) {
    final folded = _foldCaseWidth(key);
    return folded.replaceAll(RegExp(r'[^a-zA-Z0-9\u0080-\uFFFF]'), '');
  }

  static String _foldCaseWidth(String key) {
    final buf = StringBuffer();
    for (final rune in key.runes) {
      var r = rune;
      if (r >= 0xFF01 && r <= 0xFF5E) {
        r -= 0xFEE0;
      } else if (r >= 0xFF10 && r <= 0xFF19) {
        r -= 0xFEE0;
      }
      buf.write(String.fromCharCode(r).toLowerCase());
    }
    return buf.toString();
  }

  static const _aliases = <_ImportedField, List<String>>{
    _ImportedField.expression: [
      'expression', 'word', 'japanese', 'jp', 'term', 'front',
      'kanji', 'vocab', 'vocabulary', '單字', '日文', '單詞', '詞彙',
      '單語', '単語', '見出し語', '語彙',
    ],
    _ImportedField.reading: [
      'reading', 'kana', 'hiragana', 'yomi', 'yomikata', 'pronunciation',
      '讀音', '假名', '平假名', '発音', 'よみ',
    ],
    _ImportedField.furiganaMarkup: [
      'furigana', 'furiganamarkup', 'ruby', 'markup',
      'expressionfurigana', '振假名', '注音',
    ],
    _ImportedField.meaning: [
      'meaning', 'chinese', 'zh', 'zhtw', 'definition', 'translation',
      'back', 'gloss', '意思', '中文', '解釋', '翻譯', '釋義',
    ],
    _ImportedField.exampleJapanese: [
      'example', 'examplejapanese', 'sentence', 'examplesentence',
      'examplejp', '例句', '例文',
    ],
    _ImportedField.exampleMarkup: [
      'examplefurigana', 'examplemarkup', 'exampleruby',
      'sentencefurigana', '例句振假名', '例句注音',
    ],
    _ImportedField.exampleMeaning: [
      'examplemeaning', 'exampletranslation', 'examplechinese',
      'sentencemeaning', 'sentencetranslation',
      '例句翻譯', '例句中文', '例句意思',
    ],
    _ImportedField.partOfSpeech: [
      'partofspeech', 'pos', 'wordtype', 'type', 'class',
      '詞性', '品詞',
    ],
    _ImportedField.note: [
      'note', 'notes', 'memo', 'comment', 'remark', '備註', '筆記', '註記',
    ],
  };

  static const _tagKeys = [
    'tags', 'tag', 'labels', 'label', 'deck', 'category',
    'categories', '標籤', '分類', '牌組',
  ];

  static const _noteKeys = [
    'note', 'notes', 'memo', 'comment', 'remark', '備註', '筆記', '註記',
  ];

  static const _positionalFields = [
    _ImportedField.expression,
    _ImportedField.reading,
    _ImportedField.meaning,
    _ImportedField.exampleJapanese,
    _ImportedField.exampleMeaning,
  ];

  static List<String> _splitTags(String raw) => VocabTags.parseField(raw);

  static String _fieldString(ImportedCard card, _ImportedField field) {
    switch (field) {
      case _ImportedField.expression:
        return card.expression;
      case _ImportedField.reading:
        return card.reading;
      case _ImportedField.furiganaMarkup:
        return card.furiganaMarkup;
      case _ImportedField.meaning:
        return card.meaning;
      case _ImportedField.exampleJapanese:
        return card.exampleJapanese;
      case _ImportedField.exampleMarkup:
        return card.exampleMarkup;
      case _ImportedField.exampleMeaning:
        return card.exampleMeaning;
      case _ImportedField.partOfSpeech:
        return card.partOfSpeech;
      case _ImportedField.note:
        return card.note;
    }
  }

  static void _setField(ImportedCard card, _ImportedField field, String value) {
    switch (field) {
      case _ImportedField.expression:
        card.expression = value;
      case _ImportedField.reading:
        card.reading = value;
      case _ImportedField.furiganaMarkup:
        card.furiganaMarkup = value;
      case _ImportedField.meaning:
        card.meaning = value;
      case _ImportedField.exampleJapanese:
        card.exampleJapanese = value;
      case _ImportedField.exampleMarkup:
        card.exampleMarkup = value;
      case _ImportedField.exampleMeaning:
        card.exampleMeaning = value;
      case _ImportedField.partOfSpeech:
        card.partOfSpeech = value;
      case _ImportedField.note:
        card.note = value;
    }
  }

  static void assign({required String key, required String value, required ImportedCard card}) {
    final normalized = normalizeKey(key);
    if (value.isEmpty) return;

    if (_tagKeys.contains(normalized)) {
      card.tags.addAll(_splitTags(value));
      return;
    }
    for (final entry in _aliases.entries) {
      if (entry.value.contains(normalized)) {
        if (_fieldString(card, entry.key).isEmpty) {
          _setField(card, entry.key, value);
        }
        return;
      }
    }
  }

  static List<ImportedCard> parse(Uint8List data, String filename) {
    final ext = filename.contains('.') ? filename.split('.').last.toLowerCase() : '';

    switch (ext) {
      case 'json':
        try {
          return parseJSON(data);
        } on ImportError catch (e) {
          if (e.code == ImportErrorCode.badJSON) {
            final text = decodeText(data);
            if (text != null) {
              final cards = _tryParseCsv(text);
              if (cards != null && cards.isNotEmpty) return cards;
            }
          }
          rethrow;
        }
      case 'tsv':
        final text = decodeText(data);
        if (text == null) throw const ImportError(ImportErrorCode.unreadableText);
        return parseCSV(text, delimiter: '\t');
      case 'csv':
      case 'txt':
        final text = decodeText(data);
        if (text == null) throw const ImportError(ImportErrorCode.unreadableText);
        return parseCSV(text);
      default:
        final text = decodeText(data);
        if (text == null) throw const ImportError(ImportErrorCode.unreadableText);
        final trimmed = text.trim();
        if (trimmed.startsWith('[') || trimmed.startsWith('{')) {
          try {
            return parseJSON(data);
          } on ImportError catch (e) {
            if (e.code == ImportErrorCode.badJSON) return parseCSV(text);
            rethrow;
          }
        }
        return parseCSV(text);
    }
  }

  static List<ImportedCard>? _tryParseCsv(String text) {
    try {
      return parseCSV(text);
    } on ImportError {
      return null;
    }
  }

  static List<ImportedCard> parseText(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) throw const ImportError(ImportErrorCode.emptyFile);
    if (trimmed.startsWith('[') || trimmed.startsWith('{')) {
      try {
        return parseJSON(Uint8List.fromList(utf8.encode(trimmed)));
      } on ImportError catch (e) {
        if (e.code == ImportErrorCode.badJSON) return parseCSV(text);
        rethrow;
      }
    }
    return parseCSV(text);
  }

  static String? decodeText(Uint8List data) {
    if (data.length >= 2) {
      if ((data[0] == 0xFF && data[1] == 0xFE) || (data[0] == 0xFE && data[1] == 0xFF)) {
        final endian = data[0] == 0xFF ? Endian.little : Endian.big;
        return _decodeUtf16(Uint8List.sublistView(data, 2), endian);
      }
    }
    try {
      final utf8Text = utf8.decode(data, allowMalformed: true);
      if (utf8Text.contains('\u0000')) {
        final le = _decodeUtf16(data, Endian.little);
        final be = _decodeUtf16(data, Endian.big);
        final candidates = [if (le != null) le, if (be != null) be];
        if (candidates.isNotEmpty) {
          candidates.sort((a, b) => _textScore(b).compareTo(_textScore(a)));
          if (_textScore(candidates.first) > _textScore(utf8Text)) {
            return candidates.first;
          }
        }
      }
      return utf8Text;
    } catch (_) {
      return null;
    }
  }

  static String? _decodeUtf16(Uint8List data, Endian endian) {
    if (data.length.isOdd) return null;
    final view = ByteData.sublistView(data);
    final codeUnits = <int>[];
    for (var i = 0; i < data.length; i += 2) {
      final unit = view.getUint16(i, endian);
      if (unit != 0) codeUnits.add(unit);
    }
    return String.fromCharCodes(codeUnits);
  }

  static int _textScore(String text) {
    var score = 0;
    for (final r in text.runes) {
      if ((r >= 0x30 && r <= 0x39) ||
          (r >= 0x41 && r <= 0x5A) ||
          (r >= 0x61 && r <= 0x7A) ||
          (r >= 0x3040 && r <= 0x30FF) ||
          (r >= 0x3400 && r <= 0x9FFF)) {
        score++;
      }
    }
    return score;
  }

  // MARK: JSON

  static String _looseStringValue(Object? value) {
    if (value == null) return '';
    if (value is String) return value;
    if (value is bool) return value ? 'true' : 'false';
    if (value is num) {
      if (value == value.roundToDouble()) return value.round().toString();
      return value.toString();
    }
    if (value is List) {
      return value.map(_looseStringValue).where((s) => s.isNotEmpty).join(';');
    }
    return value.toString();
  }

  /// Like [_looseStringValue], but preserves Map/List notes as JSON strings.
  static String _fieldStringValue(String key, Object? value) {
    final normalized = normalizeKey(key);
    final isNote = _noteKeys.contains(normalized);
    if (isNote && (value is Map || value is List)) {
      return jsonEncode(value);
    }
    return _looseStringValue(value);
  }

  static List<ImportedCard> parseJSON(Uint8List data) {
    if (data.isEmpty) throw const ImportError(ImportErrorCode.emptyFile);

    final text = decodeText(data);
    if (text == null) throw const ImportError(ImportErrorCode.unreadableText);
    dynamic decoded;
    try {
      decoded = jsonDecode(text);
    } catch (e) {
      throw ImportError(ImportErrorCode.badJSON, e.toString());
    }

    // 文型 catalog: { grammarPoints, comparisonSets } or a list of grammar points.
    if (GrammarImporter.looksLike(decoded)) {
      return GrammarImporter.parseDecoded(decoded);
    }

    List<Map<String, Object?>> rows = [];

    if (decoded is List) {
      if (decoded.isEmpty) {
        rows = [];
      } else if (decoded.first is Map) {
        rows = decoded.whereType<Map>().map((e) => Map<String, Object?>.from(e)).toList();
      } else if (decoded.first is List) {
        final table = decoded.whereType<List>();
        final stringRows = table.map((row) => row.map(_looseStringValue).toList()).toList();
        final read = _cardsFromRows(stringRows);
        if (read.cards.isEmpty) {
          throw ImportError(ImportErrorCode.noCardsFound, read.detail);
        }
        return read.cards;
      }
    } else if (decoded is Map) {
      final map = Map<String, Object?>.from(decoded);
      final list = [map['cards'], map['data'], map['words']]
          .whereType<List>()
          .firstOrNull;
      if (list != null) {
        rows = list
            .whereType<Map>()
            .map((e) => Map<String, Object?>.from(e))
            .toList();
      } else {
        rows = [map];
      }
    }

    if (rows.isEmpty && decoded is! List && decoded is! Map) {
      throw const ImportError(ImportErrorCode.badJSON, '');
    }

    final cards = <ImportedCard>[];
    for (final row in rows) {
      final card = ImportedCard();
      for (final entry in row.entries) {
        // Keep structured note JSON (文型 grammar payload) as real JSON text.
        final value = _fieldStringValue(entry.key, entry.value);
        assign(key: entry.key, value: value, card: card);
      }
      if (card.isValid) cards.add(card);
    }

    if (cards.isEmpty) {
      final keys = rows
          .expand((r) => r.keys)
          .toSet()
          .toList()
        ..sort();
      final listed = keys.take(12).join('、');
      final detail = listed.isEmpty
          ? ImportError.noWordsMessage
          : '讀到 ${rows.length} 筆，欄位是 $listed，但沒有單字欄。請確認有一欄叫 word 或 expression。';
      throw ImportError(ImportErrorCode.noCardsFound, detail);
    }
    return cards;
  }

  static List<ImportedCard> parseCSV(String text, {String? delimiter}) {
    if (text.trim().isEmpty) throw const ImportError(ImportErrorCode.emptyFile);
    final chosen = delimiter ?? CSVParser.detectDelimiter(text);
    final read = _readCsv(text, delimiter: chosen, allowUnwrap: true);
    if (read.cards.isEmpty) {
      throw ImportError(ImportErrorCode.noCardsFound, read.detail);
    }
    return read.cards;
  }

  static final Set<String> _knownKeySet = {
    for (final keys in _aliases.values) ...keys,
    ..._tagKeys,
  };

  static final Set<String> _expressionKeySet =
      _aliases[_ImportedField.expression]!.toSet();

  static ({List<ImportedCard> cards, String detail}) _readCsv(
    String text, {
    required String delimiter,
    required bool allowUnwrap,
  }) {
    var rows = CSVParser.parse(text, delimiter: delimiter);
    if (allowUnwrap && rows.length == 1 && rows[0].length == 1) {
      final inner = rows[0][0];
      final hasBreak = RegExp(r'\r|\n').hasMatch(inner);
      if (hasBreak || inner.contains(delimiter)) {
        final again = _readCsv(inner, delimiter: delimiter, allowUnwrap: false);
        if (again.cards.isNotEmpty) return again;
      }
    }
    if (!RegExp(r'[\r\n]').hasMatch(text)) {
      rows = _expandPackedRow(rows);
    }
    return _cardsFromRows(rows);
  }

  static List<List<String>> _expandPackedRow(List<List<String>> rows) {
    if (rows.length != 1) return rows;
    final cells = rows[0];
    var headerCount = 0;
    for (final cell in cells) {
      if (_knownKeySet.contains(normalizeKey(cell))) {
        headerCount++;
      } else {
        break;
      }
    }
    if (headerCount < 2 || cells.length <= headerCount) return rows;
    final remainder = cells.length - headerCount;
    if (remainder % headerCount != 0) return rows;
    final headerKeys = cells.take(headerCount).map(normalizeKey).toList();
    if (!headerKeys.any(_expressionKeySet.contains)) return rows;

    final expanded = <List<String>>[cells.take(headerCount).toList()];
    var index = headerCount;
    while (index < cells.length) {
      expanded.add(cells.sublist(index, index + headerCount));
      index += headerCount;
    }
    return expanded;
  }

  static ({List<ImportedCard> cards, String detail}) _cardsFromRows(List<List<String>> rows) {
    if (rows.isEmpty) {
      return (cards: <ImportedCard>[], detail: '檔案是空的。');
    }

    final headerRow = rows.first;
    final normalizedHeader = headerRow.map(normalizeKey).toList();
    final hasHeader = normalizedHeader.any(_knownKeySet.contains);
    final hasExpressionColumn = normalizedHeader.any(_expressionKeySet.contains);
    final dataRows = hasHeader ? rows.sublist(1) : rows;
    final cards = <ImportedCard>[];

    for (final row in dataRows) {
      final card = ImportedCard();
      if (hasHeader) {
        for (var columnIndex = 0; columnIndex < row.length && columnIndex < headerRow.length; columnIndex++) {
          final value = row[columnIndex];
          final header = headerRow[columnIndex];
          final key = normalizedHeader[columnIndex];
          if (!hasExpressionColumn && !_knownKeySet.contains(key) && card.expression.isEmpty) {
            final trimmed = value.trim();
            if (trimmed.isNotEmpty) card.expression = trimmed;
          }
          assign(key: header, value: value, card: card);
        }
      } else {
        for (var columnIndex = 0;
            columnIndex < row.length && columnIndex < _positionalFields.length;
            columnIndex++) {
          final trimmed = row[columnIndex].trim();
          if (trimmed.isNotEmpty) {
            _setField(card, _positionalFields[columnIndex], trimmed);
          }
        }
      }
      if (card.isValid) cards.add(card);
    }

    return (
      cards: cards,
      detail: _noWordDetail(rows: rows, hasHeader: hasHeader, header: headerRow),
    );
  }

  static String _noWordDetail({
    required List<List<String>> rows,
    required bool hasHeader,
    required List<String> header,
  }) {
    final names = header.map((h) => h.trim()).where((h) => h.isNotEmpty).toList();
    final listed = names.take(12).join('、');
    if (hasHeader && rows.length <= 1) {
      final fields = rows.isEmpty ? 0 : rows.first.length;
      if (fields > names.length) {
        return '整份內容被讀成同一列（$fields 個欄位）。標題有認到（$listed），但單字沒有被切成各自的一列。請讓每個單字自己占一行後再匯入。';
      }
      return '只讀到標題列（$listed），下面沒有單字。請確認每個單字都換到下一行。';
    }
    if (hasHeader) {
      final shown = listed.isEmpty ? '（空白）' : listed;
      return '讀到 ${rows.length > 0 ? rows.length - 1 : 0} 列，標題是 $shown。這些列裡沒有填上單字，請確認有一欄是 word 或 單字。';
    }
    return ImportError.noWordsMessage;
  }

  /// Apply import without a database: mutates [existingByKey] and returns new inserts.
  static ImportSummary commitWithoutStore(
    List<ImportedCard> cards,
    Map<String, VocabCardData> existingByKey, {
    DuplicateStrategy duplicates = DuplicateStrategy.updateContent,
    void Function(VocabCardData inserted)? onInsert,
  }) {
    final summary = ImportSummary();

    void indexCard(VocabCardData card) {
      for (final key in card.dedupeLookupKeys) {
        existingByKey.putIfAbsent(key, () => card);
      }
    }

    for (final imported in cards) {
      if (!imported.isValid) {
        summary.skippedInvalid++;
        continue;
      }

      final key = imported.dedupeKey;
      final existingCard = existingByKey[key];

      if (existingCard != null) {
        switch (duplicates) {
          case DuplicateStrategy.skip:
            summary.skippedDuplicates++;
          case DuplicateStrategy.updateContent:
            final oldKeys = existingCard.dedupeLookupKeys.toSet();
            if (imported.applyContent(existingCard)) {
              for (final old in oldKeys) {
                if (existingByKey[old] == existingCard) {
                  existingByKey.remove(old);
                }
              }
              indexCard(existingCard);
              summary.updated++;
            } else {
              summary.unchanged++;
            }
          case DuplicateStrategy.insertAnyway:
            final extra = imported.makeCard();
            onInsert?.call(extra);
            indexCard(extra);
            summary.inserted++;
        }
        continue;
      }

      final newCard = imported.makeCard();
      onInsert?.call(newCard);
      indexCard(newCard);
      summary.inserted++;
    }

    return summary;
  }

  /// Build a dedupe map from existing cards (first wins per key).
  static Map<String, VocabCardData> indexExisting(List<VocabCardData> existing) {
    final map = <String, VocabCardData>{};
    for (final card in existing) {
      for (final key in card.dedupeLookupKeys) {
        map.putIfAbsent(key, () => card);
      }
    }
    return map;
  }

  /// Returns only the [VocabCardData] instances that would be newly inserted.
  static List<VocabCardData> collectInserts(
    List<ImportedCard> cards,
    Map<String, VocabCardData> existingByKey, {
    DuplicateStrategy duplicates = DuplicateStrategy.updateContent,
  }) {
    final inserts = <VocabCardData>[];
    commitWithoutStore(
      cards,
      Map<String, VocabCardData>.from(existingByKey),
      duplicates: duplicates,
      onInsert: inserts.add,
    );
    return inserts;
  }
}

// ---------------------------------------------------------------------------
// Export
// ---------------------------------------------------------------------------

abstract final class CardExporter {
  /// All cards as JSON, in the same shape the importer accepts.
  static Uint8List json(List<VocabCardData> cards) {
    final rows = <Map<String, Object?>>[];
    for (final card in cards) {
      final row = <String, Object?>{
        'expression': card.expression,
        'reading': card.displayReading,
        'meaning': card.meaning,
      };
      if (card.furiganaMarkup.isNotEmpty) row['furigana'] = card.furiganaMarkup;
      if (card.exampleJapanese.isNotEmpty) row['example'] = card.exampleJapanese;
      if (card.exampleMarkup.isNotEmpty) row['exampleFurigana'] = card.exampleMarkup;
      if (card.exampleMeaning.isNotEmpty) row['exampleMeaning'] = card.exampleMeaning;
      if (card.partOfSpeech.isNotEmpty) row['partOfSpeech'] = card.partOfSpeech;
      if (card.tags.isNotEmpty) row['tags'] = card.tags;
      if (card.note.isNotEmpty) row['note'] = card.note;
      rows.add(row);
    }
    const encoder = JsonEncoder.withIndent('  ');
    return Uint8List.fromList(utf8.encode(encoder.convert(rows)));
  }

  /// Review history in the column layout the official FSRS optimizer expects.
  ///
  /// Columns: `card_id,review_time,review_rating,review_state`
  static String reviewLogCSV(List<({int index, List<ReviewLogLike> logs})> cards) {
    final rows = <List<String>>[
      ['card_id', 'review_time', 'review_rating', 'review_state'],
    ];
    for (final card in cards) {
      final sorted = [...card.logs]
        ..sort((a, b) => a.reviewedAt.compareTo(b.reviewedAt));
      for (final log in sorted) {
        rows.add([
          '${card.index}',
          log.reviewedAt.toUtc().toIso8601String(),
          '${log.ratingValue}',
          '${log.stateAfterValue}',
        ]);
      }
    }
    return CSVParser.serialize(rows);
  }
}

/// Minimal review fields needed by [CardExporter.reviewLogCSV].
class ReviewLogLike {
  ReviewLogLike({
    required this.reviewedAt,
    required this.ratingValue,
    required this.stateAfterValue,
  });

  final DateTime reviewedAt;
  final int ratingValue;
  final int stateAfterValue;
}