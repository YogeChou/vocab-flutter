import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:vocab/data/card_repository.dart';
import 'package:vocab/furigana/furigana_parser.dart';
import 'package:vocab/models/grammar_point.dart';
import 'package:vocab/models/vocab_card.dart';
import 'package:vocab/screens/comparison_set_view.dart';
import 'package:vocab/screens/grammar_point_view.dart';
import 'package:vocab/theme/ios_theme.dart';
import 'package:vocab/widgets/floating_dock.dart';
import 'package:vocab/widgets/grammar_detail.dart';
import 'package:vocab/widgets/japanese_text.dart';
import 'package:vocab/widgets/tag_chip.dart';

GrammarPoint _point(String id, {String? target}) => GrammarPoint.fromJson({
  'id': id,
  'pattern': '〜$id',
  'connection': {
    'slots': ['名詞'],
    'tail': id,
  },
  'usages': [
    {'title': '用法' * 12, 'connectionLabel': '接續' * 12},
  ],
  'comparisons': [
    if (target != null) {'targetId': target, 'targetPattern': '〜$target'},
  ],
});

Widget _app(Widget home, {Brightness brightness = Brightness.light}) =>
    CupertinoApp(
      theme: brightness == Brightness.dark ? IosTheme.dark() : IosTheme.light(),
      home: home,
    );

/// WCAG contrast of the text [label] on [background].
double _contrast(WidgetTester tester, String label, Color background) {
  final text = tester.widget<Text>(find.text(label).first);
  final a = Color.alphaBlend(text.style!.color!, background).computeLuminance();
  final b = background.computeLuminance();
  return a > b ? (a + 0.05) / (b + 0.05) : (b + 0.05) / (a + 0.05);
}

void main() {
  for (final brightness in Brightness.values) {
    testWidgets('text is readable in ${brightness.name} mode', (tester) async {
      final dark = brightness == Brightness.dark;
      await tester.pumpWidget(
        _app(
          const ComparisonSetView(
            set: ComparisonSet(id: 's', title: '標題', intro: '說明'),
          ),
          brightness: brightness,
        ),
      );
      final title = find.text('標題');
      final header = tester.widget<Container>(
        find.ancestor(of: title, matching: find.byType(Container)).first,
      );
      final fill = (header.decoration! as BoxDecoration).color!;
      expect(_contrast(tester, '標題', fill), greaterThan(7));

      await tester.pumpWidget(
        _app(
          SingleChildScrollView(
            child: GrammarDetail(
              payload: GrammarPayload(point: _point('a')),
              scrollable: false,
            ),
          ),
          brightness: brightness,
        ),
      );
      final page = dark ? const Color(0xFF2C2C2E) : const Color(0xFFFFFFFF);
      expect(_contrast(tester, '名詞', page), greaterThan(7));

      await tester.pumpWidget(
        _app(
          Center(
            child: FloatingDock(
              currentIndex: 0,
              onTap: (_) {},
              items: const [
                FloatingDockItem(kind: DockTabKind.study, label: '學習'),
              ],
            ),
          ),
          brightness: brightness,
        ),
      );
      expect(_contrast(tester, '學習', page), greaterThan(7));
    });
  }

  testWidgets('long usage titles and tags do not overflow', (tester) async {
    await tester.pumpWidget(
      _app(
        SingleChildScrollView(
          child: Column(
            children: [
              GrammarDetail(
                payload: GrammarPayload(point: _point('a')),
                scrollable: false,
              ),
              Wrap(children: [TagChip(label: '長' * 90)]),
            ],
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('hidden furigana does not widen the word', (tester) async {
    Future<double> width({required bool ruby}) async {
      await tester.pumpWidget(
        _app(
          Center(
            child: JapaneseText(
              segments: [FuriganaSegment(text: '志', ruby: 'こころざし')],
              fontSize: 40,
              showsFurigana: ruby,
            ),
          ),
        ),
      );
      return tester
          .getSize(
            find
                .ancestor(of: find.text('志'), matching: find.byType(Column))
                .first,
          )
          .width;
    }

    expect(await width(ruby: false), lessThan(41));
    expect(await width(ruby: true), greaterThan(41));
  });

  testWidgets('a comparison with nowhere to go shows no chevron', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        SingleChildScrollView(
          child: GrammarDetail(
            payload: GrammarPayload(point: _point('a', target: 'b')),
            scrollable: false,
          ),
        ),
      ),
    );
    expect(find.byIcon(CupertinoIcons.chevron_forward), findsNothing);
  });

  testWidgets('a nested grammar page opens a target from the deck', (
    tester,
  ) async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfiNoIsolate;
    final repo = CardRepository.instance;
    await tester.runAsync(() async {
      await repo.debugOpenMemory();
      await repo.insertCard(
        VocabCard(
          expression: '〜b',
          tags: ['文型'],
          note: '{"id":"b","pattern":"〜b","usages":[],"shortGloss":"目標頁"}',
        ),
      );
    });
    await tester.pumpWidget(
      _app(
        GrammarPointView(
          payload: GrammarPayload(point: _point('a', target: 'b')),
        ),
      ),
    );
    await tester.tap(find.text('〜b'));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pumpAndSettle();
    expect(find.text('目標頁'), findsOneWidget);
    await tester.runAsync(repo.debugClose);
  });
}
