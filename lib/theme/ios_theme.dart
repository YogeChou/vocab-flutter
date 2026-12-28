import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

/// Cupertino theme + helpers for system grouped backgrounds and label colors.
abstract final class IosTheme {
  static const accent = Color(0xFF007AFF);

  /// Soft periwinkle used for the study「顯示答案」button (reference UI).
  static const studyAction = Color(0xFF8DA9D9);

  static CupertinoThemeData light() => const CupertinoThemeData(
        brightness: Brightness.light,
        primaryColor: accent,
        barBackgroundColor: Color(0xF0F9F9F9),
        scaffoldBackgroundColor: CupertinoColors.systemGroupedBackground,
        textTheme: CupertinoTextThemeData(
          primaryColor: accent,
        ),
      );

  static CupertinoThemeData dark() => const CupertinoThemeData(
        brightness: Brightness.dark,
        primaryColor: accent,
        barBackgroundColor: Color(0xF01C1C1E),
        scaffoldBackgroundColor: CupertinoColors.systemGroupedBackground,
        textTheme: CupertinoTextThemeData(
          primaryColor: accent,
        ),
      );

  /// Material theme kept only so charts / Provider descendants can resolve
  /// [Theme.of] and [ColorScheme] without crashing under [CupertinoApp].
  static ThemeData materialBridge(Brightness brightness) {
    final cupertino = brightness == Brightness.dark ? dark() : light();
    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      platform: TargetPlatform.iOS,
      colorScheme: ColorScheme.fromSeed(
        seedColor: accent,
        brightness: brightness,
      ).copyWith(
        primary: accent,
        surface: brightness == Brightness.dark
            ? const Color(0xFF1C1C1E)
            : CupertinoColors.systemBackground,
      ),
      cupertinoOverrideTheme: cupertino,
      splashFactory: NoSplash.splashFactory,
      highlightColor: const Color(0x00000000),
      dividerColor: CupertinoColors.separator,
      scaffoldBackgroundColor: CupertinoColors.systemGroupedBackground,
      appBarTheme: const AppBarTheme(
        centerTitle: true,
        elevation: 0,
        scrolledUnderElevation: 0,
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: brightness == Brightness.dark
            ? const Color(0xFF2C2C2E)
            : CupertinoColors.systemBackground,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
  }

  static Color groupedBackground(BuildContext context) =>
      CupertinoColors.systemGroupedBackground.resolveFrom(context);

  static Color secondaryGroupedBackground(BuildContext context) =>
      CupertinoColors.secondarySystemGroupedBackground.resolveFrom(context);

  static Color systemBackground(BuildContext context) =>
      CupertinoColors.systemBackground.resolveFrom(context);

  static Color label(BuildContext context) =>
      CupertinoColors.label.resolveFrom(context);

  static Color secondaryLabel(BuildContext context) =>
      CupertinoColors.secondaryLabel.resolveFrom(context);

  static Color tertiaryLabel(BuildContext context) =>
      CupertinoColors.tertiaryLabel.resolveFrom(context);

  static Color separator(BuildContext context) =>
      CupertinoColors.separator.resolveFrom(context);

  static bool _isDark(BuildContext context) =>
      CupertinoTheme.of(context).brightness == Brightness.dark;

  // Surfaces of the 文型 pages. Dark values are fixed so that they look the
  // same inside an elevated sheet.
  static Color grammarHeader(BuildContext context) => _isDark(context)
      ? const Color(0xFF2C2C2E)
      : secondaryGroupedBackground(context);

  static Color grammarPanel(BuildContext context) =>
      _isDark(context) ? const Color(0xFF1C1C1E) : systemBackground(context);

  static Color grammarHairline(BuildContext context) =>
      _isDark(context) ? const Color(0xFF3A3A3C) : separator(context);

  /// Ruby and short captions: brighter than [secondaryLabel] in dark mode.
  static Color softLabel(BuildContext context) =>
      _isDark(context) ? const Color(0xFFC7C7CC) : secondaryLabel(context);

  static Color destructive(BuildContext context) =>
      CupertinoColors.destructiveRed.resolveFrom(context);

  static Color systemFill(BuildContext context) =>
      CupertinoColors.systemFill.resolveFrom(context);

  static Color secondarySystemFill(BuildContext context) =>
      CupertinoColors.secondarySystemFill.resolveFrom(context);
}
