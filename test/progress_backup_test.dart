import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:vocab/fsrs/fsrs.dart';
import 'package:vocab/fsrs/settings_store.dart';
import 'package:vocab/import_export/progress_backup.dart';
import 'package:vocab/models/vocab_card.dart';

void main() {
  test('progress backup round-trips cards, reviews, and settings', () {
    final card = VocabCard(
      expression: '食べ物',
      reading: 'たべもの',
      meaning: '食物',
      partOfSpeech: '名詞',
      tags: const ['N5'],
      state: FSRSState.review,
      step: null,
      stability: 12.5,
      difficulty: 4.2,
      due: DateTime.utc(2026, 1, 10, 8),
      lastReview: DateTime.utc(2026, 1, 1, 8),
      introducedAt: DateTime.utc(2025, 12, 20, 8),
      reps: 3,
      lapses: 1,
      diagnosisRaw: 'stuck',
      isDifficult: true,
    );
    card.logs = [
      ReviewLog(
        rating: Rating.good,
        reviewedAt: DateTime.utc(2025, 12, 20, 8),
        elapsedDays: 0,
        scheduledInterval: 600,
        retrievabilityBefore: 0,
        stateAfter: FSRSState.learning,
        stabilityAfter: 2.3,
        difficultyAfter: 5.0,
      ),
      ReviewLog(
        rating: Rating.again,
        reviewedAt: DateTime.utc(2026, 1, 1, 8),
        elapsedDays: 12,
        scheduledInterval: 600,
        retrievabilityBefore: 0.55,
        stabilityBefore: 10,
        stateAfter: FSRSState.relearning,
        stabilityAfter: 3.1,
        difficultyAfter: 6.2,
      ),
    ];

    final settings = SettingsSnapshot(
      desiredRetention: 0.85,
      newCardsPerDay: 15,
      parameters: List<double>.from(FSRSScheduler.defaultParameters),
    );

    final bytes = ProgressBackup.make(cards: [card], settings: settings);
    expect(ProgressBackup.looksLikeBackup(bytes), isTrue);

    final doc = ProgressBackup.decode(bytes);
    expect(doc.format, ProgressBackup.formatName);
    expect(doc.version, 1);
    expect(doc.cards, hasLength(1));
    expect(doc.settings?.desiredRetention, 0.85);
    expect(doc.settings?.newCardsPerDay, 15);

    final restored = doc.cards.first.toVocabCard();
    expect(restored.expression, '食べ物');
    expect(restored.displayReading, 'たべもの');
    expect(restored.state, FSRSState.review);
    expect(restored.stability, 12.5);
    expect(restored.isDifficult, isTrue);
    expect(restored.logs, hasLength(2));
    expect(restored.logs.first.rating, Rating.good);
    expect(restored.logs.last.rating, Rating.again);
    expect(restored.logs.last.stateAfter, FSRSState.relearning);

    final map = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
    expect(map['format'], 'vocab-progress-backup');
    expect(map['cards'], isA<List>());
  });

  test('rejects non-backup JSON', () {
    final bytes = utf8.encode('[{"expression":"食べる"}]');
    expect(ProgressBackup.looksLikeBackup(bytes), isFalse);
    expect(
      () => ProgressBackup.decode(bytes),
      throwsA(isA<ProgressBackupException>()),
    );
  });
}
