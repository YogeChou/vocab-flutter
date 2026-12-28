import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vocab/widgets/floating_dock.dart';

void main() {
  const items = [
    FloatingDockItem(kind: DockTabKind.study, label: '學習', badge: 12),
    FloatingDockItem(kind: DockTabKind.library, label: '單字庫'),
    FloatingDockItem(kind: DockTabKind.stats, label: '統計'),
    FloatingDockItem(kind: DockTabKind.settings, label: '設定'),
  ];

  Future<List<double>> widths(WidgetTester tester, int selected) async {
    await tester.pumpWidget(
      CupertinoApp(
        home: Center(
          child: SizedBox(
            width: 360,
            child: FloatingDock(
              items: items,
              currentIndex: selected,
              onTap: (_) {},
            ),
          ),
        ),
      ),
    );
    final boxes = find.byType(AnimatedContainer);
    return [
      for (var i = 0; i < boxes.evaluate().length; i++)
        tester.getSize(boxes.at(i)).width,
    ];
  }

  testWidgets('library, stats, and settings selection match the study pill', (
    tester,
  ) async {
    for (var selected = 0; selected < items.length; selected++) {
      final measured = await widths(tester, selected);
      expect(measured, hasLength(4));
      expect(measured[1], measured[0]);
      expect(measured[2], measured[0]);
      expect(measured[3], measured[0]);
    }
  });
}
