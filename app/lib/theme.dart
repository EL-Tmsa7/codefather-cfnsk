import 'package:flutter/material.dart';

/// Red and black (و-2, D-057). Colours follow the Stitch design system.
class CfColors {
  static const black = Color(0xff0e0a0a);
  static const surface = Color(0xff1a1212);
  static const red = Color(0xffb3121b);
  static const gold = Color(0xffd9a441);
  static const text = Color(0xfff3e9e2);
  static const muted = Color(0xffa8968c);
}

ThemeData codefatherTheme() {
  final scheme =
      ColorScheme.fromSeed(
        seedColor: CfColors.red,
        brightness: Brightness.dark,
      ).copyWith(
        primary: CfColors.red,
        onPrimary: CfColors.text,
        secondary: CfColors.gold,
        surface: CfColors.surface,
        onSurface: CfColors.text,
      );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: CfColors.black,
    appBarTheme: const AppBarTheme(
      backgroundColor: CfColors.black,
      foregroundColor: CfColors.text,
      centerTitle: true,
    ),
  );
}
