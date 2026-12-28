// Study preferences and FSRS parameters, persisted in SharedPreferences and
// shared with every screen through a listenable store.

import 'dart:convert';
import 'dart:math' show max;

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fsrs.dart';

/// Study and display preferences, plus FSRS weights.
class SettingsStore extends ChangeNotifier {
  // MARK: Study

  /// Target recall probability. Lower = fewer reviews, more forgetting.
  double desiredRetention = 0.9;

  /// How many never-seen cards to introduce per day.
  int newCardsPerDay = 20;

  /// Hard ceiling on the interval, in days.
  int maximumIntervalDays = 36500;

  /// Learning steps for new cards, in minutes.
  List<double> learningStepsMinutes = [1, 10];

  /// Relearning steps for lapsed cards, in minutes.
  List<double> relearningStepsMinutes = [10];

  /// Spread due dates slightly so cards learned together don't stay clumped.
  bool enableFuzzing = true;

  /// The 21 FSRS-6 weights.
  List<double> parameters = List<double>.from(FSRSScheduler.defaultParameters);

  // MARK: Display

  /// Show furigana on the front. Turn off to quiz yourself on the reading too.
  bool showFuriganaOnFront = true;

  /// Show furigana on the back of the card.
  bool showFuriganaOnBack = true;

  /// Parity with the Swift app; no Core Text ruby on Flutter (no-op).
  bool useCoreTextRuby = false;

  static const String storageKey = 'VocabSettings.v1';

  SharedPreferences? _prefs;

  SettingsStore();

  /// Load persisted settings. Call once during app startup (SharedPreferences is async).
  Future<void> load() async {
    _prefs ??= await SharedPreferences.getInstance();
    final json = _prefs!.getString(storageKey);
    if (json == null) return;
    try {
      final decoded = jsonDecode(json) as Map<String, dynamic>;
      apply(SettingsSnapshot.fromJson(decoded));
      notifyListeners();
    } on Object {
      // Ignore corrupt storage and keep defaults.
    }
  }

  /// A scheduler configured from the current settings.
  FSRSScheduler get scheduler => FSRSScheduler(
        parameters: parameters,
        desiredRetention: desiredRetention,
        learningSteps: learningStepsMinutes.map((m) => m * 60).toList(),
        relearningSteps: relearningStepsMinutes.map((m) => m * 60).toList(),
        maximumInterval: maximumIntervalDays,
        enableFuzzing: enableFuzzing,
      );

  bool get isUsingDefaultParameters =>
      parameters.length == FSRSScheduler.parameterCount &&
      _listsNearlyEqual(parameters, FSRSScheduler.defaultParameters);

  void resetParametersToDefault() {
    parameters = List<double>.from(FSRSScheduler.defaultParameters);
    notifyListeners();
  }

  void resetAllToDefault() {
    apply(SettingsSnapshot());
    notifyListeners();
  }

  /// Replace every setting from a progress-backup snapshot and persist.
  Future<void> replaceWith(SettingsSnapshot snapshot) async {
    apply(snapshot);
    await commit();
  }

  /// Valid range for a given FSRS weight, for the settings sliders.
  static (double min, double max) boundsForParameter(int index) {
    if (index < 0 || index >= FSRSScheduler.parameterCount) {
      return (0, 1);
    }
    return (
      FSRSScheduler.lowerBounds[index],
      FSRSScheduler.upperBounds[index],
    );
  }

  /// Every persisted value in one comparable, encodable value.
  SettingsSnapshot get snapshot => SettingsSnapshot(
        desiredRetention: desiredRetention,
        newCardsPerDay: newCardsPerDay,
        maximumIntervalDays: maximumIntervalDays,
        learningStepsMinutes: List<double>.from(learningStepsMinutes),
        relearningStepsMinutes: List<double>.from(relearningStepsMinutes),
        enableFuzzing: enableFuzzing,
        parameters: List<double>.from(parameters),
        showFuriganaOnFront: showFuriganaOnFront,
        showFuriganaOnBack: showFuriganaOnBack,
        useCoreTextRuby: useCoreTextRuby,
      );

  void apply(SettingsSnapshot stored) {
    desiredRetention = stored.desiredRetention.clamp(0.70, 0.99);
    newCardsPerDay = max(0, stored.newCardsPerDay);
    maximumIntervalDays = max(1, stored.maximumIntervalDays);
    learningStepsMinutes =
        stored.learningStepsMinutes.where((m) => m > 0).toList();
    relearningStepsMinutes =
        stored.relearningStepsMinutes.where((m) => m > 0).toList();
    enableFuzzing = stored.enableFuzzing;
    parameters = FSRSScheduler.validated(stored.parameters);
    showFuriganaOnFront = stored.showFuriganaOnFront;
    showFuriganaOnBack = stored.showFuriganaOnBack;
    useCoreTextRuby = stored.useCoreTextRuby;
  }

