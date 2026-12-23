import 'dart:math' as math;
import 'dart:typed_data';

import 'package:soliciviajemoto/features/rutas/calles.dart';
import 'package:soliciviajemoto/features/rutas/ruta.dart';
import 'package:soliciviajemoto/features/rutas/velocidades.dart';

/// Calcula caminos con las calles del teléfono. Dart puro y sin red; en la app vive en otro hilo (`Rutas`).
///
/// A* por tiempo: los minutos deciden, no los metros, y así prefiere la avenida al atajo por un terraplén.
class MotorRutas {
  new(this.calles);

  final Calles calles;

  /// Más lejos que esto de toda calle, no hay camino que valga.
  static const lejos = 2000.0;

  /// Se prueban también las calles que quedan casi igual de cerca: el GPS falla, y la más próxima puede ser la otra mano de
  /// la avenida.
  static const _casiIgual = 25.0;
  static const _maxEnganches = 6;

  /// Lo que se tarda, andando, en llegar a la calle: que pese al elegir entre varias.
  static const _aPie = 1.4;

  /// Con más cruces montados, se sueltan al acabar.
  static const _maxMontados = 100000;

  final _cola = _Cola();
  int _busqueda = 0;

  /// Cruces mirados en la última búsqueda, para medir.
  int mirados = 0;

  Ruta calcular(
    double desdeLat,
    double desdeLon,
    double hastaLat,
    double hastaLon,
    Marcha marcha,
  ) {
    mirados = 0;
    try {
      final salida = enganchar(desdeLat, desdeLon);
      final llegada = salida.isEmpty
          ? const <Enganche>[]
          : enganchar(hastaLat, hastaLon);
      final camino = llegada.isEmpty
          ? null
          : _buscar(salida, llegada, _Tabla(marcha));
      return camino ??
          Ruta.recta(desdeLat, desdeLon, hastaLat, hastaLon, marcha);
    } finally {
      if (calles.crucesMontados > _maxMontados) calles.soltar();
    }
  }

  static int _u(double grados) => (grados / Calles.unidad).round();

  /// Los sitios de calle más próximos a un punto, el mejor delante. Mira la calle entera, no solo sus cruces.
  List<Enganche> enganchar(double latitud, double longitud) {
    final (lat, lon) = (_u(latitud), _u(longitud));
    // Casi siempre basta con mirar cerca.
    for (final radio in [200.0, lejos]) {
      final hallados = _enganchar(lat, lon, radio);
      if (hallados.isNotEmpty) return hallados;
    }
    return const [];
  }

  List<Enganche> _enganchar(int lat, int lon, double radio) {
    final coseno = Calles.cosDe(lat);
    var mejor = radio;
    final hallados = <Enganche>[];
    final cerca = calles.alrededor(lat, lon, radio + Calles.alcanceTramo);
    // La lista puede crecer mientras se recorre.
    for (var n = 0; n < cerca.length; n++) {
      final c = cerca[n];
      for (var t = 0; t < c.tramos; t++) {
        final y = (c.lat[c.a[t]] - lat) * Calles.metrosUnidad;
        final x = (c.lon[c.a[t]] - lon) * coseno * Calles.metrosUnidad;
        final cota = c.metros[t] + mejor + _casiIgual;
        if (x * x + y * y > cota * cota) continue;
        // Un tramo entre dos celdas está en las dos: se mira siempre en la primera, para que sea el mismo.
        final otra = c.b[t] >> 16;
        if (otra < c.numero) {
          if (!cerca.any((c) => c.numero == otra))
            cerca.add(calles.celda(otra));
          continue;
        }
        final e = _alTramo(c, t, lat, lon, coseno);
        if (e.distancia > radio || e.distancia > mejor + _casiIgual) continue;
        mejor = math.min(mejor, e.distancia);
        hallados.add(e);
      }
    }
    hallados
      ..removeWhere((e) => e.distancia > mejor + _casiIgual)
      ..sort((a, b) => a.distancia.compareTo(b.distancia));
    return hallados.length > _maxEnganches
        ? hallados.sublist(0, _maxEnganches)
        : hallados;
  }

