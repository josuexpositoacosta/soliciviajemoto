import 'dart:math' as math;
import 'dart:ui';

import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/core/mapa/mapa_cuba.dart';

/// Mercator, con el mundo entero de 0 a 1: así se mide lo que ocupa en pantalla. A zoom z el mundo mide 256 · 2^z.
Offset enMundo(LatLng p) {
  final s = math.sin(p.latitudeInRad);
  return Offset(
    p.longitude / 360 + 0.5,
    0.5 - math.log((1 + s) / (1 - s)) / (4 * math.pi),
  );
}

/// Lo que hay en pantalla de [desde] a [hasta], con el mapa a [zoom].
Offset enPantalla(LatLng desde, LatLng hasta, double zoom) =>
    (enMundo(hasta) - enMundo(desde)) * (256 * math.pow(2, zoom).toDouble());

/// Lo que miden [metros] en pantalla a la altura de [punto], con el mapa a [zoom].
double pixeles(double metros, LatLng punto, double zoom) =>
    metros *
    256 *
    math.pow(2, zoom) /
    (_vuelta * math.cos(punto.latitudeInRad));

/// El zoom con el que [metros] ocupan [ancho], sin pasar de [maximo].
double zoomPara(
  double metros,
  LatLng punto,
  double ancho, {
  double maximo = MapaCuba.zoomInicial,
}) => math.min(maximo, math.log(ancho / pixeles(metros, punto, 0)) / math.ln2);

/// La vuelta a la Tierra por el ecuador, en metros.
const _vuelta = 40075016.7;

/// Dónde poner el mapa para que se vean todos los [puntos] en un [hueco] de pantalla. Uno solo se ve a [maximo].
({LatLng centro, double zoom}) encuadrar(
  Iterable<LatLng> puntos,
  Size hueco, {
  double maximo = MapaCuba.zoomInicial,
}) {
  if (puntos.isEmpty) return (centro: MapaCuba.cuba, zoom: MapaCuba.zoomCuba);
  final xs = puntos.map((p) => enMundo(p).dx);
  final ys = puntos.map((p) => enMundo(p).dy);
  final (x0, x1) = (xs.reduce(math.min), xs.reduce(math.max));
  final (y0, y1) = (ys.reduce(math.min), ys.reduce(math.max));

  double cabe(double pixeles, double parte) => parte <= 0
      ? maximo
      : math.log(math.max(1, pixeles) / (256 * parte)) / math.ln2;
  final zoom = [
    maximo,
    cabe(hueco.width, x1 - x0),
    cabe(hueco.height, y1 - y0),
  ].reduce(math.min);

  final n = math.pi * (1 - (y0 + y1));
  final latitud = math.atan((math.exp(n) - math.exp(-n)) / 2) * 180 / math.pi;
  return (
    centro: LatLng(latitud, ((x0 + x1) / 2 - 0.5) * 360),
    zoom: math.max(zoom, MapaCuba.zoomMinimo),
  );
}
