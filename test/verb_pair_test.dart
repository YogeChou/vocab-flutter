import 'package:flutter_test/flutter_test.dart';
import 'package:vocab/models/japanese_verb_conjugator.dart';
import 'package:vocab/models/verb_pair_table.dart';
import 'package:vocab/models/vocab_card.dart';

void main() {
  test('VerbPairTable finds 整える ↔ 整う', () {
    final found = VerbPairTable.lookup(
      writing: '整える',
      reading: 'ととのえる',
      transitivity: '他動詞',
    );
    expect(found.type, '他動詞');
    expect(found.partners, isNotEmpty);
    expect(found.partners.any((p) => p.verb == '整う' && p.type == '自動詞'), isTrue);
  });

  test('VerbCardInfo.verbConjugation exposes counterpart for 整える', () {
    final card = VocabCard(
      expression: '整える',
      reading: 'ととのえる',
      meaning: '整理',
      tags: const ['他動詞', 'II 型動詞'],
      partOfSpeech: 'II 型動詞・他動詞',
    );
    card.refreshSearchIndexes();
    final conjugation = VerbCardInfo.verbConjugation(card);
    expect(conjugation, isNotNull);
    expect(conjugation!.counterpart, isNotNull);
    expect(conjugation.counterpart!.value, '整う');
  });

  test('JapaneseVerbConjugator conjugations for 整える', () {
    final result = JapaneseVerbConjugator.conjugate(
      verb: '整える',
      knownClass: KnownVerbClass.ichidan,
      reading: 'ととのえる',
      transitivity: '他動詞',
    );
    expect(result.teForm, '整えて');
    expect(result.polite, '整えます');
    expect(result.hasInflection, isTrue);
  });
}
