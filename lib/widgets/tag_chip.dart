import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart' show Colors;
import 'package:vocab/models/vocab_tags.dart';
import 'package:vocab/theme/ios_theme.dart';

/// Tint colours for [TagKind], matching the Swift app.
extension TagKindColors on TagKind {
  // Optional unused arg kept for call-site compatibility with ColorScheme.
  Color color([Color? _]) {
    switch (this) {
      case TagKind.level:
        return Colors.blue;
      case TagKind.pos:
        return Colors.purple;
      case TagKind.origin:
        return Colors.teal;
      case TagKind.form:
        return Colors.green;
      case TagKind.register:
        return Colors.cyan;
      case TagKind.keigo:
        return Colors.pink;
      case TagKind.keigoForm:
        return Colors.indigo;
      case TagKind.usage:
        return Colors.brown;
      case TagKind.marker:
        return Colors.red;
    }
  }
}

/// Coloured capsule chip for a vocab tag.
class TagChip extends StatelessWidget {
  const TagChip({
    required this.label,
    this.kind,
    this.count,
    super.key,
  });

  final String label;
  final TagKind? kind;
  final int? count;

  Color get _tint => kind?.color() ?? Colors.grey;

  @override
  Widget build(BuildContext context) {
    final tint = _tint;
    final faded = count != null && count! == 0;

    return Semantics(
      label: kind != null ? '${kind!.title}：$label' : label,
      child: Opacity(
        opacity: faded ? 0.4 : 1,
        child: Container(
          padding: EdgeInsets.fromLTRB(
            8,
            3,
            count == null ? 8 : 3,
            3,
          ),
          decoration: BoxDecoration(
            color: tint.withValues(alpha: 0.16),
            borderRadius: BorderRadius.circular(999),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: tint,
                  ),
                ),
              ),
              if (count != null) ...[
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                  decoration: BoxDecoration(
                    color: IosTheme.systemBackground(context).withValues(alpha: 0.72),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    '$count',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: IosTheme.label(context),
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
