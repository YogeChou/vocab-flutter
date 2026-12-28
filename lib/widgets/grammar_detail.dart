import 'package:flutter/cupertino.dart';
import 'package:vocab/data/card_repository.dart';
import 'package:vocab/models/grammar_point.dart';
import 'package:vocab/models/vocab_card.dart';
import 'package:vocab/screens/comparison_set_view.dart';
import 'package:vocab/theme/ios_theme.dart';
import 'package:vocab/widgets/grammar_markup_text.dart';
import 'package:vocab/widgets/grammar_mistake_card.dart';
import 'package:vocab/widgets/ios_ui.dart';

/// Detail layout for a card tagged 文型, driven by [GrammarPayload].
class GrammarDetail extends StatelessWidget {
  const GrammarDetail({
    super.key,
    required this.payload,
    this.card,
    this.showsFurigana = true,
    this.scrollable = true,
    this.scrollController,
    this.extra,
    this.onOpenRelatedCard,
    this.onOpenGrammarPoint,
  });

  final GrammarPayload payload;
  final VocabCard? card;
  final bool showsFurigana;
  final bool scrollable;
  final ScrollController? scrollController;
  final Widget? extra;
  final ValueChanged<VocabCard>? onOpenRelatedCard;
  final ValueChanged<GrammarPoint>? onOpenGrammarPoint;

  GrammarPoint get point => payload.point;

  static const _accent = Color(grammarAccent);

