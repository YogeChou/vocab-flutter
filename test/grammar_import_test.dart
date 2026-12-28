import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:vocab/import_export/card_importer.dart';
import 'package:vocab/import_export/grammar_importer.dart';
import 'package:vocab/models/grammar_point.dart';
import 'package:vocab/models/vocab_card.dart';
void main() {
  final catalog = {
    'grammarPoints': [
      {
        'id': 'g_tameni',
        'pattern': '〜ために',
        'level': 'N3',
        'registerTags': ['書面語寄り'],
        'shortGloss': '為了…（目的）',
        'description': '為了實現某個目的，刻意採取後面的行動。',
        'connection': {
          'slots': ['動詞 辞書形', '名詞 ＋ の'],
          'tail': 'ために',
        },
        'usages': [
          {
            'id': 'u_purpose',
            'title': '目的',
            'connectionLabel': '辞書形 ／ 名詞＋の',
            'note': '後句是自己能控制、刻意去做的行動。',
            'example': {
              'jp': '留学する[[ために]]、お金を貯めている。',
              'zh': '為了留學而在存錢。',
            },
          },
        ],
        'examples': [
          {
            'jp': '{留学|りゅうがく}する[[ために]]、お{金|かね}を{貯|た}めている。',
            'zh': '為了留學而在存錢。',
          },
        ],
        'commonMistakes': [],
        'comparisons': [],
        'comparisonSetIds': ['cs_conditionals'],
        'relatedWords': [],
      },
      {
        'id': 'g_teiru',
        'pattern': '〜ている',
        'level': 'N5',
        'registerTags': ['口語：〜てる'],
        'shortGloss': '動作或狀態的持續',
        'connection': {
          'slots': ['動詞 て形'],
          'tail': 'いる',
        },
        'usages': [
          {
            'id': 'u_progress',
            'title': '進行中',
            'hint': '正在做',
            'example': {
              'jp': '今、ご飯を[[食べている]]。',
              'zh': '現在正在吃飯。',
            },
          },
        ],
        'examples': [],
        'commonMistakes': [],
        'comparisons': [],
        'comparisonSetIds': [],
        'relatedWords': [],
      },
    ],
    'comparisonSets': [
      {
        'id': 'cs_conditionals',
        'title': '條件表現的四種用法',
        'intro': 'たら・ば・と・なら 都能翻成「如果…就…」。',
        'items': [
          {
            'grammarId': 'g_tara',
            'pattern': 'たら',
            'difference': '最萬用',
            'example': '駅に着いたら、電話して。',
          },
        ],
        'mistakes': [],
      },
    ],
  };

  test('GrammarImporter parses catalog into 文型 cards', () {
    final cards = GrammarImporter.parseDecoded(catalog);
    expect(cards, hasLength(2));

    final tameni = cards.first;
    expect(tameni.expression, '〜ために');
    expect(tameni.meaning, '為了…（目的）');
    expect(tameni.tags, contains('文型'));
    expect(tameni.tags, contains('N3'));
    expect(tameni.exampleJapanese, contains('留学する'));
    expect(tameni.exampleMarkup, contains('留学[りゅうがく]'));
    expect(tameni.exampleMeaning, '為了留學而在存錢。');

    final payload = GrammarPayload.tryParse(
      tameni.note,
      expression: tameni.expression,
    );
    expect(payload, isNotNull);
    expect(payload!.point.pattern, '〜ために');
    expect(payload.comparisonSets, hasLength(1));
    expect(payload.comparisonSets.first.id, 'cs_conditionals');
    expect(payload.point.id, 'g_tameni');
    expect(payload.allPoints.map((p) => p.id), contains('g_tameni'));
  });

  test('CardImporter.parseJSON detects grammar catalog', () {
    final bytes = Uint8List.fromList(utf8.encode(jsonEncode(catalog)));
    final cards = CardImporter.parseJSON(bytes);
    expect(cards, hasLength(2));
    expect(cards.map((c) => c.expression), ['〜ために', '〜ている']);
  });

  test('imported card is recognized as grammar detail payload', () {
    final imported = GrammarImporter.parseDecoded(catalog).first;
    final data = imported.makeCard();
    final card = VocabCard(
      expression: data.expression,
      meaning: data.meaning,
      exampleJapanese: data.exampleJapanese,
      exampleMarkup: data.exampleMarkup,
      exampleMeaning: data.exampleMeaning,
      partOfSpeech: data.partOfSpeech,
      tags: data.tags,
      note: data.note,
    );
    card.refreshSearchIndexes();

    expect(GrammarPayload.isGrammarTagged(card), isTrue);
    expect(GrammarPayload.tryFromCard(card), isNotNull);
  });

  test('toAnkiFuriganaMarkup strips highlights and converts ruby', () {
    expect(
      GrammarImporter.toAnkiFuriganaMarkup(
        '{留学|りゅうがく}する[[ために]]',
      ),
      '留学[りゅうがく]するために',
    );
  });

  test('文型 duplicates collide across 〜 variants', () {
    final imported = GrammarImporter.parseDecoded(catalog).first;
    final existing = VocabCardData(
      expression: 'ために',
      meaning: '舊的意思',
      tags: ['文型', 'N3'],
      note: '{"pattern":"ために","usages":[]}',
    );
    final byKey = CardImporter.indexExisting([existing]);
    expect(byKey.containsKey(imported.dedupeKey), isTrue);

    final summary = CardImporter.commitWithoutStore(
      [imported],
      byKey,
      duplicates: DuplicateStrategy.updateContent,
    );
    expect(summary.updated, 1);
    expect(summary.inserted, 0);
    expect(existing.meaning, '為了…（目的）');
    expect(existing.expression, '〜ために');
  });

  test('文型 skip leaves existing content alone', () {
    final imported = GrammarImporter.parseDecoded(catalog).first;
    final existing = VocabCardData(
      expression: '〜ために',
      meaning: '保留我',
      tags: ['文型'],
      note: '{"pattern":"〜ために","usages":[]}',
    );
    final byKey = CardImporter.indexExisting([existing]);
    final summary = CardImporter.commitWithoutStore(
      [imported],
      byKey,
      duplicates: DuplicateStrategy.skip,
    );
    expect(summary.skippedDuplicates, 1);
    expect(existing.meaning, '保留我');
  });
}
