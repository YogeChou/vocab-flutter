import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:vocab/data/card_repository.dart';
import 'package:vocab/fsrs/settings_store.dart';
import 'package:vocab/models/vocab_card.dart';
import 'package:vocab/screens/card_detail_view.dart';

final repo = CardRepository.instance;

Future<VocabCard> _add(
  String word,
  String reading, {
  List<String> tags = const [],
}) async {
  final card = VocabCard(
    expression: word,
    reading: reading,
    meaning: '意思-$word',
    tags: tags,
  );
  await repo.insertCard(card);
  return card;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfiNoIsolate;
  });
  setUp(repo.debugOpenMemory);
  tearDown(repo.debugClose);

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 8; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Future<void> open(WidgetTester tester, VocabCard card) async {
    tester.view.physicalSize = const Size(390, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => SettingsStore(),
        child: CupertinoApp(
          home: CupertinoPageScaffold(child: CardDetailView(cardId: card.id!)),
        ),
      ),
    );
    await settle(tester);
  }

  test('only the same kanji in the same order match', () async {
    final card = await _add('受け入れる', 'うけいれる');
    await _add('受け入れ', 'うけいれ');
    await _add('受入', 'うけいれ');
    await _add('受ける', 'うける');
    await _add('入受', 'x');
    await _add('受け入れ先', 'うけいれさき');
    await _add('〜受け入れ', '', tags: ['文型']);
    final found = await repo.cardsWithSameKanji(card);
    expect(found.map((c) => c.expression), ['受け入れ', '受入']);

    final repeated = await _add('人々', 'ひとびと');
    await _add('人', 'ひと');
    expect(await repo.cardsWithSameKanji(repeated), isEmpty);
    final kana = await _add('さらう', 'さらう');
    await _add('こつ', 'こつ');
    expect(await repo.cardsWithSameKanji(kana), isEmpty);
  });

  testWidgets('a word links to words with the same kanji', (tester) async {
    late VocabCard card;
    await tester.runAsync(() async {
      card = await _add('成立', 'せいりつ', tags: ['名詞']);
      await _add('成り立つ', 'なりたつ', tags: ['動詞']);
    });
    await open(tester, card);
    expect(find.text('相同漢字'), findsOneWidget);
    expect(find.text('相同讀音'), findsNothing);
    await tester.tap(find.text('意思-成り立つ'));
    await settle(tester);
    // The partner is now the current word, and links back.
    expect(find.text('意思-成立'), findsOneWidget);
    expect(find.text('相同漢字'), findsOneWidget);
  });

  testWidgets('a verb pair page lists other words, not its partner twice', (
    tester,
  ) async {
    late VocabCard card;
    await tester.runAsync(() async {
      card = await _add('整える', 'ととのえる', tags: ['動詞', '他動詞']);
      await _add('整う', 'ととのう', tags: ['動詞', '自動詞']);
      await _add('整～', 'せい～');
    });
    await open(tester, card);
    expect(find.text('自他動詞'), findsOneWidget);
    expect(find.text('相同漢字'), findsOneWidget);
    expect(find.text('意思-整～'), findsOneWidget);
    expect(find.text('意思-整う'), findsOneWidget);
  });
}
