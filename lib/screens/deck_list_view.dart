import 'dart:async';
import 'dart:math';

import 'package:flutter/cupertino.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vocab/data/card_repository.dart';
import 'package:vocab/fsrs/fsrs.dart';
import 'package:vocab/models/card_diagnosis.dart';
import 'package:vocab/models/vocab_card.dart';
import 'package:vocab/models/vocab_tags.dart';
import 'package:vocab/screens/card_detail_view.dart';
import 'package:vocab/screens/card_editor_view.dart';
import 'package:vocab/screens/import_view.dart';
import 'package:vocab/theme/ios_theme.dart';
import 'package:vocab/widgets/ios_ui.dart';
import 'package:vocab/widgets/tag_chip.dart';

/// Deck order. Random follows the order stored on each card.
enum _DeckSort {
  shuffle,
  createdNewest,
  createdOldest,
  studiedNewest,
  studiedOldest,
  gojuonForward,
  gojuonReverse;

  String get storageValue => name;
}

class _TagChoice {
  const _TagChoice(this.name, this.count);

  final String name;
  final int count;
}

/// Browse, search, filter, and sort the deck.
class DeckListView extends StatefulWidget {
  const DeckListView({super.key, this.isActive = true});

  /// When this screen sits in a tab, reload each time it becomes visible.
  final bool isActive;

  @override
  State<DeckListView> createState() => _DeckListViewState();
}

class _DeckListViewState extends State<DeckListView> {
  static const _pageSize = 25;
  static const _tagKey = 'deckTagFilter';
  static const _sortKey = 'deckSort';

  final TextEditingController _search = TextEditingController();
  Timer? _searchTimer;

  bool _didLoad = false;
  bool _loading = true;
  bool _prefsReady = false;
  Object? _error;

  String _selectedTag = '';
  _DeckSort _sort = _DeckSort.shuffle;
  int _page = 0;
  int _libraryCount = 0;
  int _statusCount = 0;
  List<VocabCard> _pageCards = [];
  int _matchCount = 0;
  List<_TagChoice> _tagChoices = [];
  List<String> _libraryTagNames = [];
  int _generation = 0;
  int _fetchGeneration = 0;

  /// In-memory deck snapshot so search / tag / sort / paging skip SQLite.
  List<VocabCard>? _libraryCache;

