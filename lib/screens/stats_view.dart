import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart' show Colors;
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:vocab/data/card_repository.dart';
import 'package:vocab/fsrs/settings_store.dart';
import 'package:vocab/models/vocab_tags.dart';
import 'package:vocab/theme/ios_theme.dart';
import 'package:vocab/widgets/ios_ui.dart';
import 'package:vocab/widgets/tag_chip.dart';

/// Statistics tab: study queue overview and library breakdown.
class StatsView extends StatefulWidget {
  const StatsView({super.key, this.isActive = true});

  final bool isActive;

  @override
  State<StatsView> createState() => _StatsViewState();
}

class _StatsViewState extends State<StatsView> {
  static const _segments = {'study': '學習', 'library': '單字庫'};

  String _segment = 'study';
  LibraryStats? _stats;
  var _loading = false;
  Object? _error;
  var _loadGeneration = 0;

  @override
  void initState() {
    super.initState();
    if (widget.isActive) _load();
  }

  @override
  void didUpdateWidget(covariant StatsView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isActive && !oldWidget.isActive) {
      _load();
    }
  }

  Future<void> _load({bool refresh = false}) async {
    if (!mounted) return;
    final generation = ++_loadGeneration;
    final repo = CardRepository.instance;
    final daily = context.read<SettingsStore>().newCardsPerDay;
    final stored = repo.storedStats;
    final showingStored = stored != null && stored.dailyNew == daily;
    if (showingStored) {
      setState(() {
        _stats = stored;
        _loading = false;
        _error = null;
      });
    } else if (_stats == null) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final stats = await repo.computeStats(
        dailyNew: daily,
        refresh: refresh || !repo.hasFreshStats || !showingStored,
      );
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _stats = stats;
        _loading = false;
        _error = null;
      });
    } catch (e) {
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _loading = false;
        if (_stats == null) _error = e;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return CupertinoPageScaffold(
      backgroundColor: IosTheme.groupedBackground(context),
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          CupertinoSliverNavigationBar(
            largeTitle: const Text('統計'),
            border: null,
            trailing: CupertinoButton(
              padding: EdgeInsets.zero,
              onPressed: _loading ? null : () => _load(refresh: true),
              child: const Icon(CupertinoIcons.refresh),
            ),
          ),
          CupertinoSliverRefreshControl(onRefresh: () => _load(refresh: true)),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: SizedBox(
                width: double.infinity,
                child: CupertinoSlidingSegmentedControl<String>(
                  groupValue: _segment,
                  children: {
                    for (final e in _segments.entries)
                      e.key: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        child: Text(
                          e.value,
                          style: TextStyle(
                            color: IosTheme.label(context),
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                  },
                  onValueChanged: (value) {
                    if (value == null) return;
                    setState(() => _segment = value);
                  },
                ),
              ),
            ),
          ),
          ..._bodySlivers(context),
        ],
      ),
    );
  }

  List<Widget> _bodySlivers(BuildContext context) {
    if (_loading && _stats == null) {
      return [
        const SliverFillRemaining(
          hasScrollBody: false,
          child: Center(child: CupertinoActivityIndicator()),
        ),
      ];
    }
    if (_error != null && _stats == null) {
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '無法載入統計：$_error',
                  style: TextStyle(color: IosTheme.label(context)),
                ),
                const SizedBox(height: 12),
                CupertinoButton.filled(
                  onPressed: () => _load(refresh: true),
                  child: const Text('重試'),
                ),
              ],
            ),
          ),
        ),
      ];
    }
    final stats = _stats;
    if (stats == null) {
      return [const SliverToBoxAdapter(child: SizedBox.shrink())];
    }
    if (stats.total == 0) {
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                CupertinoIcons.chart_bar,
                size: 56,
                color: IosTheme.secondaryLabel(context),
              ),
              const SizedBox(height: 16),
              Text(
                '尚無單字',
                style: TextStyle(fontSize: 18, color: IosTheme.label(context)),
              ),
              const SizedBox(height: 8),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 32),
                child: Text(
                  '匯入或新增單字後，這裡會顯示學習進度與預測。',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: IosTheme.secondaryLabel(context)),
                ),
              ),
            ],
          ),
        ),
      ];
    }
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    return [
      SliverPadding(
        padding: EdgeInsets.fromLTRB(16, 16, 16, bottomInset + 16),
        sliver: SliverToBoxAdapter(
          child: _segment == 'study'
              ? _StudyStatsPanel(stats: stats)
              : _LibraryStatsPanel(stats: stats),
        ),
      ),
    ];
  }
}

