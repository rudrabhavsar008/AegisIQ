import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

class AppTheme {
  // Mob Control Vibrant Palette
  static const primaryPurple = Color(0xFF6B3CE9);
  static const darkPurpleBg = Color(0xFF191038);
  static const darkCardBg = Color(0xFF251A4D);
  static const darkCardBorder = Color(0xFF3C2C75);

  static const lightBg = Color(0xFFEDEBF8);
  static const lightCardBg = Color(0xFFFFFFFF);
  static const lightCardBorder = Color(0xFFD6CEF6);

  // Status & Badges
  static const colorEntry = Color(0xFF00E096);    // Bright Mint
  static const colorExit = Color(0xFFFF9F1C);     // Radiant Amber
  static const colorDenied = Color(0xFFFF3366);   // Neon Coral
  static const colorShield = Color(0xFF00D2FF);   // Cyan Badge

  static final TextTheme _lightTextTheme = GoogleFonts.nunitoTextTheme(
    ThemeData.light().textTheme,
  ).apply(
    bodyColor: const Color(0xFF1E144F),
    displayColor: const Color(0xFF1E144F),
  );

  static final TextTheme _darkTextTheme = GoogleFonts.nunitoTextTheme(
    ThemeData.dark().textTheme,
  ).apply(
    bodyColor: Colors.white,
    displayColor: Colors.white,
  );

  static final ThemeData lightTheme = ThemeData(
    brightness: Brightness.light,
    scaffoldBackgroundColor: lightBg,
    colorScheme: const ColorScheme.light(
      primary: primaryPurple,
      secondary: Color(0xFF7A6BA8),
      surface: lightCardBg,
      error: colorDenied,
    ),
    textTheme: _lightTextTheme,
    appBarTheme: const AppBarTheme(
      backgroundColor: Colors.transparent,
      elevation: 0,
      centerTitle: true,
      iconTheme: IconThemeData(color: Color(0xFF1E144F)),
      titleTextStyle: TextStyle(
        color: Color(0xFF1E144F),
        fontSize: 22,
        fontWeight: FontWeight.w900,
        letterSpacing: 0.5,
      ),
    ),
    cardTheme: CardThemeData(
      color: lightCardBg,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: const BorderSide(color: lightCardBorder, width: 2),
      ),
    ),
  );

  static final ThemeData darkTheme = ThemeData(
    brightness: Brightness.dark,
    scaffoldBackgroundColor: darkPurpleBg,
    colorScheme: const ColorScheme.dark(
      primary: Color(0xFF8B5CF6),
      secondary: Color(0xFFA594D8),
      surface: darkCardBg,
      error: colorDenied,
    ),
    textTheme: _darkTextTheme,
    appBarTheme: const AppBarTheme(
      backgroundColor: Colors.transparent,
      elevation: 0,
      centerTitle: true,
      iconTheme: IconThemeData(color: Colors.white),
      titleTextStyle: TextStyle(
        color: Colors.white,
        fontSize: 22,
        fontWeight: FontWeight.w900,
        letterSpacing: 0.5,
      ),
    ),
    cardTheme: CardThemeData(
      color: darkCardBg,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: const BorderSide(color: darkCardBorder, width: 2),
      ),
    ),
  );
}