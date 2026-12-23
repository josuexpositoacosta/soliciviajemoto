import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart' as ll;
import 'package:maplibre_native_ffi/maplibre_native_ffi.dart';
import 'package:soliciviajemoto/core/mapa/mapa_cuba.dart';

/// Lo que se ve al abrir la app, contado con el mismo motor que lleva: ni un mapa vacío ni uno lleno de letras.
///
/// Hace falta el archivo del mapa (`tool/mapa/generar.sh`, o su ruta en MAPA_CUBA) y una tarjeta gráfica. Sin eso se salta, y lo
/// dice.
void main() {
  // Un móvil de 393 × 851 con la hoja recogida.
  const ancho = 393;
  const alto = 851;
  const arriba = 120;
  const abajo = 300;

  final mapa = _archivoMapa();
  final falta = mapa == null ? 'no está el mapa: tool/mapa/generar.sh' : null;

  /// Los nombres que se ven en el hueco libre, por capa.
  Future<Map<String, Set<String>>> rotulos(
    ll.LatLng sitio,
    double zoom,
    double letra, {
    String tema = 'claro',
  }) async {
    final estilo = prepararEstilo(
      File('assets/mapa/$tema.json').readAsStringSync(),
      mapa: 'file://$mapa',
      letra: letra,
    );
    final runtime = RuntimeHandle.create(
      options: RuntimeOptions(assetPath: Directory.current.path),
    );
    final map = runtime.createMap(
      const MapCreateOptions(
        initialExtent: LogicalExtent(
          width: ancho,
          height: alto,
          scaleFactor: 2,
        ),
        // En este modo, si falta un solo archivo de letras o iconos, falla.
        mapMode: MapMode.static,
        eventMask: RuntimeEventFlag.none,
        textLanguage: 'es',
      ),
    );
    try {
      await map.ready;
      await map.updateCamera(
        CameraUpdate(
          camera: CameraOptions(
            center: _bajar(sitio, (abajo - arriba) / 2, zoom - 1),
            zoom: zoom - 1,
          ),
        ),
      );
      await map.attachTarget(
        const RenderTarget.offscreen(
          OffscreenTarget(
            logicalSize: LogicalSize(width: ancho, height: alto),
          ),
        ),
        const RenderAttachOptions(driver: RenderDriverKind.coreWorker),
      );
      map.setStyle(JsonDocument.text(jsonDecode(estilo))).ignore();
      await map.requestStillImage().timeout(const Duration(seconds: 60));
      final vistos = <String, Set<String>>{};
      for (final v in await map.queryRenderedFeatures(
        const RenderedQueryGeometry.box(
          ScreenBox(
            min: ScreenPoint(y: 0.0 + arriba),
            max: ScreenPoint(x: 0.0 + ancho, y: 0.0 + alto - abajo),
          ),
        ),
      )) {
        final p = ((v.feature as Map?)?['properties'] as Map?) ?? const {};
        final nombre = p['corto'] ?? p['name'] ?? p['shield_text'];
        if (nombre == null) continue;
        if (!RegExp('label|^pois|^places|^referencias|shield')
            .hasMatch(v.layerId)) {
          continue;
        }
        (vistos[v.layerId] ??= {}).add('$nombre');
      }
      return vistos;
    } finally {
      await map.release();
      await runtime.release();
    }
  }

  const sitios = {
    'Santa Clara': ll.LatLng(22.4067, -79.9647),
    'La Habana Vieja': ll.LatLng(23.1375, -82.3535),
    'Camajuaní': ll.LatLng(22.468, -79.7237),
  };
  for (final MapEntry(key: nombre, value: sitio) in sitios.entries) {
    test(
      'al abrir en $nombre se ve lo principal, y sin llenarse',
      () async {
        for (final letra in [1.0, 1.4]) {
          for (final zoom in [13.0, 14.0, 15.0, 16.0]) {
            final v = await rotulos(sitio, zoom, letra);
            final cuantos = {for (final e in v.entries) e.key: e.value.length};
            final total = cuantos.values.fold(0, (a, b) => a + b);
            final principales = v['referencias']?.length ?? 0;
            printOnFailure('$nombre, zoom $zoom, letra $letra: $cuantos');
            if (Platform.environment['VER_ROTULOS'] != null) {
              // Para volver a medir al cambiar el estilo.
              // ignore: avoid_print
              print(
                '$nombre z$zoom letra $letra: $principales de $total $cuantos',
              );
            }
            if (zoom == 13) {
              // En un pueblo, a esta distancia, lo principal es su nombre.
              final ciudades = v['places_ciudad']?.length ?? 0;
              expect(principales + ciudades, greaterThanOrEqualTo(1));
            } else {
              expect(principales, greaterThanOrEqualTo(3));
            }
            expect(total, lessThanOrEqualTo(40));
          }
        }
      },
      skip: falta,
      timeout: const Timeout(Duration(minutes: 5)),
    );
  }
}

String? _archivoMapa() {
  final dado = Platform.environment['MAPA_CUBA'];
  if (dado != null) return dado;
  final fecha = RegExp(
    r'^FECHA=(\d+)',
    multiLine: true,
  ).firstMatch(File('tool/mapa/generar.sh').readAsStringSync())![1];
  final guardados =
      Platform.environment['XDG_CACHE_HOME'] ??
      '${Platform.environment['HOME']}/.cache';
  final ruta = '$guardados/soliciviajemoto/cuba-$fecha.pmtiles';
  return File(ruta).existsSync() ? ruta : null;
}

/// El punto que queda [px] más abajo de [p] en la pantalla.
LatLng _bajar(ll.LatLng p, double px, double zoom) {
  final y =
      log(tan(pi / 4 + p.latitude * pi / 360)) -
      px * 2 * pi / (512 * pow(2, zoom));
  return LatLng(
    latitude: (2 * atan(exp(y)) - pi / 2) * 180 / pi,
    longitude: p.longitude,
  );
}
