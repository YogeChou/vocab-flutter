import 'package:flutter/cupertino.dart';
import 'package:vocab/models/grammar_point.dart';
import 'package:vocab/theme/ios_theme.dart';
import 'package:vocab/widgets/grammar_markup_text.dart';

/// Wrong / correct pair with an optional note.
class GrammarMistakeCard extends StatelessWidget {
  const GrammarMistakeCard(this.mistake, {super.key});

  final GrammarMistake mistake;

  static const _wrong = Color(0xFFFF6B6B);
  static const _correct = Color(0xFF5AD88A);

  @override
  Widget build(BuildContext context) {
    final line = IosTheme.grammarHairline(context);
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: IosTheme.grammarPanel(context),
        borderRadius: BorderRadius.circular(16),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            color: _wrong.withValues(alpha: 0.08),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '✕',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: _wrong,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: GrammarMarkupText(
                    mistake.wrong,
                    fontSize: 17,
                    color: IosTheme.secondaryLabel(context),
                    showsFurigana: false,
                    strikethrough: true,
                    strikethroughColor: _wrong.withValues(alpha: 0.6),
                  ),
                ),
              ],
            ),
          ),
          Container(height: 1, color: line),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '○',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: _correct,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: GrammarMarkupText(
                    mistake.correct,
                    fontSize: 17,
                    showsFurigana: false,
                  ),
                ),
              ],
            ),
          ),
          if (mistake.note.isNotEmpty) ...[
            Container(height: 1, color: line),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Text(
                mistake.note,
                style: TextStyle(
                  fontSize: 14,
                  height: 1.6,
                  color: IosTheme.secondaryLabel(context),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