  /// Per-launch random order for 「隨機」sort. Fresh keys each app process.
  final Map<int, double> _sessionShuffle = {};
  final Random _shuffleRng = Random();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && widget.isActive) _reload();
    });
  }

  @override
  void didUpdateWidget(covariant DeckListView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isActive && !oldWidget.isActive) {
      // Soft refresh: keep cached rows on screen, refresh SQLite in background.
      _reload(forceFetch: true);
    }
  }

  @override
  void dispose() {
    _searchTimer?.cancel();
    _search.dispose();
    super.dispose();
  }

  bool _matches(VocabCard card, String tag) =>
      CardRepository.instance.matchesTag(card, tag);

  void _ensureSessionShuffle(List<VocabCard> library) {
    for (final card in library) {
      final id = card.id;
      if (id == null) continue;
      _sessionShuffle.putIfAbsent(id, _shuffleRng.nextDouble);
    }
  }

  double _shuffleKey(VocabCard card) {
    final id = card.id;
    if (id == null) return card.deckOrder;
    return _sessionShuffle[id] ?? card.deckOrder;
  }

  List<VocabCard> _applySort(List<VocabCard> cards, _DeckSort sort) {
    final sorted = [...cards];
    int createdDesc(VocabCard a, VocabCard b) => b.createdAt.compareTo(a.createdAt);
    switch (sort) {
      case _DeckSort.shuffle:
        sorted.sort((a, b) {
          final byShuffle = _shuffleKey(a).compareTo(_shuffleKey(b));
          return byShuffle != 0 ? byShuffle : createdDesc(a, b);
        });
      case _DeckSort.createdNewest:
        sorted.sort(createdDesc);
      case _DeckSort.createdOldest:
        sorted.sort((a, b) => a.createdAt.compareTo(b.createdAt));
      case _DeckSort.studiedNewest:
        sorted.sort((a, b) => _compareStudied(a, b, newest: true));
      case _DeckSort.studiedOldest:
        sorted.sort((a, b) => _compareStudied(a, b, newest: false));
      case _DeckSort.gojuonForward:
        sorted.sort((a, b) {
          final byKana = a.kanaOrder.compareTo(b.kanaOrder);
          return byKana != 0 ? byKana : a.createdAt.compareTo(b.createdAt);
        });
      case _DeckSort.gojuonReverse:
        sorted.sort((a, b) {
          final byKana = b.kanaOrder.compareTo(a.kanaOrder);
          return byKana != 0 ? byKana : b.createdAt.compareTo(a.createdAt);
        });
    }
    return sorted;
  }

  int _compareStudied(VocabCard a, VocabCard b, {required bool newest}) {
    final left = a.lastReview;
    final right = b.lastReview;
    if (left == null && right == null) return b.createdAt.compareTo(a.createdAt);
    if (left == null) return newest ? 1 : -1;
    if (right == null) return newest ? -1 : 1;
    final byReview = newest ? right.compareTo(left) : left.compareTo(right);
    if (byReview != 0) return byReview;
    return b.createdAt.compareTo(a.createdAt);
  }

  List<String> _libraryNames(List<VocabCard> cards) {
    final present = <String>{};
    var hasDifficult = false;
    for (final card in cards) {
      if (card.isDifficult) hasDifficult = true;
      for (final tag in card.groupingTags) {
        present.add(VocabTags.identity(tag));
      }
    }
    // Same order as Vocab: groupOrder, then 困難單字 at the end of the name list
    // (choices still pin it at the front of the filter bar).
    final names = <String>[
      for (final name in VocabTags.groupOrder)
        if (present.contains(VocabTags.identity(name))) name,
    ];
    if (hasDifficult) names.add(CardLeech.filterName);
    return names;
  }

  List<_TagChoice> _choicesFor(List<VocabCard> matched, List<String> names) {
    final counts = <String, int>{};
    var difficult = 0;
    for (final card in matched) {
      if (card.isDifficult) difficult += 1;
      for (final tag in card.groupingTags) {
        final key = VocabTags.identity(tag);
        counts[key] = (counts[key] ?? 0) + 1;
      }
    }
    final choices = <_TagChoice>[];
    if (names.contains(CardLeech.filterName) && difficult > 0) {
      choices.add(_TagChoice(CardLeech.filterName, difficult));
    }
    for (final name in names) {
      if (name == CardLeech.filterName) continue;
      final count = counts[VocabTags.identity(name)] ?? 0;
      if (count > 0) choices.add(_TagChoice(name, count));
    }
    return choices;
  }

  Future<void> _persist() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_tagKey, _selectedTag);
    await prefs.setString(_sortKey, _sort.storageValue);
  }

  /// [forceFetch] re-reads SQLite. Otherwise reuse [_libraryCache] so search /
  /// tag / sort / paging stay off the disk path.
  Future<void> _reload({bool forceFetch = false}) async {
    final generation = ++_generation;
    final repo = CardRepository.instance;

    if (!_prefsReady) {
      final prefs = await SharedPreferences.getInstance();
      if (!mounted || generation != _generation) return;
      _selectedTag = prefs.getString(_tagKey) ?? '';
      // Each app launch starts the deck in random order.
      _sort = _DeckSort.shuffle;
      await prefs.setString(_sortKey, _sort.storageValue);
      _prefsReady = true;
    }

    // Paint from cache immediately (tab switch / filter) while a fetch runs.
    if (_libraryCache != null) {
      _applyLibrary(_libraryCache!, generation: generation);
    } else if (mounted && generation == _generation) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }

    if (!forceFetch && _libraryCache != null) return;

    // A search or tag change during the read must not discard fresh rows.
    final fetch = ++_fetchGeneration;
    try {
      final library = await repo.deckListCards();
      if (!mounted || fetch != _fetchGeneration) return;
      _libraryCache = library;
      _applyLibrary(library, generation: _generation);
    } catch (error) {
      if (!mounted || fetch != _fetchGeneration) return;
      setState(() {
        _loading = false;
        _error = error;
        _didLoad = true;
      });
    }
  }

  void _applyLibrary(List<VocabCard> library, {required int generation}) {
    if (!mounted || generation != _generation) return;

    _ensureSessionShuffle(library);

    final libraryCount = library.length;
    final names = _libraryNames(library);
    final q = _search.text.trim().toLowerCase();
    // search_blob is already lowercased at write time.
    final matched = q.isEmpty
        ? library
        : library
            .where((card) =>
                card.searchBlob.contains(q) ||
                card.expression.toLowerCase().contains(q) ||
                card.meaning.toLowerCase().contains(q) ||
                card.displayReading.toLowerCase().contains(q))
            .toList();

    var tag = _selectedTag.trim();
    var clearTag = false;
    if (tag.isNotEmpty &&
        !names.any(
            (name) => VocabTags.identity(name) == VocabTags.identity(tag))) {
      tag = '';
      clearTag = true;
    }

    var choices = _choicesFor(matched, names);
    if (tag.isNotEmpty &&
        !choices.any((choice) =>
            VocabTags.identity(choice.name) == VocabTags.identity(tag))) {
      choices = [
        ...choices,
        _TagChoice(tag, matched.where((card) => _matches(card, tag)).length),
      ];
    }

    final filtered =
        tag.isEmpty ? matched : matched.where((c) => _matches(c, tag)).toList();
    final sorted = _applySort(filtered, _sort);
    final pages =
        sorted.isEmpty ? 1 : (sorted.length + _pageSize - 1) ~/ _pageSize;
    final page = _page.clamp(0, pages - 1).toInt();
    final start = page * _pageSize;
    final end = (start + _pageSize).clamp(0, sorted.length);

    setState(() {
      if (clearTag) _selectedTag = '';
      _libraryCount = libraryCount;
      _libraryTagNames = names;
      _tagChoices = choices;
      _statusCount = matched.length;
      _matchCount = sorted.length;
      _page = page;
      _pageCards = sorted.sublist(start, end);
      _loading = false;
      _error = null;
      _didLoad = true;
    });
    if (clearTag) _persist();
  }

  void _invalidateLibraryCache() {
    _libraryCache = null;
  }

  void _scheduleSearch(String value) {
    _searchTimer?.cancel();
    _searchTimer = Timer(const Duration(milliseconds: 160), () {
      if (!mounted) return;
      setState(() => _page = 0);
      _reload();
    });
  }

  Future<void> _setTag(String tag) async {
    setState(() {
      _selectedTag = tag;
      _page = 0;
    });
    await _persist();
    await _reload();
  }

  Future<void> _setSort(_DeckSort sort) async {
    setState(() {
      _sort = sort;
      _page = 0;
    });
    await _persist();
    await _reload();
  }

  Future<void> _openImport() async {
    await pushCupertino(context, const ImportView());
    if (!mounted) return;
    _invalidateLibraryCache();
    await _reload(forceFetch: true);
  }

  Future<void> _openEditor() async {
    await pushCupertino(context, const CardEditorView());
    if (!mounted) return;
    _invalidateLibraryCache();
    await _reload(forceFetch: true);
  }

  Future<void> _openCard(VocabCard card) async {
    final id = card.id;
    if (id == null) return;
    FocusManager.instance.primaryFocus?.unfocus();
    var dirty = false;
    // Draggable sheet: pull down (or fling) to shrink and dismiss.
    final changed = await showIosDraggableSheet<bool>(
      context: context,
      builder: (ctx, scrollController) => CardDetailView(
        cardId: id,
        scrollController: scrollController,
        onChanged: () => dirty = true,
      ),
    );
    // Only rebuild the deck list when the card was edited / deleted / 難字 cleared.
    if (mounted && (changed == true || dirty)) {
      _invalidateLibraryCache();
      await _reload(forceFetch: true);
    }
  }

  Future<void> _openSortMenu() async {
    String directionLabel({
      required String title,
      required _DeckSort ascending,
      required _DeckSort descending,
      required String ascendingTitle,
      required String descendingTitle,
    }) {
      final goingUp = _sort == ascending;
      final active = goingUp || _sort == descending;
      final direction = goingUp ? ascendingTitle : descendingTitle;
      return active ? '$title · $direction' : title;
    }

    _DeckSort nextDirection({
      required _DeckSort ascending,
      required _DeckSort descending,
      required _DeckSort initial,
    }) {
      return _sort == ascending
          ? descending
          : _sort == descending
              ? ascending
              : initial;
    }

    final picked = await showIosActionSheet<_DeckSort>(
      context: context,
      title: '排序',
      actions: [
        IosActionSheetItem(
          label: '隨機',
          value: _DeckSort.shuffle,
          isDefault: _sort == _DeckSort.shuffle,
        ),
        IosActionSheetItem(
          label: directionLabel(
            title: '建立時間',
            ascending: _DeckSort.createdOldest,
            descending: _DeckSort.createdNewest,
            ascendingTitle: '舊到新',
            descendingTitle: '新到舊',
          ),
          value: nextDirection(
            ascending: _DeckSort.createdOldest,
            descending: _DeckSort.createdNewest,
            initial: _DeckSort.createdNewest,
          ),
          isDefault: _sort == _DeckSort.createdOldest ||
              _sort == _DeckSort.createdNewest,
        ),
        IosActionSheetItem(
          label: directionLabel(
            title: '學習時間',
            ascending: _DeckSort.studiedOldest,
            descending: _DeckSort.studiedNewest,
            ascendingTitle: '舊到新',
            descendingTitle: '新到舊',
          ),
          value: nextDirection(
            ascending: _DeckSort.studiedOldest,
            descending: _DeckSort.studiedNewest,
            initial: _DeckSort.studiedNewest,
          ),
          isDefault: _sort == _DeckSort.studiedOldest ||
              _sort == _DeckSort.studiedNewest,
        ),
        IosActionSheetItem(
          label: directionLabel(
            title: '五十音',
            ascending: _DeckSort.gojuonForward,
            descending: _DeckSort.gojuonReverse,
            ascendingTitle: 'あ → ん',
            descendingTitle: 'ん → あ',
          ),
          value: nextDirection(
            ascending: _DeckSort.gojuonForward,
            descending: _DeckSort.gojuonReverse,
            initial: _DeckSort.gojuonForward,
          ),
          isDefault: _sort == _DeckSort.gojuonForward ||
              _sort == _DeckSort.gojuonReverse,
        ),
      ],
    );
    if (picked != null) await _setSort(picked);
  }

  @override
  Widget build(BuildContext context) {
    return CupertinoPageScaffold(
      backgroundColor: IosTheme.groupedBackground(context),
      child: CustomScrollView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        slivers: [
          CupertinoSliverNavigationBar(
            largeTitle: const Text('單字庫'),
            border: null,
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                CupertinoButton(
                  padding: EdgeInsets.zero,
                  onPressed: _openImport,
                  child: const Icon(CupertinoIcons.square_arrow_down),
                ),
                CupertinoButton(
                  padding: EdgeInsets.zero,
                  onPressed: _openEditor,
                  child: const Icon(CupertinoIcons.plus),
                ),
              ],
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: CupertinoSearchTextField(
                controller: _search,
                placeholder: '搜尋單字、讀音、意思或標籤',
                onChanged: _scheduleSearch,
              ),
            ),
          ),
          if (_didLoad && _libraryCount > 0 && _showsTagBar)
            SliverToBoxAdapter(child: _tagBar(context)),
          ..._bodySlivers(context),
          // Clearance for the floating dock (HomeShell injects it into padding).
          SliverToBoxAdapter(
            child: SizedBox(height: MediaQuery.paddingOf(context).bottom + 8),
          ),
        ],
      ),
    );
  }

  bool get _showsTagBar => _libraryTagNames.isNotEmpty || _selectedTag.isNotEmpty;

  Widget _tagBar(BuildContext context) {
    final selectedKey = VocabTags.identity(_selectedTag);
    _TagChoice? pinned;
    if (_selectedTag.isNotEmpty) {
      for (final choice in _tagChoices) {
        if (VocabTags.identity(choice.name) == selectedKey) {
          pinned = choice;
          break;
        }
      }
    }
    final others = [
      for (final choice in _tagChoices)
        if (pinned == null || VocabTags.identity(choice.name) != selectedKey) choice,
    ];

    return SizedBox(
      height: 40,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        children: [
          if (pinned != null)
            _filterChip(
              title: pinned.name,
              count: pinned.count,
              tint: _tintFor(pinned.name),
              selected: true,
              onTap: () => _setTag(''),
            ),
          _filterChip(
            title: '全部',
            count: _statusCount,
            tint: IosTheme.accent,
            selected: _selectedTag.isEmpty,
            onTap: () => _setTag(''),
          ),
          for (final choice in others)
            _filterChip(
              title: choice.name,
              count: choice.count,
              tint: _tintFor(choice.name),
              selected: false,
              onTap: () => _setTag(choice.name),
            ),
        ],
      ),
    );
  }

  Color _tintFor(String name) {
    if (CardLeech.isFilter(name)) {
      return CupertinoColors.destructiveRed.resolveFrom(context);
    }
    return VocabTags.kindOf(name)?.color() ??
        CupertinoColors.systemGrey.resolveFrom(context);
  }

  Widget _filterChip({
    required String title,
    required int count,
    required Color tint,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 6),
      child: IosPressable(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: selected
                ? tint.withValues(alpha: 0.2)
                : IosTheme.secondarySystemFill(context),
            borderRadius: BorderRadius.circular(999),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: title,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: selected ? tint : IosTheme.label(context),
                    ),
                  ),
                  TextSpan(
                    text: ' $count',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: selected ? tint : IosTheme.secondaryLabel(context),
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _bodySlivers(BuildContext context) {
    if (_loading && !_didLoad) {
      return const [
        SliverFillRemaining(
          hasScrollBody: false,
          child: Center(child: CupertinoActivityIndicator()),
        ),
      ];
    }
    if (_error != null && _pageCards.isEmpty && _libraryCount == 0) {
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '無法載入單字庫：$_error',
                  style: TextStyle(color: IosTheme.label(context)),
                ),
                const SizedBox(height: 12),
                CupertinoButton.filled(
                  onPressed: _reload,
                  child: const Text('重試'),
                ),
              ],
            ),
          ),
        ),
      ];
    }
    if (_libraryCount == 0) {
      return [
        SliverFillRemaining(hasScrollBody: false, child: _emptyLibrary()),
      ];
    }
    if (_matchCount == 0) {
      return [
        SliverFillRemaining(hasScrollBody: false, child: _emptyMatches()),
      ];
    }
    return _listSlivers(context);
  }

  Widget _emptyLibrary() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              CupertinoIcons.book,
              size: 56,
              color: IosTheme.secondaryLabel(context),
            ),
            const SizedBox(height: 16),
            Text(
              '單字庫是空的',
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w600,
                color: IosTheme.label(context),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              '用 JSON 或 CSV 匯入一整批單字，或手動新增一張。',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 15,
                color: IosTheme.secondaryLabel(context),
              ),
            ),
            const SizedBox(height: 20),
            CupertinoButton.filled(
              onPressed: _openImport,
              child: const Text('匯入單字'),
            ),
            const SizedBox(height: 8),
            CupertinoButton(
              onPressed: _openEditor,
              child: const Text('手動新增'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _emptyMatches() {
    final query = _search.text.trim();
    final message = query.isNotEmpty
        ? '換個關鍵字，或清掉搜尋。'
        : (_selectedTag.isNotEmpty ? '「$_selectedTag」底下沒有卡片。' : '沒有卡片。');
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              CupertinoIcons.line_horizontal_3_decrease_circle,
              size: 56,
              color: IosTheme.secondaryLabel(context),
            ),
            const SizedBox(height: 16),
            Text(
              '沒有符合的卡片',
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

  List<Widget> _listSlivers(BuildContext context) {
    final pages = _matchCount == 0 ? 1 : (_matchCount + _pageSize - 1) ~/ _pageSize;
    final index = _page.clamp(0, pages - 1).toInt();
    final start = index * _pageSize;
    final end = (start + _pageCards.length).clamp(0, _matchCount);
    final dividerColor = IosTheme.separator(context);
    return [
      SliverToBoxAdapter(
        child: _pageCaption(
          start: start,
          end: end,
          total: _matchCount,
          index: index,
          pages: pages,
        ),
      ),
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
        sliver: SliverToBoxAdapter(
          child: IosInsetSurface(
            borderRadius: 12,
            child: Column(
              children: [
                for (var i = 0; i < _pageCards.length; i++) ...[
                  if (i > 0)
                    Container(
                      height: 0.5,
                      margin: const EdgeInsets.only(left: 16),
                      color: dividerColor,
                    ),
                  _DeckRow(
                    card: _pageCards[i],
                    onTap: () => _openCard(_pageCards[i]),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
      if (pages > 1)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: _pageCaption(
              start: start,
              end: end,
              total: _matchCount,
              index: index,
              pages: pages,
              showSort: false,
            ),
          ),
        ),
    ];
  }

  Widget _pageCaption({
    required int start,
    required int end,
    required int total,
    required int index,
    required int pages,
    bool showSort = true,
  }) {
    final range = total <= _pageSize ? '$total 張卡片' : '第 ${start + 1}–$end 張，共 $total 張';
    final caption = _selectedTag.isEmpty ? range : '$range · $_selectedTag';
    final activeSort = _sort != _DeckSort.shuffle;
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 4, 4, 4),
      child: Row(
        children: [
          if (pages > 1)
            CupertinoButton(
              padding: EdgeInsets.zero,
              onPressed: index > 0
                  ? () {
                      setState(() => _page = index - 1);
                      _reload();
                    }
                  : null,
              child: const Icon(CupertinoIcons.chevron_left),
            ),
          Expanded(
            child: Text(
              caption,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13,
                color: IosTheme.secondaryLabel(context),
              ),
            ),
          ),
          if (showSort)
            CupertinoButton(
              padding: EdgeInsets.zero,
              onPressed: _openSortMenu,
              child: Icon(
                activeSort
                    ? CupertinoIcons.arrow_up_arrow_down_circle_fill
                    : CupertinoIcons.arrow_up_arrow_down,
              ),
            )
          else
            const SizedBox(width: 48),
          if (pages > 1)
            CupertinoButton(
              padding: EdgeInsets.zero,
              onPressed: index < pages - 1
                  ? () {
                      setState(() => _page = index + 1);
                      _reload();
                    }
                  : null,
              child: const Icon(CupertinoIcons.chevron_right),
            ),
        ],
      ),
    );
  }
}

class _DeckRow extends StatelessWidget {
  const _DeckRow({required this.card, required this.onTap});

  final VocabCard card;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final secondary = IosTheme.secondaryLabel(context);
    final tertiary = IosTheme.tertiaryLabel(context);
    final reading = card.displayReading;
    final leechColor = CupertinoColors.destructiveRed.resolveFrom(context);
    return IosPressable(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    card.expression,
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w600,
                      color: IosTheme.label(context),
                    ),
                  ),
                ),
                if (card.isDifficult) ...[
                  Icon(CupertinoIcons.circle_fill, size: 8, color: leechColor),
                  const SizedBox(width: 4),
                  Text(
                    '難字',
                    style: TextStyle(
                      fontSize: 12,
                      color: leechColor,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(width: 6),
                ],
                _StateBadge(card: card),
              ],
            ),
            const SizedBox(height: 2),
            Text.rich(
              TextSpan(
                children: [
                  if (reading.isNotEmpty)
                    TextSpan(text: reading, style: TextStyle(color: secondary)),
                  if (reading.isNotEmpty && card.meaning.isNotEmpty)
                    TextSpan(text: '・', style: TextStyle(color: tertiary)),
                  TextSpan(
                    text: card.meaning,
                    style: TextStyle(color: IosTheme.label(context)),
                  ),
                ],
              ),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            if (card.groupingTags.isNotEmpty) ...[
              const SizedBox(height: 6),
              Wrap(
                spacing: 4,
                runSpacing: 4,
                children: [
                  for (final tag in card.groupingTags)
                    TagChip(label: tag, kind: VocabTags.kindOf(tag)),
                ],
              ),
            ],
            const SizedBox(height: 4),
            Text(
              _statusLine(card),
              style: TextStyle(
                fontSize: 12,
                color: tertiary,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _statusLine(VocabCard card) {
    if (card.isNew) return '尚未學習';
    final parts = <String>['下次：${_dueDescription(card.due)}'];
    final stability = card.stability;
    if (stability != null) parts.add('S ${stability.toStringAsFixed(1)}');
    final difficulty = card.difficulty;
    if (difficulty != null) parts.add('D ${difficulty.toStringAsFixed(1)}');
    return parts.join('  ');
  }

  String _dueDescription(DateTime due) {
    final now = DateTime.now();
    if (!due.isAfter(now)) return '現在';
    final delta = due.difference(now);
    if (delta.inMinutes < 60) return '${delta.inMinutes.clamp(1, 59)} 分鐘後';
    if (delta.inHours < 24) return '${delta.inHours} 小時後';
    if (delta.inDays < 30) return '${delta.inDays} 天後';
    return DateFormat('y/M/d').format(due);
  }
}

class _StateBadge extends StatelessWidget {
  const _StateBadge({required this.card});

  final VocabCard card;

  @override
  Widget build(BuildContext context) {
    final label = card.isNew ? '新卡' : card.state.label;
    final color = card.isNew
        ? CupertinoColors.systemGreen.resolveFrom(context)
        : switch (card.state) {
            FSRSState.learning => CupertinoColors.systemOrange.resolveFrom(context),
            FSRSState.review => CupertinoColors.systemBlue.resolveFrom(context),
            FSRSState.relearning =>
              CupertinoColors.systemRed.resolveFrom(context),
          };
    return DecoratedBox(
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            color: color,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}
