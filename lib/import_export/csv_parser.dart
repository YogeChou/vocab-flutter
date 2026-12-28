/// RFC 4180 CSV reader: quoted fields, ``""`` escapes, embedded commas and
/// newlines, and CRLF / CR / LF line endings. Tab-separated files work too by
/// passing [delimiter]: `'\t'`.
library;

// ---------------------------------------------------------------------------
// Parser
// ---------------------------------------------------------------------------

abstract final class CSVParser {
  CSVParser._();

  static const String _bom = '\uFEFF';

  static const List<String> _delimiterCandidates = [
    ',',
    '\t',
    ';',
    '，',
    '；',
  ];

  /// Delimiter of the first line that actually contains one.
  ///
  /// Comma wins ties. A title line with no separator is skipped so the real
  /// header can still decide. Semicolons inside later tag cells are ignored.
  static String detectDelimiter(String text) {
    final counts = <String, int>{
      for (final c in _delimiterCandidates) c: 0,
    };
    var inQuotes = false;
    var field = '';
    var seenContent = false;

    var characters = _charsOf(text);
    if (characters.isNotEmpty && characters.first == _bom) {
      characters = characters.sublist(1);
    }

    var index = 0;
    while (index < characters.length) {
      final ch = characters[index];
      if (ch == _bom) {
        index++;
        continue;
      }

      if (inQuotes) {
        if (ch == '"') {
          final next =
              index + 1 < characters.length ? characters[index + 1] : null;
          if (next == '"') {
            index += 2;
            continue;
          }
          inQuotes = false;
        }
        index++;
        continue;
      }

      if (_isLineBreak(ch)) {
        if (seenContent && counts.values.any((c) => c > 0)) break;
        field = '';
        seenContent = false;
        for (final candidate in _delimiterCandidates) {
          counts[candidate] = 0;
        }
        if (ch == '\r' &&
            index + 1 < characters.length &&
            characters[index + 1] == '\n') {
          index += 2;
        } else {
          index++;
        }
        continue;
      }

      if (ch == '"' && _isOnlyWhitespace(field)) {
        field = '';
        inQuotes = true;
        index++;
        continue;
      }

      if (counts.containsKey(ch)) {
        counts[ch] = (counts[ch] ?? 0) + 1;
        field = '';
        seenContent = true;
        index++;
        continue;
      }

      field += ch;
      if (!_isWhitespaceChar(ch)) seenContent = true;
      index++;
    }

    var best = ',';
    var bestCount = 0;
    for (final candidate in _delimiterCandidates) {
      final count = counts[candidate] ?? 0;
      if (count > bestCount) {
        best = candidate;
        bestCount = count;
      }
    }
    return best;
  }

  /// Split CSV text into rows of fields.
  ///
  /// Blank lines are dropped. A trailing newline does not produce an empty row.
  /// Line separators from spreadsheets and web paste (U+2028, U+2029, U+0085)
  /// end a row too. A quote starts a quoted field only at the beginning of a
  /// field, so a stray `"` in a note cannot swallow the rest of the file.
  static List<List<String>> parse(String text, {String delimiter = ','}) {
    final rows = <List<String>>[];
    var currentRow = <String>[];
    final field = StringBuffer();
    var inQuotes = false;

    var characters = _charsOf(text);
    if (characters.isNotEmpty && characters.first == _bom) {
      characters = characters.sublist(1);
    }

    var index = 0;
    while (index < characters.length) {
      final ch = characters[index];
      if (ch == _bom) {
        index++;
        continue;
      }

      if (inQuotes) {
        if (ch == '"') {
          final next =
              index + 1 < characters.length ? characters[index + 1] : null;
          if (next == '"') {
            field.write('"');
            index += 2;
            continue;
          }
          inQuotes = false;
          index++;
          continue;
        }
        field.write(ch);
        index++;
        continue;
      }

      if (ch == '"' && _isOnlyWhitespace(field.toString())) {
        field.clear();
        inQuotes = true;
        index++;
        continue;
      }

      if (ch == delimiter) {
        currentRow.add(field.toString());
        field.clear();
        index++;
        continue;
      }

      if (_isLineBreak(ch)) {
        currentRow.add(field.toString());
        field.clear();
        rows.add(currentRow);
        currentRow = [];
        if (ch == '\r' &&
            index + 1 < characters.length &&
            characters[index + 1] == '\n') {
          index += 2;
        } else {
          index++;
        }
        continue;
      }

      field.write(ch);
      index++;
    }

    if (field.isNotEmpty || currentRow.isNotEmpty) {
      currentRow.add(field.toString());
      rows.add(currentRow);
    }

    return rows
        .where(
          (row) => row.any((cell) => !_isWhitespaceAndNewlineOnly(cell.trim())),
        )
        .toList();
  }

  /// Quote a single field for output.
  static String escape(String field) {
    if (field.contains(',') ||
        field.contains('"') ||
        field.contains('\n') ||
        field.contains('\r')) {
      return '"${field.replaceAll('"', '""')}"';
    }
    return field;
  }

  /// Build CSV text from rows.
  static String serialize(List<List<String>> rows) {
    return '${rows.map((row) => row.map(escape).join(',')).join('\n')}\n';
  }

  /// CR, LF, and the line separators spreadsheets and web views paste.
  static bool _isLineBreak(String ch) {
    if (ch.isEmpty) return false;
    return ch.runes.every(_isLineBreakCodePoint);
  }
}

String _charFromRune(int rune) {
  if (rune <= 0xFFFF) return String.fromCharCode(rune);
  final n = rune - 0x10000;
  return String.fromCharCodes([0xD800 + (n >> 10), 0xDC00 + (n & 0x3FF)]);
}

List<String> _charsOf(String s) {
  return [for (final r in s.runes) _charFromRune(r)];
}

bool _isLineBreakCodePoint(int codePoint) {
  switch (codePoint) {
    case 0x000A: // LF
    case 0x000B: // VT
    case 0x000C: // FF
    case 0x000D: // CR
    case 0x0085: // NEL
    case 0x2028: // Line separator
    case 0x2029: // Paragraph separator
      return true;
    default:
      return false;
  }
}

/// Swift `CharacterSet.whitespaces` (spaces and tabs, not newlines).
bool _isOnlyWhitespace(String s) {
  if (s.isEmpty) return true;
  for (final r in s.runes) {
    if (!_isWhitespaceCodePoint(r)) return false;
  }
  return true;
}

bool _isWhitespaceChar(String ch) {
  if (ch.isEmpty) return false;
  return ch.runes.every(_isWhitespaceCodePoint);
}

bool _isWhitespaceCodePoint(int codePoint) {
  switch (codePoint) {
    case 0x20:
    case 0x09:
    case 0xA0:
    case 0x1680:
    case 0x2000:
    case 0x2001:
    case 0x2002:
    case 0x2003:
    case 0x2004:
    case 0x2005:
    case 0x2006:
    case 0x2007:
    case 0x2008:
    case 0x2009:
    case 0x200A:
    case 0x202F:
    case 0x205F:
    case 0x3000:
      return true;
    default:
      return false;
  }
}

/// Swift `trimmingCharacters(in: .whitespacesAndNewlines).isEmpty`
bool _isWhitespaceAndNewlineOnly(String s) {
  if (s.isEmpty) return true;
  for (final r in s.runes) {
    if (!_isWhitespaceCodePoint(r) && !_isLineBreakCodePoint(r)) {
      return false;
    }
  }
  return true;
}