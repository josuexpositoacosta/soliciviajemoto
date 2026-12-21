import 'package:flutter/material.dart';

/// Colores de la app, adaptados del diseño «Botea» (taxis y motores): oscuro primero, amarillo de taxi como
/// color principal, turquesa de acento y verde para «cerca» / «activo».
abstract final class Colores {
  static const Color primario = Color(0xFFF5B700);
  static const Color sobrePrimario = Color(0xFF16181C);
  static const Color acento = Color(0xFF2DD4BF);
  static const Color exito = Color(0xFF22C55E);
  static const Color error = Color(0xFFEF4444);
}

/// Colores que cambian entre el tema oscuro y el claro.
@immutable
class Paleta extends ThemeExtension<Paleta> {
  const new({
    required this.fondo,
    required this.superficie,
    required this.superficieAlta,
    required this.borde,
    required this.texto,
    required this.tenue,
  });

  static const Paleta oscura = Paleta(
    fondo: Color(0xFF0E0F11),
    superficie: Color(0xFF17191C),
    superficieAlta: Color(0xFF22252A),
    borde: Color(0xFF2A2E34),
    texto: Color(0xFFE5E7EB),
    tenue: Color(0xFF9CA3AF),
  );

  static const Paleta clara = Paleta(
    fondo: Color(0xFFF7F7F8),
    superficie: Color(0xFFFFFFFF),
    superficieAlta: Color(0xFFEEF0F2),
    borde: Color(0xFFE3E5E8),
    texto: Color(0xFF16181C),
    tenue: Color(0xFF5B6270),
  );

  final Color fondo;
  final Color superficie;
  final Color superficieAlta;
  final Color borde;
  final Color texto;
  final Color tenue;

  static Paleta de(BuildContext context) =>
      Theme.of(context).extension<Paleta>() ?? oscura;

  @override
  Paleta copyWith({
    Color? fondo,
    Color? superficie,
    Color? superficieAlta,
    Color? borde,
    Color? texto,
    Color? tenue,
  }) => Paleta(
    fondo: fondo ?? this.fondo,
    superficie: superficie ?? this.superficie,
    superficieAlta: superficieAlta ?? this.superficieAlta,
    borde: borde ?? this.borde,
    texto: texto ?? this.texto,
    tenue: tenue ?? this.tenue,
  );

  @override
  Paleta lerp(Paleta? other, double t) {
    if (other == null) return this;
    return Paleta(
      fondo: Color.lerp(fondo, other.fondo, t)!,
      superficie: Color.lerp(superficie, other.superficie, t)!,
      superficieAlta: Color.lerp(superficieAlta, other.superficieAlta, t)!,
      borde: Color.lerp(borde, other.borde, t)!,
      texto: Color.lerp(texto, other.texto, t)!,
      tenue: Color.lerp(tenue, other.tenue, t)!,
    );
  }
}

/// Espacios y radios del diseño.
abstract final class Medidas {
  static const double xs = 4;
  static const double s = 8;
  static const double m = 16;
  static const double l = 24;
  static const double xl = 32;

  static const double radioControl = 12;
  static const double radioTarjeta = 16;
  static const double radioPildora = 999;

  /// Ancho máximo del contenido en tablet (la app es responsiva).
  static const double anchoMaximo = 480;
}

/// Tema Material 3 claro y oscuro.
abstract final class Tema {
  static ThemeData get oscuro => _crear(Brightness.dark, Paleta.oscura);

  static ThemeData get claro => _crear(Brightness.light, Paleta.clara);

  static ThemeData _crear(Brightness brillo, Paleta p) {
    final esquema = ColorScheme(
      brightness: brillo,
      primary: Colores.primario,
      onPrimary: Colores.sobrePrimario,
      secondary: Colores.acento,
      onSecondary: Colores.sobrePrimario,
      error: Colores.error,
      onError: Colors.white,
      surface: p.superficie,
      onSurface: p.texto,
      onSurfaceVariant: p.tenue,
      surfaceContainerHighest: p.superficieAlta,
      outline: p.borde,
      outlineVariant: p.borde,
    );
    final controles = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(Medidas.radioControl),
    );
    return ThemeData(
      useMaterial3: true,
      brightness: brillo,
      colorScheme: esquema,
      scaffoldBackgroundColor: p.fondo,
      extensions: [p],
      appBarTheme: AppBarTheme(
        backgroundColor: p.fondo,
        foregroundColor: p.texto,
        elevation: 0,
        scrolledUnderElevation: 0,
      ),
      cardTheme: CardThemeData(
        color: p.superficie,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Medidas.radioTarjeta),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: Colores.primario,
          foregroundColor: Colores.sobrePrimario,
          minimumSize: const Size.fromHeight(52),
          shape: controles,
          textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: p.texto,
          backgroundColor: p.superficieAlta,
          side: BorderSide.none,
          minimumSize: const Size.fromHeight(52),
          shape: controles,
          textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: p.superficieAlta,
        contentTextStyle: TextStyle(color: p.texto),
        shape: controles,
      ),
      textTheme: const TextTheme(
        headlineMedium: TextStyle(fontSize: 28, fontWeight: FontWeight.w800),
        titleLarge: TextStyle(fontSize: 24, fontWeight: FontWeight.w700),
        titleMedium: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
        bodyLarge: TextStyle(fontSize: 15),
        bodyMedium: TextStyle(fontSize: 15),
        bodySmall: TextStyle(fontSize: 13),
      ),
    );
  }
}
