// Decides which cards are 難字 from the review log. The rules come from the
// FSRSDiagnostics project: calibration against the model's own prediction,
// not a raw lapse count. The result is only stored for display and filtering.
// It is never fed back into the scheduler.

import 'dart:math' as math;

import 'package:vocab/fsrs/fsrs.dart';
import 'package:vocab/models/vocab_tags.dart';

/// The deck and study filter for cards the diagnosis says need attention.
abstract final class CardLeech {
  static const filterName = '難字';

  static bool isFilter(String tag) =>
      VocabTags.identity(tag) == VocabTags.identity(filterName);
}

// --- Verdict ---

enum CardVerdict {
  /// Not enough evidence to decide.
  insufficientData,

  /// Behaving as the model expects.
  ok,

  /// Failures happened when recall was already unlikely, after a long break.
  overdue,

  /// Failed across several study days in a row.
  stuck,

  /// Many study days, and the card has never survived a short interval.
  neverAcquired,

  /// Difficulty is saturated and each study day buys almost no stability.
  plateau,

  /// It used to stick, and recent reviews are worse than the model expects.
  regressed,

  /// Almost every pass is Hard, without a lapse.
  marginal;

  /// Cards the study and deck screens treat as 難字.
  bool get needsAttention => switch (this) {
        CardVerdict.stuck ||
        CardVerdict.neverAcquired ||
        CardVerdict.plateau ||
        CardVerdict.regressed =>
          true,
        CardVerdict.insufficientData ||
        CardVerdict.ok ||
        CardVerdict.overdue ||
        CardVerdict.marginal =>
          false,
      };

  String get label => switch (this) {
        CardVerdict.insufficientData => '資料不足',
        CardVerdict.ok => '正常',
        CardVerdict.overdue => '逾期造成',
        CardVerdict.stuck => '連續失敗',
        CardVerdict.neverAcquired => '從未學會',
        CardVerdict.plateau => '卡在低原',
        CardVerdict.regressed => '近期退步',
        CardVerdict.marginal => '勉強記得',
      };

  String get advice => switch (this) {
        CardVerdict.insufficientData => '複習次數還太少，再觀察幾天。',
        CardVerdict.ok => '不用處理。',
        CardVerdict.overdue => '失敗是因為複習中斷太久，不是這張卡片的問題。',
        CardVerdict.stuck => '已經連續跨日失敗。建議重寫這張卡，繼續排程只是重複同一題。',
        CardVerdict.neverAcquired =>
          '內容可能太多、提示不唯一，或和其他卡片混淆。可以拆開或改寫問法。',
        CardVerdict.plateau => '難度已經被推到上限。補一個提示，或拆成更小的單位。',
        CardVerdict.regressed => '以前記得很牢。看看最近有沒有加入很像的卡片。',
        CardVerdict.marginal => '答得出來但不穩固。先不用特別處理。',
      };
}

class CardVerdictThresholds {
  CardVerdictThresholds({
    this.window = 20,
    this.minVariance = 1.0,
    this.zCritical = -1.64,
    this.minLongTermReviews = 2,
    this.minStudyDays = 3,
    this.consecutiveAgain = 3,
    this.overdueMeanRetrievability = 0.75,
    this.minFailuresForOverdue = 2,
    this.neverAcquiredStudyDays = 6,
    this.neverAcquiredInterval = 7,
    this.plateauEfficiency = 1.5,
    this.plateauDifficulty = 9.0,
    this.regressedInterval = 21,
    this.marginalHardRate = 0.6,
    this.marginalMinReviews = 8,
  });

  int window;
  double minVariance;
  double zCritical;
  int minLongTermReviews;
  int minStudyDays;
  int consecutiveAgain;
  double overdueMeanRetrievability;
  int minFailuresForOverdue;
  int neverAcquiredStudyDays;
  int neverAcquiredInterval;
  double plateauEfficiency;
  double plateauDifficulty;
  int regressedInterval;
  double marginalHardRate;
  int marginalMinReviews;

  static final CardVerdictThresholds defaults = CardVerdictThresholds();
}

class CardVerdictReport {
  const CardVerdictReport({
    required this.verdict,
    required this.calibrationZ,
    required this.expectedRecalls,
    required this.observedRecalls,
    required this.efficiency,
    required this.meanRetrievabilityAtFailure,
    required this.hardRate,
    required this.sampleSize,
    required this.trailingLongTermAgain,
  });

