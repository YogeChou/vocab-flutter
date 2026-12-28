import 'dart:math' show max;

import 'package:flutter/cupertino.dart';
import 'package:vocab/models/grammar_point.dart';
import 'package:vocab/theme/ios_theme.dart';

/// Renders grammar markup: `[[highlight]]` and `{kanji|ruby}`.
class GrammarMarkupText extends StatelessWidget {
  const GrammarMarkupText(
    this.source, {
    this.fontSize = 17,
    this.fontWeight = FontWeight.w400,
    this.color,
    this.highlightColor = const Color(grammarAccent),
    this.rubyColor,
    this.showsFurigana = true,
    this.strikethrough = false,
    this.strikethroughColor,
    this.textAlign = TextAlign.start,
    super.key,
  });

  final String source;
  final double fontSize;
  final FontWeight fontWeight;
  final Color? color;
  final Color highlightColor;
  final Color? rubyColor;
  final bool showsFurigana;
  final bool strikethrough;
  final Color? strikethroughColor;
  final TextAlign textAlign;

  @override
  Widget build(BuildContext context) {
    final spans = parseGrammarMarkup(source);
    final base = color ?? IosTheme.label(context);
    final ruby = rubyColor ?? IosTheme.softLabel(context);
    final hasRuby = showsFurigana && spans.any((s) => s.ruby != null);

    if (!hasRuby && !strikethrough) {
      return Text.rich(
        TextSpan(
          children: [
            for (final span in spans)
              TextSpan(
                text: span.text,
                style: TextStyle(
                  fontSize: fontSize,
                  fontWeight: span.highlight ? FontWeight.w700 : fontWeight,
                  color: span.highlight ? highlightColor : base,
                  height: 1.35,
                ),
              ),
          ],
        ),
        textAlign: textAlign,
      );
    }

    final rubySize = max(9.0, fontSize * 0.42);
    final pieces = <InlineSpan>[];
    for (final span in spans) {
      final style = TextStyle(
        fontSize: fontSize,
        fontWeight: span.highlight ? FontWeight.w700 : fontWeight,
        color: span.highlight ? highlightColor : base,
        height: 1.15,
        decoration: strikethrough ? TextDecoration.lineThrough : null,
        decorationColor: strikethroughColor,
      );
      if (showsFurigana && span.ruby != null && span.ruby!.isNotEmpty) {
        pieces.add(
          WidgetSpan(
            // Column has no text baseline; middle avoids baseline layout asserts.
            alignment: PlaceholderAlignment.middle,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  span.ruby!,
                  style: TextStyle(
                    fontSize: rubySize,
                    color: ruby,
                    height: 1.1,
                  ),
                ),
                Text(span.text, style: style),
              ],
            ),
          ),
        );
      } else {
        pieces.add(TextSpan(text: span.text, style: style));
      }
    }

    return Text.rich(
      TextSpan(children: pieces),
      textAlign: textAlign,
    );
  }
}
