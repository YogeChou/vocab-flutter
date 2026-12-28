// A faithful Dart port of FSRS-6 (Free Spaced Repetition Scheduler),
// matching the reference implementation in py-fsrs
// (https://github.com/open-spaced-repetition/py-fsrs).
//
// FSRS-6 uses 21 trainable parameters (w0...w20) and models memory with the
// DSR model: Difficulty, Stability, Retrievability.
//
//   * Stability (S)      - the number of days until recall probability drops to 90%.
//   * Difficulty (D)     - how hard it is to raise this card's stability, in [1, 10].
//   * Retrievability (R) - the predicted probability of recall right now.
//
// No Flutter UI dependency — suitable for unit tests on its own.

import 'dart:math';

// --- Rating ---

/// The grade the user gives a card after seeing the answer.
enum Rating {
  again(1), // 忘記了
  hard(2), // 想起來了，但很吃力
  good(3), // 正常想起來
  easy(4); // 太簡單了

  const Rating(this.value);

  final int value;

  static Rating? fromValue(int value) {
    return switch (value) {
      1 => Rating.again,
      2 => Rating.hard,
      3 => Rating.good,
      4 => Rating.easy,
      _ => null,
    };
  }

  /// Hard still counts as a successful recall. Only Again is a lapse.
  bool get isRecall => this != Rating.again;

  /// Button label shown in the UI.
  String get label => switch (this) {
        Rating.again => '忘記',
        Rating.hard => '困難',
        Rating.good => '普通',
        Rating.easy => '簡單',
      };

  String get systemImage => switch (this) {
        Rating.again => 'arrow.counterclockwise',
        Rating.hard => 'tortoise',
        Rating.good => 'checkmark',
        Rating.easy => 'hare',
      };

  static const List<Rating> valuesOrdered = [
    Rating.again,
    Rating.hard,
    Rating.good,
    Rating.easy,
  ];
}

// --- Card state ---

/// Which phase of the FSRS state machine a card is in.
enum FSRSState {
  learning(0), // 新卡，正在走 learning steps
  review(1), // 已畢業，以天為單位排程
  relearning(2); // 複習時忘記了，正在走 relearning steps

  const FSRSState(this.value);

  final int value;

  static FSRSState? fromValue(int value) {
    return switch (value) {
      0 => FSRSState.learning,
      1 => FSRSState.review,
      2 => FSRSState.relearning,
      _ => null,
    };
  }

  String get label => switch (this) {
        FSRSState.learning => '學習中',
        FSRSState.review => '複習中',
        FSRSState.relearning => '重新學習',
      };
}

// --- Memory state ---

/// The complete scheduling state of a single card.
///
/// `stability` and `difficulty` are null until the card has been reviewed once.
class FSRSMemory {
  FSRSState state;
  /// Index into `learningSteps` / `relearningSteps`. Null when the card is in [FSRSState.review].
  int? step;
  double? stability;
  double? difficulty;
  DateTime due;
  DateTime? lastReview;

  FSRSMemory({
    this.state = FSRSState.learning,
    this.step = 0,
    this.stability,
    this.difficulty,
    DateTime? due,
    this.lastReview,
  }) : due = due ?? DateTime.now();

  /// A brand new, never-reviewed card that is due immediately.
  factory FSRSMemory.newCard({DateTime? due}) {
    return FSRSMemory(
      state: FSRSState.learning,
      step: 0,
      due: due ?? DateTime.now(),
    );
  }

  bool get isNew => lastReview == null;

