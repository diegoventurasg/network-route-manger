import 'package:flutter/material.dart';

import 'pages/home_page.dart';

void main() {
  runApp(const NetworkRouteManagerApp());
}

/// Root Material 3 application with neutral Zinc/Slate light and dark themes.
class NetworkRouteManagerApp extends StatefulWidget {
  const NetworkRouteManagerApp({super.key});

  @override
  State<NetworkRouteManagerApp> createState() => _NetworkRouteManagerAppState();
}

class _NetworkRouteManagerAppState extends State<NetworkRouteManagerApp> {
  ThemeMode _themeMode = ThemeMode.system;

  void _toggleTheme() {
    setState(() {
      final isCurrentlyDark =
          _themeMode == ThemeMode.dark ||
          (_themeMode == ThemeMode.system &&
              WidgetsBinding.instance.platformDispatcher.platformBrightness ==
                  Brightness.dark);
      _themeMode = isCurrentlyDark ? ThemeMode.light : ThemeMode.dark;
    });
  }

  ThemeData _buildTheme(Brightness brightness) {
    final isDark = brightness == Brightness.dark;

    // Neutral Zinc/Slate palette
    const slateSeed = Color(0xFF475569);
    final colorScheme =
        ColorScheme.fromSeed(
          seedColor: slateSeed,
          brightness: brightness,
          surface: isDark ? const Color(0xFF09090B) : const Color(0xFFFAFAFA),
        ).copyWith(
          surfaceContainerLowest: isDark
              ? const Color(0xFF09090B)
              : const Color(0xFFFFFFFF),
          surfaceContainerLow: isDark
              ? const Color(0xFF18181B)
              : const Color(0xFFF4F4F5),
          surfaceContainer: isDark
              ? const Color(0xFF18181B)
              : const Color(0xFFFFFFFF),
          surfaceContainerHigh: isDark
              ? const Color(0xFF27272A)
              : const Color(0xFFE4E4E7),
          surfaceContainerHighest: isDark
              ? const Color(0xFF27272A)
              : const Color(0xFFE4E4E7),
          outlineVariant: isDark
              ? const Color(0xFF27272A)
              : const Color(0xFFE4E4E7),
        );

    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: colorScheme.surface,
      appBarTheme: AppBarTheme(
        backgroundColor: colorScheme.surfaceContainerLowest,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: Border(bottom: BorderSide(color: colorScheme.outlineVariant)),
      ),
      cardTheme: CardThemeData(
        color: colorScheme.surfaceContainerLowest,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: colorScheme.outlineVariant),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
        isDense: true,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: colorScheme.surfaceContainerLowest,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: colorScheme.outlineVariant),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Network Route Manager',
      debugShowCheckedModeBanner: false,
      themeMode: _themeMode,
      theme: _buildTheme(Brightness.light),
      darkTheme: _buildTheme(Brightness.dark),
      home: HomePage(themeMode: _themeMode, onToggleTheme: _toggleTheme),
    );
  }
}