class _StudyStatsPanel extends StatelessWidget {
  const _StudyStatsPanel({required this.stats});

  final LibraryStats stats;

  @override
  Widget build(BuildContext context) {
    final retentionPct = (stats.retention * 100).clamp(0, 100);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _CountGrid(
          items: [
            _CountItem('待複習', stats.reviewDueCount, CupertinoColors.systemTeal),
            _CountItem('學習中', stats.learningCount, IosTheme.accent),
            _CountItem(
              '困難單字',
              stats.difficultCount,
              CupertinoColors.systemOrange,
            ),
          ],
        ),
        const SizedBox(height: 24),
        Text(
          '14 天預測（到期張數）',
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w600,
            color: IosTheme.label(context),
          ),
        ),
        const SizedBox(height: 8),
        SizedBox(height: 180, child: _ForecastChart(forecast: stats.forecast)),
        const SizedBox(height: 24),
        Text(
          '14 天活動（複習次數）',
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w600,
            color: IosTheme.label(context),
          ),
        ),
        const SizedBox(height: 8),
        SizedBox(height: 180, child: _ActivityChart(activity: stats.activity)),
        const SizedBox(height: 24),
        IosInsetSurface(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '記憶保留率',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: IosTheme.label(context),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      stats.logCount == 0 ? '尚無複習紀錄' : '依全部評分計算（Again 視為遺忘）',
                      style: TextStyle(
                        fontSize: 13,
                        color: IosTheme.secondaryLabel(context),
                      ),
                    ),
                  ],
                ),
              ),
              Text(
                stats.logCount == 0
                    ? '—'
                    : '${retentionPct.toStringAsFixed(1)}%',
                style: TextStyle(
                  fontSize: 28,
                  fontWeight: FontWeight.bold,
                  color: IosTheme.accent,
                ),
              ),
            ],
          ),
        ),
        if (stats.dailyNew > 0) ...[
          const SizedBox(height: 8),
          Text(
            '每日新卡上限：${stats.dailyNew}',
            style: TextStyle(
              fontSize: 13,
              color: IosTheme.secondaryLabel(context),
            ),
          ),
        ],
      ],
    );
  }
}

class _LibraryStatsPanel extends StatelessWidget {
  const _LibraryStatsPanel({required this.stats});

  final LibraryStats stats;

  int _tagCount(String name) => stats.tagCounts[VocabTags.identity(name)] ?? 0;

  @override
  Widget build(BuildContext context) {
    // Same catalogue layout as Vocab StatsView.TagCatalogue.
    final groups = <({String title, TagKind? kind, List<String> names})>[
      for (final kind in TagKind.all)
        (title: kind.title, kind: kind, names: VocabTags.names(kind)),
      (title: '其他', kind: null, names: const ['custom']),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          '全庫 ${stats.total} 張',
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w600,
            color: IosTheme.secondaryLabel(context),
          ),
        ),
        const SizedBox(height: 12),
        _CountGrid(
          items: [
            _CountItem('未學', stats.unseenCount, Colors.grey),
            _CountItem('學習中', stats.learningCount, Colors.orange),
            _CountItem('已進入複習', stats.reviewCount, Colors.green),
          ],
        ),
        const SizedBox(height: 28),
        Text(
          '標籤',
          style: TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w600,
            color: IosTheme.label(context),
          ),
        ),
        const SizedBox(height: 16),
        for (final group in groups) ...[
          if (group.names.isNotEmpty) ...[
            Text(
              group.title,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: IosTheme.secondaryLabel(context),
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 8,
              children: [
                for (final name in group.names)
                  TagChip(
                    label: name,
                    kind: group.kind,
                    count: _tagCount(name),
                  ),
              ],
            ),
            const SizedBox(height: 22),
          ],
        ],
      ],
    );
  }
}

class _CountItem {
  _CountItem(this.label, this.value, this.color);
  final String label;
  final int value;
  final Color color;
}

