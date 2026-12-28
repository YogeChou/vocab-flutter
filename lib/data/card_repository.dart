import 'dart:async';
import 'dart:math' show max;

import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';
import 'package:vocab/fsrs/fsrs.dart';
import 'package:vocab/fsrs/settings_store.dart';
import 'package:vocab/import_export/card_importer.dart';
import 'package:vocab/import_export/progress_backup.dart';
import 'package:vocab/models/card_diagnosis.dart';
import 'package:vocab/models/vocab_card.dart';
import 'package:vocab/models/vocab_tags.dart';

/// One card's scheduling fields for the study menu.
///
/// Deliberately omits `note`, furigana, and example text. Those blobs dominate
/// the table after a 文型 import and are not needed to count the queue.
class StudyIndexRow {
  const StudyIndexRow({
    required this.groupingIndex,
    required this.isDifficult,
    required this.due,
    required this.isNew,
  });

  final String groupingIndex;
  final bool isDifficult;
  final DateTime due;
  final bool isNew;

  /// Same predicate as the study queue's SQL tag filter.
  bool matches(String tag) {
    final trimmed = tag.trim();
    if (trimmed.isEmpty) return true;
    if (CardLeech.isFilter(trimmed)) return isDifficult;
    final needle = '\u0001${VocabTags.canonical(trimmed)}\u0001';
    return groupingIndex.contains(needle);
  }
}

/// SQLite-backed card store (SwiftData equivalent).
class CardRepository {
  CardRepository._();
  static final CardRepository instance = CardRepository._();

  Database? _db;
  bool _debugDb = false;

  LibraryStats? _statsCache;
  int _statsEpoch = 0;
  int _statsCacheEpoch = -1;
  Future<LibraryStats>? _statsInFlight;
  int _statsInFlightEpoch = -1;
  int? _statsInFlightDaily;
  Timer? _statsRefreshTimer;

  /// Last successfully stored statistics. May lag a review by a moment.
  LibraryStats? get storedStats => _statsCache;

  bool get hasFreshStats {
    final cached = _statsCache;
    return cached != null &&
        _statsCacheEpoch == _statsEpoch &&
        DateTime.now().isBefore(cached.validUntil);
  }

  /// Opens a private in-memory database. Tests only.
  @visibleForTesting
  Future<void> debugOpenMemory() async {
    _dropStoredStats();
    if (_debugDb) {
      await _db?.close();
      _db = null;
    }
    _db = await openDatabase(
      inMemoryDatabasePath,
      version: _schemaVersion,
      singleInstance: false,
      onCreate: (db, version) => _createSchema(db),
    );
    _debugDb = true;
  }

  @visibleForTesting
  Future<void> debugClose() async {
    _dropStoredStats();
    if (!_debugDb) return;
    final db = _db;
    _db = null;
    _debugDb = false;
    if (db != null && db.isOpen) await db.close();
  }

  void _dropStoredStats() {
    _statsRefreshTimer?.cancel();
    _statsRefreshTimer = null;
    _statsEpoch++;
    _statsCache = null;
    _statsCacheEpoch = -1;
    _statsInFlight = null;
  }

  Future<Database> get database async {
    if (_db != null) return _db!;
    final dir = await getApplicationDocumentsDirectory();
    final path = p.join(dir.path, 'vocab.db');
    _db = await openDatabase(
      path,
      version: _schemaVersion,
      onCreate: (db, version) => _createSchema(db),
      onUpgrade: (db, oldVersion, newVersion) => upgradeToV2(db),
    );
    return _db!;
  }

  static const _schemaVersion = 2;

  /// v1 stored restored backups as UTC (`…Z`) next to local times. Queries
  /// compare these columns as text, so every row must use local time.
  @visibleForTesting
  static Future<void> upgradeToV2(Database db) async {
    const dateColumns = {
      'cards': ['created_at', 'due', 'last_review', 'introduced_at'],
      'review_logs': ['reviewed_at'],
    };
    for (final MapEntry(key: table, value: columns) in dateColumns.entries) {
      for (final column in columns) {
        await db.execute(
          "UPDATE $table SET $column = COALESCE("
          "strftime('%Y-%m-%dT%H:%M:%f', $column, 'localtime'), $column) "
          "WHERE $column LIKE '%Z'",
        );
      }
    }
    // Search uses LIKE '%…%' in memory, so this index only slowed writes.
    await db.execute('DROP INDEX IF EXISTS idx_cards_search');
    await _createLookupIndexes(db);
  }

