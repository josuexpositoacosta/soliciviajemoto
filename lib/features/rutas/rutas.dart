import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/core/hilo.dart';
import 'package:soliciviajemoto/features/perfil/transporte.dart';
import 'package:soliciviajemoto/features/rutas/calles.dart';
import 'package:soliciviajemoto/features/rutas/motor_rutas.dart';
import 'package:soliciviajemoto/features/rutas/ruta.dart';
import 'package:soliciviajemoto/features/rutas/seguidor.dart';
import 'package:soliciviajemoto/features/rutas/velocidades.dart';

/// Caminos por las calles, calculados en el teléfono y sin internet. El motor vive en otro hilo: se abre con la primera
/// ruta y se cierra tras un rato sin pedir ninguna, para devolver su memoria. No lanza errores.
class Rutas {
  new({
    Future<ByteData> Function()? leer,
    this._descanso = const Duration(minutes: 2),
  }) : _leer = leer ?? (() => rootBundle.load(archivo));

  static const archivo = 'assets/mapa/calles.bin';

  final Future<ByteData> Function() _leer;
  final Duration _descanso;
  Future<Hilo<MotorRutas>>? _hilo;
  Timer? _cierre;
  int _pendientes = 0;
  bool _cerrado = false;

  /// Si no hay camino, o las calles no se pueden leer, la línea recta con `hayCamino` en false.
  Future<Ruta> calcular(
    LatLng desde,
    LatLng hasta,
    TipoTransporte transporte,
  ) async {
    final marcha = transporte.marcha;
    final (lat1, lon1) = (desde.latitude, desde.longitude);
    final (lat2, lon2) = (hasta.latitude, hasta.longitude);
    _cierre?.cancel();
    _pendientes++;
    try {
      if (_cerrado) return Ruta.recta(lat1, lon1, lat2, lon2, marcha);
      final hilo = await (_hilo ??= _abrir());
      final r = await hilo.pide(
        (m) => m.calcular(lat1, lon1, lat2, lon2, marcha),
      );
      return r! as Ruta;
    } on Object catch (e) {
      debugPrint('Rutas: $e');
      return Ruta.recta(lat1, lon1, lat2, lon2, marcha);
    } finally {
      if (--_pendientes == 0 && !_cerrado) {
        _cierre = Timer(_descanso, _soltar);
      }
    }
  }

  Future<Hilo<MotorRutas>> _abrir() async {
    final hilo = await Hilo.abrir(await _leer(), _montar, nombre: 'rutas');
    if (_cerrado) hilo.cerrar();
    return hilo;
  }

  static MotorRutas _montar(Uint8List bytes) => MotorRutas(Calles(bytes));

  void _soltar() {
    final hilo = _hilo;
    _hilo = null;
    unawaited(hilo?.then((h) => h.cerrar(), onError: (_) {}));
  }

  void cerrar() {
    _cerrado = true;
    _cierre?.cancel();
    _soltar();
  }
}

extension MarchaDeTransporte on TipoTransporte {
  Marcha get marcha => switch (this) {
    TipoTransporte.moto => Marcha.moto,
    TipoTransporte.auto || TipoTransporte.furgoneta => Marcha.carro,
    TipoTransporte.bicitaxi => Marcha.bicitaxi,
    TipoTransporte.motocarro || TipoTransporte.otro => Marcha.triciclo,
  };

  /// Minutos cuando solo se sabe la línea recta, sin calcular la ruta: para listas y marcadores.
  int minutosEnRecta(double metros) =>
      Ruta.aMinutos(segundosEnRecta(metros, marcha));
}

extension AvanceEnMapa on Seguidor {
  Avance en(LatLng punto, {double precision = 15}) =>
      avance(punto.latitude, punto.longitude, precision: precision);
}

final rutasProvider = Provider<Rutas>((ref) {
  final rutas = Rutas();
  ref.onDispose(rutas.cerrar);
  return rutas;
});
