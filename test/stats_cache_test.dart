import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:vocab/data/card_repository.dart';
import 'package:vocab/fsrs/fsrs.dart';
import 'package:vocab/models/vocab_card.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  setUp(() async {
    await CardRepository.instance.debugOpenMemory();
  });

  tearDown(() async {
    await CardRepository.instance.debugClose();
  });

  test('library stats are stored and do not need card notes', () async {
    final repo = CardRepository.instance;
    final now = DateTime.now();
    final card = VocabCard(
      expression: '食べる',
      meaning: '吃',
      note: 'n' * 20000,
      tags: const ['動詞', 'N5'],
      due: now.subtract(const Duration(hours: 1)),
      lastReview: now.subtract(const Duration(days: 1)),
      state: FSRSState.review,
      isDifficult: true,
    );
    await repo.insertCard(card);
    await repo.insertLog(
      ReviewLog(
        cardId: card.id,
        rating: Rating.good,
        reviewedAt: now,
        stateAfter: FSRSState.review,
      ),
    );

    final first = await repo.computeStats(dailyNew: 20);
    final second = await repo.computeStats(dailyNew: 20);

    expect(identical(first, second), isTrue);
    expect(repo.storedStats, same(first));
    expect(first.total, 1);
    expect(first.reviewCount, 1);
    expect(first.reviewDueCount, 1);
    expect(first.difficultCount, 1);
    expect(first.logCount, 1);
    expect(first.retention, 1);
    expect(first.tagCounts[VocabTagsIdentity.verb], 1);

    final fresh = VocabCard(
      expression: '新しい',
      tags: const ['形容詞'],
      note: 'fresh',
    );
    await repo.insertCard(fresh);
    final updated = await repo.computeStats(dailyNew: 20, refresh: true);
    expect(updated.total, 2);
    expect(updated.unseenCount, 1);
    expect(identical(updated, first), isFalse);
  });

  test('a failed stats refresh keeps the stored numbers', () async {
    final repo = CardRepository.instance;
    await repo.insertCard(VocabCard(expression: '本', tags: const ['名詞']));
    final stored = await repo.computeStats(dailyNew: 10);
    final db = await repo.database;
    await db.close();

    await expectLater(
      repo.computeStats(dailyNew: 10, refresh: true),
      throwsA(isA<Exception>()),
    );
    expect(repo.storedStats, same(stored));
    expect(repo.storedStats!.total, 1);
  });
}

/// Avoid importing the tag catalogue just to spell one identity.
abstract final class VocabTagsIdentity {
  static const verb = '動詞';
}
