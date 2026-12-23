import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/core/hilo.dart';
import 'package:soliciviajemoto/features/lugares/indice_lugares.dart';
import 'package:soliciviajemoto/features/lugares/lugar.dart';
import 'package:soliciviajemoto/features/lugares/municipios.dart';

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
  new({
    Future<ByteData> Function()? leer,
    Future<ByteData> Function()? leerMunicipios,
  }) : _leer = leer ?? (() => rootBundle.load(archivo)),
       _leerMunicipios =
           leerMunicipios ?? (() => rootBundle.load(archivoMunicipios));

  static const archivo = 'assets/mapa/lugares.bin';
  static const archivoMunicipios = 'assets/mapa/municipios.bin';

  /// Más lejos que esto, el barrio solo no dice nada: se añade su ciudad.
  static const _lejos = 30000.0;

  final Future<ByteData> Function() _leer;
  final Future<ByteData> Function() _leerMunicipios;
  Future<Hilo<IndiceLugares>>? _hilo;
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

  Future<Hilo<IndiceLugares>> _abrir() async {
    final hilo = await Hilo.abrir(
      await _juntos(),
      _montar,
      nombre: 'buscador de lugares',
    );
    if (_cerrado) hilo.cerrar();
    return hilo;
  }

  /// Los dos archivos seguidos, con el largo del primero delante: al otro hilo viaja un solo trozo. Sin los
  /// municipios se busca igual.
  Future<ByteData> _juntos() async {
    final lugares = await _leer();
    var limites = ByteData(0);
    try {
      limites = await _leerMunicipios();
    } on Object catch (e) {
      debugPrint('Municipios: $e');
    }
    final n = lugares.lengthInBytes;
    final todo = Uint8List(4 + n + limites.lengthInBytes)
      ..setAll(4, Uint8List.sublistView(lugares))
      ..setAll(4 + n, Uint8List.sublistView(limites));
    return ByteData.sublistView(todo)..setUint32(0, n);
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

  @override
  Future<Donde?> donde(LatLng punto) async {
    final (lat, lon) = (punto.latitude, punto.longitude);
    return await _pide((i) => i.donde(lat, lon)) as Donde?;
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
      donde: Donde(
        calle: h.calle,
        barrio: zona == h.ciudad ? null : zona,
        // De una localidad, su propio nombre ya dice la ciudad.
        ciudad: h.ciudad,
        municipio: h.municipio,
        provincia: h.provincia,
      ),
      grupo: h.grupo,
      ambito: h.ambito,
    );
  }
}

typedef _Orden = Object? Function(IndiceLugares indice);

IndiceLugares _montar(Uint8List juntos) {
  final n = ByteData.sublistView(juntos).getUint32(0);
  Uint8List abre(Uint8List comprimido) {
    final entero = gzip.decode(comprimido);
    return entero is Uint8List ? entero : Uint8List.fromList(entero);
  }

  Municipios? municipios;
  try {
    if (juntos.length > 4 + n) {
      municipios = Municipios(abre(Uint8List.sublistView(juntos, 4 + n)));
    }
  } on Object catch (e) {
    debugPrint('Municipios: $e');
  }
  return IndiceLugares(
    abre(Uint8List.sublistView(juntos, 4, 4 + n)),
    municipios: municipios,
  );
}

/// Uno para toda la app: ocupa unos megas y tarda en abrirse.
final buscadorIndiceProvider = Provider<BuscadorIndice>((ref) {
  final buscador = BuscadorIndice();
  ref.onDispose(buscador.cerrar);
  return buscador;
});
