import 'package:flutter/cupertino.dart';
import 'package:provider/provider.dart';
import 'package:vocab/fsrs/fsrs.dart';
import 'package:vocab/fsrs/settings_store.dart';
import 'package:vocab/theme/ios_theme.dart';
import 'package:vocab/widgets/ios_ui.dart';

/// Editor for the 21 FSRS-6 weights.
class FsrsParametersView extends StatelessWidget {
  const FsrsParametersView({super.key});

  @override
  Widget build(BuildContext context) {
    return CupertinoPageScaffold(
      backgroundColor: IosTheme.groupedBackground(context),
      navigationBar: CupertinoNavigationBar(
        middle: const Text('FSRS-6 參數'),
        trailing: Consumer<SettingsStore>(
          builder: (context, settings, _) {
            return CupertinoButton(
              padding: EdgeInsets.zero,
              onPressed: settings.isUsingDefaultParameters
                  ? null
                  : () async {
                      settings.resetParametersToDefault();
                      await settings.commit();
                    },
              child: const Text('重設'),
            );
          },
        ),
      ),
      child: SafeArea(
        child: Consumer<SettingsStore>(
          builder: (context, settings, _) {
            return ListView(
              padding: const EdgeInsets.only(top: 8, bottom: 32),
              children: [
                const IosSectionFooter(
                  '進階使用者可調整權重。大部分情況使用預設值即可。',
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: CupertinoButton.filled(
                    onPressed: () => _pasteCsv(context, settings),
                    child: const Text('貼上 CSV 權重'),
                  ),
                ),
                const SizedBox(height: 12),
                CupertinoListSection.insetGrouped(
                  children: [
                    for (var i = 0; i < FSRSScheduler.parameterCount; i++)
                      _ParameterSlider(index: i),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Future<void> _pasteCsv(BuildContext context, SettingsStore settings) async {
    final raw = await showIosTextPrompt(
      context,
      title: '貼上權重',
      placeholder: '21 個以逗號分隔的數字',
      confirmLabel: '套用',
      maxLines: 4,
    );
    if (!context.mounted || raw == null) return;
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return;

    final parts = trimmed.split(RegExp(r'[,\s]+'));
    final values = <double>[];
    for (final p in parts) {
      if (p.isEmpty) continue;
      final v = double.tryParse(p);
      if (v == null) {
        await showIosToast(context, '無法解析權重，請確認格式。');
        return;
      }
      values.add(v);
    }
    if (values.length != FSRSScheduler.parameterCount) {
      await showIosToast(
        context,
        '需要 ${FSRSScheduler.parameterCount} 個數值，目前 ${values.length} 個。',
      );
      return;
    }
    settings.parameters = FSRSScheduler.validated(values);
    await settings.commit();
  }
}

class _ParameterSlider extends StatelessWidget {
  const _ParameterSlider({required this.index});

  final int index;

  @override
  Widget build(BuildContext context) {
    return Consumer<SettingsStore>(
      builder: (context, settings, _) {
        final (min, max) = SettingsStore.boundsForParameter(index);
        final value = settings.parameters[index].clamp(min, max);
        return CupertinoListTile(
          title: Text('w$index'),
          additionalInfo: Text(
            value.toStringAsFixed(4),
            style: const TextStyle(
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
          subtitle: Padding(
            padding: const EdgeInsets.only(top: 8, right: 8),
            child: CupertinoSlider(
              min: min,
              max: max,
              value: value,
              onChanged: (v) async {
                final next = List<double>.from(settings.parameters);
                next[index] = v;
                settings.parameters = FSRSScheduler.validated(next);
                await settings.commit();
              },
            ),
          ),
        );
      },
    );
  }
}
