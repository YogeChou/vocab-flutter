import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:vocab/fsrs/settings_store.dart';
import 'package:vocab/models/vocab_card.dart';
import 'package:vocab/widgets/flashcard_view.dart';

void main() {
  testWidgets('flipping to the back returns the answer to the top', (
    tester,
  ) async {
    final flipped = ValueNotifier(false);
    addTearDown(flipped.dispose);

    VocabCard card(int id) => VocabCard(
      id: id,
      expression: '語$id',
      meaning: '意思$id',
      note: List.filled(40, '這是背面第 $id 行，用來把答案拉長。').join('\n'),
    );

    Future<void> pump(VocabCard card) {
      return tester.pumpWidget(
        ChangeNotifierProvider(
          create: (_) => SettingsStore(),
          child: CupertinoApp(
            home: Center(
              child: SizedBox(
                width: 320,
                height: 420,
                child: FlashcardView(
                  frontCard: card,
                  backCard: card,
                  isFlipped: flipped,
                ),
              ),
            ),
          ),
        ),
      );
    }

    await pump(card(1));
    flipped.value = true;
    await tester.pumpAndSettle();

    final position = tester
        .state<ScrollableState>(find.byType(Scrollable))
        .position;
    position.jumpTo(position.maxScrollExtent);
    await tester.pump();
    final scrolled = position.pixels;
    expect(scrolled, greaterThan(0));

    // A rebuild while the answer is open keeps the place the reader scrolled to.
    await pump(card(1));
    expect(position.pixels, scrolled);

    flipped.value = false;
    await tester.pumpAndSettle();
    flipped.value = true;
    await tester.pump();
    await tester.pump();
    expect(position.pixels, 0);

    position.jumpTo(position.maxScrollExtent);
    await tester.pump();
    expect(position.pixels, greaterThan(0));

    await pump(card(2));
    await tester.pump();
    expect(position.pixels, 0);
  });
}