  Future<void> persist() async {
    _prefs ??= await SharedPreferences.getInstance();
    final data = jsonEncode(snapshot.toJson());
    await _prefs!.setString(storageKey, data);
  }

  /// Persist and notify listeners after in-place field updates.
  Future<void> commit() async {
    notifyListeners();
    await persist();
  }

  static bool _listsNearlyEqual(List<double> a, List<double> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if ((a[i] - b[i]).abs() >= 1e-9) return false;
    }
    return true;
  }
}

/// JSON-serializable snapshot of [SettingsStore].
class SettingsSnapshot {
  SettingsSnapshot({
    this.desiredRetention = 0.9,
    this.newCardsPerDay = 20,
    this.maximumIntervalDays = 36500,
    List<double>? learningStepsMinutes,
    List<double>? relearningStepsMinutes,
    this.enableFuzzing = true,
    List<double>? parameters,
    this.showFuriganaOnFront = true,
    this.showFuriganaOnBack = true,
    this.useCoreTextRuby = false,
  })  : learningStepsMinutes = learningStepsMinutes ?? [1, 10],
        relearningStepsMinutes = relearningStepsMinutes ?? [10],
        parameters = parameters ?? List<double>.from(FSRSScheduler.defaultParameters);

  double desiredRetention;
  int newCardsPerDay;
  int maximumIntervalDays;
  List<double> learningStepsMinutes;
  List<double> relearningStepsMinutes;
  bool enableFuzzing;
  List<double> parameters;
  bool showFuriganaOnFront;
  bool showFuriganaOnBack;
  bool useCoreTextRuby;

  factory SettingsSnapshot.fromJson(Map<String, dynamic> json) {
    return SettingsSnapshot(
      desiredRetention: (json['desiredRetention'] as num?)?.toDouble() ?? 0.9,
      newCardsPerDay: json['newCardsPerDay'] as int? ?? 20,
      maximumIntervalDays: json['maximumIntervalDays'] as int? ?? 36500,
      learningStepsMinutes: _readDoubleList(json['learningStepsMinutes'], [1, 10]),
      relearningStepsMinutes:
          _readDoubleList(json['relearningStepsMinutes'], [10]),
      enableFuzzing: json['enableFuzzing'] as bool? ?? true,
      parameters: _readDoubleList(
        json['parameters'],
        FSRSScheduler.defaultParameters,
      ),
      showFuriganaOnFront: json['showFuriganaOnFront'] as bool? ?? true,
      showFuriganaOnBack: json['showFuriganaOnBack'] as bool? ?? true,
      useCoreTextRuby: json['useCoreTextRuby'] as bool? ?? false,
    );
  }

  Map<String, dynamic> toJson() => {
        'desiredRetention': desiredRetention,
        'newCardsPerDay': newCardsPerDay,
        'maximumIntervalDays': maximumIntervalDays,
        'learningStepsMinutes': learningStepsMinutes,
        'relearningStepsMinutes': relearningStepsMinutes,
        'enableFuzzing': enableFuzzing,
        'parameters': parameters,
        'showFuriganaOnFront': showFuriganaOnFront,
        'showFuriganaOnBack': showFuriganaOnBack,
        'useCoreTextRuby': useCoreTextRuby,
      };

  static List<double> _readDoubleList(Object? value, List<double> fallback) {
    if (value is! List) return List<double>.from(fallback);
    return value.map((e) => (e as num).toDouble()).toList();
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SettingsSnapshot &&
          desiredRetention == other.desiredRetention &&
          newCardsPerDay == other.newCardsPerDay &&
          maximumIntervalDays == other.maximumIntervalDays &&
          _listsNearlyEqual(learningStepsMinutes, other.learningStepsMinutes) &&
          _listsNearlyEqual(
            relearningStepsMinutes,
            other.relearningStepsMinutes,
          ) &&
          enableFuzzing == other.enableFuzzing &&
          _listsNearlyEqual(parameters, other.parameters) &&
          showFuriganaOnFront == other.showFuriganaOnFront &&
          showFuriganaOnBack == other.showFuriganaOnBack &&
          useCoreTextRuby == other.useCoreTextRuby;

  @override
  int get hashCode => Object.hash(
        desiredRetention,
        newCardsPerDay,
        maximumIntervalDays,
        Object.hashAll(learningStepsMinutes),
        Object.hashAll(relearningStepsMinutes),
        enableFuzzing,
        Object.hashAll(parameters),
        showFuriganaOnFront,
        showFuriganaOnBack,
        useCoreTextRuby,
      );

  static bool _listsNearlyEqual(List<double> a, List<double> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}