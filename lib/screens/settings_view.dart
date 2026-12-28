import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:vocab/data/card_repository.dart';
import 'package:vocab/fsrs/settings_store.dart';
import 'package:vocab/import_export/card_importer.dart';
import 'package:vocab/import_export/progress_backup.dart';
import 'package:vocab/models/vocab_card.dart';
import 'package:vocab/screens/fsrs_parameters_view.dart';
import 'package:vocab/theme/ios_theme.dart';
import 'package:vocab/widgets/ios_ui.dart';

/// App settings tab — Cupertino inset-grouped list (HIG).
class SettingsView extends StatefulWidget {
  const SettingsView({super.key});

  @override
  State<SettingsView> createState() => _SettingsViewState();
}

class _SettingsViewState extends State<SettingsView> {
  static const _intervalChoices = <int, String>{
    1: '1 天',
    7: '7 天',
    30: '30 天',
    90: '90 天',
    180: '半年',
    365: '1 年',
    1825: '5 年',
    36500: '無上限',
  };

  bool _restoreSettingsToo = true;
  bool _isRestoringBackup = false;

  Future<void> _save(SettingsStore settings) => settings.commit();

  @override
  Widget build(BuildContext context) {
    return CupertinoPageScaffold(
      backgroundColor: IosTheme.groupedBackground(context),
      child: Consumer<SettingsStore>(
        builder: (context, settings, _) {
          return CustomScrollView(
            slivers: [
              const CupertinoSliverNavigationBar(
                largeTitle: Text('設定'),
                border: null,
              ),
              SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    CupertinoListSection.insetGrouped(
                      header: const Text('學習'),
                      children: [
                        CupertinoListTile(
                          title: Text(
                            '目標保留率 ${(settings.desiredRetention * 100).round()}%',
                          ),
                          subtitle: Padding(
                            padding: const EdgeInsets.only(top: 8, right: 8),
                            child: CupertinoSlider(
                              min: 0.70,
                              max: 0.97,
                              divisions: 27,
                              value: settings.desiredRetention.clamp(0.70, 0.97),
                              onChanged: (v) async {
                                settings.desiredRetention = v;
                                await _save(settings);
                              },
                            ),
                          ),
                        ),
                        CupertinoListTile(
                          title: const Text('每日新卡'),
                          subtitle: Text(
                            '每天最多介紹 ${settings.newCardsPerDay} 張新卡',
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              CupertinoButton(
                                padding: EdgeInsets.zero,
                                minimumSize: const Size(28, 28),
                                onPressed: settings.newCardsPerDay <= 0
                                    ? null
                                    : () async {
                                        settings.newCardsPerDay -= 1;
                                        await _save(settings);
                                      },
                                child: const Icon(CupertinoIcons.minus_circle),
                              ),
                              SizedBox(
                                width: 28,
                                child: Text(
                                  '${settings.newCardsPerDay}',
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                    fontFeatures: [FontFeature.tabularFigures()],
                                  ),
                                ),
                              ),
                              CupertinoButton(
                                padding: EdgeInsets.zero,
                                minimumSize: const Size(28, 28),
                                onPressed: () async {
                                  settings.newCardsPerDay += 1;
                                  await _save(settings);
                                },
                                child: const Icon(CupertinoIcons.plus_circle),
                              ),
                            ],
                          ),
                        ),
                        CupertinoListTile(
                          title: const Text('最長間隔'),
                          additionalInfo: Text(
                            _intervalChoices[settings.maximumIntervalDays] ??
                                '${settings.maximumIntervalDays} 天',
                          ),
                          trailing: const CupertinoListTileChevron(),
                          onTap: () => _pickInterval(context, settings),
                        ),
                        CupertinoListTile(
                          title: const Text('到期日模糊化'),
                          subtitle: const Text('避免同一天學的字永遠同一天到期'),
                          trailing: CupertinoSwitch(
                            value: settings.enableFuzzing,
                            onChanged: (v) async {
                              settings.enableFuzzing = v;
                              await _save(settings);
                            },
                          ),
                        ),
                      ],
                    ),
                    CupertinoListSection.insetGrouped(
                      header: const Text('振假名'),
                      children: [
                        CupertinoListTile(
                          title: const Text('正面顯示振假名'),
                          trailing: CupertinoSwitch(
                            value: settings.showFuriganaOnFront,
                            onChanged: (v) async {
                              settings.showFuriganaOnFront = v;
                              await _save(settings);
                            },
                          ),
                        ),
                        CupertinoListTile(
                          title: const Text('背面顯示振假名'),
                          trailing: CupertinoSwitch(
                            value: settings.showFuriganaOnBack,
                            onChanged: (v) async {
                              settings.showFuriganaOnBack = v;
                              await _save(settings);
                            },
                          ),
                        ),
                        CupertinoListTile(
                          title: const Text('使用 Core Text 注音'),
                          subtitle: const Text('Flutter 版不支援，僅保留選項以對應 Swift 版'),
                          trailing: CupertinoSwitch(
                            value: settings.useCoreTextRuby,
                            onChanged: null,
                          ),
                        ),
                      ],
                    ),
                    CupertinoListSection.insetGrouped(
                      header: const Text('短期步驟'),
                      children: [
                        _StepsSection(
                          title: '新卡學習步驟（分鐘）',
                          steps: settings.learningStepsMinutes,
                          onChanged: (next) async {
                            settings.learningStepsMinutes = next;
                            await _save(settings);
                          },
                        ),
                        _StepsSection(
                          title: '重新學習步驟（分鐘）',
                          steps: settings.relearningStepsMinutes,
                          onChanged: (next) async {
                            settings.relearningStepsMinutes = next;
                            await _save(settings);
                          },
                        ),
                      ],
                    ),
                    CupertinoListSection.insetGrouped(
                      header: const Text('FSRS-6'),
                      children: [
                        CupertinoListTile(
                          title: const Text('模型權重'),
                          subtitle: Text(
                            settings.isUsingDefaultParameters
                                ? '使用預設參數'
                                : '已自訂參數',
                          ),
                          trailing: const CupertinoListTileChevron(),
                          onTap: () {
                            pushCupertino(
                              context,
                              const FsrsParametersView(),
                            );
                          },
                        ),
                        CupertinoListTile(
                          leading: Icon(
                            CupertinoIcons.arrow_counterclockwise,
                            color: settings.isUsingDefaultParameters
                                ? IosTheme.tertiaryLabel(context)
                                : IosTheme.accent,
                          ),
                          title: Text(
                            '將權重重設為預設',
                            style: TextStyle(
                              color: settings.isUsingDefaultParameters
                                  ? IosTheme.tertiaryLabel(context)
                                  : IosTheme.label(context),
                            ),
                          ),
                          onTap: settings.isUsingDefaultParameters
                              ? null
                              : () async {
                                  settings.resetParametersToDefault();
                                  await _save(settings);
                                },
                        ),
                        CupertinoListTile(
                          leading: const Icon(CupertinoIcons.table),
                          title: const Text('匯出複習紀錄（給 optimizer）'),
                          subtitle: const Text('CSV：card_id / rating / state'),
                          onTap: () => _exportReviewLogCsv(context),
                        ),
                      ],
                    ),
                    CupertinoListSection.insetGrouped(
                      header: const Text('資料'),
                      children: [
                        CupertinoListTile(
                          leading: const Icon(CupertinoIcons.share),
                          title: const Text('匯出學習進度（完整備份）'),
                          subtitle: const Text('單字 + FSRS 狀態 + 每筆複習紀錄 + 設定'),
                          onTap: () => _exportProgressBackup(context, settings),
                        ),
                        CupertinoListTile(
                          leading: _isRestoringBackup
                              ? const CupertinoActivityIndicator()
                              : const Icon(CupertinoIcons.square_arrow_down),
                          title: Text(
                            _isRestoringBackup ? '正在還原…' : '匯入學習進度',
                          ),
                          subtitle: const Text('會先清空現有單字再整批寫入'),
                          onTap: _isRestoringBackup
                              ? null
                              : () => _importProgressBackup(context, settings),
                        ),
                        CupertinoListTile(
                          title: const Text('匯入時一併還原設定'),
                          subtitle: const Text('含目標記憶率、每日新卡、FSRS 權重等'),
                          trailing: CupertinoSwitch(
                            value: _restoreSettingsToo,
                            onChanged: _isRestoringBackup
                                ? null
                                : (v) =>
                                    setState(() => _restoreSettingsToo = v),
                          ),
                        ),
                        CupertinoListTile(
                          leading: const Icon(CupertinoIcons.doc),
                          title: const Text('匯出全部單字（僅內容 JSON）'),
                          subtitle: const Text('不含背誦進度，可再從單字庫匯入'),
                          onTap: () => _exportJson(context),
                        ),
                        CupertinoListTile(
                          leading: const Icon(CupertinoIcons.hammer),
                          title: const Text('重建搜尋索引'),
                          onTap: () => _rebuildIndexes(context),
                        ),
                        CupertinoListTile(
                          leading: Icon(
                            CupertinoIcons.clock,
                            color: IosTheme.destructive(context),
                          ),
                          title: Text(
                            '重設所有排程',
                            style: TextStyle(
                              color: IosTheme.destructive(context),
                            ),
                          ),
                          subtitle: const Text('保留單字內容，清除進度與紀錄'),
                          onTap: () => _confirmDestructive(
                            context,
                            title: '重設所有排程？',
                            body: '所有卡片的 FSRS 狀態與複習紀錄將被清除，內容不會刪除。',
                            confirmLabel: '重設',
                            onConfirm: () async {
                              await CardRepository.instance.resetSchedules();
                              if (context.mounted) {
                                await showIosToast(context, '已重設排程。');
                              }
                            },
                          ),
                        ),
                        CupertinoListTile(
                          leading: Icon(
                            CupertinoIcons.delete,
                            color: IosTheme.destructive(context),
                          ),
                          title: Text(
                            '刪除全部單字',
                            style: TextStyle(
                              color: IosTheme.destructive(context),
                            ),
                          ),
                          onTap: () => _confirmDestructive(
                            context,
                            title: '刪除全部單字？',
                            body: '此操作無法復原，所有單字與複習紀錄都會被刪除。',
                            confirmLabel: '刪除',
                            onConfirm: () async {
                              await CardRepository.instance.deleteAll();
                              if (context.mounted) {
                                await showIosToast(context, '已刪除全部單字。');
                              }
                            },
                          ),
                        ),
                      ],
                    ),
                    const IosSectionFooter(
                      '「完整備份」含單字、FSRS 排程狀態、每筆複習紀錄與學習設定，可與 Swift 版互相還原。'
                      '「僅內容 JSON」不含背誦進度。匯入學習進度會先清空現有單字再整批寫入。',
                    ),
                    CupertinoListSection.insetGrouped(
                      header: const Text('關於'),
                      children: [
                        CupertinoListTile(
                          title: const Text('日本語本当上手'),
                          subtitle: const Text(
                            'FSRS-6 · Flutter\n'
                            '以間隔重複演算法排程複習，幫助長期記住日文詞彙。',
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 32),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _pickInterval(
    BuildContext context,
    SettingsStore settings,
  ) async {
    final picked = await showIosActionSheet<int>(
      context: context,
      title: '最長間隔',
      actions: [
        for (final e in _intervalChoices.entries)
          IosActionSheetItem(
            label: e.value,
            value: e.key,
            isDefault: e.key == settings.maximumIntervalDays,
          ),
      ],
    );
    if (picked == null || !context.mounted) return;
    settings.maximumIntervalDays = picked;
    await _save(settings);
  }

  Future<void> _exportJson(BuildContext context) async {
    try {
      final cards = await CardRepository.instance.allCards();
      final data = cards.map(_cardToData).toList();
      final bytes = CardExporter.json(data);
      if (!context.mounted) return;
      await _shareBytes(
        context,
        bytes,
        'vocab-cards.json',
        mimeType: 'application/json',
      );
    } catch (e) {
      if (context.mounted) {
        await showIosToast(context, '匯出失敗：$e');
      }
    }
  }

  Future<void> _exportProgressBackup(
    BuildContext context,
    SettingsStore settings,
  ) async {
    try {
      final cards = await CardRepository.instance.allCards(withLogs: true);
      if (cards.isEmpty) {
        if (context.mounted) {
          await showIosToast(context, '還沒有單字可以備份。');
        }
        return;
      }
      final bytes = ProgressBackup.make(
        cards: cards,
        settings: settings.snapshot,
      );
      final stamp = DateFormat('yyyyMMdd-HHmm').format(DateTime.now());
      if (!context.mounted) return;
      await _shareBytes(
        context,
        bytes,
        'vocab-progress-$stamp.json',
        mimeType: 'application/json',
      );
    } catch (e) {
      if (context.mounted) {
        await showIosToast(context, '匯出失敗：$e');
      }
    }
  }

  Future<void> _importProgressBackup(
    BuildContext context,
    SettingsStore settings,
  ) async {
    try {
      final file = await FilePicker.pickFile(
        dialogTitle: '選擇學習進度備份',
        type: FileType.custom,
        allowedExtensions: const ['json'],
      );
      if (file == null) return;

      final bytes = await file.readAsBytes();
      final document = ProgressBackup.decode(bytes);
      if (!mounted) return;

      final count = document.cards.length;
      final body = _restoreSettingsToo
          ? '會刪掉目前全部單字與複習紀錄，再寫入備份裡的 $count 張卡，並還原學習設定。'
          : '會刪掉目前全部單字與複習紀錄，再寫入備份裡的 $count 張卡。學習設定維持現狀。';
      final confirm = await showIosConfirm(
        this.context,
        title: '匯入學習進度？',
        body: body,
        confirmLabel: '還原',
        isDestructive: true,
      );
      if (!confirm || !mounted) return;

      setState(() => _isRestoringBackup = true);
      final summary = await CardRepository.instance.restoreProgressBackup(
        document,
        settings: settings,
        restoreSettings: _restoreSettingsToo,
      );
      if (!mounted) return;
      setState(() => _isRestoringBackup = false);

      final parts = <String>[
        '已還原 ${summary.cardCount} 張卡、${summary.reviewCount} 筆複習紀錄。',
      ];
      if (summary.restoredSettings) {
        parts.add('學習設定也已還原。');
      }
      await showIosToast(this.context, parts.join(' '));
    } catch (e) {
      if (mounted) {
        setState(() => _isRestoringBackup = false);
        await showIosToast(this.context, '匯入失敗：$e');
      }
    }
  }

  Future<void> _exportReviewLogCsv(BuildContext context) async {
    try {
      final cards = await CardRepository.instance.allCards(withLogs: true);
      final csv = CardExporter.reviewLogCSV([
        for (var i = 0; i < cards.length; i++)
          (
            index: i,
            logs: [
              for (final log in cards[i].logs)
                ReviewLogLike(
                  reviewedAt: log.reviewedAt,
                  ratingValue: log.rating.value,
                  stateAfterValue: log.stateAfter.value,
                ),
            ],
          ),
      ]);
      final bytes = Uint8List.fromList(utf8.encode(csv));
      if (!context.mounted) return;
      await _shareBytes(
        context,
        bytes,
        'vocab-review-logs.csv',
        mimeType: 'text/csv',
      );
    } catch (e) {
      if (context.mounted) {
        await showIosToast(context, '匯出失敗：$e');
      }
    }
  }

  Future<void> _rebuildIndexes(BuildContext context) async {
    try {
      final count = await CardRepository.instance.rebuildSearchIndexes();
      if (context.mounted) {
        await showIosToast(context, '已重建 $count 張卡的索引。');
      }
    } catch (e) {
      if (context.mounted) {
        await showIosToast(context, '重建失敗：$e');
      }
    }
  }

  Future<void> _shareBytes(
    BuildContext context,
    List<int> bytes,
    String filename, {
    required String mimeType,
  }) async {
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/$filename');
    await file.writeAsBytes(bytes);
    if (!context.mounted) return;
    // iPad refuses to open the share sheet without an anchor.
    final box = context.findRenderObject()! as RenderBox;
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(file.path, mimeType: mimeType, name: filename)],
        subject: filename,
        sharePositionOrigin: box.localToGlobal(Offset.zero) & box.size,
      ),
    );
  }

  Future<void> _confirmDestructive(
    BuildContext context, {
    required String title,
    required String body,
    required String confirmLabel,
    required Future<void> Function() onConfirm,
  }) async {
    final ok = await showIosConfirm(
      context,
      title: title,
      body: body,
      confirmLabel: confirmLabel,
      isDestructive: true,
    );
    if (!ok) return;
    try {
      await onConfirm();
    } catch (e) {
      if (context.mounted) await showIosToast(context, '操作失敗：$e');
    }
  }
}

VocabCardData _cardToData(VocabCard c) => VocabCardData(
      expression: c.expression,
      reading: c.reading,
      furiganaMarkup: c.furiganaMarkup,
      meaning: c.meaning,
      exampleJapanese: c.exampleJapanese,
      exampleMarkup: c.exampleMarkup,
      exampleMeaning: c.exampleMeaning,
      partOfSpeech: c.partOfSpeech,
      tags: List.of(c.tags),
      note: c.note,
      groupingIndex: c.groupingIndex,
    );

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
    if (m < 60) return '${m.round()} 分鐘';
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