  final CardVerdict verdict;
  final double? calibrationZ;
  final double expectedRecalls;
  final int observedRecalls;
  final double efficiency;
  final double? meanRetrievabilityAtFailure;
  final double hardRate;
  final int sampleSize;
  final int trailingLongTermAgain;

  bool get needsAttention => verdict.needsAttention;
}

// --- Study day ---

/// Maps a timestamp onto a study-day number. Reviews before 4:00 belong to the previous day.
class StudyDayCalendar {
  StudyDayCalendar({
    this.cutoffHour = 4,
    int Function(DateTime date)? offsetSecondsFromUtc,
  }) : _offsetSecondsFromUtc = offsetSecondsFromUtc ?? _localOffsetSeconds;

  /// Seconds east of UTC at [date], matching `TimeZone.secondsFromGMT(for:)` when local.
  final int Function(DateTime date) _offsetSecondsFromUtc;

  int cutoffHour;

  static int _localOffsetSeconds(DateTime date) {
    return DateTime.fromMillisecondsSinceEpoch(
      date.toUtc().millisecondsSinceEpoch,
    ).timeZoneOffset.inSeconds;
  }

  int studyDay(DateTime date) {
    final epochSeconds = date.toUtc().millisecondsSinceEpoch / 1000.0;
    final offset = _offsetSecondsFromUtc(date).toDouble();
    final shifted = epochSeconds + offset - cutoffHour * 3600.0;
    return (shifted / 86400).floor();
  }
}

/// One review row used as input to [CardDiagnoser].
class DiagnosisReviewLog {
  const DiagnosisReviewLog({
    required this.reviewedAt,
    required this.rating,
    required this.retrievabilityBefore,
  });

  final DateTime reviewedAt;
  final Rating rating;
  final double retrievabilityBefore;
}

/// Card scheduling state and history for diagnosis, without tying to [VocabCard].
class DiagnosisCardInput {
  const DiagnosisCardInput({
    required this.logs,
    this.stability = 0,
    this.difficulty = 0,
  });

  final List<DiagnosisReviewLog> logs;
  final double stability;
  final double difficulty;
}

// --- Replay (private) ---

class _DiagnosisReview {
  const _DiagnosisReview({
    required this.reviewedAt,
    required this.rating,
    required this.retrievability,
  });

  final DateTime reviewedAt;
  final Rating rating;
  final double? retrievability;
}

class _AnalyzedReview {
  const _AnalyzedReview({
    required this.review,
    required this.studyDay,
    required this.elapsedDays,
    required this.retrievability,
  });

  final _DiagnosisReview review;
  final int studyDay;
  final int elapsedDays;
  final double? retrievability;

  bool get isLongTerm => elapsedDays >= 1;
  bool get isRecall => review.rating.isRecall;
  bool get isCalibratable => isLongTerm && retrievability != null;
}

class _CardReviewStats {
  int repsLongTerm = 0;
  int distinctStudyDays = 0;
  int longestPassedInterval = 0;
}

abstract final class _ReviewReplay {
  static List<_AnalyzedReview> analyze(
    List<_DiagnosisReview> reviews,
    StudyDayCalendar calendar,
  ) {
    final sorted = [...reviews]..sort((a, b) => a.reviewedAt.compareTo(b.reviewedAt));
    final result = <_AnalyzedReview>[];
    int? previousDay;
    var hasPrevious = false;

    for (final review in sorted) {
      final day = calendar.studyDay(review.reviewedAt);
      final elapsedDays = previousDay != null ? day - previousDay : 0;
      final predicted = hasPrevious ? review.retrievability : null;
      result.add(
        _AnalyzedReview(
          review: review,
          studyDay: day,
          elapsedDays: math.max(0, elapsedDays),
          retrievability: predicted,
        ),
      );
      previousDay = day;
      hasPrevious = true;
    }
    return result;
  }

  static _CardReviewStats stats(List<_AnalyzedReview> analyzed) {
    final stats = _CardReviewStats();
    int? previousDay;
    for (final review in analyzed) {
      if (review.studyDay != previousDay) {
        stats.distinctStudyDays += 1;
        previousDay = review.studyDay;
      }
      if (review.elapsedDays < 1) continue;
      stats.repsLongTerm += 1;
      if (review.isRecall) {
        stats.longestPassedInterval = math.max(
          stats.longestPassedInterval,
          review.elapsedDays,
        );
      }
    }
    return stats;
  }
}

