import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

/// Un municipio o una provincia, con su cabecera o capital.
typedef Ambito = ({String nombre, double lat, double lon});

/// Los límites de los municipios de Cuba y sus provincias. Los genera `tool/mapa/municipios.mjs`, donde está descrito el
/// formato. Sin Flutter.
class Municipios {
  /// Lee el archivo ya descomprimido.
  factory(Uint8List datos) {
    if (datos.length < 4 || String.fromCharCodes(datos, 0, 4) != 'MUN1') {
      throw const FormatException('No son los límites de los municipios');
    }
    var i = 4;
    int n() {
      var v = 0;
      for (var s = 0; ; s += 7) {
        final c = datos[i++];
        v |= (c & 127) << s;
        if (c < 128) return v;
      }
    }

    int z() {
      final v = n();
      return v.isOdd ? -(v >> 1) - 1 : v >> 1;
    }

    String texto() {
      final largo = n();
      return utf8.decode(Uint8List.sublistView(datos, i, i += largo));
    }

    Ambito ambito(String nombre) =>
        (nombre: nombre, lat: z() / _unidad, lon: z() / _unidad);

    final provincias = [for (var p = n(); p > 0; p--) ambito(texto())];
    final municipios = <Ambito>[];
    final suProvincia = <int>[];
    for (var m = n(); m > 0; m--) {
      final nombre = texto();
      suProvincia.add(n());
      municipios.add(ambito(nombre));
    }
    final bordes = List.generate(municipios.length, (_) => <int>[]);
    final puntos = <int>[];
    var (la, lo) = (0, 0);
    for (var k = n(); k > 0; k--) {
      final quienes = [for (var q = n(); q > 0; q--) n()];
      final cuantos = n();
      for (var p = 0; p < cuantos; p++) {
        // Cada tramo va del punto anterior a este.
        if (p > 0) {
          for (final q in quienes) {
            bordes[q].add(puntos.length ~/ 2 - 1);
          }
        }
        puntos
          ..add(la += z())
          ..add(lo += z());
      }
    }
    return Municipios._(
      provincias,
      municipios,
      suProvincia,
      Int32List.fromList(puntos),
      [for (final b in bordes) Int32List.fromList(b)],
    );
  }

  new _(
    this.provincias,
    this.municipios,
    this._provincia,
    this._puntos,
    this._tramos,
  ) : _cajas = Int32List(4 * municipios.length) {
    for (var m = 0; m < municipios.length; m++) {
      var (s, o, n, e) = (1 << 30, 1 << 30, -(1 << 30), -(1 << 30));
      for (final t in _tramos[m]) {
        s = math.min(s, _puntos[2 * t]);
        o = math.min(o, _puntos[2 * t + 1]);
        n = math.max(n, _puntos[2 * t]);
        e = math.max(e, _puntos[2 * t + 1]);
      }
      _cajas.setAll(4 * m, [s, o, n, e]);
    }
  }

  static const _unidad = 10000;

  /// Fuera de todos (un muelle, un cayo, la costa simplificada), el del límite más próximo a menos de esto.
  static const _cerca = 5000.0;

  final List<Ambito> provincias;
  final List<Ambito> municipios;
  final List<int> _provincia;

  /// Latitud y longitud de cada punto, seguidas.
  final Int32List _puntos;

  /// De cada municipio, el primer punto de cada tramo de su límite.
  final List<Int32List> _tramos;
  final Int32List _cajas;

  /// Número de la provincia del municipio [m].
  int provinciaDe(int m) => _provincia[m];

  /// Número del municipio del punto, o null lejos de todos. Igual que en `tool/mapa/municipios_leer.mjs`.
  int? de(double lat, double lon) {
    final (y, x) = (lat * _unidad, lon * _unidad);
    for (var m = 0; m < municipios.length; m++) {
      if (y < _cajas[4 * m] ||
          x < _cajas[4 * m + 1] ||
          y > _cajas[4 * m + 2] ||
          x > _cajas[4 * m + 3]) {
        continue;
      }
      var dentro = false;
      for (final t in _tramos[m]) {
        final (ay, ax) = (_puntos[2 * t], _puntos[2 * t + 1]);
        final (by, bx) = (_puntos[2 * t + 2], _puntos[2 * t + 3]);
        if ((ay > y) != (by > y) && x < ax + (y - ay) / (by - ay) * (bx - ax)) {
          dentro = !dentro;
        }
      }
      if (dentro) return m;
    }
    const porLat = 111195 / _unidad;
    final porLon = porLat * math.cos(21.5 * math.pi / 180);
    const margen = _cerca / porLat;
    int? mejor;
    var menor = _cerca;
    for (var m = 0; m < municipios.length; m++) {
      if (y < _cajas[4 * m] - margen ||
          y > _cajas[4 * m + 2] + margen ||
          x < _cajas[4 * m + 1] - margen * 1.1 ||
          x > _cajas[4 * m + 3] + margen * 1.1) {
        continue;
      }
      for (final t in _tramos[m]) {
        final ax = (_puntos[2 * t + 1] - x) * porLon;
        final ay = (_puntos[2 * t] - y) * porLat;
        final dx = (_puntos[2 * t + 3] - _puntos[2 * t + 1]) * porLon;
        final dy = (_puntos[2 * t + 2] - _puntos[2 * t]) * porLat;
        final largo = dx * dx + dy * dy;
        final u = largo == 0
            ? 0.0
            : (-(ax * dx + ay * dy) / largo).clamp(0.0, 1.0);
        final d = math.sqrt(
          (ax + u * dx) * (ax + u * dx) + (ay + u * dy) * (ay + u * dy),
        );
        if (d < menor) (mejor, menor) = (m, d);
      }
    }
    return mejor;
  }
}