  static Enganche _alTramo(Celda c, int t, int lat, int lon, double coseno) {
    final l = c.linea(t);
    var (mejor, desdeA, va) = (double.infinity, 0.0, 0.0);
    var (enLat, enLon) = (0.0, 0.0);
    for (var i = 2; i < l.length; i += 2) {
      final ay = (l[i - 2] - lat).toDouble();
      final ax = (l[i - 1] - lon) * coseno;
      final dy = (l[i] - l[i - 2]).toDouble();
      final dx = (l[i + 1] - l[i - 1]) * coseno;
      final cuadrado = dx * dx + dy * dy;
      final k = cuadrado == 0
          ? 0.0
          : (-(ax * dx + ay * dy) / cuadrado).clamp(0.0, 1.0);
      final (py, px) = (ay + k * dy, ax + k * dx);
      final d = math.sqrt(px * px + py * py) * Calles.metrosUnidad;
      final paso = math.sqrt(cuadrado) * Calles.metrosUnidad;
      if (d < mejor) {
        mejor = d;
        desdeA = va + k * paso;
        enLat = l[i - 2] + k * (l[i] - l[i - 2]);
        enLon = l[i - 1] + k * (l[i + 1] - l[i - 1]);
      }
      va += paso;
    }
    return Enganche._(
      celda: c.numero,
      tramo: t,
      distancia: mejor,
      metros: math.min(desdeA, c.metros[t]),
      lat: enLat * Calles.unidad,
      lon: enLon * Calles.unidad,
    );
  }

