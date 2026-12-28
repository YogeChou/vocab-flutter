import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vocab/models/grammar_point.dart';
import 'package:vocab/widgets/grammar_detail.dart';
import 'package:vocab/widgets/grammar_markup_text.dart';

Future<List<String>> _captureFlutterErrors(
  WidgetTester tester,
  Future<void> Function() body,
) async {
  final errors = <String>[];
  final old = FlutterError.onError;
  FlutterError.onError = (details) {
    errors.add(details.exceptionAsString());
  };
  addTearDown(() => FlutterError.onError = old);
  await body();
  final taken = tester.takeException();
  if (taken != null) errors.add('$taken');
  return errors;
}

void main() {
  testWidgets('GrammarDetail with furigana does not report FlutterError',
      (tester) async {
    final payload = GrammarPayload(
      point: GrammarPoint.fromJson({
        'id': 'g_tameni',
        'pattern': '〜ために',
        'level': 'N3',
        'registerTags': ['書面語寄り'],
        'shortGloss': '為了…（目的）',
        'description': '描述',
        'connection': {
          'slots': ['動詞 辞書形', '名詞 ＋ の'],
          'tail': 'ために',
        },
        'usages': [
          {
            'id': 'u1',
            'title': '目的',
            'connectionLabel': '辞書形',
            'note': '說明',
            'example': {'jp': '留学する[[ために]]', 'zh': '為了'},
          },
          {
            'id': 'u2',
            'title': '原因',
            'connectionLabel': 'た形',
            'note': '說明',
            'example': {'jp': '降っ[[た]]ために', 'zh': '因為'},
          },
        ],
        'examples': [
          {
            'jp': '{留学|りゅうがく}する[[ために]]、お{金|かね}を{貯|た}めている。',
            'zh': '為了留學而在存錢。',
          },
        ],
        'comparisons': [
          {
            'targetPattern': 'ように',
            'selfLabel': '意志',
            'selfExample': '留学する〜',
            'targetLabel': '無意志',
            'targetExample': '話せる〜',
            'keyDifference': '[[能不能自己控制]]',
          },
        ],
        'relatedWords': [
          {'surface': '貯める', 'pos': 'transitive'},
        ],
      }),
    );

    final errors = await _captureFlutterErrors(tester, () async {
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
                    showsFurigana: true,
                  ),
                  const GrammarMarkupText(
                    '{留学|りゅうがく}する[[ために]]',
                    showsFurigana: true,
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump();
    });

    expect(errors, isEmpty, reason: errors.join('\n---\n'));
  });
}
