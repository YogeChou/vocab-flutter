import 'dart:math' show max, pi;

import 'package:flutter/cupertino.dart';
import 'package:provider/provider.dart';
import 'package:vocab/fsrs/settings_store.dart';
import 'package:vocab/models/grammar_point.dart';
import 'package:vocab/models/japanese_verb_conjugator.dart';
import 'package:vocab/models/vocab_card.dart';
import 'package:vocab/theme/ios_theme.dart';
import 'package:vocab/widgets/grammar_detail.dart';
import 'package:vocab/widgets/ios_ui.dart';
import 'package:vocab/widgets/japanese_text.dart';
import 'package:vocab/widgets/tag_badge_rows.dart';
import 'package:vocab/widgets/transitive_pair_detail.dart';

/// Study flashcard with a 3D Y-axis flip. Tap the front to reveal the answer.
///
/// [frontCard] and [backCard] can differ: while the back of the current card is
/// showing, [frontCard] may already be the next card so flipping back reveals it.
class FlashcardView extends StatefulWidget {
  const FlashcardView({
    required this.frontCard,
    required this.backCard,
    this.isFlipped,
    this.onFlip,
    super.key,
  });

  /// Duration of the 3D flip either way — study waits this long before advancing.
  static const flipDuration = Duration(milliseconds: 550);

  /// Face shown when the card is not flipped (and after flipping back).
  final VocabCard frontCard;

  /// Face shown when the card is flipped (answer side).
  final VocabCard backCard;

  /// When provided, the widget listens and updates the flip animation.
  final ValueNotifier<bool>? isFlipped;

  /// Called when the user taps the front to flip (after [isFlipped] is set).
  final VoidCallback? onFlip;

  @override
  State<FlashcardView> createState() => _FlashcardViewState();
}

