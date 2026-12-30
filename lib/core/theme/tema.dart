import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Colores fijos del diseño v2 (`docs/diseno/app.lienzo.json`): amarillo de marca, turquesa para la ruta y «tú»,
/// verde para «disponible» y rojo suave para cancelar. Los que cambian con el tema están en [Paleta].
abstract final class Colores {
  static const Color primario = Color(0xFFF5B700);
  static const Color primarioFuerte = Color(0xFFFF8A00);
  static const Color sobrePrimario = Color(0xFF16181C);
  static const Color blanco = Color(0xFFFFFFFF);

  /// Degradado de la marca (logo, avatares, iconos destacados).
  static const LinearGradient degradado = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFFFFC933), primarioFuerte],
  );
}

/// Colores que cambian entre el tema oscuro y el claro (mismos nombres que los tokens del diseño).
@immutable
class Paleta extends ThemeExtension<Paleta> {
  const new({
    required this.fondo,
    required this.superficie,
    required this.superficieAlta,
    required this.vidrio,
    required this.borde,
    required this.texto,
    required this.tenue,
    required this.primarioSuave,
    required this.primarioTexto,
    required this.acento,
    required this.acentoSuave,
    required this.exito,
    required this.exitoSuave,
    required this.peligro,
    required this.peligroSuave,
    required this.sombra,
    required this.mapa,
    required this.manzana,
    required this.parque,
    required this.agua,
    required this.via,
  });

  static const Paleta oscura = Paleta(
    fondo: Color(0xFF0A0B0D),
    superficie: Color(0xFF15171B),
    superficieAlta: Color(0xFF1F2227),
    vidrio: Color(0xD915171B),
    borde: Color(0x14FFFFFF),
    texto: Color(0xFFF4F5F7),
    tenue: Color(0xFFA1A7B3),
    primarioSuave: Color(0x1FF5B700),
    primarioTexto: Color(0xFFFFC933),
    acento: Color(0xFF2DD4BF),
    acentoSuave: Color(0x1F2DD4BF),
    exito: Color(0xFF22C55E),
    exitoSuave: Color(0x1F22C55E),
    peligro: Color(0xFFF87171),
    peligroSuave: Color(0x1FF87171),
    sombra: Color(0x99000000),
    mapa: Color(0xFF1A1E24),
    manzana: Color(0xFF111418),
    parque: Color(0xFF122319),
    agua: Color(0xFF0D1F2D),
    via: Color(0xFF2A3039),
  );

  static const Paleta clara = Paleta(
    fondo: Color(0xFFF5F5F3),
    superficie: Color(0xFFFFFFFF),
    superficieAlta: Color(0xFFEEEFF1),
    vidrio: Color(0xE0FFFFFF),
    borde: Color(0x1A000000),
    texto: Color(0xFF111318),
    tenue: Color(0xFF5A6170),
    primarioSuave: Color(0x29F5B700),
    primarioTexto: Color(0xFF7A5A00),
    acento: Color(0xFF0B7A6C),
    acentoSuave: Color(0x1F0F9E8C),
    exito: Color(0xFF166534),
    exitoSuave: Color(0x1F15803D),
    peligro: Color(0xFFB91C1C),
    peligroSuave: Color(0x1ADC2626),
    sombra: Color(0x2E000000),
    mapa: Color(0xFFE3E7EB),
    manzana: Color(0xFFF2F4F6),
    parque: Color(0xFFD3EBD9),
    agua: Color(0xFFBFDDF0),
    via: Color(0xFFFFFFFF),
  );

  final Color fondo;
  final Color superficie;
  final Color superficieAlta;
  final Color vidrio;
  final Color borde;
  final Color texto;
  final Color tenue;
  final Color primarioSuave;
  final Color primarioTexto;
  final Color acento;
  final Color acentoSuave;
  final Color exito;
  final Color exitoSuave;
  final Color peligro;
  final Color peligroSuave;
  final Color sombra;
  final Color mapa;
  final Color manzana;
  final Color parque;
  final Color agua;
  final Color via;

  static Paleta de(BuildContext context) =>
      Theme.of(context).extension<Paleta>() ?? oscura;

  /// Sombra de las superficies elevadas (tarjetas flotantes, controles sobre el mapa).
  List<BoxShadow> get sombraElevada => [
    BoxShadow(color: sombra, blurRadius: 24, offset: const Offset(0, 8)),
  ];

  /// Sombra hacia arriba de las hojas inferiores.
  List<BoxShadow> get sombraHoja => [
    BoxShadow(color: sombra, blurRadius: 32, offset: const Offset(0, -8)),
  ];

  /// Brillo amarillo del botón principal.
  static const List<BoxShadow> brillo = [
    BoxShadow(color: Color(0x59F5B700), blurRadius: 24, offset: Offset(0, 8)),
  ];

  @override
  Paleta copyWith() => this;