// --- Diagnosis ---

abstract final class CardDiagnoser {
  static CardVerdictReport report(
    DiagnosisCardInput card, {
    CardVerdictThresholds? thresholds,
    StudyDayCalendar? calendar,
  }) {
    final t = thresholds ?? CardVerdictThresholds.defaults;
    final cal = calendar ?? StudyDayCalendar();
    final reviews = [
      for (final log in card.logs)
        _DiagnosisReview(
          reviewedAt: log.reviewedAt,
          rating: log.rating,
          retrievability: log.retrievabilityBefore > 0 ? log.retrievabilityBefore : null,
        ),
    ];
    final analyzed = _ReviewReplay.analyze(reviews, cal);
    return _diagnose(
      stability: card.stability,
      difficulty: card.difficulty,
      stats: _ReviewReplay.stats(analyzed),
      analyzed: analyzed,
      thresholds: t,
    );
  }

  static CardVerdictReport _diagnose({
    required double stability,
    required double difficulty,
    required _CardReviewStats stats,
    required List<_AnalyzedReview> analyzed,
    required CardVerdictThresholds thresholds,
  }) {
    final t = thresholds;
    final longTerm = analyzed.where((r) => r.isCalibratable).toList();
    final windowStart = longTerm.length > t.window ? longTerm.length - t.window : 0;
    final recent = longTerm.sublist(windowStart);

    var expected = 0.0;
    var variance = 0.0;
    var observed = 0;
    var hardCount = 0;
    final failureRs = <double>[];

    for (final review in recent) {
      final r = review.retrievability;
      if (r == null) continue;
      expected += r;
      variance += r * (1.0 - r);
      if (review.isRecall) {
        observed += 1;
        if (review.review.rating == Rating.hard) hardCount += 1;
      } else {
        failureRs.add(r);
      }
    }

    final double? z = variance >= t.minVariance
        ? (observed - expected) / math.sqrt(variance)
        : null;
    final meanRAtFailure = failureRs.isEmpty
        ? null
        : failureRs.reduce((a, b) => a + b) / failureRs.length;
    final hardRate = recent.isEmpty ? 0.0 : hardCount / recent.length;
    final efficiency = stability / math.max(stats.distinctStudyDays, 1);

    var trailingAgain = 0;
    for (final review in longTerm.reversed) {
      if (review.isRecall) break;
      trailingAgain += 1;
    }

    CardVerdictReport buildReport(CardVerdict verdict) => CardVerdictReport(
          verdict: verdict,
          calibrationZ: z,
          expectedRecalls: expected,
          observedRecalls: observed,
          efficiency: efficiency,
          meanRetrievabilityAtFailure: meanRAtFailure,
          hardRate: hardRate,
          sampleSize: recent.length,
          trailingLongTermAgain: trailingAgain,
        );

    if (trailingAgain >= t.consecutiveAgain) {
      return buildReport(CardVerdict.stuck);
    }
    if (stats.repsLongTerm < t.minLongTermReviews ||
        stats.distinctStudyDays < t.minStudyDays) {
      return buildReport(CardVerdict.insufficientData);
    }
    if (meanRAtFailure != null &&
        failureRs.length >= t.minFailuresForOverdue &&
        meanRAtFailure < t.overdueMeanRetrievability) {
      return buildReport(CardVerdict.overdue);
    }
    if (stats.distinctStudyDays >= t.neverAcquiredStudyDays &&
        stats.longestPassedInterval < t.neverAcquiredInterval) {
      return buildReport(CardVerdict.neverAcquired);
    }
    if (efficiency < t.plateauEfficiency && difficulty >= t.plateauDifficulty) {
      return buildReport(CardVerdict.plateau);
    }
    if (z != null &&
        z < t.zCritical &&
        stats.longestPassedInterval >= t.regressedInterval) {
      return buildReport(CardVerdict.regressed);
    }
    if (hardRate > t.marginalHardRate && recent.length >= t.marginalMinReviews) {
      return buildReport(CardVerdict.marginal);
    }
    return buildReport(CardVerdict.ok);
  }
}