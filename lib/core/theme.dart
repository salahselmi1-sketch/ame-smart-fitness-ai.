import 'package:flutter/material.dart';

class AmeColors {
  static const black = Color(0xFF07090C);
  static const navy = Color(0xFF0B1A2E);
  static const navy2 = Color(0xFF12284A);
  static const green = Color(0xFF1FD18B);
  static const greenDark = Color(0xFF0E9F67);
  static const amber = Color(0xFFFFB020);
  static const red = Color(0xFFFF4D4F);
}

ThemeData buildTheme(Brightness b, double textScale) {
  final dark = b == Brightness.dark;
  final scheme = ColorScheme.fromSeed(
    seedColor: AmeColors.green,
    brightness: b,
    primary: dark ? AmeColors.green : AmeColors.greenDark,
    secondary: AmeColors.navy2,
    surface: dark ? AmeColors.navy : const Color(0xFFF5F8FB),
    error: AmeColors.red,
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: dark ? AmeColors.black : const Color(0xFFEFF3F7),
    appBarTheme: AppBarTheme(
      backgroundColor: dark ? AmeColors.black : AmeColors.navy,
      foregroundColor: Colors.white,
      elevation: 0,
      centerTitle: true,
    ),
    cardTheme: CardThemeData(
      color: dark ? AmeColors.navy : Colors.white,
      elevation: dark ? 0 : 1,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: dark ? AmeColors.navy2 : const Color(0xFFDDE5EE)),
      ),
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(48, 48),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
      isDense: true,
    ),
  );
}
