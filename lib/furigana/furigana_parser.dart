/// Turns a Japanese string into furigana segments: base text plus optional ruby.
///
/// Supports explicit bracket markup and automatic alignment from expression +
/// whole-word reading (backtracking over kanji runs).
library;

// ---------------------------------------------------------------------------
// Segment
// ---------------------------------------------------------------------------

/// One piece of a Japanese string: base text plus optional ruby above it.
class FuriganaSegment {
  FuriganaSegment({required this.text, String? ruby})
      : ruby = (ruby == null || ruby.isEmpty) ? null : ruby;

  final String text;
  final String? ruby;

  FuriganaSegment copyWith({String? text, String? ruby}) {
    return FuriganaSegment(
      text: text ?? this.text,
      ruby: ruby ?? this.ruby,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is FuriganaSegment && other.text == text && other.ruby == ruby;

  @override
  int get hashCode => Object.hash(text, ruby);

  Map<String, dynamic> toJson() => {
        'text': text,
        if (ruby != null) 'ruby': ruby,
      };

  factory FuriganaSegment.fromJson(Map<String, dynamic> json) {
    return FuriganaSegment(
      text: json['text'] as String,
      ruby: json['ruby'] as String?,
    );
  }
}

// ---------------------------------------------------------------------------
// Character classification
// ---------------------------------------------------------------------------

enum _CharClass {
  /// Kanji, 々, 〇 and digits — can carry ruby.
  rubyBearing,

  /// Hiragana and katakana — anchors used to align the reading.
  kana,

  /// Punctuation, spaces, latin letters — carried through untouched.
  neutral,
}

int? _firstCodePoint(String ch) {
  if (ch.isEmpty) return null;
  return ch.runes.first;
}

_CharClass _charClass(String ch) {
  final v = _firstCodePoint(ch);
  if (v == null) return _CharClass.neutral;

  // CJK Unified Ideographs + Extension A, iteration mark 々, ideographic zero 〇
  if ((v >= 0x4E00 && v <= 0x9FFF) ||
      (v >= 0x3400 && v <= 0x4DBF) ||
      v == 0x3005 ||
      v == 0x3007) {
    return _CharClass.rubyBearing;
  }
  // ASCII and fullwidth digits (３時 -> さんじ)
  if ((v >= 0x30 && v <= 0x39) || (v >= 0xFF10 && v <= 0xFF19)) {
    return _CharClass.rubyBearing;
  }
  // Hiragana (minus punctuation at the start of the block)
  if (v >= 0x3041 && v <= 0x309F) return _CharClass.kana;
  // Katakana, including the prolonged sound mark ー
  if (v >= 0x30A0 && v <= 0x30FF) return _CharClass.kana;
  // Halfwidth katakana
  if (v >= 0xFF66 && v <= 0xFF9F) return _CharClass.kana;

  return _CharClass.neutral;
}

/// Katakana folded to hiragana so readings can be compared loosely.
String _foldedToHiragana(String ch) {
  final v = _firstCodePoint(ch);
  if (v == null) return ch;
  // Fold the main katakana range, but leave ー (30FC) and ヽヾ alone.
  if (v >= 0x30A1 && v <= 0x30F6) {
    return String.fromCharCode(v - 0x60);
  }
  return ch;
}

String _charFromRune(int rune) {
  if (rune <= 0xFFFF) return String.fromCharCode(rune);
  final n = rune - 0x10000;
  return String.fromCharCodes([0xD800 + (n >> 10), 0xDC00 + (n & 0x3FF)]);
}

List<String> _charsOf(String s) {
  return [for (final r in s.runes) _charFromRune(r)];
}

bool _isWhitespaceOnly(String s) {
  if (s.isEmpty) return true;
  for (final r in s.runes) {
    if (!_isWhitespaceCodePoint(r)) return false;
  }
  return true;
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

typedef _Run = ({List<String> text, _CharClass charClass});

// ---------------------------------------------------------------------------
// Parser
// ---------------------------------------------------------------------------

/// Furigana markup parsing and automatic expression/reading alignment.
abstract final class FuriganaParser {
  FuriganaParser._();

  /// Build segments for a card, preferring explicit markup when present.
  static List<FuriganaSegment> segments({
    required String expression,
    String? reading,
    String? markup,
  }) {
    if (markup != null && !_isWhitespaceOnly(markup.trim())) {
      return parseMarkup(markup);
    }
    if (reading != null && !_isWhitespaceOnly(reading.trim())) {
      return align(expression: expression, reading: reading);
    }
    return [FuriganaSegment(text: expression)];
  }

  /// Does this string look like it contains bracket furigana markup?
  static bool containsMarkup(String string) {
    return string.contains('[') || string.contains('［');
  }

  // -------------------------------------------------------------------------
  // Bracket markup
  // -------------------------------------------------------------------------

  /// Parse `食[た]べ物[もの]` into segments.
  static List<FuriganaSegment> parseMarkup(String markup) {
    final segments = <FuriganaSegment>[];
    final buffer = <String>[];
    final chars = _charsOf(markup);
    var index = 0;

    void flushBuffer() {
      if (buffer.isEmpty) return;
      segments.add(FuriganaSegment(text: buffer.join()));
      buffer.clear();
    }

    while (index < chars.length) {
      final ch = chars[index];

      if (ch == '[' || ch == '［') {
        final ruby = <String>[];
        var cursor = index + 1;
        var closed = false;
        while (cursor < chars.length) {
          final inner = chars[cursor];
          if (inner == ']' || inner == '］') {
            closed = true;
            cursor++;
            break;
          }
          ruby.add(inner);
          cursor++;
        }

        if (!closed) {
          buffer.add(ch);
          index++;
          continue;
        }

        final base = <String>[];
        while (buffer.isNotEmpty &&
            _charClass(buffer.last) == _CharClass.rubyBearing) {
          base.insert(0, buffer.removeLast());
        }
        if (base.isEmpty && buffer.isNotEmpty) {
          base.add(buffer.removeLast());
        }

        flushBuffer();
        if (base.isEmpty) {
          segments.add(FuriganaSegment(text: ruby.join()));
        } else {
          segments.add(FuriganaSegment(text: base.join(), ruby: ruby.join()));
        }
        index = cursor;
        continue;
      }

      // Anki writes a space before the kanji run; it is a separator, not content.
      if (ch == ' ' &&
          buffer.isNotEmpty &&
          _charClass(buffer.last) != _CharClass.rubyBearing) {
        buffer.add(ch);
        index++;
        continue;
      }

      buffer.add(ch);
      index++;
    }

    flushBuffer();
    return segments.isEmpty ? [FuriganaSegment(text: markup)] : segments;
  }

  /// Render segments back into bracket markup.
  static String markup(List<FuriganaSegment> segments) {
    return segments.map((segment) {
      final ruby = segment.ruby;
      if (ruby == null) return segment.text;
      return '${segment.text}[$ruby]';
    }).join();
  }

  // -------------------------------------------------------------------------
  // Automatic alignment
  // -------------------------------------------------------------------------

  /// Distribute [reading] over the kanji runs in [expression].
  static List<FuriganaSegment> align({
    required String expression,
    required String reading,
  }) {
    final expressionChars = _charsOf(expression);
    if (expressionChars.isEmpty) return [];

    final readingChars = _charsOf(reading)
        .where((c) => _charClass(c) != _CharClass.neutral)
        .map(_foldedToHiragana)
        .toList();

    final runs = <_Run>[];
    for (final ch in expressionChars) {
      final cls = _charClass(ch);
      if (runs.isNotEmpty && runs.last.charClass == cls) {
        final last = runs.last;
        runs[runs.length - 1] = (text: [...last.text, ch], charClass: cls);
      } else {
        runs.add((text: [ch], charClass: cls));
      }
    }

    final hasRubyBearing =
        runs.any((r) => r.charClass == _CharClass.rubyBearing);
    if (!hasRubyBearing) {
      return [FuriganaSegment(text: expression)];
    }

    final aligned = _solve(
      runs: runs,
      runIndex: 0,
      reading: readingChars,
      readIndex: 0,
    );
    if (aligned != null) {
      return _merged(aligned);
    }
    return [FuriganaSegment(text: expression)];
  }

  static List<FuriganaSegment>? _solve({
    required List<_Run> runs,
    required int runIndex,
    required List<String> reading,
    required int readIndex,
  }) {
    if (runIndex == runs.length) {
      return readIndex == reading.length ? [] : null;
    }

    final run = runs[runIndex];
    final runText = run.text.join();

    switch (run.charClass) {
      case _CharClass.neutral:
        final rest = _solve(
          runs: runs,
          runIndex: runIndex + 1,
          reading: reading,
          readIndex: readIndex,
        );
        if (rest == null) return null;
        return [FuriganaSegment(text: runText), ...rest];

      case _CharClass.kana:
        final folded = run.text.map(_foldedToHiragana).toList();
        if (readIndex + folded.length > reading.length) return null;
        for (var offset = 0; offset < folded.length; offset++) {
          if (reading[readIndex + offset] != folded[offset]) return null;
        }
        final rest = _solve(
          runs: runs,
          runIndex: runIndex + 1,
          reading: reading,
          readIndex: readIndex + folded.length,
        );
        if (rest == null) return null;
        return [FuriganaSegment(text: runText), ...rest];

      case _CharClass.rubyBearing:
        final minimumForRest = _minimumReadingLength(runs, runIndex + 1);
        final available = reading.length - readIndex - minimumForRest;
        if (available < 1) return null;

        for (var length = 1; length <= available; length++) {
          final ruby = reading.sublist(readIndex, readIndex + length).join();
          final rest = _solve(
            runs: runs,
            runIndex: runIndex + 1,
            reading: reading,
            readIndex: readIndex + length,
          );
          if (rest != null) {
            return [FuriganaSegment(text: runText, ruby: ruby), ...rest];
          }
        }
        return null;
    }
  }

  static int _minimumReadingLength(List<_Run> runs, int index) {
    var total = 0;
    for (final run in runs.sublist(index)) {
      switch (run.charClass) {
        case _CharClass.kana:
          total += run.text.length;
        case _CharClass.rubyBearing:
          total += 1;
        case _CharClass.neutral:
          break;
      }
    }
    return total;
  }

  static List<FuriganaSegment> _merged(List<FuriganaSegment> segments) {
    final result = <FuriganaSegment>[];
    for (final segment in segments) {
      if (segment.ruby == null &&
          result.isNotEmpty &&
          result.last.ruby == null) {
        final last = result.last;
        result[result.length - 1] =
            FuriganaSegment(text: last.text + segment.text);
      } else {
        result.add(segment);
      }
    }
    return result;
  }

  // -------------------------------------------------------------------------
  // Plain text helpers
  // -------------------------------------------------------------------------

  /// The expression with all ruby stripped — `食[た]べ物[もの]` -> `食べ物`.
  static String plainText(String markup) {
    return parseMarkup(markup).map((s) => s.text).join();
  }

  /// The full kana reading — `食[た]べ物[もの]` -> `たべもの`.
  static String kanaReading(String markup) {
    return parseMarkup(markup)
        .map((s) => s.ruby ?? s.text)
        .join();
  }
}