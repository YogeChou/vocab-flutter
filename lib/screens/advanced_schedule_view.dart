import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:vocab/fsrs/settings_store.dart';
import 'package:vocab/screens/fsrs_parameters_view.dart';
import 'package:vocab/theme/ios_theme.dart';
import 'package:vocab/widgets/ios_ui.dart';

/// Scheduling options most people never change.
class AdvancedScheduleView extends StatelessWidget {
  const AdvancedScheduleView({super.key});

  @override
  Widget build(BuildContext context) {
    return CupertinoPageScaffold(
      backgroundColor: IosTheme.groupedBackground(context),
      navigationBar: const CupertinoNavigationBar(middle: Text('進階排程')),
      child: SafeArea(
        child: Consumer<SettingsStore>(
          builder: (context, settings, _) {
            return ListView(
              children: [
                CupertinoListSection.insetGrouped(
                  children: [
                    _StepsSection(
                      title: '新卡學習步驟',
                      steps: settings.learningStepsMinutes,
                      onChanged: (next) {
                        settings.learningStepsMinutes = next;
                        settings.commit();
                      },
                    ),
                  ],
                ),
                CupertinoListSection.insetGrouped(
                  children: [
                    _StepsSection(
                      title: '忘記後重新學習步驟',
                      steps: settings.relearningStepsMinutes,
                      onChanged: (next) {
                        settings.relearningStepsMinutes = next;
                        settings.commit();
                      },
                    ),
                  ],
                ),
                CupertinoListSection.insetGrouped(
                  children: [
                    CupertinoListTile(
                      title: const Text('到期日模糊化'),
                      subtitle: const Text('避免同一天學的字永遠同一天到期'),
                      trailing: CupertinoSwitch(
                        value: settings.enableFuzzing,
                        onChanged: (v) async {
                          settings.enableFuzzing = v;
                          await settings.commit();
                        },
                      ),
                    ),
                    CupertinoListTile(
                      title: const Text('FSRS-6 模型權重'),
                      additionalInfo: Text(
                        settings.isUsingDefaultParameters ? '預設' : '已自訂',
                      ),
                      trailing: const CupertinoListTileChevron(),
                      onTap: () =>
                          pushCupertino(context, const FsrsParametersView()),
                    ),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _StepsSection extends StatelessWidget {
  const _StepsSection({
    required this.title,
    required this.steps,
    required this.onChanged,
  });

  final String title;
  final List<double> steps;
  final ValueChanged<List<double>> onChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        CupertinoListTile(
          title: Text(title),
          trailing: CupertinoButton(
            padding: EdgeInsets.zero,
            minimumSize: const Size(28, 28),
            onPressed: () => onChanged([...steps, 10]),
            child: const Icon(CupertinoIcons.plus_circle),
          ),
        ),
        for (var i = 0; i < steps.length; i++)
          CupertinoListTile(
            title: Text('步驟 ${i + 1}'),
            additionalInfo: Text(_formatMinutes(steps[i])),
            trailing: CupertinoButton(
              padding: EdgeInsets.zero,
              minimumSize: const Size(28, 28),
              onPressed: steps.length <= 1
                  ? null
                  : () {
                      final next = List<double>.from(steps)..removeAt(i);
                      onChanged(next);
                    },
              child: Icon(
                CupertinoIcons.minus_circle,
                color: steps.length <= 1
                    ? IosTheme.tertiaryLabel(context)
                    : IosTheme.destructive(context),
              ),
            ),
            onTap: () => _editStep(context, i),
          ),
      ],
    );
  }

  String _formatMinutes(double m) {
    if (m < 60) return '${m.toStringAsFixed(m % 1 == 0 ? 0 : 1)} 分鐘';
    final h = m / 60;
    if (h < 24) return '${h.toStringAsFixed(1)} 小時';
    return '${(m / 1440).toStringAsFixed(1)} 天';
  }

  Future<void> _editStep(BuildContext context, int index) async {
    final text = await showIosTextPrompt(
      context,
      title: '編輯步驟 ${index + 1}',
      placeholder: '間隔（分鐘）',
      initialValue: steps[index].toStringAsFixed(
        steps[index] == steps[index].roundToDouble() ? 0 : 1,
      ),
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      inputFormatters: [
        FilteringTextInputFormatter.allow(RegExp(r'[\d.]')),
      ],
    );
    if (text == null) return;
    final minutes = double.tryParse(text.trim());
    if (minutes == null || minutes <= 0) return;
    final next = List<double>.from(steps);
    next[index] = minutes;
    onChanged(next);
  }
}
