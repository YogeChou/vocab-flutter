import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart' show DefaultMaterialLocalizations, Theme;
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vocab/data/card_repository.dart';
import 'package:vocab/fsrs/settings_store.dart';
import 'package:vocab/models/pitch_accents.dart';
import 'package:vocab/models/verb_pair_table.dart';
import 'package:vocab/models/vocab_tags.dart';
import 'package:vocab/screens/deck_list_view.dart';
import 'package:vocab/screens/settings_view.dart';
import 'package:vocab/screens/stats_view.dart';
import 'package:vocab/screens/study_view.dart';
import 'package:vocab/theme/ios_theme.dart';
import 'package:vocab/widgets/floating_dock.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
  ]);

  final settings = SettingsStore();
  await settings.load();
  await CardRepository.instance.database;
  // Build 自／他 pair index before the first verb card opens.
  VerbPairTable.warmUp();
  await PitchAccents.load();
  // Store library statistics before the stats tab is opened.
  unawaited(
    CardRepository.instance
        .computeStats(dailyNew: settings.newCardsPerDay)
        .then<void>(
          (_) {},
          onError: (Object error, StackTrace stack) {
            FlutterError.reportError(
              FlutterErrorDetails(
                exception: error,
                stack: stack,
                library: 'vocab',
                context: ErrorDescription('storing library stats'),
              ),
            );
          },
        ),
  );

  runApp(VocabApp(settings: settings));
}

class VocabApp extends StatelessWidget {
  const VocabApp({required this.settings, super.key});

  final SettingsStore settings;

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider.value(
      value: settings,
      child: CupertinoApp(
        title: '日本語本当上手',
        debugShowCheckedModeBanner: false,
        theme: IosTheme.light(),
        localizationsDelegates: const [
          DefaultCupertinoLocalizations.delegate,
          DefaultMaterialLocalizations.delegate,
          DefaultWidgetsLocalizations.delegate,
        ],
        builder: (context, child) {
          final brightness = MediaQuery.platformBrightnessOf(context);
          final cupertino = brightness == Brightness.dark
              ? IosTheme.dark()
              : IosTheme.light();
          return CupertinoTheme(
            data: cupertino,
            child: Theme(
              data: IosTheme.materialBridge(brightness),
              child: child ?? const SizedBox.shrink(),
            ),
          );
        },
        home: const HomeShell(),
      ),
    );
  }
}

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = 0;
  int _dueBadge = 0;
  int _badgeGeneration = 0;

  // Sit close to the home indicator so answer / rating buttons clear the dock.
  static const _dockBottomGap = 2.0;

  Future<void> _refreshBadge() async {
    final generation = ++_badgeGeneration;
    final prefs = await SharedPreferences.getInstance();
    final studyTag = prefs.getString(VocabTags.studySelectionKey) ?? '';
    final count = await CardRepository.instance.dueCount(
      studyTag: studyTag,
      now: DateTime.now(),
    );
    if (!mounted || generation != _badgeGeneration) return;
    if (count == _dueBadge) return;
    setState(() => _dueBadge = count);
  }

  @override
  Widget build(BuildContext context) {
    final safeBottom = MediaQuery.paddingOf(context).bottom;
    final dockReserve = FloatingDock.height + _dockBottomGap + safeBottom + 6;

    return ColoredBox(
      color: IosTheme.groupedBackground(context),
      child: Stack(
        children: [
          MediaQuery(
            data: MediaQuery.of(context).copyWith(
              padding: MediaQuery.paddingOf(
                context,
              ).copyWith(bottom: dockReserve),
            ),
            child: IndexedStack(
              index: _index,
              children: [
                StudyView(
                  isActive: _index == 0,
                  onQueueChanged: _refreshBadge,
                ),
                DeckListView(isActive: _index == 1),
                StatsView(isActive: _index == 2),
                const SettingsView(),
              ],
            ),
          ),
          Positioned(
            left: 8,
            right: 8,
            bottom: safeBottom + _dockBottomGap,
            child: FloatingDock(
              currentIndex: _index,
              onTap: (i) {
                if (i == _index) return;
                setState(() => _index = i);
              },
              items: [
                FloatingDockItem(
                  kind: DockTabKind.study,
                  label: '學習',
                  badge: _dueBadge,
                ),
                const FloatingDockItem(kind: DockTabKind.library, label: '單字庫'),
                const FloatingDockItem(kind: DockTabKind.stats, label: '統計'),
                const FloatingDockItem(kind: DockTabKind.settings, label: '設定'),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
