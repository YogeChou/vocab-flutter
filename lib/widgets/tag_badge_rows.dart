import 'package:flutter/cupertino.dart';
import 'package:vocab/models/vocab_tags.dart';
import 'package:vocab/widgets/tag_chip.dart';

/// Tag chips on the word detail / card back, one category line at a time.
///
/// Row 1: 程度・詞性・敬語
/// Row 2: 敬語形式・形式・語域・標記
/// Row 3: 語種・custom（及其他）
class TagBadgeRows extends StatelessWidget {
  const TagBadgeRows({required this.badges, super.key});

  final List<VocabTagBadge> badges;

  @override
  Widget build(BuildContext context) {
    final rows = VocabTags.detailRows(badges);
    final flat = rows.expand((r) => r).toList();

    if (flat.length <= 3) {
      return Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final badge in flat)
            TagChip(label: badge.name, kind: badge.kind),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < rows.length; i++) ...[
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final badge in rows[i])
                TagChip(label: badge.name, kind: badge.kind),
            ],
          ),
          if (i < rows.length - 1) const SizedBox(height: 8),
        ],
      ],
    );
  }
}
