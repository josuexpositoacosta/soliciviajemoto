import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:maplibre/maplibre.dart' as ml;
import 'package:soliciviajemoto/core/mapa/mapa_cuba.dart';
import 'package:soliciviajemoto/core/mapa/trazo.dart';

/// Lo que necesita un motor para dibujar el mapa.
@immutable
class DatosMotor {
  const new({
    required this.estilo,
    required this.fondo,
    required this.centro,
    required this.zoom,
    required this.marcadores,
    required this.marcadoresTocables,
    required this.alCrear,
    required this.alTocar,
    required this.alMover,
    required this.alParar,
    this.trazo,
  });

  final String estilo;
  final Color fondo;

  /// Punto de partida: después manda la función que se da en [alCrear].
  final LatLng centro;
  final double zoom;
  final List<MarcadorMapa> marcadores;
  final bool marcadoresTocables;
  final void Function(void Function(LatLng punto, double zoom) mover) alCrear;
  final void Function(LatLng punto) alTocar;
  final void Function(LatLng centro, double zoom, {required bool conGesto})
  alMover;
  final VoidCallback alParar;

  /// El camino pintado. Cambia solo, sin reconstruir el mapa.
  final ValueListenable<TrazoMapa?>? trazo;
}

/// Quién dibuja el mapa. Está aparte porque MapLibre es código nativo: las pruebas de widgets ponen otro.
typedef MotorMapa = Widget Function(DatosMotor datos);

final motorMapaProvider = Provider<MotorMapa>((ref) => _MapLibre.new);

class _MapLibre extends StatelessWidget {
  const new(this.d);

  final DatosMotor d;

  @override
  Widget build(BuildContext context) {
    // El mapa entero sale del teléfono; esto asegura que un estilo mal hecho tampoco gaste datos.
    ml.MapLibreNetwork.offline = true;
    return ml.MapLibreMap(
      options: ml.MapOptions(
        style: ml.MapStyle.json(d.estilo),
        initCamera: ml.CameraUpdate.position(
          center: _geo(d.centro),
          zoom: _aMapLibre(d.zoom),
        ),
        minZoom: _aMapLibre(MapaCuba.zoomMinimo),
        maxZoom: _aMapLibre(MapaCuba.zoomMaximo),
        // Siempre con el norte arriba y sin inclinar, como hasta ahora.
        movements: const ml.MapMovements(rotate: false, pitch: false),
        loadColor: d.fondo,
      ),
      onMapCreated: (mapa) => d.alCrear(
        (punto, zoom) => unawaited(
          mapa.moveCamera(
            ml.CameraUpdate.position(
              center: _geo(punto),
              zoom: _aMapLibre(zoom),
            ),
          ),
        ),
      ),
      onClick: (e) => d.alTocar(_punto(e.point)),
      onCameraMove: (e) => d.alMover(
        _punto(e.camera.center),
        e.camera.zoom + 1,
        conGesto: e.reason == ml.CameraChangeReason.gesture,
      ),
      onCameraMoveEnd: (_) => d.alParar(),
      onError: (e) => debugPrint('Mapa: $e'),
      children: [
        if (d.trazo case final trazo?) CapaTrazo(trazo),
        ml.WidgetLayer(
          allowInteraction: d.marcadoresTocables,
          markers: [
            for (final m in d.marcadores)
              ml.Marker(
                point: _geo(m.punto),
                size: m.tamano,
                // MapLibre dice qué lado del marcador toca el punto igual que Flutter.
                alignment: m.alineacion,
                child: m.hijo,
              ),
          ],
        ),
      ],
    );
  }

  /// MapLibre usa cuadros de 512: su zoom es uno menos que el habitual (cuadros de 256) para ver lo mismo.
  static double _aMapLibre(double zoom) => zoom - 1;

  static ml.Geographic _geo(LatLng p) =>
      ml.Geographic(lon: p.longitude, lat: p.latitude);

  static LatLng _punto(ml.Geographic g) => LatLng(g.lat, g.lon);
}