class _CountGrid extends StatelessWidget {
  const _CountGrid({required this.items});

  final List<_CountItem> items;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        for (var i = 0; i < items.length; i++) ...[
          if (i > 0) const SizedBox(width: 8),
          Expanded(child: _CountTile(item: items[i])),
        ],
      ],
    );
  }
}

class _CountTile extends StatelessWidget {
  const _CountTile({required this.item});

  final _CountItem item;

  @override
  Widget build(BuildContext context) {
    return IosInsetSurface(
      padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 10),
      child: Column(
        children: [
          Text(
            '${item.value}',
            style: TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.bold,
              color: item.color,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            item.label,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: IosTheme.secondaryLabel(context),
            ),
          ),
        ],
      ),
    );
  }
}

class _ForecastChart extends StatelessWidget {
  const _ForecastChart({required this.forecast});

  final List<int> forecast;

  @override
  Widget build(BuildContext context) {
    final maxY = forecast.fold<int>(0, (a, b) => a > b ? a : b);
    final yMax = maxY == 0 ? 5.0 : maxY * 1.2;
    final now = DateTime.now();

    return BarChart(
      BarChartData(
        maxY: yMax,
        gridData: const FlGridData(show: true, drawVerticalLine: false),
        borderData: FlBorderData(show: false),
        titlesData: FlTitlesData(
          topTitles: const AxisTitles(
            sideTitles: SideTitles(showTitles: false),
          ),
          rightTitles: const AxisTitles(
            sideTitles: SideTitles(showTitles: false),
          ),
          leftTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 28,
              getTitlesWidget: (v, _) => Text(
                v.toInt().toString(),
                style: TextStyle(
                  fontSize: 10,
                  color: IosTheme.secondaryLabel(context),
                ),
              ),
            ),
          ),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              getTitlesWidget: (v, meta) {
                final i = v.toInt();
                if (i < 0 || i >= 14 || i % 2 != 0) {
                  return const SizedBox.shrink();
                }
                final day = now.add(Duration(days: i));
                return Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    DateFormat('M/d').format(day),
                    style: TextStyle(
                      fontSize: 9,
                      color: IosTheme.secondaryLabel(context),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
        barGroups: [
          for (var i = 0; i < 14; i++)
            BarChartGroupData(
              x: i,
              barRods: [
                BarChartRodData(
                  toY: forecast[i].toDouble(),
                  color: IosTheme.accent,
                  width: 10,
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(4),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

class _ActivityChart extends StatelessWidget {
  const _ActivityChart({required this.activity});

  final List<int> activity;

  @override
  Widget build(BuildContext context) {
    final maxY = activity.fold<int>(0, (a, b) => a > b ? a : b);
    final yMax = maxY == 0 ? 5.0 : maxY * 1.2;
    final now = DateTime.now();
    final startOfToday = DateTime(now.year, now.month, now.day);

    return BarChart(
      BarChartData(
        maxY: yMax,
        gridData: const FlGridData(show: true, drawVerticalLine: false),
        borderData: FlBorderData(show: false),
        titlesData: FlTitlesData(
          topTitles: const AxisTitles(
            sideTitles: SideTitles(showTitles: false),
          ),
          rightTitles: const AxisTitles(
            sideTitles: SideTitles(showTitles: false),
          ),
          leftTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 28,
              getTitlesWidget: (v, _) => Text(
                v.toInt().toString(),
                style: TextStyle(
                  fontSize: 10,
                  color: IosTheme.secondaryLabel(context),
                ),
              ),
            ),
          ),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              getTitlesWidget: (v, meta) {
                final i = v.toInt();
                if (i < 0 || i >= 14 || i % 2 != 0) {
                  return const SizedBox.shrink();
                }
                final day = startOfToday.subtract(Duration(days: 13 - i));
                return Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    DateFormat('M/d').format(day),
                    style: TextStyle(
                      fontSize: 9,
                      color: IosTheme.secondaryLabel(context),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
        barGroups: [
          for (var i = 0; i < 14; i++)
            BarChartGroupData(
              x: i,
              barRods: [
                BarChartRodData(
                  toY: activity[i].toDouble(),
                  color: CupertinoColors.systemPurple.resolveFrom(context),
                  width: 10,
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(4),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}
