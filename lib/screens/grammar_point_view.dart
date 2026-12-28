import 'package:flutter/cupertino.dart';
import 'package:vocab/models/grammar_point.dart';
import 'package:vocab/theme/ios_theme.dart';
import 'package:vocab/widgets/grammar_detail.dart';

/// Read-only grammar point page (opened from 近義比較 inside the same payload).
class GrammarPointView extends StatelessWidget {
  const GrammarPointView({
    super.key,
    required this.payload,
  });

  final GrammarPayload payload;

  @override
  Widget build(BuildContext context) {
    return CupertinoPageScaffold(
      backgroundColor: IosTheme.groupedBackground(context),
      navigationBar: CupertinoNavigationBar(
        backgroundColor: IosTheme.grammarPanel(context),
        border: null,
        middle: Text(
          payload.point.pattern,
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
      ),
      child: SafeArea(
        child: GrammarDetail(
          payload: payload,
          showsFurigana: true,
          onOpenGrammarPoint: (point) {
            final next = GrammarPayload(
              point: point,
              comparisonSets: payload.comparisonSets,
              allPoints: payload.allPoints,
            );
            Navigator.of(context).push(
              CupertinoPageRoute<void>(
                builder: (_) => GrammarPointView(payload: next),
              ),
            );
          },
        ),
      ),
    );
  }
}
