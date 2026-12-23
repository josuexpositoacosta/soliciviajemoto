import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// El punto que el usuario corrigió a mano (P04) manda sobre el GPS hasta que el teléfono se aleje [alcance] metros
/// de donde estaba al corregir. Se guarda en el teléfono. El estado cambia con cada corrección, para volver a consultar.
class CorreccionUbicacion extends Notifier<int> {
  static const alcance = 300.0;
  static const _clave = 'ubicacion_corregida';

  @override
  int build() => 0;

  void avisar() => state++;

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

  /// El punto corregido, si sigue valiendo con el teléfono en [gps]. Al alejarse se olvida, pero solo si es seguro: con una
  /// [precision] mala, el GPS puede decir que está lejos sin haberse movido.
  Future<LatLng?> puntoPara(
    String usuario,
    LatLng gps, {
    double precision = 0,
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final texto = prefs.getString(_clave);
      if (texto == null) return null;
      final datos = jsonDecode(texto) as Map<String, dynamic>;
      if (datos['usuario'] != usuario) return null;
      if (const Distance()(_punto(datos['gps']), gps) - precision < alcance) {
        return _punto(datos['punto']);
      }
      await prefs.remove(_clave);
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

final correccionProvider = NotifierProvider<CorreccionUbicacion, int>(
  CorreccionUbicacion.new,
);
