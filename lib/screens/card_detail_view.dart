import 'dart:convert';

import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:vocab/data/card_repository.dart';
import 'package:vocab/fsrs/settings_store.dart';
import 'package:vocab/models/grammar_point.dart';
import 'package:vocab/models/japanese_verb_conjugator.dart';
import 'package:vocab/models/vocab_card.dart';
import 'package:vocab/screens/card_editor_view.dart';
import 'package:vocab/screens/grammar_point_view.dart';
import 'package:vocab/theme/ios_theme.dart';
import 'package:vocab/widgets/grammar_detail.dart';
import 'package:vocab/widgets/ios_ui.dart';
import 'package:vocab/widgets/japanese_text.dart';
import 'package:vocab/widgets/meaning_text.dart';
import 'package:vocab/widgets/tag_badge_rows.dart';
import 'package:vocab/widgets/transitive_pair_detail.dart';

/// One card: reading, meaning, example, tags, and the 難字 note.
class CardDetailView extends StatefulWidget {
  const CardDetailView({
    super.key,
    required this.cardId,
    this.scrollController,
    this.onChanged,
  });

  final int cardId;

  /// Optional shared controller when hosted in a scrollable sheet.
  final ScrollController? scrollController;

  /// Fired when the card is edited / deleted / 難字 cleared (sheet may pop without a result).
  final VoidCallback? onChanged;

  @override
  State<CardDetailView> createState() => _CardDetailViewState();
}

