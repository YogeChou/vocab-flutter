import 'dart:typed_data';

import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:vocab/data/card_repository.dart';
import 'package:vocab/fsrs/fsrs.dart';
import 'package:vocab/fsrs/settings_store.dart';
import 'package:vocab/import_export/card_importer.dart';
import 'package:vocab/import_export/grammar_importer.dart';
import 'package:vocab/import_export/progress_backup.dart';
import 'package:vocab/models/japanese_verb_conjugator.dart';
import 'package:vocab/models/vocab_card.dart';
import 'package:vocab/screens/study_view.dart';

final repo = CardRepository.instance;

VocabCard _reviewed(String word, {required DateTime due, DateTime? last}) =>
    VocabCard(
      expression: word,
      meaning: '意思-$word',
      state: FSRSState.review,
      step: null,
      stability: 2,
      difficulty: 6,
      due: due,
      lastReview: last ?? due.subtract(const Duration(days: 2)),
    );

ReviewLog _log(int? cardId, DateTime at, {Rating rating = Rating.good}) =>
    ReviewLog(
      cardId: cardId,
      rating: rating,
      reviewedAt: at,
      retrievabilityBefore: 0.9,
      stateAfter: FSRSState.review,
    );

ProgressBackupDocument _backupOf(List<VocabCard> cards) =>
    ProgressBackup.decode(
      ProgressBackup.make(cards: cards, settings: SettingsSnapshot()),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    sqfliteFfiInit();
    // Same isolate, so widget tests can await it inside runAsync.
    databaseFactory = databaseFactoryFfiNoIsolate;
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await repo.debugOpenMemory();
  });
  tearDown(() => repo.debugClose());

  group('dates', () {
    test('a restored backup is stored in local time', () async {
      final due = DateTime.utc(2026, 1, 10, 2);
      await repo.restoreProgressBackup(
        _backupOf([_reviewed('本', due: due)]),
      );
      final db = await repo.database;
      final row = (await db.query('cards')).single;
      for (final column in ['due', 'last_review', 'created_at']) {
        expect(row[column], isNot(endsWith('Z')), reason: column);
      }
      expect((await repo.allCards()).single.due.isAtSameMomentAs(due), isTrue);
    });

    test('the v2 upgrade rewrites UTC rows to the same moment', () async {
      final due = DateTime.utc(2026, 1, 10, 2, 3, 4, 567);
      final id = await repo.insertCard(_reviewed('本', due: due));
      final db = await repo.database;
      await db.update('cards', {'due': due.toIso8601String()});
      await CardRepository.upgradeToV2(db);
      expect((await db.query('cards')).single['due'], isNot(endsWith('Z')));
      expect((await repo.getCard(id))!.due.isAtSameMomentAs(due), isTrue);
    });
  });

  test('a failed restore keeps the old deck', () async {
    await repo.insertCard(VocabCard(expression: '古い'));
    final db = await repo.database;
    await db.execute(
      'CREATE TRIGGER boom BEFORE INSERT ON review_logs '
      "BEGIN SELECT RAISE(ABORT, 'boom'); END",
    );
    final card = _reviewed('新しい', due: DateTime.now());
    card.logs = [_log(null, DateTime.now())];
    await expectLater(
      repo.restoreProgressBackup(_backupOf([card])),
      throwsA(isA<Exception>()),
    );
    expect((await repo.allCards()).map((c) => c.expression), ['古い']);
  });

  test('logs attach to the right card across query chunks', () async {
    final now = DateTime.now();
    final cards = [
      for (var i = 0; i < 1100; i++)
        _reviewed('語$i', due: now)..logs = [_log(null, now)],
    ];
    final summary = await repo.restoreProgressBackup(_backupOf(cards));
    expect(summary.reviewCount, 1100);
    final loaded = await repo.allCards(withLogs: true);
    expect(loaded, hasLength(1100));
    expect(
      loaded.every((c) => c.logs.length == 1 && c.logs.single.cardId == c.id),
      isTrue,
    );
  });

  test('resetting one card leaves the others alone', () async {
    final now = DateTime.now();
    final a = await repo.insertCard(_reviewed('一', due: now));
    final b = await repo.insertCard(_reviewed('二', due: now));
    await repo.insertLog(_log(a, now));
    await repo.insertLog(_log(b, now));
    await repo.resetSchedules(cardId: a);
    final first = (await repo.getCard(a))!;
    expect(first.isNew, isTrue);
    expect(first.meaning, '意思-一');
    expect(first.logs, isEmpty);
    final second = (await repo.getCard(b))!;
    expect(second.isNew, isFalse);
    expect(second.logs, hasLength(1));
    await repo.resetSchedules();
    expect((await repo.getCard(b))!.isNew, isTrue);
  });

  test('stats put reviews and due cards on their calendar day', () async {
    final now = DateTime.now();
    DateTime noon(int offset) =>
        DateTime(now.year, now.month, now.day + offset, 12);
    final id = await repo.insertCard(_reviewed('昨日', due: noon(-5)));
    await repo.insertCard(_reviewed('明日', due: noon(1)));
    await repo.insertLog(_log(id, noon(-1)));
    await repo.insertLog(_log(id, noon(-13)));
    final stats = await repo.computeStats(dailyNew: 20);
    expect(stats.activity[13], 0);
    expect(stats.activity[12], 1);
    expect(stats.activity[0], 1);
    expect(stats.forecast.take(3), [1, 1, 0]);
  });

  test('stored stats expire when the next card falls due', () async {
    final due = DateTime.now().add(const Duration(milliseconds: 400));
    await repo.insertCard(_reviewed('間もなく', due: due));
    expect((await repo.computeStats(dailyNew: 20)).reviewDueCount, 0);
    await Future<void>.delayed(const Duration(milliseconds: 500));
    expect(repo.hasFreshStats, isFalse);
    expect((await repo.computeStats(dailyNew: 20)).reviewDueCount, 1);
  });

  group('import', () {
    test('a word repeated in one file becomes one updated card', () async {
      final summary = await repo.commitImport([
        ImportedCard(expression: '本', reading: 'ほん', meaning: '舊'),
        ImportedCard(expression: '本', reading: 'ほん', meaning: '新'),
      ]);
      expect((summary.inserted, summary.updated), (1, 1));
      expect((await repo.allCards()).single.meaning, '新');
    });

    test('an update keeps the schedule', () async {
      final due = DateTime(2030, 1, 2, 3);
      final id = await repo.insertCard(_reviewed('本', due: due));
      await repo.commitImport([ImportedCard(expression: '本', meaning: '書')]);
      final card = (await repo.getCard(id))!;
      expect(card.meaning, '書');
      expect(card.due, due);
      expect(card.state, FSRSState.review);
    });

    test('UTF-16 JSON is read', () {
      const json = '[{"word":"本","meaning":"書"}]';
      final bytes = Uint8List.fromList([
        0xFF, 0xFE,
        for (final unit in json.codeUnits) ...[unit & 0xFF, unit >> 8],
      ]);
      expect(CardImporter.parse(bytes, 'a.json').single.expression, '本');
      expect(
        () => CardImporter.parse(Uint8List.fromList([...bytes, 0]), 'a.csv'),
        throwsA(isA<ImportError>()),
      );
    });

    test('a grammar card stores only the comparison sets it links to', () {
      Map<String, Object?> point(String id, List<String> sets) => {
        'id': id,
        'pattern': '〜$id',
        'usages': <Object>[],
        'comparisonSetIds': sets,
      };
      final cards = GrammarImporter.parseDecoded({
        'grammarPoints': [
          point('a', ['s1']),
          point('b', []),
        ],
        'comparisonSets': [
          {'id': 's1', 'title': 'ONE'},
          {'id': 's2', 'title': 'TWO'},
        ],
      });
      expect(cards[0].note, contains('ONE'));
      expect(cards[0].note, isNot(contains('TWO')));
      expect(cards[1].note, isNot(contains('comparisonSets')));
    });
  });

  test('verb forms for 行く, ある and one-kanji 一段 verbs', () {
    final go = JapaneseVerbConjugator.conjugate(verb: '行く');
    expect((go.teForm, go.past, go.causative), ('行って', '行った', '行かせる'));
    expect(JapaneseVerbConjugator.conjugate(verb: '持って行く').teForm, '持って行って');
    expect(JapaneseVerbConjugator.conjugate(verb: '書く').teForm, '書いて');
    expect(JapaneseVerbConjugator.conjugate(verb: '見る').negative, '見ない');
    expect(JapaneseVerbConjugator.conjugate(verb: '切る').negative, '切らない');
    expect(JapaneseVerbConjugator.conjugate(verb: 'ある').negative, 'ない');
  });

  group('study screen', () {
    /// Let real database work finish, then draw a frame.
    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 12; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 5)),
        );
        await tester.pump(const Duration(milliseconds: 10));
      }
    }

    Future<void> open(WidgetTester tester, {VoidCallback? onChanged}) async {
      await tester.pumpWidget(
        ChangeNotifierProvider(
          create: (_) => SettingsStore(),
          child: CupertinoApp(home: StudyView(onQueueChanged: onChanged)),
        ),
      );
      await settle(tester);
    }

    testWidgets('a third failed day marks the card 難字', (tester) async {
      final now = DateTime.now();
      var changes = 0;
      final id = await tester.runAsync(() async {
        final id = await repo.insertCard(_reviewed('難', due: now));
        for (final (days, rating) in [
          (8, Rating.good),
          (6, Rating.again),
          (4, Rating.again),
        ]) {
          await repo.insertLog(
            _log(id, now.subtract(Duration(days: days)), rating: rating),
          );
        }
        return id;
      });
      await open(tester, onChanged: () => changes++);
      expect(changes, 1);
      await tester.tap(find.text('顯示答案'));
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(find.text('忘記'));
      await settle(tester);
      await tester.pump(const Duration(seconds: 1));
      final card = await tester.runAsync(() => repo.getCard(id!));
      expect(card!.logs, hasLength(4));
      expect(card.isDifficult, isTrue);
      expect(card.diagnosisRaw, 'stuck');
      expect(changes, 2);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('progress counts today and survives a restart', (
      tester,
    ) async {
      final now = DateTime.now();
      final midnight = DateTime(now.year, now.month, now.day);
      await tester.runAsync(() async {
        final done = await repo.insertCard(
          _reviewed('済', due: now.add(const Duration(days: 9)))
            ..tags = ['名詞'],
        );
        await repo.insertLog(_log(done, midnight));
        await repo.insertLog(
          _log(done, midnight.subtract(const Duration(minutes: 1))),
        );
        await repo.insertCard(_reviewed('残', due: now)..tags = ['動詞']);
        expect(await repo.reviewedToday(tag: '名詞', now: now), 1);
        expect(await repo.reviewedToday(tag: '動詞', now: now), 0);
      });
      await open(tester);
      expect(find.text('今天 1 / 2'), findsOneWidget);
      await tester.tap(find.text('顯示答案'));
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(find.text('簡單'));
      await settle(tester);
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('今天 2 / 2'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
      await open(tester);
      expect(find.text('今天 2 / 2'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('revealing during the flip-back rates the new card', (
      tester,
    ) async {
      final now = DateTime.now();
      await tester.runAsync(() async {
        await repo.insertCard(_reviewed('甲', due: now));
        await repo.insertCard(_reviewed('乙', due: now));
      });
      await open(tester);
      await tester.tap(find.text('顯示答案'));
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(find.text('普通'));
      await settle(tester); // 120 ms of the 550 ms flip
      await tester.pump(const Duration(milliseconds: 260));
      await tester.tap(find.text('顯示答案'));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('普通'), findsOneWidget, reason: 'answer stays open');
      await tester.tap(find.text('普通'));
      await settle(tester);
      await tester.pump(const Duration(seconds: 1));
      final cards = await tester.runAsync(() => repo.allCards(withLogs: true));
      expect(cards!.map((c) => c.logs.length), [1, 1]);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });
  });
}
