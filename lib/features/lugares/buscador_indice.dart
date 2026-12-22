import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/features/lugares/indice_lugares.dart';
import 'package:soliciviajemoto/features/lugares/lugar.dart';

/// Dónde cae un punto según el índice. [ciudad] es la localidad de OpenStreetMap más próxima, que en el campo no
/// siempre es el municipio.
class Situacion {
  const new({
    required this.ciudad,
    required this.zona,
    required this.dentro,
    required this.importancia,
    this.calle,
  });

  final String ciudad;

  /// Barrio, o la propia [ciudad].
  final String zona;

  /// Está dentro de lo que abarca [ciudad], y no solo cerca.
  final bool dentro;

  /// La de [ciudad]: 12 es La Habana; 6, un pueblo grande; 2, un caserío.
  final int importancia;
  final String? calle;
}

/// El buscador de verdad: el índice vive en otro hilo, que se abre la primera vez que alguien pregunta y se queda
/// abierto. Así ni leerlo ni buscar paran la pantalla. No lanza errores: si el índice falla, no encuentra nada.
class BuscadorIndice implements BuscadorLugares {
  new({Future<ByteData> Function()? leer})
    : _leer = leer ?? (() => rootBundle.load(archivo));

  static const archivo = 'assets/mapa/lugares.bin';

  /// Más lejos que esto, el barrio solo no dice nada: se añade su ciudad.
  static const _lejos = 30000.0;

  final Future<ByteData> Function() _leer;
  Future<_Hilo>? _hilo;
  bool _cerrado = false;

  /// null también si algo falla: sin índice, la app sigue con el mapa y con lo escrito a mano.
  Future<Object?> _pide(_Orden orden) async {
    if (_cerrado) return null;
    final abriendo = _hilo ??= _abrir();
    try {
      return await (await abriendo).pide(orden);
    } on Object catch (e) {
      debugPrint('Buscador de lugares: $e');
      return null;
    }
  }

  Future<_Hilo> _abrir() async {
    // Se cede la memoria al otro hilo en vez de copiarla.
    final datos = TransferableTypedData.fromList([await _leer()]);
    final hilo = await _Hilo.abrir(datos);
    if (_cerrado) hilo.cerrar();
    return hilo;
  }

  void cerrar() {
    _cerrado = true;
    unawaited(_hilo?.then((h) => h.cerrar(), onError: (_) {}));
  }

  @override
  Future<List<LugarMapa>> buscar(
    String texto, {
    LatLng? cerca,
    int max = 8,
  }) async {
    final r = await _pide(
      (i) => i.buscar(
        texto,
        lat: cerca?.latitude,
        lon: cerca?.longitude,
        max: max,
      ),
    );
    return [for (final h in r as List<Hallazgo>? ?? <Hallazgo>[]) _lugar(h)];
  }

  /// De una calle, [LugarMapa.punto] es el sitio de la calle más próximo a [punto], no su mitad.
  @override
  Future<LugarMapa?> masCercano(LatLng punto, {double metros = 150}) async {
    final (lat, lon) = (punto.latitude, punto.longitude);
    final r = await _pide((i) => i.masCercano(lat, lon, metros: metros));
    return r == null ? null : _lugar(r as Hallazgo);
  }

  /// Ciudad, barrio y calle de un punto; null lejos de toda localidad (en el mar…).
  Future<Situacion?> situacion(LatLng punto) async {
    final (lat, lon) = (punto.latitude, punto.longitude);
    final r = await _pide((i) {
      final z = i.zonaDe(lat, lon);
      if (z == null) return null;
      final calle = i.masCercano(lat, lon, soloCalles: true);
      return (z.zona, z.ciudad, z.dentro, z.rango, calle?.nombre);
    });
    if (r == null) return null;
    final (zona, ciudad, dentro, importancia, calle) =
        r as (String, String, bool, int, String?);
    return Situacion(
      ciudad: ciudad,
      zona: zona,
      dentro: dentro,
      importancia: importancia,
      calle: calle,
    );
  }

  static LugarMapa _lugar(Hallazgo h) {
    final zona = h.zona;
    final lejos = (h.metros ?? double.infinity) > _lejos;
    return LugarMapa(
      nombre: h.nombre,
      punto: LatLng(h.lat, h.lon),
      tipo: h.tipo,
      zona: zona != null && lejos && zona != h.ciudad
          ? '$zona, ${h.ciudad}'
          : zona,
    );
  }
}

typedef _Orden = Object? Function(IndiceLugares indice);

/// El hilo con el índice cargado. Contesta en orden.
class _Hilo {
  new _(this._isolate, this._ordenes, this._respuestas) {
    _respuestas.handler = (Object? mensaje) {
      final (int id, Object? valor, String? fallo) =
          mensaje! as (int, Object?, String?);
      final espera = _esperan.remove(id);
      if (fallo == null) {
        espera?.complete(valor);
      } else {
        espera?.completeError(StateError(fallo));
      }
    };
  }

  final Isolate _isolate;
  final SendPort _ordenes;
  final RawReceivePort _respuestas;
  final Map<int, Completer<Object?>> _esperan = {};
  int _ultimo = 0;

  static Future<_Hilo> abrir(TransferableTypedData datos) async {
    final respuestas = RawReceivePort();
    final listo = Completer<SendPort>();
    respuestas.handler = (Object? m) => m is SendPort
        ? listo.complete(m)
        : listo.completeError(StateError('$m'));
    try {
      final isolate = await Isolate.spawn(_trabajar, (
        datos,
        respuestas.sendPort,
      ), debugName: 'buscador de lugares');
      return _Hilo._(isolate, await listo.future, respuestas);
    } on Object {
      respuestas.close();
      rethrow;
    }
  }

  Future<Object?> pide(_Orden orden) {
    final espera = Completer<Object?>();
    _esperan[++_ultimo] = espera;
    _ordenes.send((_ultimo, orden));
    return espera.future;
  }

  void cerrar() {
    _isolate.kill(priority: Isolate.immediate);
    _respuestas.close();
    for (final e in _esperan.values) {
      e.completeError(StateError('El buscador se cerró'));
    }
    _esperan.clear();
  }

  static void _trabajar((TransferableTypedData, SendPort) inicio) {
    final (datos, salida) = inicio;
    final IndiceLugares indice;
    try {
      final comprimido = datos.materialize().asUint8List();
      final entero = gzip.decode(comprimido);
      indice = IndiceLugares(
        entero is Uint8List ? entero : Uint8List.fromList(entero),
      );
    } on Object catch (e) {
      salida.send('No se pudo leer el índice de lugares: $e');
      return;
    }
    final ordenes = RawReceivePort();
    ordenes.handler = (Object? mensaje) {
      final (int id, _Orden orden) = mensaje! as (int, _Orden);
      try {
        salida.send((id, orden(indice), null));
      } on Object catch (e) {
        salida.send((id, null, '$e'));
      }
    };
    salida.send(ordenes.sendPort);
  }
}

/// Uno para toda la app: ocupa unos megas y tarda en abrirse.
final buscadorIndiceProvider = Provider<BuscadorIndice>((ref) {
  final buscador = BuscadorIndice();
  ref.onDispose(buscador.cerrar);
  return buscador;
});
