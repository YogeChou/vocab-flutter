import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vocab/fsrs/settings_store.dart';
import 'package:vocab/screens/settings_view.dart';

void main() {
  testWidgets('settings keep daily options in front and the rest one tap away', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(390, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final settings = SettingsStore()..learningStepsMinutes = [1.5, 10];
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: settings,
        child: const CupertinoApp(home: SettingsView()),
      ),
    );
    for (final label in [
      '每日新卡',
      '最長間隔',
      '進階排程',
      '正面顯示振假名',
      '背面顯示振假名',
      '匯出學習進度（完整備份）',
      '匯入學習進度',
      '匯出單字內容（JSON）',
      '匯出複習紀錄（CSV）',
      '重建搜尋索引',
      '重設所有排程',
      '刪除全部單字',
    ]) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
    expect(find.text('到期日模糊化'), findsNothing);

    await tester.tap(find.text('進階排程'));
    await tester.pumpAndSettle();
    expect(find.text('1.5 分鐘'), findsOneWidget);
    await tester.tap(find.byType(CupertinoSwitch));
    await tester.pumpAndSettle();
    expect(settings.enableFuzzing, isFalse);
    await tester.tap(find.byIcon(CupertinoIcons.plus_circle).first);
    await tester.pumpAndSettle();
    expect(settings.learningStepsMinutes, [1.5, 10, 10]);
    await tester.tap(find.text('FSRS-6 模型權重'));
    await tester.pumpAndSettle();
    expect(find.text('重設'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
