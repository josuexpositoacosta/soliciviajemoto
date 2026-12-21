import 'package:flutter/material.dart';

/// Tema Material 3 de la app, claro y oscuro, a partir de un color semilla.
abstract final class Tema {
  /// Naranja: se ve bien al sol y recuerda a la señalización vial.
  static const Color semilla = Color(0xFFF57C00);

  static ThemeData get claro => _crear(Brightness.light);

  static ThemeData get oscuro => _crear(Brightness.dark);

  static ThemeData _crear(Brightness brillo) {
    final esquema = ColorScheme.fromSeed(
      seedColor: semilla,
      brightness: brillo,
    );
    return ThemeData(
      colorScheme: esquema,
      useMaterial3: true,
      appBarTheme: AppBarTheme(
        centerTitle: true,
        backgroundColor: esquema.surface,
        foregroundColor: esquema.onSurface,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size.fromHeight(52),
          textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
        ),
      ),
    );
  }
}
