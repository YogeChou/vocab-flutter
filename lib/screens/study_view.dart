import 'dart:async';
import 'dart:math' show max;

import 'package:flutter/cupertino.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vocab/data/card_repository.dart';
import 'package:vocab/fsrs/fsrs.dart';
import 'package:vocab/fsrs/settings_store.dart';
import 'package:vocab/models/card_diagnosis.dart';
import 'package:vocab/models/vocab_card.dart';
import 'package:vocab/models/vocab_tags.dart';
import 'package:vocab/theme/ios_theme.dart';
import 'package:vocab/widgets/flashcard_view.dart';
import 'package:vocab/widgets/ios_ui.dart';

/// One study-menu row: a tag name and how many of its cards are due.
class _MenuEntry {
  const _MenuEntry({required this.name, required this.due});

  final String name;
  final int due;
}

/// Result of prefetching the study queue after a rating.
class _QueueUpdate {
  const _QueueUpdate({
    required this.session,
    required this.dealt,
    required this.moment,
    required this.allowance,
    required this.totalDue,
    required this.nextDue,
    required this.reviewedToday,
  });

  final List<VocabCard> session;
  final List<int> dealt;
  final DateTime moment;
  final int allowance;
  final int totalDue;
  final DateTime? nextDue;
  final int reviewedToday;
}

/// Review session: due cards plus today's new-card allowance.
class StudyView extends StatefulWidget {
  const StudyView({super.key, this.isActive = true, this.onQueueChanged});

  /// When this screen sits in a tab, reload the queue each time it becomes visible.
  final bool isActive;

  /// Fired after the queue is reloaded or a card is answered.
  final VoidCallback? onQueueChanged;

  @override
  State<StudyView> createState() => _StudyViewState();
}

class _StudyViewState extends State<StudyView> {
  final ValueNotifier<bool> _flipped = ValueNotifier(false);

  bool _didLoad = false;
  bool _loading = true;
  bool _prefsReady = false;
  bool _busy = false;
  bool _showAnswer = false;
  Object? _error;

  String _studyTag = '';
  List<_MenuEntry> _menu = [];
  int _totalDue = 0;

  /// Ratings given today under the current tag, read from the review log.
  int _reviewedToday = 0;

  List<VocabCard> _sessionCards = [];
  List<int> _dealtOrder = [];
  DateTime _now = DateTime.now();
  int _newAllowance = 0;
  int _newInScope = 0;
  bool _libraryIsEmpty = true;
  bool _scopedIsEmpty = true;
  int _waitingOutsideTag = 0;
  DateTime? _nextDueDate;
  int _appliedDailyNew = -1;

  int _generation = 0;

  /// Explicit faces for the 3D card. Null means "follow the queue head".
  VocabCard? _frontFace;
  VocabCard? _backFace;

  /// Once the back is fully showing, the hidden front may already be the next card.
  bool _frontShowsNext = false;

  Timer? _armFrontTimer;

  /// Queue waiting for the flip-back animation to finish.
  _QueueUpdate? _pendingUpdate;

  late final AppLifecycleListener _lifecycle;

  SettingsStore? _settings;
  Timer? _dueTimer;
  Timer? _countdownTimer;

  @override
  void initState() {
    super.initState();
    _flipped.addListener(_onFlipChanged);
    // Timers stop while the app is suspended, and the day may have changed.
    _lifecycle = AppLifecycleListener(
      onResume: () {
        if (_didLoad && widget.isActive && !_busy) _reload();
      },
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && widget.isActive) _reload();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final store = context.read<SettingsStore>();
    if (!identical(_settings, store)) {
      _settings?.removeListener(_onSettingsChanged);
      _settings = store;
      store.addListener(_onSettingsChanged);
    }
  }

