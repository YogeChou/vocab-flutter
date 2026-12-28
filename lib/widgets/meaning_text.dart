import 'package:flutter/cupertino.dart';
import 'package:vocab/models/pitch_accents.dart';
import 'package:vocab/models/vocab_card.dart';
import 'package:vocab/theme/ios_theme.dart';

/// A card's meaning, led by its pitch accent when known: `[0] [4]  接受`.
class MeaningText extends StatelessWidget {
  const MeaningText(this.card, {super.key});

  final VocabCard card;

  @override
  Widget build(BuildContext context) {
    final accent = PitchAccents.of(card);
    return Text.rich(
      TextSpan(
        children: [
          if (accent.isNotEmpty)
            TextSpan(
              text: '$accent  ',
              style: TextStyle(
                fontSize: 14,
                color: IosTheme.secondaryLabel(context),
              ),
            ),
          TextSpan(text: card.meaning),
        ],
      ),
      style: TextStyle(fontSize: 17, color: IosTheme.label(context)),
    );
  }
}