  @override
  Widget build(BuildContext context) {
    final children = <Widget>[
      _headerCard(context),
      if (point.usages.isNotEmpty) ...[
        const SizedBox(height: 22),
        _usagesSection(context),
      ],
      if (point.examples.isNotEmpty) ...[
        const SizedBox(height: 22),
        _sectionLabel(context, '例句'),
        const SizedBox(height: 8),
        for (var i = 0; i < point.examples.length; i++) ...[
          if (i > 0) const SizedBox(height: 10),
          _exampleCard(context, point.examples[i]),
        ],
      ],
      if (point.commonMistakes.isNotEmpty) ...[
        const SizedBox(height: 22),
        _sectionLabel(context, '常見錯誤'),
        const SizedBox(height: 8),
        for (var i = 0; i < point.commonMistakes.length; i++) ...[
          if (i > 0) const SizedBox(height: 10),
          GrammarMistakeCard(point.commonMistakes[i]),
        ],
      ],
      if (point.comparisons.isNotEmpty) ...[
        const SizedBox(height: 22),
        _sectionLabel(context, '近義比較'),
        const SizedBox(height: 8),
        for (final comparison in point.comparisons) ...[
          _comparisonPair(context, comparison),
          if (comparison.keyDifference != null &&
              comparison.keyDifference!.trim().isNotEmpty) ...[
            const SizedBox(height: 10),
            _differenceNote(context, comparison.keyDifference!),
          ],
          const SizedBox(height: 10),
        ],
      ],
      if (point.comparisonSetIds.isNotEmpty) ...[
        for (final setId in point.comparisonSetIds)
          if (payload.setById(setId) != null) ...[
            const SizedBox(height: 12),
            _comparisonSetLink(context, payload.setById(setId)!),
          ],
      ],
      if (extra != null) ...[
        const SizedBox(height: 22),
        extra!,
      ],
    ];

    if (!scrollable) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      );
    }
    return ListView(
      controller: scrollController,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
      children: children,
    );
  }

  // ---------------------------------------------------------------------------
  // Header
  // ---------------------------------------------------------------------------

  Widget _headerCard(BuildContext context) {
    final connection = point.connection;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
      decoration: BoxDecoration(
        color: IosTheme.grammarHeader(context),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            point.pattern,
            style: TextStyle(
              fontSize: point.pattern.length > 8 ? 36 : 40,
              fontWeight: FontWeight.w600,
              color: IosTheme.label(context),
              height: 1.3,
            ),
          ),
          if (connection != null &&
              (connection.slots.isNotEmpty || connection.tail.isNotEmpty)) ...[
            const SizedBox(height: 16),
            if (connection.slots.length > 1)
              Text(
                '接續',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.48,
                  color: IosTheme.secondaryLabel(context),
                ),
              ),
            if (connection.slots.length > 1) const SizedBox(height: 6),
            _connectionBox(context, connection),
          ],
          if ((point.shortGloss != null && point.shortGloss!.isNotEmpty) ||
              (point.description != null &&
                  point.description!.isNotEmpty)) ...[
            const SizedBox(height: 14),
            Container(height: 1, color: IosTheme.grammarHairline(context)),
            if (point.shortGloss != null && point.shortGloss!.isNotEmpty) ...[
              const SizedBox(height: 14),
              Text(
                point.shortGloss!,
                style: TextStyle(
                  fontSize: point.description == null ? 18 : 19,
                  fontWeight: FontWeight.w600,
                  color: IosTheme.label(context),
                ),
              ),
            ],
            if (point.description != null &&
                point.description!.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                point.description!,
                style: TextStyle(
                  fontSize: 14,
                  height: 1.6,
                  color: IosTheme.secondaryLabel(context),
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }

  Widget _connectionBox(BuildContext context, GrammarConnection connection) {
    final multi = connection.slots.length > 1;
    return Container(
      width: double.infinity,
      padding: EdgeInsets.symmetric(
        horizontal: 14,
        vertical: multi ? 12 : 10,
      ),
      decoration: BoxDecoration(
        color: _accent.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _accent.withValues(alpha: 0.38)),
      ),
      clipBehavior: Clip.antiAlias,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: multi
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (var i = 0; i < connection.slots.length; i++) ...[
                        if (i > 0) const SizedBox(height: 6),
                        _slotChip(context, connection.slots[i]),
                      ],
                    ],
                  ),
                  const SizedBox(width: 13),
                  Container(
                    width: 1,
                    height: connection.slots.length * 32.0,
                    color: _accent.withValues(alpha: 0.38),
                  ),
                  const SizedBox(width: 13),
                  Text(
                    '＋ ${connection.tail}',
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      color: _accent,
                    ),
                  ),
                ],
              )
            : Row(
                children: [
                  if (connection.slots.isNotEmpty) ...[
                    _slotChip(context, connection.slots.first),
                    const SizedBox(width: 11),
                  ],
                  Text(
                    '＋ ${connection.tail}',
                    style: const TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.w700,
                      color: _accent,
                    ),
                  ),
                ],
              ),
      ),
    );
  }

  Widget _slotChip(BuildContext context, String label) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: _accent.withValues(alpha: 0.22),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: _accent.withValues(alpha: 0.45)),
      ),
      child: Text(
        label,
        softWrap: false,
        style: TextStyle(
          fontSize: 14,
          color: IosTheme.label(context),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Usages
  // ---------------------------------------------------------------------------

  Widget _usagesSection(BuildContext context) {
    final compact = !point.usesSeparateUsageCards;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            _sectionLabel(context, '用法', padded: false),
            if (compact) ...[
              const SizedBox(width: 8),
              Text(
                '${_chineseCount(point.usages.length)}種，接續相同',
                style: TextStyle(
                  fontSize: 13,
                  color: IosTheme.secondaryLabel(context),
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 8),
        if (compact)
          _compactUsagesCard(context)
        else
          for (var i = 0; i < point.usages.length; i++) ...[
            if (i > 0) const SizedBox(height: 10),
            _usageCard(context, point.usages[i], index: i + 1),
          ],
      ],
    );
  }

  Widget _usageCard(BuildContext context, GrammarUsage usage, {required int index}) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: IosTheme.grammarPanel(context),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 9,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _indexBadge('$index'),
              Text(
                usage.title,
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  color: IosTheme.label(context),
                ),
              ),
              if (usage.connectionLabel != null &&
                  usage.connectionLabel!.isNotEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: IosTheme.grammarHeader(context),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    usage.connectionLabel!,
                    style: TextStyle(
                      fontSize: 11,
                      color: IosTheme.secondaryLabel(context),
                    ),
                  ),
                ),
            ],
          ),
          if (usage.note != null && usage.note!.isNotEmpty) ...[
            const SizedBox(height: 9),
            Text(
              usage.note!,
              style: TextStyle(
                fontSize: 14,
                height: 1.6,
                color: IosTheme.secondaryLabel(context),
              ),
            ),
          ],
          if (usage.example != null && usage.example!.jp.isNotEmpty) ...[
            const SizedBox(height: 9),
            GrammarMarkupText(
              usage.example!.jp,
              fontSize: 17,
              showsFurigana: false,
            ),
          ],
        ],
      ),
    );
  }

  Widget _compactUsagesCard(BuildContext context) {
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: IosTheme.grammarPanel(context),
        borderRadius: BorderRadius.circular(16),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          for (var i = 0; i < point.usages.length; i++) ...[
            if (i > 0)
              Container(height: 1, color: IosTheme.grammarHairline(context)),
            _compactUsageRow(context, point.usages[i], index: i + 1),
          ],
        ],
      ),
    );
  }

  Widget _compactUsageRow(
    BuildContext context,
    GrammarUsage usage, {
    required int index,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _indexBadge('$index', small: true),
              const SizedBox(width: 9),
              Text(
                usage.title,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: IosTheme.label(context),
                ),
              ),
              if (usage.hint != null && usage.hint!.isNotEmpty) ...[
                const SizedBox(width: 9),
                Text(
                  usage.hint!,
                  style: TextStyle(
                    fontSize: 12,
                    color: IosTheme.secondaryLabel(context),
                  ),
                ),
              ],
              if (usage.badge != null) ...[
                const SizedBox(width: 9),
                _posMiniBadge(usage.badge!.pos),
                if (usage.badge!.note != null &&
                    usage.badge!.note!.isNotEmpty) ...[
                  const SizedBox(width: 4),
                  Flexible(
                    child: Text(
                      usage.badge!.note!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: IosTheme.secondaryLabel(context),
                      ),
                    ),
                  ),
                ],
              ],
            ],
          ),
          if (usage.example != null && usage.example!.jp.isNotEmpty) ...[
            const SizedBox(height: 6),
            Padding(
              padding: const EdgeInsets.only(left: 30),
              child: GrammarMarkupText(
                usage.example!.jp,
                fontSize: 17,
                showsFurigana: false,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _indexBadge(String label, {bool small = false}) {
    final size = small ? 21.0 : 22.0;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: _accent.withValues(alpha: 0.20),
        borderRadius: BorderRadius.circular(7),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: small ? 11 : 12,
          fontWeight: FontWeight.w700,
          color: _accent,
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Examples / mistakes / comparisons / related
  // ---------------------------------------------------------------------------

  Widget _exampleCard(BuildContext context, GrammarExample example) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
      decoration: BoxDecoration(
        color: IosTheme.grammarPanel(context),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          GrammarMarkupText(
            example.jp,
            fontSize: 18,
            showsFurigana: showsFurigana,
          ),
          if (example.zh.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Container(height: 1, color: IosTheme.grammarHairline(context)),
            ),
            Text(
              example.zh,
              style: TextStyle(
                color: IosTheme.secondaryLabel(context),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _comparisonPair(BuildContext context, GrammarComparison comparison) {
    // Do not use CrossAxisAlignment.stretch here: this Row sits in a
    // scrollable Column (unbounded height) and stretch throws, crashing the app.
    // The study card passes no callbacks: nothing to open, so no tap or chevron.
    final canOpen = onOpenGrammarPoint != null || onOpenRelatedCard != null;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
          Expanded(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
              decoration: BoxDecoration(
                color: _accent.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: _accent.withValues(alpha: 0.55)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    '目前這個',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.48,
                      color: _accent,
                    ),
                  ),
                  const SizedBox(height: 7),
                  Text(
                    _barePattern(point.pattern),
                    style: TextStyle(
                      fontSize: 21,
                      fontWeight: FontWeight.w600,
                      color: IosTheme.label(context),
                    ),
                  ),
                  if (comparison.selfLabel != null) ...[
                    const SizedBox(height: 7),
                    Text(
                      comparison.selfLabel!,
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.5,
                        color: IosTheme.softLabel(context),
                      ),
                    ),
                  ],
                  if (comparison.selfExample != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      comparison.selfExample!,
                      style: TextStyle(
                        fontSize: 14,
                        color: IosTheme.secondaryLabel(context),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: GestureDetector(
              onTap: canOpen
                  ? () => _openComparisonTarget(context, comparison)
                  : null,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                decoration: BoxDecoration(
                  color: IosTheme.grammarPanel(context),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: IosTheme.grammarHairline(context)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        '比較',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.48,
                          color: IosTheme.secondaryLabel(context),
                        ),
                      ),
                      if (canOpen) ...[
                        const SizedBox(width: 4),
                        Icon(
                          CupertinoIcons.chevron_forward,
                          size: 12,
                          color: IosTheme.secondaryLabel(context),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 7),
                  Text(
                    comparison.targetPattern,
                    style: TextStyle(
                      fontSize: 21,
                      fontWeight: FontWeight.w600,
                      color: IosTheme.label(context),
                    ),
                  ),
                  if (comparison.targetLabel != null) ...[
                    const SizedBox(height: 7),
                    Text(
                      comparison.targetLabel!,
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.5,
                        color: IosTheme.softLabel(context),
                      ),
                    ),
                  ],
                  if (comparison.targetExample != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      comparison.targetExample!,
                      style: TextStyle(
                        fontSize: 14,
                        color: IosTheme.secondaryLabel(context),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _differenceNote(BuildContext context, String text) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: IosTheme.grammarPanel(context),
        borderRadius: BorderRadius.circular(16),
      ),
      child: GrammarMarkupText(
        text,
        fontSize: 14,
        showsFurigana: false,
      ),
    );
  }

  Widget _comparisonSetLink(BuildContext context, ComparisonSet set) {
    return GestureDetector(
      onTap: () => _openComparisonSet(context, set),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          color: IosTheme.grammarPanel(context),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: _accent.withValues(alpha: 0.35)),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                set.title,
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  color: IosTheme.label(context),
                ),
              ),
            ),
            Icon(
              CupertinoIcons.chevron_forward,
              size: 14,
              color: IosTheme.secondaryLabel(context),
            ),
          ],
        ),
      ),
    );
  }

  Widget _posMiniBadge(String? pos) {
    final style = _posStyle(pos);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: style.bg,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        style.label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: style.fg,
        ),
      ),
    );
  }

  Widget _sectionLabel(
    BuildContext context,
    String title, {
    bool padded = true,
  }) {
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: padded ? 4 : 0),
      child: Text(
        title,
        style: TextStyle(
          fontWeight: FontWeight.w600,
          color: IosTheme.secondaryLabel(context),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Actions
  // ---------------------------------------------------------------------------

  Future<void> _openComparisonTarget(
    BuildContext context,
    GrammarComparison comparison,
  ) async {
    final byId = comparison.targetId == null
        ? null
        : payload.pointById(comparison.targetId!);
    if (byId != null) {
      onOpenGrammarPoint?.call(byId);
      return;
    }
    final surface = comparison.targetPattern.trim();
    if (surface.isEmpty) return;
    final match = await CardRepository.instance.findByExpression(surface) ??
        await CardRepository.instance.findByExpression('〜$surface') ??
        await CardRepository.instance.findByExpression('～$surface');
    if (!context.mounted) return;
    if (match != null && onOpenRelatedCard != null) {
      onOpenRelatedCard!(match);
      return;
    }
    // Pages opened from another point can only show a point, not a card.
    final matchedPoint =
        match == null ? null : GrammarPayload.tryFromCard(match)?.point;
    if (matchedPoint != null) {
      onOpenGrammarPoint?.call(matchedPoint);
      return;
    }
    await showIosToast(context, '牌組裡還沒有「$surface」');
  }

  void _openComparisonSet(BuildContext context, ComparisonSet set) {
    pushCupertino<void>(
      context,
      ComparisonSetView(set: set, payload: payload),
    );
  }

  static String _barePattern(String pattern) {
    return pattern
        .replaceFirst(RegExp(r'^[〜～~]+'), '')
        .trim();
  }

  static String _chineseCount(int n) {
    const digits = ['零', '一', '二', '三', '四', '五', '六', '七', '八', '九', '十'];
    if (n >= 0 && n <= 10) return digits[n];
    return '$n';
  }

  static ({String label, Color fg, Color bg}) _posStyle(String? pos) {
    switch (pos) {
      case 'transitive':
      case '他動詞':
      case '他':
        return (
          label: '他',
          fg: const Color(0xFFFFB340),
          bg: const Color(0x2EFF9F0A),
        );
      case 'intransitive':
      case '自動詞':
      case '自':
        return (
          label: '自',
          fg: const Color(0xFF64D2FF),
          bg: const Color(0x2E64D2FF),
        );
      case 'noun':
      case '名詞':
      case '名':
        return (
          label: '名',
          fg: const Color(0xFFC7C7CC),
          bg: const Color(0xFF2C2C2E),
        );
      default:
        final label = (pos == null || pos.isEmpty) ? '語' : pos;
        return (
          label: label.length > 2 ? label.substring(0, 1) : label,
          fg: const Color(0xFFC7C7CC),
          bg: const Color(0xFF2C2C2E),
        );
    }
  }

}
