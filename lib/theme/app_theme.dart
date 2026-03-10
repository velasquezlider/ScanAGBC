import 'package:flutter/material.dart';

class AppTheme {
  static const Color blue = Color(0xFF1B305F);
  static const Color blueDark = Color(0xFF142A54);
  static const Color blueMid = Color(0xFF2B4C88);
  static const Color yellow = Color(0xFFF5BD28);
  static const Color yellowSoft = Color(0xFFFBE19A);
  static const Color yellowSurface = Color(0xFFFFF7E7);
  static const Color yellowField = Color(0xFFFFF1CF);
  static const Color yellowLight = Color(0xFFFFF8E8);
  static const Color orangeWarm = Color(0xFFF8CF6A);
  static const Color confirmBlue = Color(0xFF2B6FC4);
  static const Color confirmBlueDark = Color(0xFF235DA5);
  static const Color successGreen = Color(0xFF39FF14);
  static const Color warningYellow = Color(0xFFFFEA00);
  static const Color errorRed = Color(0xFFDC2626);
  static const Color errorSoft = Color(0xFFFFE4E6);

  static ThemeData buildTheme() {
    final colorScheme = ColorScheme.fromSeed(
      seedColor: yellow,
      primary: blue,
      secondary: yellow,
      surface: yellowSurface,
      error: errorRed,
      brightness: Brightness.light,
    );

    return ThemeData(
      useMaterial3: true,
      fontFamily: 'Roboto',
      colorScheme: colorScheme,
      scaffoldBackgroundColor: yellow,
      appBarTheme: const AppBarTheme(
        backgroundColor: yellow,
        foregroundColor: blue,
        elevation: 0,
      ),
      snackBarTheme: const SnackBarThemeData(
        backgroundColor: blue,
        contentTextStyle: TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}