  Ruta? _buscar(List<Enganche> salida, List<Enganche> llegada, _Tabla tabla) {
    final busqueda = ++_busqueda;
    _cola.vaciar();
    // Cualquier llegada está a esta distancia o menos de la primera: se descuenta para no pasarse al estimar.
    final (metaLat, metaLon) = (_u(llegada[0].lat), _u(llegada[0].lon));
    var holgura = 0.0;
    for (final e in llegada) {
      final d = Calles.metros(metaLat, metaLon, _u(e.lat), _u(e.lon));
      holgura = math.max(holgura, d + 3);
    }
    int falta(int lat, int lon) {
      final y = (lat - metaLat) * Calles.metrosUnidad;
      // El menor coseno de Cuba: estimar de menos nunca da un camino peor.
      final x = (lon - metaLon) * (0.915 * Calles.metrosUnidad);
      final d = math.sqrt(x * x + y * y) - holgura;
      return d <= 0 ? 0 : (d * tabla.menosPorMetro).floor();
    }

    var mejor = const _Fin(coste: _sinFin);
    // Los dos en la misma calle: puede que no haga falta pasar por ningún cruce.
    for (final (i, s) in salida.indexed) {
      for (final e in llegada) {
        if (s.celda != e.celda || s.tramo != e.tramo) continue;
        final c = calles.celda(s.celda);
        final alReves = e.metros < s.metros;
        final metros = (e.metros - s.metros).abs();
        if (metros > 0 && !c.deja(s.tramo, alReves: alReves)) continue;
        final coste =
            (metros * tabla.coste[c.clase(s.tramo)] +
                    1000 * (s.distancia + e.distancia) / _aPie)
                .round();
        if (coste < mejor.coste) {
          mejor = _Fin(coste: coste, salida: i, llegada: e, directo: true);
        }
      }
    }

    void alcanzar(int cruce, int coste, int antes, int arco) {
      final c = calles.celda(cruce >> 16);
      final i = cruce & 0xffff;
      if (c.busqueda != busqueda) {
        c.busqueda = busqueda;
        c.coste.fillRange(0, c.cruces, _sinFin);
      }
      if (coste >= c.coste[i]) return;
      c.coste[i] = coste;
      c.antes[i] = antes;
      c.porArco[i] = arco;
      _cola.meter(coste + falta(c.lat[i], c.lon[i]), coste, cruce);
    }

    for (final (i, s) in salida.indexed) {
      final c = calles.celda(s.celda);
      final porMetro = tabla.coste[c.clase(s.tramo)];
      final andando = 1000 * s.distancia / _aPie;
      // Con `antes` negativo, el camino empieza ahí: dice por qué enganche.
      if (c.deja(s.tramo, alReves: false)) {
        final resto = c.metros[s.tramo] - s.metros;
        alcanzar(c.b[s.tramo], (andando + resto * porMetro).round(), -1 - i, 0);
      }
      if (c.deja(s.tramo, alReves: true)) {
        alcanzar(
          c.numero << 16 | c.a[s.tramo],
          (andando + s.metros * porMetro).round(),
          -1 - i,
          1,
        );
      }
    }

    // Por qué cruces se entra a las calles de llegada.
    final metas = <int, List<(Enganche, int, bool)>>{};
    for (final e in llegada) {
      final c = calles.celda(e.celda);
      final porMetro = tabla.coste[c.clase(e.tramo)];
      final andando = 1000 * e.distancia / _aPie;
      if (c.deja(e.tramo, alReves: false)) {
        final coste = (andando + e.metros * porMetro).round();
        (metas[c.numero << 16 | c.a[e.tramo]] ??= []).add((e, coste, false));
      }
      if (c.deja(e.tramo, alReves: true)) {
        final resto = c.metros[e.tramo] - e.metros;
        final coste = (andando + resto * porMetro).round();
        (metas[c.b[e.tramo]] ??= []).add((e, coste, true));
      }
    }

    while (_cola.sacar()) {
      if (_cola.estimado >= mejor.coste) break;
      final (cruce, coste) = (_cola.cruce, _cola.coste);
      final c = calles.celda(cruce >> 16);
      final i = cruce & 0xffff;
      // Se metió otra vez con menos.
      if (coste > c.coste[i]) continue;
      mirados++;
      final (de, hasta) = (c.primero[i], c.primero[i + 1]);
      final esquina = hasta - de > 2 ? tabla.esquina : 0;
      for (final (e, resto, alReves)
          in metas[cruce] ?? const <(Enganche, int, bool)>[]) {
        final total = coste + esquina + resto;
        if (total < mejor.coste) {
          mejor = _Fin(
            coste: total,
            cruce: cruce,
            llegada: e,
            alReves: alReves,
          );
        }
      }
      for (var k = de; k < hasta; k++) {
        final arco = c.arcos[k];
        final t = arco >> 1;
        final alReves = arco & 1 == 1;
        if (!c.deja(t, alReves: alReves)) continue;
        final siguiente = alReves ? c.numero << 16 | c.a[t] : c.b[t];
        final paso = (c.metros[t] * tabla.coste[c.clase(t)]).round();
        alcanzar(siguiente, coste + esquina + paso, cruce, arco);
      }
    }
    final llega = mejor.llegada;
    return llega == null ? null : _montar(mejor, llega, salida, tabla);
  }

