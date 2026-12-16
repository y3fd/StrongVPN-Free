import 'package:flutter/material.dart';
import '../services/app_settings.dart';

class AppColors {
  static bool get isDark => AppSettings.instance.isDarkMode;

  static Color get bg => isDark ? const Color(0xFF0A1120) : const Color(0xFFF8FAFC);
  static Color get card => isDark ? const Color(0xFF111B2E) : Colors.white;
  static Color get cardSecondary => isDark ? const Color(0xFF18233C) : const Color(0xFFF1F5F9);
  static Color get border => isDark ? const Color(0xFF1E2A44) : const Color(0xFFE2E8F0);
  static Color get textPrimary => isDark ? Colors.white : const Color(0xFF0F172A);
  static Color get textSecondary => isDark ? const Color(0xFF8A96A6) : const Color(0xFF64748B);
  static Color get divider => isDark ? const Color(0xFF1E2A44) : const Color(0xFFE2E8F0);
  static const Color accent = Color(0xFF1A6DFF);
  static const Color success = Color(0xFF00E676);
  static const Color error = Color(0xFFEF4444);
}

class AppTheme {
  static ThemeData get darkTheme {
    return ThemeData(
      brightness: Brightness.dark,
      fontFamily: 'Arad',
      scaffoldBackgroundColor: const Color(0xFF0A1120),
      colorScheme: const ColorScheme.dark(
        primary: Color(0xFF1A6DFF),
        surface: Color(0xFF111B2E),
        onSurface: Colors.white,
      ),
      textTheme: Typography.material2021().white.apply(fontFamily: 'Arad'),
      primaryTextTheme: Typography.material2021().white.apply(fontFamily: 'Arad'),
      appBarTheme: const AppBarTheme(
        backgroundColor: Color(0xFF0A1120),
        elevation: 0,
        centerTitle: true,
        iconTheme: IconThemeData(color: Colors.white),
        titleTextStyle: TextStyle(
          fontFamily: 'Arad',
          color: Colors.white,
          fontSize: 18,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }

  static ThemeData get lightTheme {
    return ThemeData(
      brightness: Brightness.light,
      fontFamily: 'Arad',
      scaffoldBackgroundColor: const Color(0xFFF8FAFC),
      colorScheme: const ColorScheme.light(
        primary: Color(0xFF1A6DFF),
        surface: Colors.white,
        onSurface: Color(0xFF0F172A),
      ),
      textTheme: Typography.material2021().black.apply(fontFamily: 'Arad'),
      primaryTextTheme: Typography.material2021().black.apply(fontFamily: 'Arad'),
      appBarTheme: const AppBarTheme(
        backgroundColor: Color(0xFFF8FAFC),
        elevation: 0,
        centerTitle: true,
        iconTheme: IconThemeData(color: Color(0xFF0F172A)),
        titleTextStyle: TextStyle(
          fontFamily: 'Arad',
          color: Color(0xFF0F172A),
          fontSize: 18,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }
}
