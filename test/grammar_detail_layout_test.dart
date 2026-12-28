import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vocab/models/grammar_point.dart';
import 'package:vocab/widgets/grammar_detail.dart';

void main() {
  testWidgets('GrammarDetail with comparisons does not throw in a scroll view',
      (tester) async {
    final payload = GrammarPayload(
      point: GrammarPoint.fromJson({
        'id': 'g_tameni',
        'pattern': '〜ために',
        'level': 'N3',
        'registerTags': ['書面語寄り'],
        'shortGloss': '為了…（目的）',
        'description': '為了實現某個目的。',
        'connection': {
          'slots': ['動詞 辞書形', '名詞 ＋ の'],
          'tail': 'ために',
        },
        'usages': [
          {
            'id': 'u_purpose',
            'title': '目的',
            'connectionLabel': '辞書形',
            'note': '後句是自己能控制的行動。',
            'example': {
              'jp': '留学する[[ために]]、お金を貯めている。',
              'zh': '為了留學而在存錢。',
            },
          },
        ],
        'examples': [
          {
            'jp': '留学する[[ために]]、お金を貯めている。',
            'zh': '為了留學而在存錢。',
          },
        ],
        'commonMistakes': [
          {
            'wrong': '雨が降るために、試合が中止になった。',
            'correct': '雨が降っ[[た]]ために、試合が中止になった。',
            'note': '表示原因時要用た形。',
          },
        ],
        'comparisons': [
          {
            'targetId': 'g_youni',
            'targetPattern': 'ように',
            'selfLabel': '意志動詞',
            'selfExample': '留学する〜',
            'targetLabel': '無意志・可能形',
            'targetExample': '話せる〜',
            'keyDifference': '差別：[[能不能自己控制]]。',
          },
        ],
        'relatedWords': [
          {'surface': '貯める', 'pos': 'transitive'},
        ],
      }),
    );

    await tester.pumpWidget(
      CupertinoApp(
        home: MediaQuery(
          data: const MediaQueryData(size: Size(390, 844)),
          child: CupertinoPageScaffold(
            child: ListView(
              children: [
                GrammarDetail(
                  payload: payload,
                  scrollable: false,
                  showsFurigana: false,
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(find.text('〜ために'), findsOneWidget);
    expect(find.text('近義比較'), findsOneWidget);
    expect(find.text('ように'), findsOneWidget);
  });
}