  FSRSMemory copyWith({
    FSRSState? state,
    int? step,
    bool clearStep = false,
    double? stability,
    bool clearStability = false,
    double? difficulty,
    bool clearDifficulty = false,
    DateTime? due,
    DateTime? lastReview,
    bool clearLastReview = false,
  }) {
    return FSRSMemory(
      state: state ?? this.state,
      step: clearStep ? null : (step ?? this.step),
      stability: clearStability ? null : (stability ?? this.stability),
      difficulty: clearDifficulty ? null : (difficulty ?? this.difficulty),
      due: due ?? this.due,
      lastReview:
          clearLastReview ? null : (lastReview ?? this.lastReview),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is FSRSMemory &&
          runtimeType == other.runtimeType &&
          state == other.state &&
          step == other.step &&
          stability == other.stability &&
          difficulty == other.difficulty &&
          due == other.due &&
          lastReview == other.lastReview;

  @override
  int get hashCode => Object.hash(
        state,
        step,
        stability,
        difficulty,
        due,
        lastReview,
      );
}

// --- Scheduler ---

/// The FSRS-6 scheduler.
///
/// Create one (usually from study settings) and call [review] to get the card's
/// next state, or [preview] to show what each button would do before pressing it.
class FSRSScheduler {
  FSRSScheduler({
    List<double>? parameters,
    double desiredRetention = 0.9,
    List<double> learningSteps = const [60, 600],
    List<double> relearningSteps = const [600],
    int maximumInterval = 36500,
    bool enableFuzzing = true,
  })  : parameters = validated(parameters ?? defaultParameters),
        desiredRetention = desiredRetention.clamp(0.70, 0.99),
        learningSteps = learningSteps,
        relearningSteps = relearningSteps,
        maximumInterval = maximumInterval < 1 ? 1 : maximumInterval,
        enableFuzzing = enableFuzzing;

  /// FSRS-6 default parameters (w0...w20), from the official optimizer run
  /// over ~10k Anki collections. w20 is the trainable forgetting-curve decay.
  static const List<double> defaultParameters = [
    0.212, // w0  - initial stability, Again
    1.2931, // w1  - initial stability, Hard
    2.3065, // w2  - initial stability, Good
    8.2956, // w3  - initial stability, Easy
    6.4133, // w4  - initial difficulty base
    0.8334, // w5  - initial difficulty exponent
    3.0194, // w6  - difficulty delta per grade
    0.001, // w7  - difficulty mean reversion strength
    1.8722, // w8  - stability increase scale
    0.1666, // w9  - stability saturation exponent
    0.796, // w10 - retrievability bonus
    1.4835, // w11 - post-lapse stability scale
    0.0614, // w12 - post-lapse difficulty exponent
    0.2629, // w13 - post-lapse stability exponent
    1.6483, // w14 - post-lapse retrievability factor
    0.6014, // w15 - hard penalty
    1.8729, // w16 - easy bonus
    0.5425, // w17 - same-day stability scale
    0.0912, // w18 - same-day grade offset
    0.0658, // w19 - same-day saturation exponent
    0.1542, // w20 - forgetting curve decay
  ];

  static const int parameterCount = 21;
  static const double stabilityMin = 0.001;
  static const double minDifficulty = 1.0;
  static const double maxDifficulty = 10.0;
  static const double initialStabilityMax = 100.0;

  /// Valid range for each parameter, used to validate user-supplied weights.
  static const List<double> lowerBounds = [
    stabilityMin, stabilityMin, stabilityMin, stabilityMin,
    1.0, 0.001, 0.001, 0.001, 0.0, 0.0, 0.001,
    0.001, 0.001, 0.001, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 0.1,
  ];

  static const List<double> upperBounds = [
    initialStabilityMax, initialStabilityMax, initialStabilityMax, initialStabilityMax,
    10.0, 4.0, 4.0, 0.75, 4.5, 0.8, 3.5,
    5.0, 0.25, 0.9, 4.0, 1.0, 6.0, 2.0, 2.0, 0.8, 0.8,
  ];

  List<double> parameters;
  double desiredRetention;
  List<double> learningSteps;
  List<double> relearningSteps;
  int maximumInterval;
  bool enableFuzzing;

  final Random _random = Random();

  /// Falls back to the defaults if the supplied weights are the wrong length,
  /// and clamps anything out of range, so a bad settings value can never crash the app.
  static List<double> validated(List<double> parameters) {
    if (parameters.length != parameterCount) {
      return List<double>.from(defaultParameters);
    }
    return List<double>.generate(parameterCount, (index) {
      final value = parameters[index];
      if (!value.isFinite) {
        return defaultParameters[index];
      }
      return value.clamp(lowerBounds[index], upperBounds[index]);
    });
  }

  /// Decay exponent of the forgetting curve. Negative; FSRS-6 makes it trainable (w20).
  double get _decay => -parameters[20];

  /// Chosen so that R(S, S) == 0.9 — i.e. stability really is "the 90% interval".
  double get _factor => pow(0.9, 1.0 / _decay).toDouble() - 1.0;

  /// Whole days elapsed between two dates, floored, never negative.
  static int elapsedDays({required DateTime start, required DateTime end}) {
    final seconds = end.difference(start).inMilliseconds / 1000.0;
    if (seconds <= 0) return 0;
    return (seconds / 86400).floor();
  }

  /// Predicted probability of recalling this card right now, in [0, 1].
  ///
  /// R(t, S) = (1 + factor · t / S) ^ decay
  double retrievability(FSRSMemory memory, {DateTime? now}) {
    final at = now ?? DateTime.now();
    final lastReview = memory.lastReview;
    final stability = memory.stability;
    if (lastReview == null || stability == null || stability <= 0) {
      return 0;
    }
    final t = elapsedDays(start: lastReview, end: at).toDouble();
    return pow(1.0 + _factor * t / stability, _decay).toDouble();
  }

  double _clampDifficulty(double d) =>
      d.clamp(minDifficulty, maxDifficulty);

  double _clampStability(double s) => max(s, stabilityMin);

  /// S₀(G) = w[G-1]
  double _initialStability(Rating rating) {
    return _clampStability(parameters[rating.value - 1]);
  }

  /// D₀(G) = w4 − e^(w5·(G−1)) + 1
  double _initialDifficulty(Rating rating, {required bool clamp}) {
    final d = parameters[4] -
        exp(parameters[5] * (rating.value - 1).toDouble()) +
        1.0;
    return clamp ? _clampDifficulty(d) : d;
  }

  /// Interval, in whole days, that brings retrievability down to [desiredRetention].
  ///
  /// I(r, S) = (S / factor) · (r^(1/decay) − 1)
  int _nextInterval(double stability) {
    final raw = (stability / _factor) *
        (pow(desiredRetention, 1.0 / _decay).toDouble() - 1.0);
    if (!raw.isFinite) return 1;
    final days = raw.round();
    return days.clamp(1, maximumInterval);
  }

  /// Stability update for a second review on the *same day*. New in FSRS-6:
  /// S' = S · e^(w17·(G − 3 + w18)) · S^(−w19)
  double _shortTermStability({
    required double stability,
    required Rating rating,
  }) {
    var increase = exp(parameters[17] * (rating.value - 3.0 + parameters[18])) *
        pow(stability, -parameters[19]);
    // A passing grade must never *reduce* stability.
    if (rating != Rating.again) {
      increase = max(increase.toDouble(), 1.0);
    }
    return _clampStability(stability * increase);
  }

  /// Difficulty update with linear damping and mean reversion toward D₀(Easy).
  double _nextDifficulty({required double difficulty, required Rating rating}) {
    final deltaDifficulty = -(parameters[6] * (rating.value - 3).toDouble());
    final damped =
        difficulty + (10.0 - difficulty) * deltaDifficulty / 9.0;
    final reverted = parameters[7] * _initialDifficulty(Rating.easy, clamp: false) +
        (1.0 - parameters[7]) * damped;
    return _clampDifficulty(reverted);
  }

  /// Stability after a successful recall (Hard / Good / Easy).
  double _recallStability({
    required double difficulty,
    required double stability,
    required double r,
    required Rating rating,
  }) {
    final hardPenalty = rating == Rating.hard ? parameters[15] : 1.0;
    final easyBonus = rating == Rating.easy ? parameters[16] : 1.0;
    return stability *
        (1.0 +
            exp(parameters[8]) *
                (11.0 - difficulty) *
                pow(stability, -parameters[9]) *
                (exp((1.0 - r) * parameters[10]) - 1.0) *
                hardPenalty *
                easyBonus);
  }

  /// Stability after a lapse (Again). Capped so a lapse can never increase stability.
  double _forgetStability({
    required double difficulty,
    required double stability,
    required double r,
  }) {
    final longTerm = parameters[11] *
        pow(difficulty, -parameters[12]) *
        (pow(stability + 1.0, parameters[13]) - 1.0) *
        exp((1.0 - r) * parameters[14]);
    final shortTerm = stability / exp(parameters[17] * parameters[18]);
    return min(longTerm.toDouble(), shortTerm);
  }

  double _nextStability({
    required double difficulty,
    required double stability,
    required double r,
    required Rating rating,
  }) {
    final double s;
    if (rating == Rating.again) {
      s = _forgetStability(difficulty: difficulty, stability: stability, r: r);
    } else {
      s = _recallStability(
        difficulty: difficulty,
        stability: stability,
        r: r,
        rating: rating,
      );
    }
    return _clampStability(s);
  }

  static const List<_FuzzRange> _fuzzRanges = [
    _FuzzRange(start: 2.5, end: 7.0, factor: 0.15),
    _FuzzRange(start: 7.0, end: 20.0, factor: 0.1),
    _FuzzRange(start: 20.0, end: double.infinity, factor: 0.05),
  ];

  /// Randomly nudges an interval by a few percent so that cards studied on the
  /// same day don't stay permanently synchronised.
  int _fuzzed(int intervalDays) {
    if (!enableFuzzing || intervalDays < 3) {
      return intervalDays;
    }
    var delta = 1.0;
    for (final range in _fuzzRanges) {
      delta += range.factor *
          max(min(intervalDays.toDouble(), range.end) - range.start, 0.0);
    }
    var minIvl = (intervalDays - delta).round();
    var maxIvl = (intervalDays + delta).round();
    minIvl = max(2, minIvl);
    maxIvl = min(maxIvl, maximumInterval);
    minIvl = min(minIvl, maxIvl);
    if (maxIvl < minIvl) return intervalDays;
    return minIvl + _random.nextInt(maxIvl - minIvl + 1);
  }

  /// Apply a rating to a card and return its new scheduling state.
  FSRSReviewOutcome review(
    FSRSMemory memory, {
    required Rating rating,
    DateTime? now,
  }) {
    final at = now ?? DateTime.now();
    var card = memory.copyWith();
    final daysSinceLastReview = card.lastReview != null
        ? elapsedDays(start: card.lastReview!, end: at)
        : null;
    final isSameDay = (daysSinceLastReview ?? 1) < 1 && card.lastReview != null;
    final rBefore = retrievability(card, now: at);
    final wasReview = card.state == FSRSState.review;
    late double interval;

    switch (card.state) {
      case FSRSState.learning:
        if (card.stability == null || card.difficulty == null) {
          card.stability = _initialStability(rating);
          card.difficulty = _initialDifficulty(rating, clamp: true);
        } else if (isSameDay) {
          card.stability = _shortTermStability(
            stability: card.stability!,
            rating: rating,
          );
          card.difficulty = _nextDifficulty(
            difficulty: card.difficulty!,
            rating: rating,
          );
        } else {
          card.stability = _nextStability(
            difficulty: card.difficulty!,
            stability: card.stability!,
            r: rBefore,
            rating: rating,
          );
          card.difficulty = _nextDifficulty(
            difficulty: card.difficulty!,
            rating: rating,
          );
        }

        final step = card.step ?? 0;
        if (learningSteps.isEmpty ||
            (step >= learningSteps.length && rating != Rating.again)) {
          card.state = FSRSState.review;
          card = card.copyWith(clearStep: true);
          interval = _graduatedInterval(card.stability!);
        } else {
          switch (rating) {
            case Rating.again:
              card.step = 0;
              interval = learningSteps[0];
            case Rating.hard:
              interval = _hardStepInterval(steps: learningSteps, step: step);
            case Rating.good:
              if (step + 1 == learningSteps.length) {
                card.state = FSRSState.review;
                card = card.copyWith(clearStep: true);
                interval = _graduatedInterval(card.stability!);
              } else {
                card.step = step + 1;
                interval = learningSteps[step + 1];
              }
            case Rating.easy:
              card.state = FSRSState.review;
              card = card.copyWith(clearStep: true);
              interval = _graduatedInterval(card.stability!);
          }
        }

      case FSRSState.review:
        if (isSameDay) {
          card.stability = _shortTermStability(
            stability: card.stability ?? stabilityMin,
            rating: rating,
          );
        } else {
          card.stability = _nextStability(
            difficulty: card.difficulty ?? 5,
            stability: card.stability ?? stabilityMin,
            r: rBefore,
            rating: rating,
          );
        }
        card.difficulty = _nextDifficulty(
          difficulty: card.difficulty ?? 5,
          rating: rating,
        );

        if (rating == Rating.again) {
          if (relearningSteps.isEmpty) {
            interval = _graduatedInterval(card.stability!);
          } else {
            card.state = FSRSState.relearning;
            card.step = 0;
            interval = relearningSteps[0];
          }
        } else {
          interval = _graduatedInterval(card.stability!);
        }

      case FSRSState.relearning:
        if (isSameDay) {
          card.stability = _shortTermStability(
            stability: card.stability ?? stabilityMin,
            rating: rating,
          );
        } else {
          card.stability = _nextStability(
            difficulty: card.difficulty ?? 5,
            stability: card.stability ?? stabilityMin,
            r: rBefore,
            rating: rating,
          );
        }
        card.difficulty = _nextDifficulty(
          difficulty: card.difficulty ?? 5,
          rating: rating,
        );

        final step = card.step ?? 0;
        if (relearningSteps.isEmpty ||
            (step >= relearningSteps.length && rating != Rating.again)) {
          card.state = FSRSState.review;
          card = card.copyWith(clearStep: true);
          interval = _graduatedInterval(card.stability!);
        } else {
          switch (rating) {
            case Rating.again:
              card.step = 0;
              interval = relearningSteps[0];
            case Rating.hard:
              interval = _hardStepInterval(steps: relearningSteps, step: step);
            case Rating.good:
              if (step + 1 == relearningSteps.length) {
                card.state = FSRSState.review;
                card = card.copyWith(clearStep: true);
                interval = _graduatedInterval(card.stability!);
              } else {
                card.step = step + 1;
                interval = relearningSteps[step + 1];
              }
            case Rating.easy:
              card.state = FSRSState.review;
              card = card.copyWith(clearStep: true);
              interval = _graduatedInterval(card.stability!);
          }
        }
    }

    card.lastReview = at;
    card.due = at.add(Duration(milliseconds: (interval * 1000).round()));

    return FSRSReviewOutcome(
      memory: card,
      interval: interval,
      elapsedDays: daysSinceLastReview ?? 0,
      retrievabilityBefore: rBefore,
      isLapse: wasReview && rating == Rating.again,
    );
  }

  /// Interval in seconds for a card that has graduated to day-level scheduling.
  double _graduatedInterval(double stability) {
    return _fuzzed(_nextInterval(stability)) * 86400.0;
  }

  /// "Hard" on a learning step repeats the step rather than advancing it.
  double _hardStepInterval({required List<double> steps, required int step}) {
    if (step == 0 && steps.length == 1) {
      return steps[0] * 1.5;
    } else if (step == 0 && steps.length >= 2) {
      return (steps[0] + steps[1]) / 2.0;
    } else {
      return steps[min(step, steps.length - 1)];
    }
  }

  /// What each of the four buttons would schedule, without mutating the card.
  ///
  /// Fuzz is disabled for the preview so that the number shown on the button
  /// is stable while the user is looking at it.
  Map<Rating, double> preview(FSRSMemory memory, {DateTime? now}) {
    final unfuzzed = FSRSScheduler(
      parameters: parameters,
      desiredRetention: desiredRetention,
      learningSteps: learningSteps,
      relearningSteps: relearningSteps,
      maximumInterval: maximumInterval,
      enableFuzzing: false,
    );
    final result = <Rating, double>{};
    for (final rating in Rating.valuesOrdered) {
      result[rating] = unfuzzed.review(memory, rating: rating, now: now).interval;
    }
    return result;
  }
}

/// What one review did to a card — enough to write a review log row.
class FSRSReviewOutcome {
  FSRSReviewOutcome({
    required this.memory,
    required this.interval,
    required this.elapsedDays,
    required this.retrievabilityBefore,
    required this.isLapse,
  });

  FSRSMemory memory;

  /// Interval actually scheduled, in seconds (sub-day for learning steps).
  double interval;

  /// Days elapsed since the previous review, 0 for a new card.
  int elapsedDays;

  /// Retrievability at the moment of review, before the update.
  double retrievabilityBefore;

  bool isLapse;
}

class _FuzzRange {
  const _FuzzRange({
    required this.start,
    required this.end,
    required this.factor,
  });

  final double start;
  final double end;
  final double factor;
}

// --- Interval formatting ---

/// Human-readable interval strings for rating buttons.
abstract final class IntervalFormatter {
  /// Human-readable interval for the rating buttons: 「10 分鐘」「3 天」「1.4 個月」.
  static String short(double interval) {
    final minutes = interval / 60;
    if (minutes < 1) return '<1 分鐘';
    if (minutes < 60) return '${minutes.round()} 分鐘';

    final hours = minutes / 60;
    if (hours < 24) return '${hours.round()} 小時';

    final days = hours / 24;
    if (days < 30) return '${days.round()} 天';

    final months = days / 30.44;
    if (months < 12) {
      return '${months.toStringAsFixed(1)} 個月';
    }
    return '${(days / 365.25).toStringAsFixed(1)} 年';
  }
}