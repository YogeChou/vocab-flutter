import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:vocab/data/card_repository.dart';
import 'package:vocab/fsrs/fsrs.dart';
import 'package:vocab/models/card_diagnosis.dart';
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

  test(
    'opening the study queue does not read note or furigana blobs',
    () async {
      final repo = CardRepository.instance;
      final now = DateTime.now();
      final heavyNote = 'NOTE-MARKER-${'文' * 8000}';

      await repo.insertCard(
        VocabCard(
          expression: '食べる',
          reading: 'たべる',
          furiganaMarkup: '食[た]べる',
          meaning: '吃',
          exampleJapanese: 'ご飯を食べる',
          exampleMarkup: 'ご飯[ごはん]を食[た]べる',
          exampleMeaning: '吃飯',
          note: heavyNote,
          tags: const ['動詞', 'N5'],
          due: now.subtract(const Duration(hours: 1)),
          lastReview: now.subtract(const Duration(days: 1)),
          state: FSRSState.review,
          isDifficult: true,
        ),
      );
      await repo.insertCard(
        VocabCard(
          expression: '新しい',
          meaning: '新的',
          note: 'FRESH-NOTE',
          tags: const ['形容詞'],
          lastReview: null,
        ),
      );
      await repo.insertCard(
        VocabCard(
          expression: '明日',
          meaning: '明天',
          note: 'LATER-NOTE',
          tags: const ['名詞'],
          due: now.add(const Duration(days: 3)),
          lastReview: now.subtract(const Duration(days: 2)),
          state: FSRSState.review,
        ),
      );

      final stored = await repo.allCards();
      expect(
        stored.singleWhere((card) => card.expression == '食べる').note,
        heavyNote,
      );

      final queue = await repo.fetchStudyQueue(
        tag: '動詞',
        now: now,
        newLimit: 10,
      );
      expect(queue.map((card) => card.expression), ['食べる']);
      final light = queue.single;
      expect(light.note, isEmpty);
      expect(light.furiganaMarkup, isEmpty);
      expect(light.exampleMarkup, isEmpty);
      expect(light.exampleJapanese, isEmpty);
      expect(light.searchBlob, isEmpty);
      expect(light.meaning, '吃');
      expect(light.state, FSRSState.review);
      expect(light.isDifficult, isTrue);

      final freshOnly = await repo.fetchStudyQueue(
        tag: '形容詞',
        now: now,
        newLimit: 0,
      );
      expect(freshOnly, isEmpty);

      final index = await repo.studyIndex();
      expect(index, hasLength(3));
      final verb = index.where((row) => row.matches('動詞')).toList();
      expect(verb, hasLength(1));
      expect(verb.single.isNew, isFalse);
      expect(verb.single.isDifficult, isTrue);
      expect(verb.single.matches('形容詞'), isFalse);
      expect(verb.single.matches(CardLeech.filterName), isTrue);
      expect(index.where((row) => row.isNew), hasLength(1));

      await repo.attachStudyFaces([light]);
      expect(light.note, heavyNote);
      expect(light.furiganaMarkup, '食[た]べる');
      expect(light.exampleJapanese, 'ご飯を食べる');
      expect(light.exampleMarkup, 'ご飯[ごはん]を食[た]べる');
      expect(light.exampleMeaning, '吃飯');

      final missing = VocabCard(
        id: 999999,
        expression: 'missing',
        note: 'keep',
      );
      await repo.attachStudyFaces([missing]);
      expect(missing.note, 'keep');
    },
  );

  test('a closed study database is an error, not an empty queue', () async {
    final repo = CardRepository.instance;
    final db = await repo.database;
    await db.close();

    await expectLater(repo.studyIndex(), throwsA(isA<Exception>()));
    await expectLater(
      repo.fetchStudyQueue(tag: '', now: DateTime.now(), newLimit: 1),
      throwsA(isA<Exception>()),
    );
  });
}
