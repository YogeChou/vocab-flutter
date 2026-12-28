import 'dart:math' show max;
import 'dart:ui';

import 'package:flutter/cupertino.dart';
import 'package:vocab/theme/ios_theme.dart';
import 'package:vocab/widgets/dock_icons.dart';

/// Matches Vocab (Swift) `ContentView` tab SF Symbols.
enum DockTabKind { study, library, stats, settings }

class FloatingDockItem {
  const FloatingDockItem({
    required this.kind,
    required this.label,
    this.badge = 0,
  });

  final DockTabKind kind;
  final String label;
  final int badge;
}

/// Floating pill tab bar matching the reference study UI.
class FloatingDock extends StatelessWidget {
  const FloatingDock({
    required this.items,
    required this.currentIndex,
    required this.onTap,
    super.key,
  });

  final List<FloatingDockItem> items;
  final int currentIndex;
  final ValueChanged<int> onTap;

  static const height = 64.0;

  @override
  Widget build(BuildContext context) {
    FloatingDockItem? study;
    for (final item in items) {
      if (item.kind == DockTabKind.study) {
        study = item;
        break;
      }
    }
    final selectionWidth = study == null
        ? _DockIcon.glyphSize
        : _studySelectionWidth(context, study);
    final isDark = CupertinoTheme.of(context).brightness == Brightness.dark;
    final fill = isDark ? const Color(0x661C1C1E) : const Color(0x66FFFFFF);
    final border = CupertinoColors.white.withValues(
      alpha: isDark ? 0.18 : 0.35,
    );

    return ClipRRect(
      borderRadius: BorderRadius.circular(30),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 40, sigmaY: 40),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: fill,
            borderRadius: BorderRadius.circular(30),
            border: Border.all(color: border, width: 0.6),
          ),
          child: SizedBox(
            height: FloatingDock.height,
            child: Row(
              children: [
                for (var i = 0; i < items.length; i++)
                  Expanded(
                    child: _DockTab(
                      item: items[i],
                      selected: i == currentIndex,
                      selectionWidth: selectionWidth,
                      onTap: () => onTap(i),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Width of the study tab's selection pill, so the other tabs match it.
  double _studySelectionWidth(BuildContext context, FloatingDockItem study) {
    final painter = TextPainter(
      text: TextSpan(
        text: study.label,
        style: const TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w600,
          height: 1.1,
        ),
      ),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final iconWidth = study.badge > 0
        ? _DockIcon.badgeSlotWidth
        : _DockIcon.glyphSize;
    final width = max(iconWidth, painter.width);
    painter.dispose();
    return width;
  }
}

class _DockTab extends StatelessWidget {
  const _DockTab({
    required this.item,
    required this.selected,
    required this.selectionWidth,
    required this.onTap,
  });

  final FloatingDockItem item;
  final bool selected;
  final double selectionWidth;
  final VoidCallback onTap;

  /// Same SF Symbols as Vocab `ContentView` tabs (filled when selected).
  Widget _glyph(Color color) {
    const size = _DockIcon.glyphSize;
    switch (item.kind) {
      case DockTabKind.study:
        // SF Symbol: rectangle.on.rectangle.angled
        return Icon(
          selected
              ? CupertinoIcons.rectangle_fill_on_rectangle_angled_fill
              : CupertinoIcons.rectangle_on_rectangle_angled,
          size: size,
          color: color,
        );
      case DockTabKind.library:
        // SF Symbol: books.vertical (not in CupertinoIcons)
        return DockIcons.booksVertical(color: color, size: size);
      case DockTabKind.stats:
        // SF Symbol: chart.bar
        return Icon(
          selected ? CupertinoIcons.chart_bar_fill : CupertinoIcons.chart_bar,
          size: size,
          color: color,
        );
      case DockTabKind.settings:
        // SF Symbol: gearshape ≈ gear_alt
        return Icon(
          selected ? CupertinoIcons.gear_alt_fill : CupertinoIcons.gear_alt,
          size: size,
          color: color,
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = CupertinoTheme.of(context).brightness == Brightness.dark;
    final activeColor = IosTheme.label(context);
    final inactiveColor = isDark
        ? CupertinoColors.white.withValues(alpha: 0.55)
        : IosTheme.secondaryLabel(context);
    final color = selected ? activeColor : inactiveColor;
    final highlight = isDark
        ? const Color(0x2EFFFFFF)
        : const Color(0x14000000);

    return CupertinoButton(
      padding: EdgeInsets.zero,
      minimumSize: Size.zero,
      onPressed: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOut,
        margin: const EdgeInsets.symmetric(horizontal: 3, vertical: 5),
        constraints: BoxConstraints(minWidth: selectionWidth),
        decoration: BoxDecoration(
          color: selected ? highlight : const Color(0x00000000),
          borderRadius: BorderRadius.circular(22),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            _DockIcon(glyph: _glyph(color), badge: item.badge),
            const SizedBox(height: 2),
            Text(
              item.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 10,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                color: color,
                height: 1.1,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DockIcon extends StatelessWidget {
  const _DockIcon({required this.glyph, required this.badge});

  static const glyphSize = 22.0;
  static const badgeSlotWidth = 36.0;

  final Widget glyph;
  final int badge;

  @override
  Widget build(BuildContext context) {
    if (badge <= 0) return glyph;

    final label = badge > 9999
        ? '9999+'
        : badge >= 1000
        ? badge.toString().replaceAllMapped(
            RegExp(r'(\d)(?=(\d{3})+$)'),
            (m) => '${m[1]},',
          )
        : '$badge';

    return SizedBox(
      width: badgeSlotWidth,
      height: 24,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: [
          glyph,
          Positioned(
            right: -12,
            top: -6,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
              constraints: const BoxConstraints(minWidth: 16, minHeight: 15),
              decoration: BoxDecoration(
                color: CupertinoColors.systemRed.resolveFrom(context),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                label,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: CupertinoColors.white,
                  fontSize: 9,
                  fontWeight: FontWeight.w700,
                  height: 1.15,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
