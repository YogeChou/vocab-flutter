import 'package:flutter/services.dart' show rootBundle;
import 'package:vocab/models/verb_pair_table.dart';
import 'package:vocab/models/vocab_card.dart';

/// Pitch accent numbers for the bundled word lists, from Kanjium.
///
/// 0 never drops; n drops after the n-th mora. 箸 [1], 橋 [2], 端 [0].
abstract final class PitchAccents {
  static Map<String, String> _labels = const {};

  static Future<void> load() async =>
      _labels = parse(await rootBundle.loadString('assets/pitch_accents.tsv'));

  /// Lines of `word<TAB>hiragana reading<TAB>0,4`.
  static Map<String, String> parse(String tsv) => {
    for (final line in tsv.split('\n'))
      if (line.split('\t') case [final word, final reading, final numbers])
        // fold() drops ー, so both sides of the lookup must go through it.
        '$word\t${VerbPairTable.fold(reading)}': [
          for (final n in numbers.trim().split(',')) '[$n]',
        ].join(' '),
  };

  /// `[0]`, `[0] [4]` when both are in use, or empty when unknown.
  static String of(VocabCard card) =>
      _labels['${card.expression.trim()}\t${VerbPairTable.fold(card.displayReading)}'] ??
      '';
}