  static Future<void> _createLookupIndexes(Database db) async {
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_cards_expression ON cards(expression)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_cards_kana ON cards(kana_order)',
    );
  }

  static Future<void> _createSchema(Database db) async {
    await db.execute('''
CREATE TABLE cards (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  expression TEXT NOT NULL,
  reading TEXT NOT NULL DEFAULT '',
  furigana_markup TEXT NOT NULL DEFAULT '',
  meaning TEXT NOT NULL DEFAULT '',
  example_japanese TEXT NOT NULL DEFAULT '',
  example_markup TEXT NOT NULL DEFAULT '',
  example_meaning TEXT NOT NULL DEFAULT '',
  part_of_speech TEXT NOT NULL DEFAULT '',
  tags_json TEXT NOT NULL DEFAULT '[]',
  note TEXT NOT NULL DEFAULT '',
  grouping_index TEXT NOT NULL DEFAULT '',
  search_blob TEXT NOT NULL DEFAULT '',
  kana_order TEXT NOT NULL DEFAULT '',
  created_at TEXT NOT NULL,
  deck_order REAL NOT NULL DEFAULT 0,
  state_raw INTEGER NOT NULL DEFAULT 0,
  step INTEGER,
  stability REAL,
  difficulty REAL,
  due TEXT NOT NULL,
  last_review TEXT,
  introduced_at TEXT,
  reps INTEGER NOT NULL DEFAULT 0,
  lapses INTEGER NOT NULL DEFAULT 0,
  diagnosis_raw TEXT NOT NULL DEFAULT '',
  is_difficult INTEGER NOT NULL DEFAULT 0
)''');
    await db.execute('''
CREATE TABLE review_logs (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  card_id INTEGER NOT NULL,
  rating_raw INTEGER NOT NULL,
  reviewed_at TEXT NOT NULL,
  elapsed_days INTEGER NOT NULL DEFAULT 0,
  scheduled_interval REAL NOT NULL DEFAULT 0,
  retrievability_before REAL NOT NULL DEFAULT 0,
  stability_before REAL,
  state_after_raw INTEGER NOT NULL DEFAULT 0,
  stability_after REAL NOT NULL DEFAULT 0,
  difficulty_after REAL NOT NULL DEFAULT 0,
  FOREIGN KEY (card_id) REFERENCES cards(id) ON DELETE CASCADE
)''');
    await db.execute('CREATE INDEX idx_cards_due ON cards(due)');
    await db.execute('CREATE INDEX idx_logs_card ON review_logs(card_id)');
    await _createLookupIndexes(db);
  }

  Future<int> count({String? where, List<Object?>? whereArgs}) async {
    final db = await database;
    final result = await db.rawQuery(
      'SELECT COUNT(*) AS c FROM cards${where != null ? ' WHERE $where' : ''}',
      whereArgs,
    );
    return Sqflite.firstIntValue(result) ?? 0;
  }

  Future<List<VocabCard>> allCards({bool withLogs = false}) async {
    final db = await database;
    final rows = await db.query('cards', orderBy: 'created_at ASC');
    final cards = rows.map(VocabCard.fromMap).toList();
    if (withLogs) await attachLogs(cards);
    return cards;
  }

  /// Columns needed for the deck list / filter / sort — skips heavy blobs
  /// (`note`, example markup, furigana) that dominate I/O after grammar import.
  static const _deckListColumns = [
    'id',
    'expression',
    'reading',
    'meaning',
    'part_of_speech',
    'tags_json',
    'grouping_index',
    'search_blob',
    'kana_order',
    'created_at',
    'deck_order',
    'state_raw',
    'step',
    'stability',
    'difficulty',
    'due',
    'last_review',
    'introduced_at',
    'reps',
    'lapses',
    'diagnosis_raw',
    'is_difficult',
  ];

  /// Lightweight deck snapshot for 單字庫 browsing.
  Future<List<VocabCard>> deckListCards() async {
    final db = await database;
    final rows = await db.query(
      'cards',
      columns: _deckListColumns,
      orderBy: 'created_at ASC',
    );
    return rows.map(VocabCard.fromMap).toList();
  }

  /// Menu / due / new-card counts. Does not read note, furigana, or examples.
  Future<List<StudyIndexRow>> studyIndex() async {
    final db = await database;
    final rows = await db.query(
      'cards',
      columns: ['grouping_index', 'is_difficult', 'due', 'last_review'],
    );
    return [
      for (final row in rows)
        StudyIndexRow(
          groupingIndex: row['grouping_index'] as String? ?? '',
          isDifficult: (row['is_difficult'] as int? ?? 0) == 1,
          due: DateTime.tryParse(row['due'] as String? ?? '') ?? DateTime.now(),
          isNew: DateTime.tryParse(row['last_review'] as String? ?? '') == null,
        ),
    ];
  }

  Future<VocabCard?> getCard(int id, {bool withLogs = true}) async {
    final db = await database;
    final rows = await db.query('cards', where: 'id = ?', whereArgs: [id]);
    if (rows.isEmpty) return null;
    final card = VocabCard.fromMap(rows.first);
    if (withLogs) await attachLogs([card]);
    return card;
  }

  /// Same 五十音 reading group — used by the detail screen. Avoids loading the deck.
  Future<List<VocabCard>> cardsWithSameKanaOrder(
    String kanaOrder, {
    int? excludingId,
  }) async {
    final key = kanaOrder.trim();
    if (key.isEmpty) return const [];
    final db = await database;
    if (excludingId == null) {
      final rows = await db.query(
        'cards',
        where: 'kana_order = ?',
        whereArgs: [key],
        orderBy: 'expression ASC',
      );
      return rows.map(VocabCard.fromMap).toList();
    }
    final rows = await db.query(
      'cards',
      where: 'kana_order = ? AND id != ?',
      whereArgs: [key, excludingId],
      orderBy: 'expression ASC',
    );
    return rows.map(VocabCard.fromMap).toList();
  }

  /// Words written with exactly the same kanji (受け入れ / 受け入れる).
  ///
  /// [excluding] drops cards the detail screen already lists elsewhere.
  Future<List<VocabCard>> cardsWithSameKanji(
    VocabCard card, {
    Set<int?> excluding = const {},
  }) async {
    final key = card.kanjiKey;
    if (key.isEmpty) return const [];
    final db = await database;
    // LIKE narrows the read; the exact comparison is on kanjiKey below.
    final rows = await db.query(
      'cards',
      columns: [..._deckListColumns, 'furigana_markup'],
      where: 'expression LIKE ? AND grouping_index NOT LIKE ?',
      whereArgs: [
        '%${key.runes.map(String.fromCharCode).join('%')}%',
        '%\u0001文型\u0001%',
      ],
      orderBy: 'kana_order ASC, id ASC',
    );
    return [
      for (final match in rows.map(VocabCard.fromMap))
        if (match.id != card.id &&
            !excluding.contains(match.id) &&
            match.kanjiKey == key)
          match,
    ];
  }

  /// First deck card whose expression matches (used by 自他 partner rows).
  Future<VocabCard?> findByExpression(
    String expression, {
    int? excludingId,
  }) async {
    final key = expression.trim();
    if (key.isEmpty) return null;
    final db = await database;
    final rows = await db.query(
      'cards',
      where: excludingId == null
          ? 'expression = ?'
          : 'expression = ? AND id != ?',
      whereArgs: excludingId == null ? [key] : [key, excludingId],
      orderBy: 'created_at ASC',
      limit: 5,
    );
    if (rows.isEmpty) return null;
    return VocabCard.fromMap(rows.first);
  }

  Future<List<ReviewLog>> logsFor(int cardId) async {
    final db = await database;
    final rows = await db.query(
      'review_logs',
      where: 'card_id = ?',
      whereArgs: [cardId],
      orderBy: 'reviewed_at ASC',
    );
    return rows.map(ReviewLog.fromMap).toList();
  }

  /// Loads every card's logs in a few chunked queries (avoids N+1).
  Future<void> attachLogs(List<VocabCard> cards) async {
    if (cards.isEmpty) return;
    final byId = <int, VocabCard>{
      for (final card in cards)
        if (card.id != null) card.id!: card,
    };
    if (byId.isEmpty) return;
    for (final card in byId.values) {
      card.logs = [];
    }
    final db = await database;
    // SQLite before 3.32 (Android 11 and older) allows 999 variables a query.
    for (final chunk in byId.keys.slices(500)) {
      final placeholders = List.filled(chunk.length, '?').join(',');
      final rows = await db.rawQuery(
        'SELECT * FROM review_logs WHERE card_id IN ($placeholders) '
        'ORDER BY reviewed_at ASC',
        chunk,
      );
      for (final row in rows) {
        final log = ReviewLog.fromMap(row);
        byId[log.cardId]?.logs.add(log);
      }
    }
  }

  Future<int> insertCard(VocabCard card) async {
    card.refreshSearchIndexes();
    final db = await database;
    final id = await db.insert('cards', card.toMap());
    card.id = id;
    _noteStatsChanged();
    return id;
  }

  Future<void> updateCard(VocabCard card) async {
    card.refreshSearchIndexes();
    final db = await database;
    await db.update(
      'cards',
      card.toMap()..remove('id'),
      where: 'id = ?',
      whereArgs: [card.id],
    );
    _noteStatsChanged();
  }

  /// Persist FSRS / diagnosis fields only — skips rebuilding search indexes.
  Future<void> updateSchedule(VocabCard card) async {
    await _updateSchedule(await database, card);
    _noteStatsChanged();
  }

  static Future<void> _updateSchedule(DatabaseExecutor db, VocabCard card) =>
      db.update(
        'cards',
        card.scheduleMap(),
        where: 'id = ?',
        whereArgs: [card.id],
      );

  /// Store one answer: the log row and the new schedule, or neither.
  Future<void> recordReview(VocabCard card, ReviewLog log) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.insert('review_logs', log.toMap());
      await _updateSchedule(txn, card);
    });
    _noteStatsChanged();
  }

  /// Rewrite the search / grouping columns of every card. Returns the count.
  Future<int> rebuildSearchIndexes() async {
    final cards = await allCards();
    final db = await database;
    final batch = db.batch();
    for (final card in cards) {
      _batchUpdate(batch, card);
    }
    await batch.commit(noResult: true);
    _noteStatsChanged();
    return cards.length;
  }

  static void _batchUpdate(Batch batch, VocabCard card) {
    card.refreshSearchIndexes();
    batch.update(
      'cards',
      card.toMap()..remove('id'),
      where: 'id = ?',
      whereArgs: [card.id],
    );
  }

  Future<void> deleteAll() async {
    final db = await database;
    await db.transaction(_deleteAll);
    _noteStatsChanged();
  }

  static Future<void> _deleteAll(Transaction txn) async {
    await txn.delete('review_logs');
    await txn.delete('cards');
  }

  /// Wipe the deck and rebuild from a progress backup (cards + every review).
  Future<ProgressBackupRestoreSummary> restoreProgressBackup(
    ProgressBackupDocument document, {
    SettingsStore? settings,
    bool restoreSettings = false,
  }) async {
    final cards = [
      for (final entry in document.cards)
        if (entry.expression.trim().isNotEmpty)
          entry.toVocabCard()..refreshSearchIndexes(),
    ];
    var reviewCount = 0;
    final db = await database;
    // One transaction: a failure part-way must leave the old deck in place.
    await db.transaction((txn) async {
      await _deleteAll(txn);
      final cardBatch = txn.batch();
      for (final card in cards) {
        cardBatch.insert('cards', card.toMap());
      }
      final ids = await cardBatch.commit();
      final logBatch = txn.batch();
      for (final (i, card) in cards.indexed) {
        card.id = ids[i] as int;
        for (final log in card.logs) {
          log.cardId = card.id;
          logBatch.insert('review_logs', log.toMap());
          reviewCount += 1;
        }
      }
      await logBatch.commit(noResult: true);
    });
    _noteStatsChanged();

    var didRestoreSettings = false;
    if (restoreSettings && document.settings != null && settings != null) {
      await settings.replaceWith(document.settings!);
      didRestoreSettings = true;
    }

    return ProgressBackupRestoreSummary(
      cardCount: cards.length,
      reviewCount: reviewCount,
      restoredSettings: didRestoreSettings,
    );
  }

  Future<int> insertLog(ReviewLog log) async {
    final db = await database;
    final id = await db.insert('review_logs', log.toMap());
    log.id = id;
    _noteStatsChanged();
    return id;
  }

  Future<Set<String>> dedupeKeys() async {
    final cards = await allCards();
    final keys = <String>{};
    for (final card in cards) {
      keys.addAll(card.dedupeLookupKeys);
    }
    return keys;
  }

  Future<ImportSummary> commitImport(
    List<ImportedCard> cards, {
    DuplicateStrategy strategy = DuplicateStrategy.updateContent,
  }) async {
    final summary = ImportSummary();
    final existing = await allCards();
    final byKey = <String, VocabCard>{};
    void indexCard(VocabCard card) {
      for (final key in card.dedupeLookupKeys) {
        byKey.putIfAbsent(key, () => card);
      }
    }

    for (final card in existing) {
      indexCard(card);
    }

    // Collected here and written once below, so an import is all or nothing.
    final inserts = <VocabCard>[];
    final updates = <VocabCard>{};

    for (final imported in cards) {
      if (!imported.isValid) {
        summary.skippedInvalid += 1;
        continue;
      }
      final key = imported.dedupeKey;
      final existingCard = byKey[key];
      if (existingCard != null) {
        switch (strategy) {
          case DuplicateStrategy.skip:
            summary.skippedDuplicates += 1;
          case DuplicateStrategy.updateContent:
            final data = _toData(existingCard);
            final oldKeys = existingCard.dedupeLookupKeys.toSet();
            if (imported.applyContent(data)) {
              _applyData(existingCard, data);
              // A card new in this same file has no id; its insert is pending.
              if (existingCard.id != null) updates.add(existingCard);
              // Refresh indexes in case expression / tags changed.
              for (final old in oldKeys) {
                if (byKey[old] == existingCard) byKey.remove(old);
              }
              indexCard(existingCard);
              summary.updated += 1;
            } else {
              summary.unchanged += 1;
            }
          case DuplicateStrategy.insertAnyway:
            final neu = imported.makeCard();
            final card = _fromData(neu);
            inserts.add(card);
            indexCard(card);
            summary.inserted += 1;
        }
        continue;
      }
      final neu = imported.makeCard();
      final card = _fromData(neu);
      inserts.add(card);
      indexCard(card);
      summary.inserted += 1;
    }

    final db = await database;
    final batch = db.batch();
    for (final card in inserts) {
      card.refreshSearchIndexes();
      batch.insert('cards', card.toMap());
    }
    for (final card in updates) {
      _batchUpdate(batch, card);
    }
    await batch.commit(noResult: true);
    _noteStatsChanged();
    return summary;
  }

  VocabCardData _toData(VocabCard c) => VocabCardData(
    expression: c.expression,
    reading: c.reading,
    furiganaMarkup: c.furiganaMarkup,
    meaning: c.meaning,
    exampleJapanese: c.exampleJapanese,
    exampleMarkup: c.exampleMarkup,
    exampleMeaning: c.exampleMeaning,
    partOfSpeech: c.partOfSpeech,
    tags: List.of(c.tags),
    note: c.note,
    due: c.due,
    groupingIndex: c.groupingIndex,
  );

  void _applyData(VocabCard c, VocabCardData d) {
    c.expression = d.expression;
    c.reading = d.reading;
    c.furiganaMarkup = d.furiganaMarkup;
    c.meaning = d.meaning;
    c.exampleJapanese = d.exampleJapanese;
    c.exampleMarkup = d.exampleMarkup;
    c.exampleMeaning = d.exampleMeaning;
    c.partOfSpeech = d.partOfSpeech;
    c.tags = List.of(d.tags);
    c.note = d.note;
  }

  VocabCard _fromData(VocabCardData d) => VocabCard(
    expression: d.expression,
    reading: d.reading,
    furiganaMarkup: d.furiganaMarkup,
    meaning: d.meaning,
    exampleJapanese: d.exampleJapanese,
    exampleMarkup: d.exampleMarkup,
    exampleMeaning: d.exampleMeaning,
    partOfSpeech: d.partOfSpeech,
    tags: List.of(d.tags),
    note: d.note,
    due: d.due,
  );

  // --- Study / deck queries ---

  /// SQL fragment + args for a study/deck tag filter.
  (String sql, List<Object?> args) _tagClause(
    String tag, {
    String prefix = 'AND',
  }) {
    final trimmed = tag.trim();
    if (trimmed.isEmpty) return ('', const []);
    if (CardLeech.isFilter(trimmed)) {
      return ('$prefix is_difficult = 1', const []);
    }
    final needle = '\u0001${VocabTags.canonical(trimmed)}\u0001';
    return ('$prefix grouping_index LIKE ?', ['%$needle%']);
  }

  bool matchesTag(VocabCard card, String tag) {
    final trimmed = tag.trim();
    if (trimmed.isEmpty) return true;
    if (CardLeech.isFilter(trimmed)) return card.isDifficult;
    final needle = '\u0001${VocabTags.canonical(trimmed)}\u0001';
    if (card.groupingIndex.contains(needle)) return true;
    final key = VocabTags.identity(trimmed);
    return card.groupingTags.any((g) => VocabTags.identity(g) == key);
  }

  /// Columns the queue needs in order to schedule and label a card.
  ///
  /// `note`, furigana, examples, and `search_blob` stay out of this read.
  /// Call [attachStudyFaces] for the cards actually on screen.
  static const _studyQueueColumns =
      'id, expression, reading, meaning, '
      'part_of_speech, tags_json, grouping_index, kana_order, created_at, '
      'deck_order, state_raw, step, stability, difficulty, due, last_review, '
      'introduced_at, reps, lapses, diagnosis_raw, is_difficult';

  Future<List<VocabCard>> fetchStudyQueue({
    required String tag,
    required DateTime now,
    required int newLimit,
  }) async {
    final db = await database;
    final dueIso = now.toIso8601String();
    final tagFilter = _tagClause(tag);
    final dueRows = await db.rawQuery(
      'SELECT $_studyQueueColumns FROM cards '
      'WHERE last_review IS NOT NULL AND due <= ? ${tagFilter.$1} '
      'ORDER BY due ASC',
      [dueIso, ...tagFilter.$2],
    );
    final due = dueRows.map(VocabCard.fromMap).toList();
    if (newLimit <= 0) return due;
    final freshRows = await db.rawQuery(
      'SELECT $_studyQueueColumns FROM cards '
      'WHERE last_review IS NULL ${tagFilter.$1} '
      'ORDER BY deck_order ASC LIMIT ?',
      [...tagFilter.$2, newLimit],
    );
    return [...due, ...freshRows.map(VocabCard.fromMap)];
  }

  /// Fills furigana, examples, and note for the cards about to be shown.
  ///
  /// A missing id means that card was deleted after the queue was read; its
  /// face stays blank. A failed query throws and leaves the caller to retry.
  Future<void> attachStudyFaces(List<VocabCard> cards) async {
    final byId = <int, VocabCard>{};
    for (final card in cards) {
      final id = card.id;
      if (id != null) byId[id] = card;
    }
    if (byId.isEmpty) return;
    final db = await database;
    for (final chunk in byId.keys.slices(500)) {
      final placeholders = List.filled(chunk.length, '?').join(',');
      final rows = await db.rawQuery(
        'SELECT id, furigana_markup, example_japanese, example_markup, '
        'example_meaning, note FROM cards WHERE id IN ($placeholders)',
        chunk,
      );
      for (final row in rows) {
        final id = row['id'] as int?;
        if (id == null) continue;
        final card = byId[id];
        if (card == null) continue;
        card.furiganaMarkup = row['furigana_markup'] as String? ?? '';
        card.exampleJapanese = row['example_japanese'] as String? ?? '';
        card.exampleMarkup = row['example_markup'] as String? ?? '';
        card.exampleMeaning = row['example_meaning'] as String? ?? '';
        card.note = row['note'] as String? ?? '';
      }
    }
  }

  Future<int> dueCount({
    required String studyTag,
    required DateTime now,
  }) async {
    final db = await database;
    final dueIso = now.toIso8601String();
    final tag = studyTag.trim();
    if (tag.isNotEmpty && !CardLeech.isFilter(tag)) {
      final members = await count(
        where: 'grouping_index LIKE ?',
        whereArgs: ['%\u0001${VocabTags.canonical(tag)}\u0001%'],
      );
      if (members == 0) {
        final all = await db.rawQuery(
          'SELECT COUNT(*) AS c FROM cards '
          'WHERE last_review IS NOT NULL AND due <= ?',
          [dueIso],
        );
        return Sqflite.firstIntValue(all) ?? 0;
      }
    }
    final tagFilter = _tagClause(tag);
    final rows = await db.rawQuery(
      'SELECT COUNT(*) AS c FROM cards '
      'WHERE last_review IS NOT NULL AND due <= ? ${tagFilter.$1}',
      [dueIso, ...tagFilter.$2],
    );
    return Sqflite.firstIntValue(rows) ?? 0;
  }

  Future<int> introducedToday(DateTime now) async {
    final start = DateTime(now.year, now.month, now.day);
    final end = DateTime(now.year, now.month, now.day + 1);
    final db = await database;
    final rows = await db.rawQuery(
      'SELECT COUNT(*) AS c FROM cards '
      'WHERE introduced_at IS NOT NULL '
      'AND introduced_at >= ? AND introduced_at < ?',
      [start.toIso8601String(), end.toIso8601String()],
    );
    return Sqflite.firstIntValue(rows) ?? 0;
  }

  /// Ratings given since midnight, for one study tag or the whole deck.
  Future<int> reviewedToday({required String tag, required DateTime now}) async {
    final db = await database;
    final filter = _tagClause(tag, prefix: 'WHERE');
    final rows = await db.rawQuery(
      'SELECT COUNT(*) AS c FROM review_logs '
      'WHERE reviewed_at >= ? AND reviewed_at < ?'
      '${filter.$1.isEmpty ? '' : ' AND card_id IN (SELECT id FROM cards ${filter.$1})'}',
      [
        DateTime(now.year, now.month, now.day).toIso8601String(),
        DateTime(now.year, now.month, now.day + 1).toIso8601String(),
        ...filter.$2,
      ],
    );
    return Sqflite.firstIntValue(rows) ?? 0;
  }

  Future<DateTime?> nextDueDate({
    required String tag,
    required DateTime now,
  }) async {
    final db = await database;
    final tagFilter = _tagClause(tag);
    final rows = await db.rawQuery(
      'SELECT due FROM cards '
      'WHERE last_review IS NOT NULL AND due > ? ${tagFilter.$1} '
      'ORDER BY due ASC LIMIT 1',
      [now.toIso8601String(), ...tagFilter.$2],
    );
    if (rows.isEmpty) return null;
    return DateTime.tryParse(rows.first['due'] as String? ?? '');
  }

  /// Turn one card, or every card, back into a new card and drop its logs.
  Future<void> resetSchedules({int? cardId}) async {
    final db = await database;
    final args = cardId == null ? null : [cardId];
    await db.transaction((txn) async {
      await txn.delete(
        'review_logs',
        where: cardId == null ? null : 'card_id = ?',
        whereArgs: args,
      );
      await txn.update(
        'cards',
        VocabCard(expression: '').scheduleMap(),
        where: cardId == null ? null : 'id = ?',
        whereArgs: args,
      );
    });
    _noteStatsChanged();
  }

  /// Scheduling and tag columns. Notes and furigana stay out of this read.
  static const _statsCardColumns = [
    'part_of_speech',
    'tags_json',
    'state_raw',
    'due',
    'last_review',
    'introduced_at',
    'is_difficult',
  ];

  /// Stored statistics for [dailyNew]. A fresh read runs when the store is
  /// empty, [refresh] is set, or a card write has marked the store stale.
  ///
  /// A failed read throws and leaves the previous store in place.
  Future<LibraryStats> computeStats({
    required int dailyNew,
    bool refresh = false,
  }) {
    final cached = _statsCache;
    if (!refresh && cached?.dailyNew == dailyNew && hasFreshStats) {
      return Future.value(cached);
    }
    if (_statsInFlight != null &&
        _statsInFlightEpoch == _statsEpoch &&
        _statsInFlightDaily == dailyNew) {
      return _statsInFlight!;
    }
    final generation = _statsEpoch;
    final future = _readStats(dailyNew);
    _statsInFlight = future;
    _statsInFlightEpoch = generation;
    _statsInFlightDaily = dailyNew;
    return future.then(
      (stats) {
        if (generation == _statsEpoch) {
          _statsCache = stats;
          _statsCacheEpoch = generation;
        }
        if (identical(_statsInFlight, future)) _statsInFlight = null;
        return stats;
      },
      onError: (Object error, StackTrace stack) {
        if (identical(_statsInFlight, future)) _statsInFlight = null;
        Error.throwWithStackTrace(error, stack);
      },
    );
  }

  /// Card or review data changed. Keep the stored numbers on screen and
  /// replace them once a coalesced reread succeeds.
  void _noteStatsChanged() {
    _statsEpoch++;
    _statsRefreshTimer?.cancel();
    final daily = _statsCache?.dailyNew;
    if (daily == null) return;
    _statsRefreshTimer = Timer(const Duration(milliseconds: 350), () {
      unawaited(
        computeStats(dailyNew: daily, refresh: true).then<void>(
          (_) {},
          onError: (Object error, StackTrace stack) {
            FlutterError.reportError(
              FlutterErrorDetails(
                exception: error,
                stack: stack,
                library: 'card repository',
                context: ErrorDescription('refreshing stored library stats'),
              ),
            );
          },
        ),
      );
    });
  }

  Future<LibraryStats> _readStats(int dailyNew) async {
    final db = await database;
    final cardRows = await db.query('cards', columns: _statsCardColumns);
    final logRows = await db.query(
      'review_logs',
      columns: ['rating_raw', 'reviewed_at'],
    );
    final cards = cardRows.map(VocabCard.fromMap).toList();
    final now = DateTime.now();
    final start = DateTime(now.year, now.month, now.day);
    final end = DateTime(now.year, now.month, now.day + 1);
    // The counts change at midnight, or earlier when the next card falls due.
    var validUntil = end;

    var learning = 0, review = 0, reviewDue = 0, unseen = 0, newToday = 0;
    var logCount = 0, difficult = 0, difficultDue = 0;
    final tagCounts = <String, int>{};
    final forecast = List<int>.filled(14, 0);
    final activity = List<int>.filled(14, 0);
    var correct = 0, totalRated = 0;

    for (final card in cards) {
      if (card.isNew) {
        unseen++;
      } else if (card.state == FSRSState.review) {
        review++;
        if (!card.due.isAfter(now)) reviewDue++;
      } else {
        learning++;
      }
      if (card.introducedAt != null &&
          !card.introducedAt!.isBefore(start) &&
          card.introducedAt!.isBefore(end)) {
        newToday++;
      }
      if (card.isDifficult) {
        difficult++;
        if (!card.due.isAfter(now)) difficultDue++;
      }
      // Count each display tag once per card, keyed by identity (matches Vocab).
      final seen = <String>{};
      for (final name in card.displayTags) {
        final key = VocabTags.identity(name);
        if (!seen.add(key)) continue;
        tagCounts[key] = (tagCounts[key] ?? 0) + 1;
      }
      if (!card.isNew) {
        // Overdue cards are still waiting, so they count as today.
        final days = max(0, _dayOffset(card.due, now));
        if (days < 14) forecast[days]++;
        if (card.due.isAfter(now) && card.due.isBefore(validUntil)) {
          validUntil = card.due;
        }
      }
    }

    for (final row in logRows) {
      final log = ReviewLog.fromMap(row);
      logCount++;
      totalRated++;
      if (log.wasCorrect) correct++;
      final idx = 13 + _dayOffset(log.reviewedAt, now);
      if (idx >= 0 && idx < 14) activity[idx]++;
    }

    return LibraryStats(
      total: cards.length,
      learningCount: learning,
      reviewCount: review,
      reviewDueCount: reviewDue,
      unseenCount: unseen,
      newToday: newToday,
      logCount: logCount,
      difficultCount: difficult,
      difficultDueCount: difficultDue,
      tagCounts: tagCounts,
      forecast: forecast,
      activity: activity,
      retention: totalRated == 0 ? 0 : correct / totalRated,
      dailyNew: dailyNew,
      validUntil: validUntil,
    );
  }

  /// Calendar days from [today] to [date]; yesterday is -1.
  static int _dayOffset(DateTime date, DateTime today) {
    final local = date.toLocal();
    return DateTime.utc(local.year, local.month, local.day)
        .difference(DateTime.utc(today.year, today.month, today.day))
        .inDays;
  }
}

class LibraryStats {
  LibraryStats({
    required this.total,
    required this.learningCount,
    required this.reviewCount,
    required this.reviewDueCount,
    required this.unseenCount,
    required this.newToday,
    required this.logCount,
    required this.difficultCount,
    required this.difficultDueCount,
    required this.tagCounts,
    required this.forecast,
    required this.activity,
    required this.retention,
    required this.dailyNew,
    required this.validUntil,
  });

  final int total;
  final int learningCount;
  final int reviewCount;
  final int reviewDueCount;
  final int unseenCount;
  final int newToday;
  final int logCount;
  final int difficultCount;
  final int difficultDueCount;
  final Map<String, int> tagCounts;
  final List<int> forecast;
  final List<int> activity;
  final double retention;
  final int dailyNew;

  /// When time alone makes these numbers wrong.
  final DateTime validUntil;
}