  @override
  Paleta lerp(Paleta? other, double t) {
    if (other == null) return this;
    Color m(Color a, Color b) => Color.lerp(a, b, t)!;
    return Paleta(
      fondo: m(fondo, other.fondo),
      superficie: m(superficie, other.superficie),
      superficieAlta: m(superficieAlta, other.superficieAlta),
      vidrio: m(vidrio, other.vidrio),
      borde: m(borde, other.borde),
      texto: m(texto, other.texto),
      tenue: m(tenue, other.tenue),
      primarioSuave: m(primarioSuave, other.primarioSuave),
      primarioTexto: m(primarioTexto, other.primarioTexto),
      acento: m(acento, other.acento),
      acentoSuave: m(acentoSuave, other.acentoSuave),
      exito: m(exito, other.exito),
      exitoSuave: m(exitoSuave, other.exitoSuave),
      peligro: m(peligro, other.peligro),
      peligroSuave: m(peligroSuave, other.peligroSuave),
      sombra: m(sombra, other.sombra),
      mapa: m(mapa, other.mapa),
      manzana: m(manzana, other.manzana),
      parque: m(parque, other.parque),
      agua: m(agua, other.agua),
      via: m(via, other.via),
    );
  }
}

/// Espacios, radios y alturas del diseño (escala de 4 dp).
abstract final class Medidas {
  static const double xxs = 2;
  static const double xs = 4;
  static const double s = 8;
  static const double sm = 12;
  static const double m = 16;
  static const double l = 24;
  static const double xl = 32;
  static const double xxl = 48;

  static const double radioS = 10;
  static const double radioControl = 16;
  static const double radioTarjeta = 20;
  static const double radioHoja = 28;
  static const double radioPildora = 999;

  static const double altoControl = 56;
  static const double altoToque = 48;

  /// Ancho máximo del contenido en tablet (la app es responsiva).
  static const double anchoMaximo = 480;
}

/// Tipografía: Space Grotesk para titulares y cifras, Inter para el texto.
abstract final class Letra {
  static const String titulos = 'SpaceGrotesk';
  static const String texto = 'Inter';

  static const double mini = 12;
  static const double pequeno = 13;
  static const double cuerpo = 15;
  static const double grande = 17;
  static const double subtitulo = 20;
  static const double titulo = 26;
  static const double display = 34;
  static const double precio = 56;

  /// Space Grotesk es una fuente variable: el grosor va en `fontVariations`.
  static TextStyle titular(
    double tamano, {
    Color? color,
    double espaciado = -0.5,
  }) => TextStyle(
    fontFamily: titulos,
    fontSize: tamano,
    fontWeight: FontWeight.w700,
    fontVariations: const [FontVariation('wght', 700)],
    letterSpacing: espaciado,
    height: 1.15,
    color: color,
  );
}

/// Tema Material 3 claro y oscuro construido con los tokens.
abstract final class Tema {
  static ThemeData get oscuro => _crear(Brightness.dark, Paleta.oscura);

  static ThemeData get claro => _crear(Brightness.light, Paleta.clara);

  /// La hora y los iconos del teléfono, que se lean sobre [Paleta.fondo].
  static SystemUiOverlayStyle barras(Brightness brillo) {
    final oscuro = brillo == Brightness.dark;
    return SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: oscuro ? Brightness.light : Brightness.dark,
      statusBarBrightness: brillo,
    );
  }

  static ThemeData _crear(Brightness brillo, Paleta p) {
    final esquema = ColorScheme(
      brightness: brillo,
      primary: Colores.primario,
      onPrimary: Colores.sobrePrimario,
      secondary: p.acento,
      onSecondary: Colores.sobrePrimario,
      error: p.peligro,
      onError: Colores.blanco,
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
      fontFamily: Letra.texto,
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
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: p.superficieAlta,
        contentTextStyle: TextStyle(color: p.texto, fontFamily: Letra.texto),
        actionTextColor: p.primarioTexto,
        shape: controles,
      ),
      // El amarillo de marca no se lee como texto sobre blanco.
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(foregroundColor: p.primarioTexto),
      ),
      // Apagado, el interruptor se distingue del fondo por su borde y su botón.
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (e) => e.contains(WidgetState.selected) ? null : p.tenue,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (e) => e.contains(WidgetState.selected) ? null : p.superficieAlta,
        ),
        trackOutlineColor: WidgetStateProperty.resolveWith(
          (e) => e.contains(WidgetState.selected) ? null : p.tenue,
        ),
      ),
      // Sin el fondo puesto, Material lo pinta turquesa y una barra a cero parece llena.
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: Colores.primario,
        linearTrackColor: p.superficieAlta,
      ),
      textTheme: TextTheme(
        displaySmall: Letra.titular(Letra.display, espaciado: -1),
        headlineSmall: Letra.titular(Letra.titulo),
        titleLarge: Letra.titular(Letra.subtitulo),
        titleMedium: const TextStyle(
          fontSize: Letra.grande,
          fontWeight: FontWeight.w700,
        ),
        bodyLarge: const TextStyle(fontSize: Letra.grande),
        bodyMedium: const TextStyle(fontSize: Letra.cuerpo),
        bodySmall: const TextStyle(fontSize: Letra.pequeno),
        labelSmall: const TextStyle(
          fontSize: Letra.mini,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
