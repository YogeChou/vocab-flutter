import 'package:flutter/cupertino.dart';
import 'package:vocab/models/grammar_point.dart';
import 'package:vocab/theme/ios_theme.dart';
import 'package:vocab/widgets/grammar_mistake_card.dart';

/// Standalone「近義比較」page for a [ComparisonSet].
class ComparisonSetView extends StatelessWidget {
  const ComparisonSetView({
    super.key,
    required this.set,
    this.payload,
  });

  final ComparisonSet set;
  final GrammarPayload? payload;

  static const _accent = Color(grammarAccent);

  @override
  Widget build(BuildContext context) {
    return CupertinoPageScaffold(
      backgroundColor: IosTheme.groupedBackground(context),
      navigationBar: CupertinoNavigationBar(
        backgroundColor: IosTheme.grammarPanel(context),
        border: null,
        middle: const Text(
          '近義比較',
          style: TextStyle(fontWeight: FontWeight.w600),
        ),
      ),
      child: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
              decoration: BoxDecoration(
                color: IosTheme.grammarHeader(context),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    set.title,
                    style: TextStyle(
                      fontSize: 21,
                      fontWeight: FontWeight.w600,
                      color: IosTheme.label(context),
                    ),
                  ),
                  if (set.intro != null && set.intro!.isNotEmpty) ...[
                    const SizedBox(height: 7),
                    Text(
                      set.intro!,
                      style: TextStyle(
                        fontSize: 14,
                        height: 1.6,
                        color: IosTheme.secondaryLabel(context),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (set.items.isNotEmpty) ...[
              const SizedBox(height: 20),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Text(
                  '一句話分辨',
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: IosTheme.secondaryLabel(context),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Container(
                decoration: BoxDecoration(
                  color: IosTheme.grammarPanel(context),
                  borderRadius: BorderRadius.circular(16),
                ),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  children: [
                    for (var i = 0; i < set.items.length; i++) ...[
                      if (i > 0)
                        Container(height: 1, color: IosTheme.grammarHairline(context)),
                      _itemRow(context, set.items[i]),
                    ],
                  ],
                ),
              ),
            ],
            if (set.mistakes.isNotEmpty) ...[
              const SizedBox(height: 22),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Text(
                  '最容易錯的一點',
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: IosTheme.secondaryLabel(context),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              for (var i = 0; i < set.mistakes.length; i++) ...[
                if (i > 0) const SizedBox(height: 10),
                GrammarMistakeCard(set.mistakes[i]),
              ],
            ],
          ],
        ),
      ),
    );
  }

  Widget _itemRow(BuildContext context, ComparisonSetItem item) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            constraints: const BoxConstraints(minWidth: 52),
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
            decoration: BoxDecoration(
              color: _accent.withValues(alpha: 0.18),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: _accent.withValues(alpha: 0.40)),
            ),
            alignment: Alignment.center,
            child: Text(
              item.pattern,
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: _accent,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (item.difference != null && item.difference!.isNotEmpty)
                  Text(
                    item.difference!,
                    style: TextStyle(
                      fontSize: 15,
                      height: 1.5,
                      color: IosTheme.label(context),
                    ),
                  ),
                if (item.example != null && item.example!.isNotEmpty) ...[
                  const SizedBox(height: 5),
                  Text(
                    item.example!,
                    style: TextStyle(
                      fontSize: 14,
                      height: 1.6,
                      color: IosTheme.secondaryLabel(context),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