class _FlashcardViewState extends State<FlashcardView>
    with SingleTickerProviderStateMixin {
  late final AnimationController _flipController;
  late final Animation<double> _flipAnimation;
  final ScrollController _backScroll = ScrollController();
  bool _localFlipped = false;
  bool? _flipRequest;
  VoidCallback? _notifierListener;

  bool get _isFlipped => widget.isFlipped?.value ?? _localFlipped;

  @override
  void initState() {
    super.initState();
    _flipController = AnimationController(
      vsync: this,
      duration: FlashcardView.flipDuration,
    );
    _flipAnimation = CurvedAnimation(
      parent: _flipController,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );

    _flipRequest = widget.isFlipped?.value ?? false;
    if (widget.isFlipped != null) {
      final notifier = widget.isFlipped!;
      if (notifier.value) _flipController.value = 1;
      _notifierListener = () => _syncAnimation(notifier.value);
      notifier.addListener(_notifierListener!);
    }
  }

  @override
  void didUpdateWidget(covariant FlashcardView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isFlipped != widget.isFlipped) {
      if (_notifierListener != null) {
        oldWidget.isFlipped?.removeListener(_notifierListener!);
      }
      _notifierListener = null;
      if (widget.isFlipped != null) {
        _notifierListener = () => _syncAnimation(widget.isFlipped!.value);
        widget.isFlipped!.addListener(_notifierListener!);
        _syncAnimation(widget.isFlipped!.value);
      }
    } else if (widget.isFlipped != null) {
      _syncAnimation(widget.isFlipped!.value);
    }
    if (oldWidget.backCard.id != widget.backCard.id) {
      _scrollBackToTop();
    }
  }

  @override
  void dispose() {
    if (_notifierListener != null) {
      widget.isFlipped?.removeListener(_notifierListener!);
    }
    _flipController.dispose();
    _backScroll.dispose();
    super.dispose();
  }

  void _syncAnimation(bool flipped) {
    final openingBack = flipped && _flipRequest != true;
    _flipRequest = flipped;
    if (flipped) {
      if (openingBack) _scrollBackToTop();
      _flipController.forward();
    } else {
      _flipController.reverse();
    }
  }

  /// The answer face keeps its scroll offset across cards. Put it back at the
  /// top when that face is about to be shown.
  void _scrollBackToTop() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_backScroll.hasClients) return;
      if (_backScroll.offset == 0) return;
      _backScroll.jumpTo(0);
    });
  }

  void _handleFrontTap() {
    if (_isFlipped) return;
    if (widget.isFlipped != null) {
      widget.isFlipped!.value = true;
    } else {
      setState(() => _localFlipped = true);
      _flipController.forward();
    }
    widget.onFlip?.call();
  }

  double _frontFontSize(String expression) {
    final count = expression.trim().runes.length;
    if (count <= 5) return 44;
    return max(20, (44 * 5 / count).roundToDouble());
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsStore>();
    final front = _FrontContent(
      card: widget.frontCard,
      fontSize: _frontFontSize(widget.frontCard.expression),
      showFurigana: settings.showFuriganaOnFront,
    );
    final back = _BackContent(
      card: widget.backCard,
      scrollController: _backScroll,
      showFuriganaOnWord: settings.showFuriganaOnBack,
      showFuriganaOnExample: settings.showFuriganaOnBack,
    );
    // Slightly recessed face so inset section blocks read as separate cards.
    final backFill = IosTheme.groupedBackground(context);

    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _flipAnimation,
        child: const SizedBox.expand(),
        builder: (context, _) {
          final t = _flipAnimation.value;
          final showFront = t < 0.5;
          return Transform(
            alignment: Alignment.center,
            transform: Matrix4.identity()
              ..setEntry(3, 2, 0.001)
              ..rotateY(pi * t),
            child: Stack(
              fit: StackFit.expand,
              children: [
                _CardFace(
                  visible: showFront,
                  onTap: showFront ? _handleFrontTap : null,
                  padding: 24,
                  child: front,
                ),
                Transform(
                  alignment: Alignment.center,
                  transform: Matrix4.rotationY(pi),
                  child: _CardFace(
                    visible: !showFront,
                    padding: 0,
                    background: backFill,
                    child: back,
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _CardFace extends StatelessWidget {
  const _CardFace({
    required this.child,
    required this.visible,
    this.onTap,
    this.padding = 24,
    this.background,
  });

  final Widget child;
  final bool visible;
  final VoidCallback? onTap;
  final double padding;
  final Color? background;

  @override
  Widget build(BuildContext context) {
    // Match reference study card: elevated dark-gray panel, soft radius.
    final fill = background ?? IosTheme.secondaryGroupedBackground(context);

    return IgnorePointer(
      ignoring: !visible,
      child: Opacity(
        opacity: visible ? 1 : 0,
        child: IosPressable(
          onTap: onTap,
          borderRadius: BorderRadius.circular(26),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: fill,
              borderRadius: BorderRadius.circular(26),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(26),
              child: Padding(padding: EdgeInsets.all(padding), child: child),
            ),
          ),
        ),
      ),
    );
  }
}

class _FrontContent extends StatelessWidget {
  const _FrontContent({
    required this.card,
    required this.fontSize,
    required this.showFurigana,
  });

  final VocabCard card;
  final double fontSize;
  final bool showFurigana;

  @override
  Widget build(BuildContext context) {
    final tertiary = IosTheme.tertiaryLabel(context);

    return Stack(
      children: [
        Column(
          children: [
            if (card.partOfSpeech.isNotEmpty) ...[
              _PartOfSpeechChip(label: card.partOfSpeech),
              const SizedBox(height: 20),
            ],
            const Spacer(),
            Center(
              child: JapaneseText(
                segments: card.segments,
                fontSize: fontSize,
                fontWeight: FontWeight.w600,
                showsFurigana: showFurigana,
                textAlign: TextAlign.center,
              ),
            ),
            const Spacer(),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(CupertinoIcons.hand_raised, size: 15, color: tertiary),
                const SizedBox(width: 6),
                Text('點一下看答案', style: TextStyle(fontSize: 13, color: tertiary)),
              ],
            ),
          ],
        ),
        if (card.isDifficult)
          const Positioned(top: 0, right: 0, child: _LeechDot()),
      ],
    );
  }
}

class _BackContent extends StatelessWidget {
  const _BackContent({
    required this.card,
    required this.scrollController,
    required this.showFuriganaOnWord,
    required this.showFuriganaOnExample,
  });

  final VocabCard card;
  final ScrollController scrollController;
  final bool showFuriganaOnWord;
  final bool showFuriganaOnExample;

  @override
  Widget build(BuildContext context) {
    final sectionFill = IosTheme.secondaryGroupedBackground(context);
    final grammar = GrammarPayload.tryFromCard(card);
    if (grammar != null) {
      return Stack(
        children: [
          SingleChildScrollView(
            controller: scrollController,
            child: GrammarDetail(
              payload: grammar,
              card: card,
              showsFurigana: showFuriganaOnExample,
              scrollable: false,
            ),
          ),
          if (card.isDifficult)
            const Positioned(top: 12, right: 12, child: _LeechDot()),
        ],
      );
    }
    final conjugation = VerbCardInfo.verbConjugation(card);
    if (conjugation != null && conjugation.counterpart != null) {
      return Stack(
        children: [
          SingleChildScrollView(
            controller: scrollController,
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 16),
            child: TransitivePairDetail(
              card: card,
              conjugation: conjugation,
              showsFuriganaOnWord: showFuriganaOnWord,
              showsFuriganaOnExample: showFuriganaOnExample,
              scrollable: false,
            ),
          ),
          if (card.isDifficult)
            const Positioned(top: 12, right: 12, child: _LeechDot()),
        ],
      );
    }

    return Stack(
      children: [
        SingleChildScrollView(
          controller: scrollController,
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: sectionFill,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  children: [
                    JapaneseText(
                      segments: card.segments,
                      fontSize: 32,
                      fontWeight: FontWeight.w600,
                      showsFurigana: showFuriganaOnWord,
                      textAlign: TextAlign.center,
                    ),
                    if (card.meaning.isNotEmpty) ...[
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: Container(
                          height: 0.5,
                          color: IosTheme.separator(context),
                        ),
                      ),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          card.meaning,
                          style: TextStyle(
                            fontSize: 17,
                            color: IosTheme.label(context),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (card.hasExample) ...[
                const SizedBox(height: 20),
                Text(
                  '例句',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: IosTheme.label(context),
                  ),
                ),
                const SizedBox(height: 10),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: sectionFill,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      JapaneseText(
                        segments: card.exampleSegments,
                        fontSize: 18,
                        fontWeight: FontWeight.w400,
                        showsFurigana: showFuriganaOnExample,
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
                const SizedBox(height: 20),
                Text(
                  '備註',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: IosTheme.label(context),
                  ),
                ),
                const SizedBox(height: 10),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: sectionFill,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    card.note,
                    style: TextStyle(color: IosTheme.label(context)),
                  ),
                ),
              ],
              if (card.partOfSpeech.isNotEmpty ||
                  card.tagBadges.isNotEmpty) ...[
                const SizedBox(height: 20),
                Text(
                  '標籤',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: IosTheme.label(context),
                  ),
                ),
                const SizedBox(height: 10),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: sectionFill,
                    borderRadius: BorderRadius.circular(12),
                  ),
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
                        if (card.partOfSpeech.isNotEmpty)
                          const SizedBox(height: 10),
                        TagBadgeRows(badges: card.tagBadges),
                      ],
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
        if (card.isDifficult)
          const Positioned(top: 12, right: 12, child: _LeechDot()),
      ],
    );
  }
}

class _PartOfSpeechChip extends StatelessWidget {
  const _PartOfSpeechChip({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final secondary = IosTheme.secondaryLabel(context);

    return DecoratedBox(
      decoration: BoxDecoration(
        color: IosTheme.tertiaryLabel(context).withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w500,
            color: secondary,
          ),
        ),
      ),
    );
  }
}

class _LeechDot extends StatelessWidget {
  const _LeechDot();

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: '難字',
      child: SizedBox(
        width: 8,
        height: 8,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: CupertinoColors.systemRed.resolveFrom(context),
            shape: BoxShape.circle,
          ),
        ),
      ),
    );
  }
}