  Ruta _montar(_Fin fin, Enganche llega, List<Enganche> salidas, _Tabla tabla) {
    final linea = _Linea();
    void arco(
      Celda c,
      int tramo, {
      required bool alReves,
      double? desde,
      double? hasta,
    }) => linea.tramo(
      c.linea(tramo),
      1000 / tabla.tiempo[c.clase(tramo)],
      alReves: alReves,
      desde: desde,
      hasta: hasta,
    );

    final Enganche sale;
    if (fin.directo) {
      sale = salidas[fin.salida];
      arco(
        calles.celda(sale.celda),
        sale.tramo,
        alReves: llega.metros < sale.metros,
        desde: sale.metros,
        hasta: llega.metros,
      );
    } else {
      // Hacia atrás, de cruce en cruce.
      final pasos = [fin.cruce];
      Celda de(int cruce) => calles.celda(cruce >> 16);
      for (;;) {
        final antes = de(pasos.last).antes[pasos.last & 0xffff];
        if (antes < 0) break;
        pasos.add(antes);
      }
      final (primero, n) = (de(pasos.last), pasos.last & 0xffff);
      sale = salidas[-1 - primero.antes[n]];
      arco(
        calles.celda(sale.celda),
        sale.tramo,
        alReves: primero.porArco[n] == 1,
        desde: sale.metros,
      );
      for (var i = pasos.length - 1; i >= 0; i--) {
        final (c, n) = (de(pasos[i]), pasos[i] & 0xffff);
        if (c.primero[n + 1] - c.primero[n] > 2) {
          linea.espera(tabla.esquina / 1000);
        }
        if (i == 0) break;
        // Cada cruce apunta por qué arco se llegó a él, contado en la celda de la que se salió.
        final por = de(pasos[i - 1]).porArco[pasos[i - 1] & 0xffff];
        arco(c, por >> 1, alReves: por & 1 == 1);
      }
      arco(
        calles.celda(llega.celda),
        llega.tramo,
        alReves: fin.alReves,
        hasta: llega.metros,
      );
    }
    return linea.ruta(sale.distancia, llega.distancia);
  }

  static const _sinFin = 0x7fffffff;
}

/// Un sitio de una calle: el más próximo a un punto.
class Enganche {
  const new _({
    required this.celda,
    required this.tramo,
    required this.distancia,
    required this.metros,
    required this.lat,
    required this.lon,
  });

  final int celda;
  final int tramo;

  /// Del punto a la calle.
  final double distancia;

  /// Por la calle, desde el cruce «a» del tramo.
  final double metros;
  final double lat;
  final double lon;
}

/// El mejor final encontrado hasta ahora.
class _Fin {
  const new({
    required this.coste,
    this.cruce = -1,
    this.salida = 0,
    this.llegada,
    this.alReves = false,
    this.directo = false,
  });

  final int coste;
  final int cruce;
  final int salida;
  final Enganche? llegada;
  final bool alReves;
  final bool directo;
}

/// Milisegundos por metro de cada clase (y con el firme malo, desde la 8). El coste incluye lo que se quiere evitar.
class _Tabla {
  new(Marcha m)
    : tiempo = Float64List(16),
      coste = Float64List(16),
      esquina = (m.segundosPorCruce * 1000).round() {
    for (var i = 0; i < 16; i++) {
      final via = i & 7;
      tiempo[i] = 1000 / m.metrosPorSegundo(via, malo: i > 7);
      coste[i] = tiempo[i] * m.evita[via];
    }
    menosPorMetro = coste.reduce(math.min);
  }

  final Float64List tiempo;
  final Float64List coste;
  final int esquina;
  late final double menosPorMetro;
}

/// Junta los trozos del camino.
class _Linea {
  final _puntos = <double>[];
  final _metros = <double>[];
  final _segundos = <double>[];

  /// Un tramo o parte de él: [desde] y [hasta] son metros desde su «a», aunque se recorra al revés. [velocidad] en m/s.
  void tramo(
    Int32List l,
    double velocidad, {
    required bool alReves,
    double? desde,
    double? hasta,
  }) {
    final n = l.length ~/ 2;
    final en = Float64List(n);
    for (var i = 1; i < n; i++) {
      en[i] =
          en[i - 1] +
          Calles.metros(l[2 * i - 2], l[2 * i - 1], l[2 * i], l[2 * i + 1]);
    }
    void corte(double metros) {
      var i = 1;
      while (i < n - 1 && en[i] < metros) {
        i++;
      }
      final paso = en[i] - en[i - 1];
      final k = paso == 0 ? 0.0 : ((metros - en[i - 1]) / paso).clamp(0.0, 1.0);
      _pon(
        l[2 * i - 2] + k * (l[2 * i] - l[2 * i - 2]),
        l[2 * i - 1] + k * (l[2 * i + 1] - l[2 * i - 1]),
        velocidad,
      );
    }

    final menor = (alReves ? hasta : desde) ?? -1;
    final mayor = (alReves ? desde : hasta) ?? double.infinity;
    if (desde != null) corte(desde);
    for (var k = 0; k < n; k++) {
      final i = alReves ? n - 1 - k : k;
      if (en[i] > menor && en[i] < mayor) {
        _pon(l[2 * i].toDouble(), l[2 * i + 1].toDouble(), velocidad);
      }
    }
    if (hasta != null) corte(hasta);
  }

