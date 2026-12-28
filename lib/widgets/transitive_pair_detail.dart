import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart' show Colors;
import 'package:vocab/data/card_repository.dart';
import 'package:vocab/furigana/furigana_parser.dart';
import 'package:vocab/models/japanese_verb_conjugator.dart';
import 'package:vocab/models/verb_pair_table.dart';
import 'package:vocab/models/vocab_card.dart';
import 'package:vocab/theme/ios_theme.dart';
import 'package:vocab/widgets/ios_ui.dart';
import 'package:vocab/widgets/japanese_text.dart';
import 'package:vocab/widgets/meaning_text.dart';
import 'package:vocab/widgets/tag_badge_rows.dart';

/// Detail layout for a verb that has a 自／他 partner (Swift TransitivePairDetail).
class TransitivePairDetail extends StatefulWidget {
  const TransitivePairDetail({
    super.key,
    required this.card,
    required this.conjugation,
    this.showsFuriganaOnWord = true,
    this.showsFuriganaOnExample = true,
    this.onReplace,
    this.readingMatches = const [],
    this.kanjiMatches = const [],
    this.onSelectMatch,
    this.extra,
    this.scrollable = true,
    this.scrollController,
  });

  final VocabCard card;
  final VerbConjugationResult conjugation;
  final bool showsFuriganaOnWord;
  final bool showsFuriganaOnExample;

  /// Set on the detail page so tapping a linked partner replaces the card.
  final ValueChanged<VocabCard>? onReplace;

  final List<VocabCard> readingMatches;
  final List<VocabCard> kanjiMatches;
  final ValueChanged<VocabCard>? onSelectMatch;

  /// Optional trailing block (raw-data toggle, etc.).
  final Widget? extra;

  /// When false, renders a shrink-wrapped column for embedding in another scroll view.
  final bool scrollable;

  /// Shared with [DraggableScrollableSheet] when shown as a dismissible sheet.
  final ScrollController? scrollController;

  @override
  State<TransitivePairDetail> createState() => _TransitivePairDetailState();
}

class _TransitivePairDetailState extends State<TransitivePairDetail> {
  Map<String, VocabCard> _matched = {};
  var _didLookUp = false;

  VocabCard get card => widget.card;
  VerbConjugationResult get conjugation => widget.conjugation;

  String get _currentType {
    switch (conjugation.verbType) {
      case '自動詞':
      case '他動詞':
        return conjugation.verbType;
      default:
        return '';
    }
  }

  String get _partnerKey =>
      conjugation.counterparts.map((p) => p.verb).join('\n');

  @override
  void initState() {
    super.initState();
    _lookUpPartners();
  }

