import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soliciviajemoto/core/copia_local.dart';
import 'package:soliciviajemoto/core/reloj.dart';

/// El último punto que el usuario confirmó en «Mi ubicación». Sin GPS, el inicio y el pedido parten de él; no es una lectura:
/// donde se enseña se dice «Tu punto», no «Tú».
class PuntoConfirmado {
  const new({required this.punto, required this.en, this.nombre, this.ciudad});

  factory desde(Map<String, dynamic> datos) => PuntoConfirmado(
    punto: CorreccionUbicacion._punto(datos['punto']),
    en: DateTime.fromMillisecondsSinceEpoch(datos['en'] as int),
    nombre: datos['nombre'] as String?,
    ciudad: datos['ciudad'] as String?,
  );

  final LatLng punto;

  /// Cuándo lo confirmó.
  final DateTime en;

  /// Como lo escribió, o su dirección; null si lo guardó una versión anterior.
  final String? nombre;
  final String? ciudad;

  /// Pasado esto ya no se da por hecho que siga ahí: se le pregunta. Es menos de lo que se tarda en llegar a otra provincia, y
  /// en la misma mañana no se repite.
  static const vale = Duration(hours: 3);

  bool viejo(DateTime ahora) => ahora.difference(en).abs() > vale;

  /// Cabe en una línea sobre el mapa.
  String get corto {
    final nombre = this.nombre?.split(',').first.trim();
    if (nombre == null || nombre.isEmpty) return 'Tu punto';
    return 'Tu punto: ${nombre.length > 24 ? '${nombre.substring(0, 23).trim()}…' : nombre}';
  }

  Map<String, dynamic> aMapa() => {
    'punto': [punto.latitude, punto.longitude],
    'en': en.millisecondsSinceEpoch,
    'nombre': ?nombre,
    'ciudad': ?ciudad,
  };
}

/// El punto que el usuario corrigió a mano (P04) manda sobre el GPS hasta que el teléfono se aleje [alcance] metros
/// de donde estaba al corregir y del propio punto. Se guarda en el teléfono. El estado cambia con cada corrección, para volver a consultar.
class CorreccionUbicacion extends Notifier<int> {
  static const alcance = 300.0;
  static const _clave = CopiaLocal.claveCorreccion;

  @override
  int build() => 0;

  void avisar() => state++;

  /// Guarda el punto confirmado, también si es el del GPS. Con [nombre] como lo enseñará el inicio.
  Future<void> confirmar({
    required String usuario,
    required LatLng punto,
    required String? nombre,
    required String? ciudad,
  }) => _guardar(
    usuario,
    PuntoConfirmado(
      punto: punto,
      en: ref.read(relojProvider)(),
      nombre: nombre,
      ciudad: ciudad,
    ),
  );

  Future<void> _guardar(String usuario, PuntoConfirmado punto) => ref
      .read(copiaLocalProvider)
      .guardar(usuario, ParteCopia.punto, punto.aMapa());

  /// Dijo que sigue ahí. No avisa: no hay nada que volver a consultar.
  Future<void> renovar(String usuario, PuntoConfirmado punto) async {
    await _guardar(
      usuario,
      PuntoConfirmado(
        punto: punto.punto,
        en: ref.read(relojProvider)(),
        nombre: punto.nombre,
        ciudad: punto.ciudad,
      ),
    );
    if (ref.mounted) ref.read(puntoRenovadoProvider.notifier).avisar();
  }

  /// Deja [antes]: el que se acaba de confirmar no llegó al servidor.
  Future<void> deshacer(String usuario, PuntoConfirmado? antes) => antes == null
      ? ref.read(copiaLocalProvider).quitar(ParteCopia.punto)
      : _guardar(usuario, antes);

  /// El punto confirmado en [ciudad], la del perfil: si la cambió en otro teléfono, el de este ya no vale.
  Future<PuntoConfirmado?> confirmado(String usuario, String? ciudad) async {
    try {
      final datos = await ref
          .read(copiaLocalProvider)
          .leer(usuario, ParteCopia.punto);
      if (datos != null) {
        final punto = PuntoConfirmado.desde(datos);
        return punto.ciudad == null || punto.ciudad == ciudad ? punto : null;
      }
      // Las versiones anteriores solo guardaban la corrección, sin su nombre.
      final prefs = await SharedPreferences.getInstance();
      final texto = prefs.getString(_clave);
      if (texto == null) return null;
      final corregido = jsonDecode(texto) as Map<String, dynamic>;
      if (corregido['usuario'] != usuario) return null;
      return PuntoConfirmado(
        punto: _punto(corregido['punto']),
        en: DateTime.fromMillisecondsSinceEpoch(0),
      );
    } on Object {
      return null;
    }
  }

