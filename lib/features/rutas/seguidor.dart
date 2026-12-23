import 'dart:math' as math;

import 'package:soliciviajemoto/features/rutas/calles.dart';
import 'package:soliciviajemoto/features/rutas/ruta.dart';

/// Por dónde va alguien en su ruta.
class Avance {
  const new({
    required this.lat,
    required this.lon,
    required this.indice,
    required this.metros,
    required this.segundos,
    required this.fuera,
    required this.recalcular,
    required this.llegado,
  });

  /// El sitio de la línea que le toca. Lo que queda por pintar: este punto y los de [indice] en adelante.
  final double lat;
  final double lon;
  final int indice;

  /// Lo que falta.
  final double metros;
  final double segundos;
  int get minutos => Ruta.aMinutos(segundos);

  /// Esta posición no encaja con la ruta. Puede ser ruido: para actuar está [recalcular].
  final bool fuera;

  /// Se ha salido de verdad, o va al revés: toca pedir otra ruta desde donde está.
  final bool recalcular;
  final bool llegado;
}

/// Sigue a alguien por una [ruta] con las posiciones del GPS. Una ruta nueva pide un seguidor nuevo.
///
/// El GPS falla 10–50 m: una posición suelta fuera no cambia nada. Hace falta que varias seguidas digan lo mismo, y cuentan
/// más las que están más lejos. En una calle paralela a menos de lo que falla el GPS no se puede saber, y no se recalcula.
class Seguidor {
  new(this.ruta);

  final Ruta ruta;

  /// Lo que se deja a una posición buena; se suma su precisión, hasta [_maxPrecision].
  static const _margen = 30.0;
  static const _maxPrecision = 50.0;

  /// Con peor precisión que esta, la posición no dice nada.
  static const _inutil = 100.0;

  static const _minimoFuera = Duration(seconds: 5);
  static const _entreAvisos = Duration(seconds: 10);

  /// Sin camino en el mapa: tras moverse esto, puede que ya lo haya.
  static const _otraVez = 500.0;

  int _i = 1;
  double _en = 0;
  double _mejor = 0;
  bool _dentro = false;
  double _pruebas = 0;
  DateTime? _desde;
  DateTime? _ultimoAviso;
  Avance? _ultimo;

  /// [precision] es la que da el GPS, en metros.
  Avance avance(
    double lat,
    double lon, {
    double precision = 15,
    DateTime? ahora,
  }) {
    final cuando = ahora ?? DateTime.now();
    final ultimo = _ultimo;
    if (precision > _inutil && ultimo != null) {
      return Avance(
        lat: ultimo.lat,
        lon: ultimo.lon,
        indice: ultimo.indice,
        metros: ultimo.metros,
        segundos: ultimo.segundos,
        fuera: ultimo.fuera,
        recalcular: false,
        llegado: ultimo.llegado,
      );
    }
    final limite = _margen + math.min(math.max(precision, 0), _maxPrecision);
    final n = ruta.puntos.length;
    final alFinal = _metros(lat, lon, ruta.puntos[n - 2], ruta.puntos[n - 1]);
    return _ultimo = ruta.hayCamino
        ? _porCalles(lat, lon, limite, alFinal, cuando)
        : _enRecta(lat, lon, limite, alFinal, cuando);
  }

  Avance _enRecta(
    double lat,
    double lon,
    double limite,
    double alFinal,
    DateTime cuando,
  ) {
    final movido = _metros(lat, lon, ruta.puntos[0], ruta.puntos[1]);
    final llegado = alFinal <= limite;
    return Avance(
      lat: lat,
      lon: lon,
      indice: 1,
      metros: alFinal,
      segundos: ruta.metros == 0 ? 0 : ruta.segundos * alFinal / ruta.metros,
      fuera: false,
      recalcular: !llegado && movido > _otraVez && _avisa(cuando),
      llegado: llegado,
    );
  }

