import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:vocab/data/card_repository.dart';
import 'package:vocab/fsrs/settings_store.dart';
import 'package:vocab/models/pitch_accents.dart';
import 'package:vocab/models/vocab_card.dart';
import 'package:vocab/screens/card_detail_view.dart';
import 'package:vocab/widgets/flashcard_view.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfiNoIsolate;
    await PitchAccents.load();
  });

  VocabCard card(String word, String reading, {String markup = ''}) =>
      VocabCard(
        expression: word,
        reading: reading,
        furiganaMarkup: markup,
        meaning: '意思',
      );

  test('accents are found by word and reading', () {
    expect(PitchAccents.of(card('成立', 'せいりつ')), '[0]');
    expect(PitchAccents.of(card('受け入れる', 'うけいれる')), '[0] [4]');
    expect(PitchAccents.of(card('成立', '', markup: '成立[せいりつ]')), '[0]');
    expect(PitchAccents.of(card('成立', 'なりたつ')), '');
    expect(PitchAccents.of(card('～中', '～ちゅう')), '');
    // Katakana readings, with and without a long vowel.
    expect(PitchAccents.of(card('アイデア', 'アイデア')), isNotEmpty);
    expect(PitchAccents.of(card('アプローチ', 'アプローチ')), isNotEmpty);
  });

  Widget app(Widget child) => ChangeNotifierProvider(
    create: (_) => SettingsStore(),
    child: CupertinoApp(home: CupertinoPageScaffold(child: child)),
  );

  testWidgets('only the back of a study card shows the accent', (tester) async {
    for (final word in [
      card('成立', 'せいりつ'),
      card('整える', 'ととのえる')..tags = ['動詞', '他動詞'],
    ]) {
      final blank = card('無', '');
      final accent = find.text('${PitchAccents.of(word)}  意思');
      await tester.pumpWidget(
        app(FlashcardView(frontCard: word, backCard: blank)),
      );
      expect(accent, findsNothing);
      await tester.pumpWidget(
        app(FlashcardView(frontCard: blank, backCard: word)),
      );
      expect(accent, findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('the detail screen shows the accent', (tester) async {
    final repo = CardRepository.instance;
    final word = card('成立', 'せいりつ');
    await tester.runAsync(() async {
      await repo.debugOpenMemory();
      await repo.insertCard(word);
    });
    await tester.pumpWidget(app(CardDetailView(cardId: word.id!)));
    for (var i = 0; i < 8; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await tester.pump();
    }
    expect(find.text('[0]  意思'), findsOneWidget);
    await tester.runAsync(repo.debugClose);
  });
}