  void espera(double segundos) => _segundos.last += segundos;

  void _pon(double lat, double lon, double velocidad) {
    if (_metros.isEmpty) {
      _metros.add(0);
      _segundos.add(0);
    } else {
      final n = _puntos.length;
      final dy = lat - _puntos[n - 2] / Calles.unidad;
      final dx =
          (lon - _puntos[n - 1] / Calles.unidad) * Calles.cosDe(lat.round());
      final m = math.sqrt(dx * dx + dy * dy) * Calles.metrosUnidad;
      // El final de un tramo es el principio del siguiente.
      if (m < 0.01) return;
      _metros.add(_metros.last + m);
      _segundos.add(_segundos.last + m / velocidad);
    }
    _puntos
      ..add(lat * Calles.unidad)
      ..add(lon * Calles.unidad);
  }

  Ruta ruta(double alEmpezar, double alAcabar) {
    // Origen y destino en el mismo sitio.
    if (_metros.length == 1) {
      _puntos.addAll([..._puntos]);
      _metros.add(0);
      _segundos.add(_segundos.last);
    }
    return Ruta(
      puntos: Float64List.fromList(_puntos),
      metrosHasta: Float64List.fromList(_metros),
      segundosHasta: Float64List.fromList(_segundos),
      hayCamino: true,
      metrosAlEmpezar: alEmpezar,
      metrosAlAcabar: alAcabar,
    );
  }
}

/// Montículo de cruces por coste estimado, en listas de números: sin crear un objeto por cruce.
class _Cola {
  Int32List _estimado = Int32List(1024);
  Int32List _coste = Int32List(1024);
  Int32List _cruce = Int32List(1024);
  int _n = 0;

  /// El que se acaba de sacar.
  int estimado = 0;
  int coste = 0;
  int cruce = 0;

  void vaciar() => _n = 0;

  void meter(int estimado, int coste, int cruce) {
    if (_n == _cruce.length) {
      _estimado = Int32List(2 * _n)..setAll(0, _estimado);
      _coste = Int32List(2 * _n)..setAll(0, _coste);
      _cruce = Int32List(2 * _n)..setAll(0, _cruce);
    }
    var i = _n++;
    while (i > 0) {
      final padre = (i - 1) >> 1;
      if (_estimado[padre] <= estimado) break;
      _mueve(padre, i);
      i = padre;
    }
    _pon(i, estimado, coste, cruce);
  }

  bool sacar() {
    if (_n == 0) return false;
    estimado = _estimado[0];
    coste = _coste[0];
    cruce = _cruce[0];
    final n = --_n;
    final (e, c, k) = (_estimado[n], _coste[n], _cruce[n]);
    var i = 0;
    for (;;) {
      var hijo = 2 * i + 1;
      if (hijo >= n) break;
      if (hijo + 1 < n && _estimado[hijo + 1] < _estimado[hijo]) hijo++;
      if (_estimado[hijo] >= e) break;
      _mueve(hijo, i);
      i = hijo;
    }
    if (n > 0) _pon(i, e, c, k);
    return true;
  }

  void _mueve(int de, int a) => _pon(a, _estimado[de], _coste[de], _cruce[de]);

  void _pon(int i, int estimado, int coste, int cruce) {
    _estimado[i] = estimado;
    _coste[i] = coste;
    _cruce[i] = cruce;
  }
}