  @override
  void didUpdateWidget(covariant TransitivePairDetail oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.card.id != widget.card.id ||
        oldWidget.conjugation.dictionary != widget.conjugation.dictionary ||
        _partnerKeyOf(oldWidget.conjugation) != _partnerKey) {
      _lookUpPartners();
    }
  }

  String _partnerKeyOf(VerbConjugationResult c) =>
      c.counterparts.map((p) => p.verb).join('\n');

  Future<void> _lookUpPartners() async {
    final partners = List<VerbPartner>.of(conjugation.counterparts);
    final excluding = card.id;
    final found = <String, VocabCard>{};
    for (final partner in partners) {
      if (found.containsKey(partner.verb)) continue;
      final match = await CardRepository.instance.findByExpression(
        partner.verb,
        excludingId: excluding,
      );
      if (match != null) found[partner.verb] = match;
    }
    if (!mounted) return;
    setState(() {
      _matched = found;
      _didLookUp = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final children = <Widget>[
      _headerCard(context),
      if (widget.readingMatches.isNotEmpty) ...[
        const SizedBox(height: 22),
        _sectionTitle(context, '相同讀音'),
        const SizedBox(height: 10),
        _matchSection(context, widget.readingMatches),
      ],
      const SizedBox(height: 22),
      _sectionTitle(context, '自他動詞'),
      const SizedBox(height: 10),
      _pairSection(context),
      if (widget.kanjiMatches.isNotEmpty) ...[
        const SizedBox(height: 22),
        _sectionTitle(context, '相同漢字'),
        const SizedBox(height: 10),
        _matchSection(context, widget.kanjiMatches),
      ],
      if (card.hasExample) ...[
        const SizedBox(height: 22),
        _sectionTitle(context, '例句'),
        const SizedBox(height: 10),
        _exampleSection(context),
      ],
      if (card.note.isNotEmpty) ...[
        const SizedBox(height: 22),
        _sectionTitle(context, '備註'),
        const SizedBox(height: 10),
        _box(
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
      if (conjugation.lines.isNotEmpty) ...[
        const SizedBox(height: 22),
        _sectionTitle(context, '動詞變化'),
        const SizedBox(height: 10),
        _conjugationSection(context),
      ],
      if (card.partOfSpeech.isNotEmpty || card.tagBadges.isNotEmpty) ...[
        const SizedBox(height: 22),
        _sectionTitle(context, '標籤'),
        const SizedBox(height: 10),
        _tagSection(context),
      ],
      if (widget.extra != null) ...[
        const SizedBox(height: 22),
        widget.extra!,
      ],
    ];
    if (!widget.scrollable) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      );
    }
    return ListView(
      controller: widget.scrollController,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: children,
    );
  }

  Widget _sectionTitle(BuildContext context, String text) {
    return Text(
      text,
      style: TextStyle(
        fontSize: 17,
        fontWeight: FontWeight.w700,
        color: IosTheme.label(context),
      ),
    );
  }

  Widget _box(BuildContext context, {required Widget child}) {
    return IosInsetSurface(
      borderRadius: 18,
      padding: const EdgeInsets.all(16),
      child: child,
    );
  }

  Widget _headerCard(BuildContext context) {
    return _box(
      context,
      child: Column(
        children: [
          if (card.displayReading.isNotEmpty)
            Text(
              card.displayReading,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: IosTheme.secondaryLabel(context),
              ),
            ),
          Text(
            card.expression,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 32,
              fontWeight: FontWeight.w700,
              color: IosTheme.label(context),
            ),
          ),
          if (_currentType.isNotEmpty) ...[
            const SizedBox(height: 10),
            _typeBadge(context, _currentType),
          ],
          if (card.meaning.isNotEmpty) ...[
            Container(
              height: 0.5,
              margin: const EdgeInsets.symmetric(vertical: 12),
              color: IosTheme.separator(context),
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: MeaningText(card),
            ),
          ],
        ],
      ),
    );
  }

  Widget _typeBadge(BuildContext context, String type) {
    final tint = _tint(type);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: tint, width: 1.5),
      ),
      child: Text(
        _badge(type),
        style: TextStyle(
          fontSize: 15,
          color: tint,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  Widget _matchSection(BuildContext context, List<VocabCard> matches) {
    return IosInsetSurface(
      borderRadius: 18,
      child: Column(
        children: [
          _readingMatchRow(context, card, isCurrent: true),
          for (final match in matches) ...[
            Container(
              height: 0.5,
              margin: const EdgeInsets.only(left: 16),
              color: IosTheme.separator(context),
            ),
            _readingMatchRow(
              context,
              match,
              isCurrent: false,
              onTap: widget.onSelectMatch == null
                  ? null
                  : () => widget.onSelectMatch!(match),
            ),
          ],
        ],
      ),
    );
  }

  Widget _readingMatchRow(
    BuildContext context,
    VocabCard rowCard, {
    required bool isCurrent,
    VoidCallback? onTap,
  }) {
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
                    fontSize: 11,
                    color: IosTheme.accent,
                    fontWeight: FontWeight.w600,
                  ),
                )
              else if (onTap != null)
                Icon(
                  CupertinoIcons.chevron_right,
                  color: IosTheme.tertiaryLabel(context),
                  size: 18,
                ),
            ],
          ),
          JapaneseText(
            segments: rowCard.segments,
            fontSize: 22,
            fontWeight: FontWeight.w700,
            showsFurigana: widget.showsFuriganaOnWord,
            textAlign: TextAlign.start,
          ),
          if (rowCard.meaning.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              rowCard.meaning,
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
      color: isCurrent
          ? IosTheme.accent.withValues(alpha: 0.18)
          : const Color(0x00000000),
      child: body,
    );
    if (onTap == null) return colored;
    return IosPressable(onTap: onTap, child: colored);
  }

  Widget _pairSection(BuildContext context) {
    return IosInsetSurface(
      borderRadius: 18,
      child: Column(
        children: [
          _pairRow(
            context,
            type: _currentType,
            expression: card.expression,
            reading: card.displayReading,
            markup: card.furiganaMarkup,
            detail: _sentence(card.meaning),
            isCurrent: true,
            linked: null,
          ),
          for (final partner in conjugation.counterparts) ...[
            Container(
              height: 0.5,
              color: IosTheme.separator(context),
            ),
            if (_matched[partner.verb] case final match?)
              IosPressable(
                onTap: widget.onReplace == null
                    ? null
                    : () => widget.onReplace!(match),
                child: _partnerRow(
                  context,
                  partner,
                  match,
                  showsChevron: widget.onReplace != null,
                ),
              )
            else
              _pairRow(
                context,
                type: partner.type,
                expression: partner.verb,
                reading: partner.reading,
                markup: null,
                detail: null,
                isCurrent: false,
                linked: _didLookUp ? false : null,
              ),
          ],
        ],
      ),
    );
  }

  Widget _partnerRow(
    BuildContext context,
    VerbPartner partner,
    VocabCard match, {
    required bool showsChevron,
  }) {
    final reading =
        match.displayReading.isEmpty ? partner.reading : match.displayReading;
    return _pairRow(
      context,
      type: partner.type,
      expression: match.expression,
      reading: reading,
      markup: match.furiganaMarkup,
      detail: _sentence(match.meaning),
      isCurrent: false,
      linked: true,
      showsChevron: showsChevron,
    );
  }

  Widget _pairRow(
    BuildContext context, {
    required String type,
    required String expression,
    required String? reading,
    required String? markup,
    required String? detail,
    required bool isCurrent,
    required bool? linked,
    bool showsChevron = false,
  }) {
    final tint = _tint(type);
    final particle = _particle(type);
    final muted = linked == false;
    final knownType = type == '自動詞' || type == '他動詞';
    final base = muted ? IosTheme.secondaryLabel(context) : IosTheme.label(context);
    final mark = muted ? IosTheme.secondaryLabel(context) : tint;

    return ColoredBox(
      color: isCurrent && knownType
          ? tint.withValues(alpha: 0.18)
          : const Color(0x00000000),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                if (knownType)
                  Text(
                    type,
                    style: TextStyle(
                      fontSize: 15,
                      color: muted ? IosTheme.secondaryLabel(context) : tint,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                const Spacer(),
                if (isCurrent)
                  Text(
                    '目前這個字',
                    style: TextStyle(
                      fontSize: 11,
                      color: knownType ? tint : IosTheme.secondaryLabel(context),
                      fontWeight: FontWeight.w600,
                    ),
                  )
                else if (showsChevron)
                  Icon(
                    CupertinoIcons.chevron_right,
                    color: IosTheme.tertiaryLabel(context),
                    size: 18,
                  ),
              ],
            ),
            const SizedBox(height: 8),
            _verbLine(
              context,
              expression: expression,
              reading: reading,
              markup: markup,
              particle: particle,
              tint: mark,
              base: base,
              muted: muted,
            ),
            if (detail != null && detail.isNotEmpty) ...[
              const SizedBox(height: 6),
              _markedText(
                context,
                detail,
                particle: muted ? null : particle,
                tint: mark,
                base: IosTheme.secondaryLabel(context),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _verbLine(
    BuildContext context, {
    required String expression,
    required String? reading,
    required String? markup,
    required String? particle,
    required Color tint,
    required Color base,
    required bool muted,
  }) {
    final trimmed = markup?.trim();
    final segments = FuriganaParser.segments(
      expression: expression,
      reading: reading,
      markup: (trimmed == null || trimmed.isEmpty) ? null : trimmed,
    );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        if (particle != null) ...[
          Text(
            '～',
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w700,
              color: base,
            ),
          ),
          Text(
            particle,
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w700,
              color: muted ? base : tint,
            ),
          ),
        ],
        Expanded(
          child: JapaneseText(
            segments: segments,
            fontSize: 22,
            fontWeight: FontWeight.w700,
            showsFurigana: widget.showsFuriganaOnWord,
            textAlign: TextAlign.start,
            baseColor: base,
            rubyColor: muted ? base : IosTheme.secondaryLabel(context),
          ),
        ),
      ],
    );
  }

  Widget _markedText(
    BuildContext context,
    String string, {
    required String? particle,
    required Color tint,
    required Color base,
  }) {
    final style = TextStyle(
      fontSize: 15,
      color: base,
    );
    if (particle == null || particle.isEmpty || !string.contains(particle)) {
      return Text(
        string,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: style,
      );
    }
    final parts = string.split(particle);
    return Text.rich(
      TextSpan(
        children: [
          for (var i = 0; i < parts.length; i++) ...[
            TextSpan(text: parts[i], style: TextStyle(color: base)),
            if (i < parts.length - 1)
              TextSpan(
                text: particle,
                style: TextStyle(color: tint, fontWeight: FontWeight.w700),
              ),
          ],
        ],
      ),
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: style,
    );
  }

  Widget _exampleSection(BuildContext context) {
    return _box(
      context,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          JapaneseText(
            segments: card.exampleSegments,
            fontSize: 22,
            showsFurigana: widget.showsFuriganaOnExample,
            textAlign: TextAlign.start,
          ),
          if (card.exampleMeaning.isNotEmpty) ...[
            Container(
              height: 0.5,
              margin: const EdgeInsets.symmetric(vertical: 12),
              color: IosTheme.separator(context),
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
    );
  }

  Widget _conjugationSection(BuildContext context) {
    final lines = conjugation.lines;
    return IosInsetSurface(
      borderRadius: 18,
      child: Column(
        children: [
          for (var i = 0; i < lines.length; i++) ...[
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
                    lines[i].label,
                    style: TextStyle(color: IosTheme.label(context)),
                  ),
                  const Spacer(),
                  Text(
                    lines[i].value,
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
    );
  }

  Widget _tagSection(BuildContext context) {
    return _box(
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
    );
  }

  String? _sentence(String text) {
    final trimmed = text.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  static Color _tint(String type) {
    switch (type) {
      case '他動詞':
        return Colors.orange;
      case '自動詞':
        return Colors.blue;
      default:
        return Colors.teal;
    }
  }

  static String? _particle(String type) {
    switch (type) {
      case '他動詞':
        return 'を';
      case '自動詞':
        return 'が';
      default:
        return null;
    }
  }

  static String _badge(String type) {
    final particle = _particle(type);
    if (particle != null) return '$type | ～$particle';
    return type;
  }
}