class _CardDetailViewState extends State<CardDetailView> {
  late int _shownId;
  VocabCard? _card;
  List<VocabCard> _readingMatches = [];
  List<VocabCard> _kanjiMatches = [];
  var _loading = true;
  var _showRaw = false;
  var _copied = false;
  /// True when the deck list should reload after this screen closes.
  var _changed = false;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _shownId = widget.cardId;
    _load();
  }

  void _pop() => Navigator.of(context).pop(_changed);

  void _markChanged() {
    if (_changed) return;
    _changed = true;
    widget.onChanged?.call();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final repo = CardRepository.instance;
      final card = await repo.getCard(_shownId, withLogs: false);
      if (!mounted) return;
      if (card == null) {
        setState(() {
          _card = null;
          _readingMatches = [];
          _kanjiMatches = [];
          _loading = false;
        });
        return;
      }
      final matches = await repo.cardsWithSameKanaOrder(
        card.kanaOrder,
        excludingId: card.id,
      );
      final sameKanji = await repo.cardsWithSameKanji(
        card,
        excluding: {for (final match in matches) match.id},
      );
      // 自他 partners have their own section on the same screen.
      final partners = {
        for (final p
            in VerbCardInfo.verbConjugation(card)?.counterparts ?? const [])
          p.verb,
      };
      if (!mounted) return;
      setState(() {
        _card = card;
        _readingMatches = matches;
        _kanjiMatches = [
          for (final match in sameKanji)
            if (!partners.contains(match.expression)) match,
        ];
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error;
        _loading = false;
      });
    }
  }

  Future<void> _edit() async {
    await pushCupertino<bool>(context, CardEditorView(cardId: _shownId));
    if (!mounted) return;
    // 移除難字 is stored at once, so even a cancelled edit may have changed it.
    _markChanged();
    _load();
  }

  Future<void> _clearLeech() async {
    final card = _card;
    if (card == null || !card.isDifficult) return;
    final ok = await showIosConfirm(
      context,
      title: '移除難字',
      body: '這張卡會從難字名單拿掉。之後的複習若又符合條件，會再標成難字。',
      confirmLabel: '移除難字',
    );
    if (!ok || !mounted) return;
    card.clearDiagnosis();
    await CardRepository.instance.updateSchedule(card);
    if (!mounted) return;
    _markChanged();
    setState(() {});
    await showIosToast(context, '已移除難字。');
  }

  void _showMatch(VocabCard match) {
    final id = match.id;
    if (id == null || id == _shownId) return;
    setState(() {
      _shownId = id;
      _showRaw = false;
    });
    _load();
  }

  void _openGrammarPoint(GrammarPayload source, GrammarPoint point) {
    final next = GrammarPayload(
      point: point,
      comparisonSets: source.comparisonSets,
      allPoints: source.allPoints,
    );
    pushCupertino<void>(
      context,
      GrammarPointView(payload: next),
    );
  }

  static String _titleForCard(VocabCard? card) {
    if (card != null && GrammarPayload.isGrammarTagged(card)) return '文法';
    return '單字';
  }

  bool get _inSheet => widget.scrollController != null;

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsStore>();
    // Sheet: drag grabber / list down to dismiss; also swipe left / 關閉.
    return PopScope(
      canPop: true,
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onHorizontalDragEnd: (details) {
          final v = details.primaryVelocity ?? 0;
          if (v < -400) _pop();
        },
        child: ColoredBox(
          color: IosTheme.groupedBackground(context),
          child: SafeArea(
            top: false,
            bottom: true,
            child: _body(settings),
          ),
        ),
      ),
    );
  }

  Widget _toolbar() {
    return Container(
      padding: const EdgeInsets.fromLTRB(4, 0, 4, 4),
      decoration: BoxDecoration(
        color: IosTheme.systemBackground(context),
        border: Border(
          bottom: BorderSide(
            color: IosTheme.separator(context).withValues(alpha: 0.45),
            width: 0.5,
          ),
        ),
      ),
      child: SizedBox(
        height: 44,
        child: Row(
          children: [
            CupertinoButton(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              onPressed: _pop,
              child: const Text('關閉'),
            ),
            Expanded(
              child: Text(
                _titleForCard(_card),
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                  // Dark mode → white; light mode → label black.
                  color: CupertinoColors.label.resolveFrom(context),
                ),
              ),
            ),
            if (_card == null)
              const SizedBox(width: 64)
            else
              CupertinoButton(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                onPressed: _edit,
                child: const Text('編輯'),
              ),
          ],
        ),
      ),
    );
  }

  List<Widget> _sheetHeaderSlivers() {
    if (!_inSheet) return const [];
    return [SliverToBoxAdapter(child: _toolbar())];
  }

  Widget _scrollableBody({required List<Widget> children}) {
    // Toolbar is inside the sheet scroll view so a pull from the top can
    // dismiss the whole card (all-or-nothing, no half detent).
    return CustomScrollView(
      controller: widget.scrollController,
      // Clamping avoids rubber-band fighting the sheet pull-to-dismiss.
      physics: const AlwaysScrollableScrollPhysics(
        parent: ClampingScrollPhysics(),
      ),
      slivers: [
        ..._sheetHeaderSlivers(),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
          sliver: SliverList(
            delegate: SliverChildListDelegate(children),
          ),
        ),
      ],
    );
  }

  Widget _body(SettingsStore settings) {
    if (_loading) {
      return CustomScrollView(
        controller: widget.scrollController,
        physics: const AlwaysScrollableScrollPhysics(
          parent: ClampingScrollPhysics(),
        ),
        slivers: [
          ..._sheetHeaderSlivers(),
          const SliverFillRemaining(
            hasScrollBody: false,
            child: Center(child: CupertinoActivityIndicator()),
          ),
        ],
      );
    }
    if (_error != null) {
      return CustomScrollView(
        controller: widget.scrollController,
        physics: const AlwaysScrollableScrollPhysics(
          parent: ClampingScrollPhysics(),
        ),
        slivers: [
          ..._sheetHeaderSlivers(),
          SliverFillRemaining(
            hasScrollBody: false,
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    '無法載入單字：$_error',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: IosTheme.label(context)),
                  ),
                  const SizedBox(height: 12),
                  CupertinoButton.filled(
                    onPressed: _load,
                    child: const Text('重試'),
                  ),
                ],
              ),
            ),
          ),
        ],
      );
    }
    final card = _card;
    if (card == null) {
      return CustomScrollView(
        controller: widget.scrollController,
        physics: const AlwaysScrollableScrollPhysics(
          parent: ClampingScrollPhysics(),
        ),
        slivers: [
          ..._sheetHeaderSlivers(),
          SliverFillRemaining(
            hasScrollBody: false,
            child: Center(
              child: Text(
                '找不到這張卡片',
                style: TextStyle(color: IosTheme.label(context)),
              ),
            ),
          ),
        ],
      );
    }
    final showWord = settings.showFuriganaOnBack;
    final showExample = settings.showFuriganaOnBack;
    final grammar = GrammarPayload.tryFromCard(card);
    if (grammar != null) {
      return CustomScrollView(
        controller: widget.scrollController,
        physics: const AlwaysScrollableScrollPhysics(
          parent: ClampingScrollPhysics(),
        ),
        slivers: [
          ..._sheetHeaderSlivers(),
          SliverToBoxAdapter(
            child: GrammarDetail(
              payload: grammar,
              card: card,
              showsFurigana: showExample,
              scrollable: false,
              onOpenRelatedCard: _showMatch,
              onOpenGrammarPoint: (point) => _openGrammarPoint(grammar, point),
              extra: _pairExtra(card, showTags: true),
            ),
          ),
        ],
      );
    }
    final conjugation = VerbCardInfo.verbConjugation(card);
    if (conjugation != null && conjugation.counterpart != null) {
      return CustomScrollView(
        controller: widget.scrollController,
        physics: const AlwaysScrollableScrollPhysics(
          parent: ClampingScrollPhysics(),
        ),
        slivers: [
          ..._sheetHeaderSlivers(),
          SliverToBoxAdapter(
            child: TransitivePairDetail(
              card: card,
              conjugation: conjugation,
              showsFuriganaOnWord: showWord,
              showsFuriganaOnExample: showExample,
              onReplace: _showMatch,
              readingMatches: _readingMatches,
              kanjiMatches: _kanjiMatches,
              onSelectMatch: _showMatch,
              extra: _pairExtra(card),
              scrollable: false,
            ),
          ),
        ],
      );
    }
    return _scrollableBody(
      children: [
        _section(
          context,
          child: Column(
            children: [
              JapaneseText(
                segments: card.segments,
                fontSize: 36,
                fontWeight: FontWeight.w500,
                showsFurigana: showWord,
              ),
              if (card.meaning.isNotEmpty) ...[
                const SizedBox(height: 12),
                Align(
                  alignment: Alignment.centerLeft,
                  child: MeaningText(card),
                ),
              ],
            ],
          ),
        ),
        if (card.leechVerdict != null) ...[
          const SizedBox(height: 12),
          _section(
            context,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      CupertinoIcons.circle_fill,
                      size: 8,
                      color: CupertinoColors.destructiveRed.resolveFrom(context),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      '難字 · ${card.leechVerdict!.label}',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: CupertinoColors.destructiveRed.resolveFrom(context),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  card.leechVerdict!.advice,
                  style: TextStyle(
                    fontSize: 13,
                    color: IosTheme.secondaryLabel(context),
                  ),
                ),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerLeft,
                  child: CupertinoButton(
                    padding: EdgeInsets.zero,
                    onPressed: _clearLeech,
                    child: const Text('移除難字'),
                  ),
                ),
              ],
            ),
          ),
        ],
        for (final (title, matches) in [
          ('相同讀音', _readingMatches),
          ('相同漢字', _kanjiMatches),
        ])
          if (matches.isNotEmpty) ...[
            const SizedBox(height: 16),
            _heading(context, title),
            _section(
              context,
              padding: EdgeInsets.zero,
              child: Column(
                children: [
                  _readingRow(context, card, isCurrent: true, showFurigana: showWord),
                  for (final match in matches) ...[
                    Container(
                      height: 0.5,
                      color: IosTheme.separator(context),
                    ),
                    _readingRow(
                      context,
                      match,
                      isCurrent: false,
                      showFurigana: showWord,
                      onTap: () => _showMatch(match),
                    ),
                  ],
                ],
              ),
            ),
          ],
        if (card.hasExample) ...[
          const SizedBox(height: 16),
          _heading(context, '例句'),
          _section(
            context,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                JapaneseText(
                  segments: card.exampleSegments,
                  fontSize: 18,
                  showsFurigana: showExample,
                  textAlign: TextAlign.start,
                ),
                if (card.exampleMeaning.isNotEmpty) ...[
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Container(
                      height: 0.5,
                      color: IosTheme.separator(context),
                    ),
                  ),
                  Text(
                    card.exampleMeaning,
                    style: TextStyle(
                      fontSize: 15,
                      color: IosTheme.secondaryLabel(context),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
        if (card.note.isNotEmpty) ...[
          const SizedBox(height: 16),
          _heading(context, '備註'),
          _section(
            context,
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                card.note,
                style: TextStyle(color: IosTheme.label(context)),
              ),
            ),
          ),
        ],
        if (conjugation != null && conjugation.lines.isNotEmpty) ...[
          const SizedBox(height: 16),
          _heading(context, '動詞變化'),
          _section(
            context,
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (var i = 0; i < conjugation.lines.length; i++) ...[
                  if (i > 0)
                    Container(
                      height: 0.5,
                      margin: const EdgeInsets.only(left: 16),
                      color: IosTheme.separator(context),
                    ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                    child: Row(
                      children: [
                        Text(
                          conjugation.lines[i].label,
                          style: TextStyle(color: IosTheme.label(context)),
                        ),
                        const Spacer(),
                        Text(
                          conjugation.lines[i].value,
                          style: TextStyle(
                            color: IosTheme.secondaryLabel(context),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
        if (card.partOfSpeech.isNotEmpty || card.tagBadges.isNotEmpty) ...[
          const SizedBox(height: 16),
          _heading(context, '標籤'),
          _section(
            context,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (card.partOfSpeech.isNotEmpty)
                  Text(
                    card.partOfSpeech,
                    style: TextStyle(
                      fontSize: 15,
                      color: IosTheme.secondaryLabel(context),
                    ),
                  ),
                if (card.tagBadges.isNotEmpty) ...[
                  if (card.partOfSpeech.isNotEmpty) const SizedBox(height: 8),
                  TagBadgeRows(badges: card.tagBadges),
                ],
              ],
            ),
          ),
        ],
        const SizedBox(height: 16),
        _heading(context, 'FSRS 排程狀態'),
        _section(
          context,
          child: Column(
            children: [
              _statRow('狀態', card.isNew ? '新卡' : card.state.label),
              _statRow('複習次數', '${card.reps}'),
              _statRow('忘記次數', '${card.lapses}'),
              if (card.stability != null)
                _statRow('Stability', '${card.stability!.toStringAsFixed(2)} 天'),
              if (card.difficulty != null)
                _statRow('Difficulty', '${card.difficulty!.toStringAsFixed(2)} / 10'),
              _statRow('下次複習', DateFormat('y/M/d HH:mm').format(card.due)),
            ],
          ),
        ),
        const SizedBox(height: 8),
        IosInsetSurface(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: CupertinoListTile(
            padding: EdgeInsets.zero,
            title: const Text('顯示原始資料'),
            trailing: CupertinoSwitch(
              value: _showRaw,
              onChanged: (value) => setState(() => _showRaw = value),
            ),
          ),
        ),
        if (_showRaw) ...[
          const SizedBox(height: 12),
          _rawBlock(card),
        ],
      ],
    );
  }

  Widget _pairExtra(VocabCard card, {bool showTags = false}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (card.leechVerdict != null) ...[
          _section(
            context,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      CupertinoIcons.circle_fill,
                      size: 8,
                      color: CupertinoColors.destructiveRed.resolveFrom(context),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      '難字 · ${card.leechVerdict!.label}',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: CupertinoColors.destructiveRed.resolveFrom(context),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  card.leechVerdict!.advice,
                  style: TextStyle(color: IosTheme.label(context)),
                ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: CupertinoButton(
                    padding: EdgeInsets.zero,
                    onPressed: _clearLeech,
                    child: const Text('移除難字'),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
        ],
        if (showTags &&
            (card.partOfSpeech.isNotEmpty || card.tagBadges.isNotEmpty)) ...[
          _heading(context, '標籤'),
          _section(
            context,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (card.partOfSpeech.isNotEmpty)
                  Text(
                    card.partOfSpeech,
                    style: TextStyle(
                      fontSize: 15,
                      color: IosTheme.secondaryLabel(context),
                    ),
                  ),
                if (card.tagBadges.isNotEmpty) ...[
                  if (card.partOfSpeech.isNotEmpty) const SizedBox(height: 8),
                  TagBadgeRows(badges: card.tagBadges),
                ],
              ],
            ),
          ),
          const SizedBox(height: 16),
        ],
        _heading(context, 'FSRS 排程狀態'),
        _section(
          context,
          child: Column(
            children: [
              _statRow('狀態', card.isNew ? '新卡' : card.state.label),
              _statRow('複習次數', '${card.reps}'),
              _statRow('忘記次數', '${card.lapses}'),
              if (card.stability != null)
                _statRow('Stability', '${card.stability!.toStringAsFixed(2)} 天'),
              if (card.difficulty != null)
                _statRow(
                  'Difficulty',
                  '${card.difficulty!.toStringAsFixed(2)} / 10',
                ),
              _statRow('下次複習', DateFormat('y/M/d HH:mm').format(card.due)),
            ],
          ),
        ),
        IosInsetSurface(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: CupertinoListTile(
            padding: EdgeInsets.zero,
            title: const Text('顯示原始資料'),
            trailing: CupertinoSwitch(
              value: _showRaw,
              onChanged: (value) => setState(() => _showRaw = value),
            ),
          ),
        ),
        if (_showRaw) ...[
          const SizedBox(height: 12),
          _rawBlock(card),
        ],
      ],
    );
  }

  Widget _readingRow(
    BuildContext context,
    VocabCard card, {
    required bool isCurrent,
    required bool showFurigana,
    VoidCallback? onTap,
  }) {
    final accent = CupertinoTheme.of(context).primaryColor;
    final body = Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Spacer(),
              if (isCurrent)
                Text(
                  '目前這個字',
                  style: TextStyle(
                    fontSize: 12,
                    color: accent,
                    fontWeight: FontWeight.w600,
                  ),
                )
              else if (onTap != null)
                Icon(
                  CupertinoIcons.chevron_right,
                  color: IosTheme.tertiaryLabel(context),
                ),
            ],
          ),
          JapaneseText(
            segments: card.segments,
            fontSize: 22,
            fontWeight: FontWeight.w700,
            showsFurigana: showFurigana,
            textAlign: TextAlign.start,
          ),
          if (card.meaning.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              card.meaning,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 15,
                color: IosTheme.secondaryLabel(context),
              ),
            ),
          ],
        ],
      ),
    );
    final colored = ColoredBox(
      color: isCurrent ? accent.withValues(alpha: 0.12) : const Color(0x00000000),
      child: body,
    );
    if (onTap == null) return colored;
    return IosPressable(onTap: onTap, child: colored);
  }

  Widget _statRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(color: IosTheme.label(context)),
            ),
          ),
          Text(
            value,
            style: TextStyle(
              fontSize: 15,
              color: IosTheme.secondaryLabel(context),
            ),
          ),
        ],
      ),
    );
  }

  Widget _rawBlock(VocabCard card) {
    final json = const JsonEncoder.withIndent('  ').convert({
      'expression': card.expression,
      'reading': card.reading,
      'furiganaMarkup': card.furiganaMarkup,
      'meaning': card.meaning,
      'exampleJapanese': card.exampleJapanese,
      'exampleMarkup': card.exampleMarkup,
      'exampleMeaning': card.exampleMeaning,
      'partOfSpeech': card.partOfSpeech,
      'tags': card.tags,
      'note': card.note,
      'kanaOrder': card.kanaOrder,
      'groupingIndex': card.groupingIndex,
      'searchBlob': card.searchBlob,
    });
    return IosInsetSurface(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Align(
            alignment: Alignment.centerRight,
            child: CupertinoButton(
              padding: EdgeInsets.zero,
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: json));
                if (!mounted) return;
                setState(() => _copied = true);
                Future<void>.delayed(const Duration(milliseconds: 1500), () {
                  if (mounted) setState(() => _copied = false);
                });
              },
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    _copied ? CupertinoIcons.check_mark : CupertinoIcons.doc_on_doc,
                    size: 16,
                  ),
                  const SizedBox(width: 6),
                  Text(_copied ? '已複製' : '複製'),
                ],
              ),
            ),
          ),
          Text(
            json,
            style: TextStyle(
              fontSize: 12,
              fontFamily: 'monospace',
              color: IosTheme.label(context),
            ),
          ),
        ],
      ),
    );
  }

  Widget _heading(BuildContext context, String title) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8, left: 4),
      child: Text(
        title,
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: IosTheme.secondaryLabel(context),
        ),
      ),
    );
  }

  Widget _section(
    BuildContext context, {
    required Widget child,
    EdgeInsetsGeometry padding = const EdgeInsets.all(16),
  }) {
    return IosInsetSurface(
      padding: padding,
      child: child,
    );
  }
}
