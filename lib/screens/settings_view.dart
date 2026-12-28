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
import 'package:vocab/screens/advanced_schedule_view.dart';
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
                          title: const Text('最長間隔'),
                          additionalInfo: Text(
                            _intervalChoices[settings.maximumIntervalDays] ??
                                '${settings.maximumIntervalDays} 天',
                          ),
                          trailing: const CupertinoListTileChevron(),
                          onTap: () => _pickInterval(context, settings),
                        ),
                        CupertinoListTile(
                          title: const Text('進階排程'),
                          subtitle: const Text('學習步驟、模糊化、FSRS 權重'),
                          trailing: const CupertinoListTileChevron(),
                          onTap: () => pushCupertino(
                            context,
                            const AdvancedScheduleView(),
                          ),
                        ),
                      ],
                    ),
                    CupertinoListSection.insetGrouped(
                      header: const Text('卡片顯示'),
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
                      ],
                    ),
                    CupertinoListSection.insetGrouped(
                      header: const Text('備份與匯出'),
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
                          subtitle: const Text('會取代目前全部單字與紀錄'),
                          onTap: _isRestoringBackup
                              ? null
                              : () => _importProgressBackup(context, settings),
                        ),
                        CupertinoListTile(
                          leading: const Icon(CupertinoIcons.doc),
                          title: const Text('匯出單字內容（JSON）'),
                          subtitle: const Text('不含背誦進度，可再從單字庫匯入'),
                          onTap: () => _exportJson(context),
                        ),
                        CupertinoListTile(
                          leading: const Icon(CupertinoIcons.table),
                          title: const Text('匯出複習紀錄（CSV）'),
                          subtitle: const Text('給 FSRS optimizer 計算個人權重'),
                          onTap: () => _exportReviewLogCsv(context),
                        ),
                      ],
                    ),
                    const IosSectionFooter(
                      '完整備份可與 Swift 版互相還原。',
                    ),
                    CupertinoListSection.insetGrouped(
                      header: const Text('維護與清除'),
                      children: [
                        CupertinoListTile(
                          leading: const Icon(CupertinoIcons.hammer),
                          title: const Text('重建搜尋索引'),
                          subtitle: const Text('搜尋或標籤篩選結果不對時使用'),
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
                    CupertinoListSection.insetGrouped(
                      header: const Text('關於'),
                      children: [
                        CupertinoListTile(
                          title: const Text('日本語本当上手'),
                          subtitle: const Text('以 FSRS-6 間隔重複演算法安排複習'),
                        ),
                        const CupertinoListTile(
                          title: Text('重音資料'),
                          subtitle: Text('Kanjium（Uros O.），CC BY-SA 4.0'),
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

      final restoreSettings = await showIosActionSheet<bool>(
        context: this.context,
        title: '匯入學習進度？',
        message:
            '會刪掉目前全部單字與複習紀錄，換成備份裡的 ${document.cards.length} 張卡，無法復原。',
        actions: [
          if (document.settings != null)
            const IosActionSheetItem(
              label: '還原進度與設定',
              value: true,
              isDestructive: true,
            ),
          const IosActionSheetItem(
            label: '只還原進度',
            value: false,
            isDestructive: true,
          ),
        ],
      );
      if (restoreSettings == null || !mounted) return;

      setState(() => _isRestoringBackup = true);
      final summary = await CardRepository.instance.restoreProgressBackup(
        document,
        settings: settings,
        restoreSettings: restoreSettings,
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