  @override
  void didUpdateWidget(covariant StudyView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isActive && !oldWidget.isActive) {
      _reload();
    }
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _settings?.removeListener(_onSettingsChanged);
    _flipped.removeListener(_onFlipChanged);
    _flipped.dispose();
    _dueTimer?.cancel();
    _countdownTimer?.cancel();
    _armFrontTimer?.cancel();
    super.dispose();
  }

  void _onFlipChanged() {
    if (!mounted || _showAnswer == _flipped.value) return;
    final flipped = _flipped.value;
    // Revealed before the last flip-back ended: show the new card, not the old.
    if (flipped) _commitPending();
    setState(() => _showAnswer = flipped);
    _armFrontTimer?.cancel();
    if (flipped) {
      // Front stays current until the back faces the user, then becomes next.
      _frontShowsNext = false;
      _armFrontTimer = Timer(
        Duration(
          milliseconds: (FlashcardView.flipDuration.inMilliseconds / 2).ceil(),
        ),
        () {
          if (!mounted || !_flipped.value) return;
          setState(() => _frontShowsNext = true);
        },
      );
    }
  }

  void _onSettingsChanged() {
    if (!_didLoad || !mounted || _settings == null) return;
    if (_settings!.newCardsPerDay != _appliedDailyNew) {
      _reload();
    }
  }

  void _setFlipped(bool value) {
    if (_flipped.value != value) _flipped.value = value;
    if (_showAnswer != value && mounted) {
      setState(() => _showAnswer = value);
    }
    _armFrontTimer?.cancel();
    if (value) {
      // Keep front = current until the back is facing the user, then load next.
      _frontShowsNext = false;
      _armFrontTimer = Timer(
        Duration(
          milliseconds: (FlashcardView.flipDuration.inMilliseconds / 2).ceil(),
        ),
        () {
          if (!mounted || !_flipped.value) return;
          setState(() => _frontShowsNext = true);
        },
      );
    } else {
      _frontShowsNext = true;
    }
  }

  VocabCard _peekNext(VocabCard current, List<VocabCard> queue) {
    if (queue.length <= 1) return current;
    final index = queue.indexWhere((card) => card.id == current.id);
    if (index >= 0 && index + 1 < queue.length) return queue[index + 1];
    if (index < 0) return queue.first;
    return current;
  }

  VocabCard? _headOfPrepared(_QueueUpdate update, int? answeredId) {
    final ordered = _orderedQueue(
      cards: update.session,
      moment: update.moment,
      allowance: update.allowance,
      dealt: update.dealt,
    );
    if (ordered.isEmpty) return null;
    final skip = ordered.where((card) => card.id != answeredId).toList();
    return skip.isNotEmpty ? skip.first : ordered.first;
  }

  String _activeTag(String stored, List<_MenuEntry> menu) {
    final trimmed = stored.trim();
    if (trimmed.isEmpty) return '';
    return menu.any((entry) => entry.name == trimmed) ? trimmed : '';
  }

  String get _tag => _activeTag(_studyTag, _menu);

  bool _isDueReview(VocabCard card, DateTime moment) =>
      !card.isNew &&
      card.state == FSRSState.review &&
      !card.due.isAfter(moment);

  bool _isDueLearning(VocabCard card, DateTime moment) =>
      !card.isNew &&
      card.state != FSRSState.review &&
      !card.due.isAfter(moment);

  List<VocabCard> _cardsInQueue(
    List<VocabCard> cards,
    DateTime moment,
    int allowance,
  ) {
    final learning = cards.where((card) => _isDueLearning(card, moment));
    final reviews = cards.where((card) => _isDueReview(card, moment));
    final fresh = cards.where((card) => card.isNew).take(allowance);
    return [...learning, ...reviews, ...fresh];
  }

  List<VocabCard> _orderedQueue({
    required List<VocabCard> cards,
    required DateTime moment,
    required int allowance,
    required List<int> dealt,
    int? pinnedId,
  }) {
    final pool = _cardsInQueue(cards, moment, allowance);
    final place = <int, int>{
      for (var i = 0; i < dealt.length; i++) dealt[i]: i,
    };
    pool.sort((a, b) {
      final left = place[a.id] ?? 1 << 30;
      final right = place[b.id] ?? 1 << 30;
      if (left != right) return left.compareTo(right);
      return (a.id ?? 0).compareTo(b.id ?? 0);
    });
    if (pinnedId != null) {
      final index = pool.indexWhere((card) => card.id == pinnedId);
      if (index > 0) {
        pool.insert(0, pool.removeAt(index));
      }
    }
    return pool;
  }

  List<VocabCard> _visibleQueue() => _orderedQueue(
    cards: _sessionCards,
    moment: _now,
    allowance: _newAllowance,
    dealt: _dealtOrder,
  );

  List<int> _withNewcomers(List<int> dealt, List<VocabCard> cards) {
    final known = dealt.toSet();
    final newcomers = <int>[
      for (final card in cards)
        if (card.id != null && !known.contains(card.id)) card.id!,
    ];
    if (newcomers.isEmpty) return dealt;
    newcomers.shuffle();
    return [...dealt, ...newcomers];
  }

  List<int> _keepCurrentCard({
    required List<int> dealt,
    required List<int> previousIds,
    required List<VocabCard> session,
    required DateTime moment,
    required int allowance,
  }) {
    final due = _cardsInQueue(
      session,
      moment,
      allowance,
    ).map((card) => card.id).whereType<int>().toSet();
    int? anchor;
    for (final id in previousIds) {
      if (due.contains(id)) {
        anchor = id;
        break;
      }
    }
    if (anchor == null || !due.contains(anchor)) return dealt;
    final seen = previousIds.toSet();
    final newcomers = dealt
        .where((id) => due.contains(id) && !seen.contains(id) && id != anchor)
        .toList();
    if (newcomers.isEmpty) return dealt;
    final skip = {...newcomers, anchor};
    final rest = dealt.where((id) => !skip.contains(id));
    return [anchor, ...newcomers, ...rest];
  }

  ({
    int newInScope,
    bool libraryEmpty,
    bool scopedEmpty,
    int dueAll,
    int dueInTag,
    DateTime? nextDue,
  })
  _summarizeIndex(List<StudyIndexRow> rows, String tag, DateTime moment) {
    var newInScope = 0;
    var dueAll = 0;
    var dueInTag = 0;
    var inScope = tag.isEmpty;
    DateTime? nextDue;
    for (final row in rows) {
      final matches = row.matches(tag);
      if (matches) inScope = true;
      final due = !row.isNew && !row.due.isAfter(moment);
      if (due) {
        dueAll += 1;
        if (matches) dueInTag += 1;
      }
      if (row.isNew && matches) newInScope += 1;
      if (!row.isNew && row.due.isAfter(moment) && matches) {
        if (nextDue == null || row.due.isBefore(nextDue)) nextDue = row.due;
      }
    }
    return (
      newInScope: newInScope,
      libraryEmpty: rows.isEmpty,
      scopedEmpty: !inScope,
      dueAll: dueAll,
      dueInTag: dueInTag,
      nextDue: nextDue,
    );
  }

  /// Faces that can appear before the next queue fetch: the visible head,
  /// the card behind the next flip, and the card a just-answered id skips to.
  List<VocabCard> _facesFor(List<VocabCard> ordered, {int? skipId}) {
    if (ordered.isEmpty) return const [];
    final faces = <VocabCard>[];
    void add(VocabCard card) {
      final id = card.id;
      if (id != null && faces.any((existing) => existing.id == id)) return;
      faces.add(card);
    }

    add(ordered.first);
    if (ordered.length > 1) add(ordered[1]);
    if (skipId != null) {
      for (final card in ordered) {
        if (card.id == skipId) continue;
        add(card);
        break;
      }
    }
    return faces;
  }

  ({List<_MenuEntry> entries, int totalDue}) _buildMenu(
    List<StudyIndexRow> cards,
    DateTime moment,
  ) {
    // Single pass over the deck: count membership + due per grouping key.
    final memberCounts = <String, int>{};
    final dueCounts = <String, int>{};
    var difficultMembers = 0;
    var difficultDue = 0;
    var totalDue = 0;

    for (final card in cards) {
      final due = !card.isNew && !card.due.isAfter(moment);
      if (due) totalDue += 1;
      if (card.isDifficult) {
        difficultMembers += 1;
        if (due) difficultDue += 1;
      }
      // grouping_index is "\u0001a\u0001b\u0001" — split without reparsing tags.
      final raw = card.groupingIndex;
      if (raw.isEmpty) continue;
      for (final part in raw.split('\u0001')) {
        if (part.isEmpty) continue;
        memberCounts[part] = (memberCounts[part] ?? 0) + 1;
        if (due) dueCounts[part] = (dueCounts[part] ?? 0) + 1;
      }
    }

    final entries = <_MenuEntry>[];
    if (difficultMembers > 0) {
      entries.add(_MenuEntry(name: CardLeech.filterName, due: difficultDue));
    }
    for (final name in VocabTags.groupOrder) {
      final members = memberCounts[name] ?? 0;
      if (members == 0) continue;
      entries.add(_MenuEntry(name: name, due: dueCounts[name] ?? 0));
    }
    return (entries: entries, totalDue: totalDue);
  }

  Future<void> _reload() async {
    final generation = ++_generation;
    final settings = _settings ?? context.read<SettingsStore>();
    final repo = CardRepository.instance;
    final moment = DateTime.now();

    final hadSession = _didLoad && _dealtOrder.isNotEmpty;
    final previousIds = hadSession
        ? _visibleQueue().map((card) => card.id).whereType<int>().toList()
        : <int>[];

    if (!_prefsReady) {
      final prefs = await SharedPreferences.getInstance();
      if (!mounted || generation != _generation) return;
      _studyTag = prefs.getString(VocabTags.studySelectionKey) ?? _studyTag;
      _prefsReady = true;
    }

    try {
      // Counts come from a narrow index. Card text is loaded only for the
      // faces on screen — a full-table read of 文型 notes was the open delay.
      final (index, introduced) = await (
        repo.studyIndex(),
        repo.introducedToday(moment),
      ).wait;
      if (!mounted || generation != _generation) return;

      final (entries: menu, :totalDue) = _buildMenu(index, moment);
      final tag = _activeTag(_studyTag, menu);
      final allowance = max(0, settings.newCardsPerDay - introduced);
      final session = await repo.fetchStudyQueue(
        tag: tag,
        now: moment,
        newLimit: allowance,
      );
      final reviewed = await repo.reviewedToday(tag: tag, now: moment);
      if (!mounted || generation != _generation) return;

      var dealt = _withNewcomers(_dealtOrder, session);
      dealt = _keepCurrentCard(
        dealt: dealt,
        previousIds: previousIds,
        session: session,
        moment: moment,
        allowance: allowance,
      );

      final summary = _summarizeIndex(index, tag, moment);

      final nextQueue = _orderedQueue(
        cards: session,
        moment: moment,
        allowance: allowance,
        dealt: dealt,
      );
      await repo.attachStudyFaces(_facesFor(nextQueue));
      if (!mounted || generation != _generation) return;
      final nextHead = nextQueue.isEmpty ? null : nextQueue.first.id;
      final previousHead = previousIds.isEmpty ? null : previousIds.first;
      final showAnswer = _didLoad && nextHead != previousHead
          ? false
          : _showAnswer;
      if (!showAnswer && _flipped.value) _flipped.value = false;

      setState(() {
        _menu = menu;
        _totalDue = totalDue;
        _sessionCards = session;
        _dealtOrder = dealt;
        _now = moment;
        _newAllowance = allowance;
        _newInScope = summary.newInScope;
        _reviewedToday = reviewed;
        _libraryIsEmpty = summary.libraryEmpty;
        _scopedIsEmpty = summary.scopedEmpty;
        _waitingOutsideTag = tag.isEmpty
            ? 0
            : max(0, summary.dueAll - summary.dueInTag);
        _nextDueDate = summary.nextDue;
        _appliedDailyNew = settings.newCardsPerDay;
        _loading = false;
        _error = null;
        _didLoad = true;
        _busy = false;
        _showAnswer = showAnswer;
        _pendingUpdate = null;
        _frontFace = null;
        _backFace = null;
      });
      _armTimers();
      widget.onQueueChanged?.call();
    } catch (error) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _loading = false;
        _busy = false;
        _error = error;
        _didLoad = true;
      });
    }
  }

  void _armTimers() {
    _dueTimer?.cancel();
    _countdownTimer?.cancel();
    final next = _nextDueDate;
    if (next == null) return;
    final delay =
        next.difference(DateTime.now()) + const Duration(milliseconds: 300);
    if (delay <= Duration.zero) return;
    _dueTimer = Timer(delay, () {
      if (mounted && widget.isActive) _reload();
    });

    final queueEmpty =
        _didLoad &&
        !_libraryIsEmpty &&
        !_scopedIsEmpty &&
        _visibleQueue().isEmpty;
    if (!queueEmpty) return;
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      final due = _nextDueDate;
      if (due == null || !due.isAfter(DateTime.now())) {
        _countdownTimer?.cancel();
        _reload();
      } else {
        setState(() {});
      }
    });
  }

  Future<void> _chooseTag(String name) async {
    final next = name.trim();
    if (next == _studyTag) return;
    _setFlipped(false);
    setState(() {
      _studyTag = next;
      _dealtOrder = [];
      _pendingUpdate = null;
      _frontFace = null;
      _backFace = null;
      _frontShowsNext = false;
    });
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(VocabTags.studySelectionKey, next);
    if (!mounted) return;
    await _reload();
  }

  Future<void> _answer(VocabCard card, Rating rating) async {
    final id = card.id;
    if (id == null || _busy) return;
    final settings = context.read<SettingsStore>();
    final previousMemory = card.memory;
    final previousReps = card.reps;
    final previousLapses = card.lapses;
    final previousIntroducedAt = card.introducedAt;
    final previousDiagnosis = card.diagnosisRaw;
    final previousDifficult = card.isDifficult;
    final previousLogs = List<ReviewLog>.of(card.logs);

    setState(() {
      _busy = true;
      _backFace = card;
    });
    try {
      // Queue rows carry no history, and the 難字 check needs all of it.
      card.logs = await CardRepository.instance.logsFor(id);
      if (!mounted) return;
      final log = card.apply(rating: rating, scheduler: settings.scheduler);
      await CardRepository.instance.recordReview(card, log);
      if (!mounted) return;

      // Resolve the real next card while still showing this card's back.
      final update = await _prepareQueueAfterAnswer(answeredId: id);
      if (!mounted) return;
      if (update == null) {
        _setFlipped(false);
        await _reload();
        return;
      }

      final next = _headOfPrepared(update, id);
      if (next == null) {
        // Session finished — no next face to reveal.
        _setFlipped(false);
        _busy = false;
        _pendingUpdate = update;
        _commitPending();
        return;
      }

      // Hidden front becomes the next card; visible back stays the one just answered.
      // Clear busy now so「顯示答案」is not disabled for the whole flip animation.
      setState(() {
        _frontFace = next;
        _backFace = card;
        _frontShowsNext = true;
        _busy = false;
        _pendingUpdate = update;
      });

      // Flip back → reveals the next card's front.
      _setFlipped(false);
      await Future<void>.delayed(FlashcardView.flipDuration);
      if (!mounted || !identical(_pendingUpdate, update)) return;
      _commitPending();
    } catch (error) {
      card.memory = previousMemory;
      card.reps = previousReps;
      card.lapses = previousLapses;
      card.introducedAt = previousIntroducedAt;
      card.diagnosisRaw = previousDiagnosis;
      card.isDifficult = previousDifficult;
      card.logs = previousLogs;
      if (!mounted) return;
      setState(() {
        _busy = false;
        _frontFace = null;
        _backFace = null;
        _frontShowsNext = _flipped.value;
      });
      await showIosToast(context, '無法儲存評分：$error');
    }
  }

  /// Make the prepared queue the visible one. Does nothing when none waits.
  void _commitPending() {
    final update = _pendingUpdate;
    if (update == null) return;
    setState(() {
      _pendingUpdate = null;
      _sessionCards = update.session;
      _dealtOrder = update.dealt;
      _now = update.moment;
      _newAllowance = update.allowance;
      _totalDue = update.totalDue;
      _nextDueDate = update.nextDue;
      _reviewedToday = update.reviewedToday;
      _frontFace = null;
      _backFace = null;
      _frontShowsNext = false;
    });
    _armTimers();
    widget.onQueueChanged?.call();
  }

  /// Build the post-answer queue (no UI update yet).
  Future<_QueueUpdate?> _prepareQueueAfterAnswer({
    required int answeredId,
  }) async {
    final generation = ++_generation;
    final settings = _settings ?? context.read<SettingsStore>();
    final repo = CardRepository.instance;
    final moment = DateTime.now();
    final tag = _tag;
    final previousIds = [
      for (final card in _visibleQueue())
        if (card.id != null && card.id != answeredId) card.id!,
    ];

    try {
      final introduced = await repo.introducedToday(moment);
      final allowance = max(0, settings.newCardsPerDay - introduced);
      final session = await repo.fetchStudyQueue(
        tag: tag,
        now: moment,
        newLimit: allowance,
      );
      final nextDue = await repo.nextDueDate(tag: tag, now: moment);
      final reviewed = await repo.reviewedToday(tag: tag, now: moment);
      if (!mounted || generation != _generation) return null;

      var dealt = _withNewcomers(_dealtOrder, session);
      dealt = _keepCurrentCard(
        dealt: dealt,
        previousIds: previousIds,
        session: session,
        moment: moment,
        allowance: allowance,
      );

      final dueInTag = session
          .where((card) => !card.isNew && !card.due.isAfter(moment))
          .length;

      final ordered = _orderedQueue(
        cards: session,
        moment: moment,
        allowance: allowance,
        dealt: dealt,
      );
      await repo.attachStudyFaces(_facesFor(ordered, skipId: answeredId));
      if (!mounted || generation != _generation) return null;

      return _QueueUpdate(
        session: session,
        dealt: dealt,
        moment: moment,
        allowance: allowance,
        totalDue: _tag.isEmpty ? dueInTag : _totalDue,
        nextDue: nextDue,
        reviewedToday: reviewed,
      );
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.read<SettingsStore>();
    final queue = _didLoad ? _visibleQueue() : const <VocabCard>[];
    final tag = _tag;
    // Stays visible once the queue is done, so today's work can still be seen.
    final showProgress =
        _didLoad &&
        !_libraryIsEmpty &&
        !_scopedIsEmpty &&
        _reviewedToday + queue.length > 0;

    return ColoredBox(
      color: IosTheme.groupedBackground(context),
      child: SafeArea(
        // Honor HomeShell's dock reserve so「顯示答案」/ rating buttons
        // sit above the floating dock.
        bottom: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Row(
                children: [
                  if (_didLoad && _menu.isNotEmpty)
                    _TagPill(
                      label: tag.isEmpty ? '全部' : tag,
                      onTap: _showTagPicker,
                    )
                  else
                    const SizedBox(width: 1),
                  const Spacer(),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
              child: Text(
                '學習',
                style: TextStyle(
                  fontSize: 34,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.2,
                  height: 1.1,
                  color: IosTheme.label(context),
                ),
              ),
            ),
            if (showProgress)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
                child: _sessionProgress(queue.length),
              ),
            Expanded(child: _buildBody(context, settings, queue)),
          ],
        ),
      ),
    );
  }

  Future<void> _showTagPicker() async {
    // Answers since the last reload have changed the counts.
    try {
      final rows = await CardRepository.instance.studyIndex();
      if (!mounted) return;
      final built = _buildMenu(rows, DateTime.now());
      setState(() {
        _menu = built.entries;
        _totalDue = built.totalDue;
      });
    } catch (_) {
      // Older counts are still good enough to pick a tag.
      if (!mounted) return;
    }
    final tag = _tag;
    final picked = await showIosActionSheet<String>(
      context: context,
      title: '選擇標籤',
      actions: [
        IosActionSheetItem(
          label: '全部 · $_totalDue',
          value: '',
          isDefault: tag.isEmpty,
        ),
        for (final entry in _menu)
          IosActionSheetItem(
            label: '${entry.name} · ${entry.due}',
            value: entry.name,
            isDefault: tag == entry.name,
          ),
      ],
    );
    if (picked == null || !mounted) return;
    await _chooseTag(picked);
  }

  Widget _buildBody(
    BuildContext context,
    SettingsStore settings,
    List<VocabCard> queue,
  ) {
    if (_loading && !_didLoad) {
      return const Center(child: CupertinoActivityIndicator());
    }
    if (_error != null && _sessionCards.isEmpty && _libraryIsEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('無法載入學習佇列：$_error'),
            const SizedBox(height: 12),
            CupertinoButton.filled(onPressed: _reload, child: const Text('重試')),
          ],
        ),
      );
    }
    if (_libraryIsEmpty) return _emptyDeck();
    if (_scopedIsEmpty) return _emptyTag();
    if (queue.isEmpty) return _allDone(settings);
    return _session(context, settings, queue.first, queue);
  }

  Widget _session(
    BuildContext context,
    SettingsStore settings,
    VocabCard card,
    List<VocabCard> queue,
  ) {
    final backCard = _backFace ?? card;
    final frontCard = _frontShowsNext
        ? (_frontFace ?? _peekNext(backCard, queue))
        : (_frontFace ?? backCard);
    final previews = settings.scheduler.preview(backCard.memory, now: _now);

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 12),
      child: Column(
        children: [
          Expanded(
            child: FlashcardView(
              // Stable key so face content can change without remounting mid-flip.
              key: const ValueKey('study-flashcard'),
              frontCard: frontCard,
              backCard: backCard,
              isFlipped: _flipped,
            ),
          ),
          const SizedBox(height: 16),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 250),
            child: _showAnswer
                ? _ratingButtons(backCard, previews)
                : _ShowAnswerButton(
                    key: const ValueKey('show-answer'),
                    enabled: !_busy,
                    onPressed: () => _setFlipped(true),
                  ),
          ),
        ],
      ),
    );
  }

  /// Done today / (done today + still waiting). Short learning steps can grow the
  /// total, so the bar may ease back a little — same as Swift StudyView.
  Widget _sessionProgress(int remaining) {
    final total = _reviewedToday + remaining;
    final fraction = _reviewedToday / total;
    final secondary = IosTheme.secondaryLabel(context);
    final caption = TextStyle(
      fontSize: 13,
      color: secondary,
      fontFeatures: const [FontFeature.tabularFigures()],
    );

    return Semantics(
      label: '今天的進度',
      value: '已複習 $_reviewedToday 次，還剩 $remaining 張',
      child: Column(
        children: [
          IosProgressBar(value: fraction, height: 3),
          const SizedBox(height: 8),
          Row(
            children: [
              Text('今天 $_reviewedToday / $total', style: caption),
              const Spacer(),
              Text('還剩 $remaining', style: caption),
            ],
          ),
        ],
      ),
    );
  }

  Widget _ratingButtons(VocabCard card, Map<Rating, double> previews) {
    return Row(
      key: const ValueKey('ratings'),
      children: [
        for (final rating in Rating.valuesOrdered) ...[
          if (rating != Rating.again) const SizedBox(width: 8),
          Expanded(child: _ratingButton(card, rating, previews[rating] ?? 0)),
        ],
      ],
    );
  }

  Widget _ratingButton(VocabCard card, Rating rating, double interval) {
    final color = switch (rating) {
      Rating.again => CupertinoColors.systemRed,
      Rating.hard => CupertinoColors.systemOrange,
      Rating.good => CupertinoColors.activeBlue,
      Rating.easy => CupertinoColors.activeGreen,
    };
    final resolved = color.resolveFrom(context);
    return IosPressable(
      onTap: _busy ? null : () => _answer(card, rating),
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 120),
        opacity: _busy ? 0.45 : 1,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: resolved,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 2),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  rating.label,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 14,
                    color: CupertinoColors.white,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  IntervalFormatter.short(interval),
                  style: const TextStyle(
                    fontSize: 11,
                    color: CupertinoColors.white,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _emptyDeck() {
    return const _EmptyState(
      icon: CupertinoIcons.tray,
      title: '還沒有單字',
      message: '先到「單字庫」分頁用 JSON 或 CSV 匯入，或手動新增一張卡片。',
    );
  }

  Widget _emptyTag() {
    return const _EmptyState(
      icon: CupertinoIcons.tag,
      title: '這個標籤沒有單字',
      message: '左上角換一個標籤，或到單字庫幫卡片加上標籤。',
    );
  }

  Widget _allDone(SettingsStore settings) {
    final tag = _tag;
    final next = _nextDueDate;
    final remaining = next == null
        ? null
        : max(0, next.difference(DateTime.now()).inSeconds);

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              CupertinoIcons.check_mark_circled_solid,
              size: 56,
              color: CupertinoColors.activeGreen.resolveFrom(context),
            ),
            const SizedBox(height: 18),
            Text(
              tag.isEmpty ? '目前沒有要複習的卡片' : '「$tag」目前沒有要複習的卡片',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w600,
                color: IosTheme.label(context),
              ),
            ),
            if (remaining != null) ...[
              const SizedBox(height: 16),
              Text(
                '下一張卡片',
                style: TextStyle(
                  fontSize: 13,
                  color: IosTheme.secondaryLabel(context),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                _countdown(remaining),
                style: TextStyle(
                  fontSize: 28,
                  fontWeight: FontWeight.w600,
                  color: IosTheme.label(context),
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
            if (_newAllowance == 0 && _newInScope > 0) ...[
              const SizedBox(height: 16),
              Text(
                '今天的新卡額度（${settings.newCardsPerDay} 張）已用完。到「設定」可以調整。',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13,
                  color: IosTheme.secondaryLabel(context),
                ),
              ),
            ],
            if (_waitingOutsideTag > 0) ...[
              const SizedBox(height: 12),
              Text(
                '其他標籤還有 $_waitingOutsideTag 張待學習。左上角可以換標籤。',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13,
                  color: IosTheme.secondaryLabel(context),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  String _countdown(int totalSeconds) {
    if (totalSeconds >= 3600) {
      final hours = totalSeconds ~/ 3600;
      final minutes = (totalSeconds % 3600) ~/ 60;
      return '$hours 小時 ${minutes.toString().padLeft(2, '0')} 分';
    }
    final minutes = totalSeconds ~/ 60;
    final seconds = totalSeconds % 60;
    return '${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({
    required this.icon,
    required this.title,
    required this.message,
  });

  final IconData icon;
  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 56, color: IosTheme.secondaryLabel(context)),
            const SizedBox(height: 16),
            Text(
              title,
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w600,
                color: IosTheme.label(context),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 15,
                color: IosTheme.secondaryLabel(context),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TagPill extends StatelessWidget {
  const _TagPill({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return IosPressable(
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: IosTheme.secondarySystemFill(context),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 6, 12, 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                CupertinoIcons.tag_fill,
                size: 14,
                color: IosTheme.secondaryLabel(context),
              ),
              const SizedBox(width: 5),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 140),
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: IosTheme.label(context),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ShowAnswerButton extends StatelessWidget {
  const _ShowAnswerButton({
    required this.enabled,
    required this.onPressed,
    super.key,
  });

  final bool enabled;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return IosPressable(
      onTap: enabled ? onPressed : null,
      borderRadius: BorderRadius.circular(18),
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 120),
        opacity: enabled ? 1 : 0.45,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: IosTheme.studyAction,
            borderRadius: BorderRadius.circular(18),
          ),
          child: const SizedBox(
            width: double.infinity,
            height: 54,
            child: Center(
              child: Text(
                '顯示答案',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: CupertinoColors.white,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