  Avance _porCalles(
    double lat,
    double lon,
    double limite,
    double alFinal,
    DateTime cuando,
  ) {
    // Primero, cerca de por donde iba: la ruta puede volver a pasar por la misma calle.
    var p = _proyecta(lat, lon, _en - 60, _en + 300);
    if (p.lejos > limite) {
      final q = _proyecta(lat, lon, 0, double.infinity);
      if (q.lejos <= limite || q.lejos < p.lejos / 2) p = q;
    }
    // Al salir y al llegar se puede ir por donde el mapa no tiene calle.
    var permitido = limite;
    if (!_dentro) permitido += ruta.metrosAlEmpezar;
    if (ruta.metros - p.en < 100) permitido += ruta.metrosAlAcabar;
    if (p.lejos <= limite) _dentro = true;

    final atras = _mejor - p.en;
    final fuera = p.lejos > permitido;
    final alReves = !fuera && atras > 2 * limite;
    if (fuera || alReves) {
      _desde ??= cuando;
      final cuanto = alReves ? atras / (2 * limite) : p.lejos / permitido;
      _pruebas += cuanto.clamp(0.5, 1.5);
    } else if (p.lejos < 0.6 * permitido) {
      _pruebas = 0;
      _desde = null;
    }
    if (!fuera) {
      _i = p.indice;
      _en = p.en;
      _mejor = math.max(_mejor, p.en);
    }

    final llegado =
        alFinal <= limite || (!fuera && ruta.metros - p.en < 5 && _dentro);
    final desde = _desde;
    final seguro =
        _pruebas >= 2.5 &&
        desde != null &&
        cuando.difference(desde) >= _minimoFuera;
    final (y, x) = fuera ? _sitio(_en, _i) : (p.lat, p.lon);
    return Avance(
      lat: y,
      lon: x,
      indice: _i,
      metros: ruta.metros - _en,
      segundos: ruta.segundos - _segundosEn(_en, _i),
      fuera: fuera,
      recalcular: !llegado && seguro && _avisa(cuando),
      llegado: llegado,
    );
  }

  bool _avisa(DateTime cuando) {
    final ultimo = _ultimoAviso;
    if (ultimo != null && cuando.difference(ultimo) < _entreAvisos) {
      return false;
    }
    _ultimoAviso = cuando;
    return true;
  }

  double _parte(double en, int i) {
    final paso = ruta.metrosHasta[i] - ruta.metrosHasta[i - 1];
    return paso == 0
        ? 0
        : ((en - ruta.metrosHasta[i - 1]) / paso).clamp(0.0, 1.0);
  }

  double _segundosEn(double en, int i) {
    final antes = ruta.segundosHasta[i - 1];
    return antes + _parte(en, i) * (ruta.segundosHasta[i] - antes);
  }

  (double, double) _sitio(double en, int i) {
    final k = _parte(en, i);
    final p = ruta.puntos;
    return (
      p[2 * i - 2] + k * (p[2 * i] - p[2 * i - 2]),
      p[2 * i - 1] + k * (p[2 * i + 1] - p[2 * i - 1]),
    );
  }

  /// El sitio más próximo de la línea entre dos distancias desde su principio.
  _Sitio _proyecta(double lat, double lon, double de, double a) {
    final p = ruta.puntos;
    final m = ruta.metrosHasta;
    final coseno = math.cos(lat * math.pi / 180);
    var mejor = _Sitio(_i, _en, double.infinity, p[0], p[1]);
    var peso = double.infinity;
    for (var i = de <= 0 ? 1 : _desdeMetro(de); i < m.length; i++) {
      if (m[i - 1] > a) break;
      final ay = (p[2 * i - 2] - lat) * _porGrado;
      final ax = (p[2 * i - 1] - lon) * _porGrado * coseno;
      final dy = (p[2 * i] - p[2 * i - 2]) * _porGrado;
      final dx = (p[2 * i + 1] - p[2 * i - 1]) * _porGrado * coseno;
      final cuadrado = dx * dx + dy * dy;
      final k = cuadrado == 0
          ? 0.0
          : (-(ax * dx + ay * dy) / cuadrado).clamp(0.0, 1.0);
      final (y, x) = (ay + k * dy, ax + k * dx);
      final lejos = math.sqrt(x * x + y * y);
      final en = m[i - 1] + k * (m[i] - m[i - 1]);
      // A igual distancia, lo primero que toca: ida y vuelta por la misma calle.
      final este = lejos + 0.02 * (en - _en).abs();
      if (este < peso) {
        peso = este;
        mejor = _Sitio(
          i,
          en,
          lejos,
          p[2 * i - 2] + k * (p[2 * i] - p[2 * i - 2]),
          p[2 * i - 1] + k * (p[2 * i + 1] - p[2 * i - 1]),
        );
      }
    }
    return mejor;
  }

  /// El primer trozo de la línea que acaba en [metros] o después.
  int _desdeMetro(double metros) {
    var i = _i;
    while (i > 1 && ruta.metrosHasta[i - 1] > metros) {
      i--;
    }
    return i;
  }

  static const double _porGrado = Calles.metrosUnidad / Calles.unidad;

  static double _metros(double lat1, double lon1, double lat2, double lon2) {
    final y = (lat2 - lat1) * _porGrado;
    final x = (lon2 - lon1) * _porGrado * math.cos(lat1 * math.pi / 180);
    return math.sqrt(x * x + y * y);
  }
}

class _Sitio {
  const new(this.indice, this.en, this.lejos, this.lat, this.lon);

  /// El punto de la ruta en que acaba su trozo.
  final int indice;
  final double en;
  final double lejos;
  final double lat;
  final double lon;
}
