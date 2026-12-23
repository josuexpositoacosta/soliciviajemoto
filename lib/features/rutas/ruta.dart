import 'dart:typed_data';

import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/features/rutas/calles.dart';
import 'package:soliciviajemoto/features/rutas/velocidades.dart';

/// Un camino por las calles, o la línea recta si no lo hay. Solo datos: viaja entre hilos.
class Ruta {
  new({
    required this.puntos,
    required this.metrosHasta,
    required this.segundosHasta,
    required this.hayCamino,
    this.metrosAlEmpezar = 0,
    this.metrosAlAcabar = 0,
  });

  /// Sin camino: la línea recta.
  factory recta(double lat1, double lon1, double lat2, double lon2, Marcha m) {
    int u(double grados) => (grados / Calles.unidad).round();
    final metros = Calles.metros(u(lat1), u(lon1), u(lat2), u(lon2));
    return Ruta(
      puntos: Float64List.fromList([lat1, lon1, lat2, lon2]),
      metrosHasta: Float64List.fromList([0, metros]),
      segundosHasta: Float64List.fromList([0, segundosEnRecta(metros, m)]),
      hayCamino: false,
    );
  }

  /// lat, lon, lat, lon… en grados. Siempre dos puntos como mínimo.
  final Float64List puntos;

  /// Por punto, metros y segundos desde el principio.
  final Float64List metrosHasta;
  final Float64List segundosHasta;

  /// false: no se encontró camino en el mapa y [puntos] es la línea recta. Hay que decirlo.
  final bool hayCamino;

  /// Lo que hay fuera de las calles: de donde se está a la calle, y de la calle al destino.
  final double metrosAlEmpezar;
  final double metrosAlAcabar;

  int get largo => metrosHasta.length;

  /// Por las calles; si no hay camino, en línea recta.
  double get metros => metrosHasta.last;
  double get segundos => segundosHasta.last;
  int get minutos => aMinutos(segundos);

  late final List<LatLng> linea = [
    for (var i = 0; i < puntos.length; i += 2) LatLng(puntos[i], puntos[i + 1]),
  ];

  /// Siempre «unos»: hacia arriba, y 1 como mínimo.
  static int aMinutos(double segundos) =>
      segundos <= 60 ? 1 : (segundos / 60).ceil();
}
