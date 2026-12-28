import 'dart:math' show max;

import 'package:flutter/cupertino.dart';
import 'package:vocab/furigana/furigana_parser.dart';
import 'package:vocab/theme/ios_theme.dart';

/// Japanese text with optional furigana (ruby) above each segment, wrapping like text.
class JapaneseText extends StatelessWidget {
  const JapaneseText({
    required this.segments,
    this.fontSize = 34,
    this.fontWeight = FontWeight.w500,
    this.showsFurigana = true,
    this.textAlign = TextAlign.center,
    this.baseColor,
    this.rubyColor,
    super.key,
  });

  final List<FuriganaSegment> segments;
  final double fontSize;
  final FontWeight fontWeight;
  final bool showsFurigana;
  final TextAlign textAlign;
  final Color? baseColor;
  final Color? rubyColor;

  double get _rubyFontSize => max(9, fontSize * 0.42);

  WrapAlignment get _wrapAlignment {
    return switch (textAlign) {
      TextAlign.end || TextAlign.right => WrapAlignment.end,
      TextAlign.start || TextAlign.left => WrapAlignment.start,
      TextAlign.justify => WrapAlignment.spaceBetween,
      _ => WrapAlignment.center,
    };
  }

  @override
  Widget build(BuildContext context) {
    final base = baseColor ?? IosTheme.label(context);
    final ruby = rubyColor ?? IosTheme.secondaryLabel(context);
    final pieces = _flowingSegments(segments);

    return Semantics(
      label: segments.map((s) => s.text).join(),
      child: ExcludeSemantics(
        child: SizedBox(
          width: double.infinity,
          child: Wrap(
            alignment: _wrapAlignment,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 0,
            runSpacing: max(6, fontSize * 0.18),
            children: [
              for (final segment in pieces)
                _SegmentColumn(
                  segment: segment,
                  fontSize: fontSize,
                  rubyFontSize: _rubyFontSize,
                  fontWeight: fontWeight,
                  showsFurigana: showsFurigana,
                  textAlign: textAlign,
                  baseColor: base,
                  rubyColor: ruby,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SegmentColumn extends StatelessWidget {
  const _SegmentColumn({
    required this.segment,
    required this.fontSize,
    required this.rubyFontSize,
    required this.fontWeight,
    required this.showsFurigana,
    required this.textAlign,
    required this.baseColor,
    required this.rubyColor,
  });

  final FuriganaSegment segment;
  final double fontSize;
  final double rubyFontSize;
  final FontWeight fontWeight;
  final bool showsFurigana;
  final TextAlign textAlign;
  final Color baseColor;
  final Color rubyColor;

  @override
  Widget build(BuildContext context) {
    final showRuby =
        showsFurigana && segment.ruby != null && segment.ruby!.isNotEmpty;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        // The blank keeps the line height; hidden ruby must not take width.
        Text(
          showRuby ? segment.ruby! : ' ',
          maxLines: 1,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: rubyFontSize,
            color: rubyColor,
            height: 1.1,
          ),
        ),
        Text(
          segment.text,
          maxLines: 1,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: fontSize,
            fontWeight: fontWeight,
            color: baseColor,
            height: 1.15,
          ),
        ),
      ],
    );
  }
}

/// Ruby-bearing segments stay whole; plain text splits for nicer wraps.
List<FuriganaSegment> _flowingSegments(List<FuriganaSegment> segments) {
  final pieces = <FuriganaSegment>[];

  void glue(FuriganaSegment segment) {
    if (pieces.isEmpty) {
      pieces.add(segment);
      return;
    }
    final last = pieces.last;
    final next = segment.text.isNotEmpty ? segment.text[0] : '';
    final previous = last.text.isNotEmpty ? last.text[last.text.length - 1] : '';
    if (!_canEndLine(previous) || !_canStartLine(next)) {
      pieces[pieces.length - 1] = FuriganaSegment(
        text: last.text + segment.text,
        ruby: last.ruby ?? segment.ruby,
      );
      return;
    }
    pieces.add(segment);
  }

  for (final segment in segments) {
    if (segment.ruby != null) {
      glue(segment);
      continue;
    }
    for (final unit in segment.text.characters) {
      glue(FuriganaSegment(text: unit));
    }
  }
  return pieces;
}

bool _canStartLine(String character) {
  if (character.isEmpty) return true;
  if (_smallKana.contains(character)) return false;
  if ('ー〜々〻'.contains(character)) return false;
  return !_closingMarks.contains(character);
}

bool _canEndLine(String character) {
  if (character.isEmpty) return true;
  return !_openingMarks.contains(character);
}

const _smallKana = {
  'ぁ', 'ぃ', 'ぅ', 'ぇ', 'ぉ', 'ゃ', 'ゅ', 'ょ', 'ゎ', 'っ', 'ゕ', 'ゖ',
  'ァ', 'ィ', 'ゥ', 'ェ', 'ォ', 'ャ', 'ュ', 'ョ', 'ヮ', 'ッ', 'ヵ', 'ヶ',
};

const _closingMarks = {
  '）', '］', '｝', '〉', '》', '」', '』', '】', '〕', '、', '。', '，',
  '．', '・', '：', '；', '？', '！', '?', '!', '｡', '､',
};

const _openingMarks = {
  '（', '［', '｛', '〈', '《', '「', '『', '【', '〔',
};
