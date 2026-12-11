import 'package:flutter/material.dart';

/// Red and black (و-2, D-057). Colours follow the Stitch design system.
/// Fonts (DECISIONS "Goal G3 questions"): Cairo for text and buttons,
/// Aref Ruqaa for big Arabic titles, Cinzel for the name "Codefather".
class CfColors {
  static const black = Color(0xff0e0a0a);
  static const surface = Color(0xff1a1212);
  static const panel = Color(0xd9140e0e);
  static const card = Color(0xff2a1414);
  static const red = Color(0xffb3121b);
  static const brightRed = Color(0xffff4a4f);
  static const gold = Color(0xffd9a441);
  static const softGold = Color(0xffffc27a);
  static const text = Color(0xfff3e9e2);
  static const muted = Color(0xffa8968c);
  static const edge = Color(0x66ffc27a);
}

class CfFonts {
  static const text = 'Cairo';
  static const title = 'Ruqaa';
  static const latin = 'Cinzel';
}

/// A big Arabic title in Ruqaa.
TextStyle titleStyle({double size = 34, Color color = CfColors.text}) =>
    TextStyle(
      fontFamily: CfFonts.title,
      fontSize: size,
      fontWeight: FontWeight.w700,
      color: color,
      height: 1.3,
      shadows: const [Shadow(blurRadius: 8, color: Colors.black)],
    );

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
  final base = ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    fontFamily: CfFonts.text,
  );
  final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(14));
  return base.copyWith(
    scaffoldBackgroundColor: CfColors.black,
    textTheme: base.textTheme.apply(
      bodyColor: CfColors.text,
      displayColor: CfColors.text,
      fontFamily: CfFonts.text,
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: CfColors.black,
      foregroundColor: CfColors.text,
      centerTitle: true,
      titleTextStyle: TextStyle(
        fontFamily: CfFonts.title,
        fontSize: 26,
        fontWeight: FontWeight.w700,
        color: CfColors.text,
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: CfColors.red,
        foregroundColor: CfColors.text,
        disabledBackgroundColor: const Color(0xff3a2626),
        disabledForegroundColor: CfColors.muted,
        shape: shape,
        textStyle: const TextStyle(
          fontFamily: CfFonts.text,
          fontWeight: FontWeight.w700,
          fontSize: 17,
        ),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: CfColors.text,
        backgroundColor: const Color(0xcc0e0a0a),
        side: const BorderSide(color: CfColors.red, width: 1.4),
        shape: shape,
        textStyle: const TextStyle(
          fontFamily: CfFonts.text,
          fontWeight: FontWeight.w600,
          fontSize: 16,
        ),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(foregroundColor: CfColors.softGold),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: const Color(0xcc1a1212),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: CfColors.edge),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: CfColors.edge),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: CfColors.gold, width: 1.5),
      ),
      labelStyle: const TextStyle(color: CfColors.muted),
    ),
    snackBarTheme: const SnackBarThemeData(
      backgroundColor: CfColors.card,
      contentTextStyle: TextStyle(
        fontFamily: CfFonts.text,
        color: CfColors.text,
      ),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (s) =>
            s.contains(WidgetState.selected) ? CfColors.text : CfColors.muted,
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (s) =>
            s.contains(WidgetState.selected) ? CfColors.red : CfColors.surface,
      ),
    ),
  );
}