  /// Lo que hay guardado, para volver a ello con [volver].
  Future<({PuntoConfirmado? punto, String? corregido})> foto(
    String usuario,
    String? ciudad,
  ) async {
    final datos = await ref
        .read(copiaLocalProvider)
        .leer(usuario, ParteCopia.punto);
    String? corregido;
    try {
      corregido = (await SharedPreferences.getInstance()).getString(_clave);
    } on Exception {
      // Como si no hubiera.
    }
    return (
      punto: datos == null ? null : await confirmado(usuario, ciudad),
      corregido: corregido,
    );
  }

  Future<void> volver(
    String usuario,
    ({PuntoConfirmado? punto, String? corregido}) foto,
  ) async {
    await deshacer(usuario, foto.punto);
    final corregido = foto.corregido;
    if (corregido == null) return await borrar();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_clave, corregido);
    } on Exception {
      // Solo se pierde la corrección.
    }
  }

  /// Se supo después de qué ciudad es el punto: sigue siendo el mismo.
  Future<void> ponerCiudad(String usuario, LatLng punto, String ciudad) async {
    final p = await confirmado(usuario, null);
    if (p == null || p.punto != punto) return;
    await _guardar(
      usuario,
      PuntoConfirmado(punto: punto, en: p.en, nombre: p.nombre, ciudad: ciudad),
    );
  }

  /// [gps]: dónde decía el GPS que estaba. Sin GPS se toma el propio punto.
  Future<void> guardar({
    required String usuario,
    required LatLng punto,
    LatLng? gps,
  }) async {
    final desde = gps ?? punto;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _clave,
        jsonEncode({
          'usuario': usuario,
          'punto': [punto.latitude, punto.longitude],
          'gps': [desde.latitude, desde.longitude],
        }),
      );
    } on Exception {
      // Solo se pierde la corrección al reabrir.
    }
  }

  Future<void> borrar() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_clave);
    } on Exception {
      // Caducará al alejarse.
    }
  }

  /// El punto corregido, si sigue valiendo con el teléfono en [gps]. Al alejarse se olvida, también como punto que enseñar
  /// al abrir, pero solo si es seguro: con una [precision] mala, el GPS puede decir que está lejos sin haberse movido.
  ///
  /// Se mira también desde el punto: el GPS de cuando se corrigió pudo fallar más que [alcance], y entonces la primera lectura
  /// buena, justo donde él dijo que estaba, parecería lejos.
  Future<LatLng?> puntoPara(
    String usuario,
    LatLng gps, {
    double precision = 0,
  }) async {
    final copia = ref.read(copiaLocalProvider);
    bool lejos(LatLng desde) =>
        const Distance()(desde, gps) - precision >= alcance;
    try {
      final prefs = await SharedPreferences.getInstance();
      final texto = prefs.getString(_clave);
      final datos = texto == null
          ? null
          : jsonDecode(texto) as Map<String, dynamic>;
      if (datos != null && datos['usuario'] != usuario) return null;
      final guardado = await copia.leer(usuario, ParteCopia.punto);
      final suyo = guardado == null
          ? null
          : PuntoConfirmado.desde(guardado).punto;
      if (datos != null) {
        final corregido = _punto(datos['punto']);
        if (!lejos(_punto(datos['gps'])) || !lejos(corregido)) {
          return corregido;
        }
        await prefs.remove(_clave);
        // Si es otro, se acaba de confirmar y su corrección aún no está escrita.
        if (suyo != corregido) return null;
      } else if (suyo == null || !lejos(suyo)) {
        // Sin corrección: salió del GPS, o una versión anterior ya la olvidó.
        return null;
      }
      await copia.quitar(ParteCopia.punto);
      if (ref.mounted) ref.read(puntoRenovadoProvider.notifier).avisar();
    } on Object {
      // Guardado por otra versión o estropeado: manda el GPS.
    }
    return null;
  }

  static LatLng _punto(dynamic v) {
    final [lat, lon] = (v as List).cast<num>();
    return LatLng(lat.toDouble(), lon.toDouble());
  }
}

/// Cambia cada vez que se renueva el punto, para volver a leerlo.
class PuntoRenovado extends Notifier<int> {
  @override
  int build() => 0;

  void avisar() => state++;
}

final puntoRenovadoProvider = NotifierProvider<PuntoRenovado, int>(
  PuntoRenovado.new,
);

final correccionProvider = NotifierProvider<CorreccionUbicacion, int>(
  CorreccionUbicacion.new,
);
