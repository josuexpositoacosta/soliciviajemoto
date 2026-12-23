import 'dart:math' as math;
import 'dart:typed_data';

/// Clases de vía, en el orden de `tool/mapa/calles.mjs`.
enum Via {
  autopista,
  troncal,
  primaria,
  secundaria,
  terciaria,
  calle,

  /// Accesos, callejones y zonas de convivencia.
  lenta,

  /// Terraplenes y caminos de tierra.
  camino,
}

/// Las calles de Cuba. El formato está en `tool/mapa/calles.mjs`.
///
/// Se guarda el archivo tal cual (unos 5 MB) y solo se montan, en listas de números, las celdas de 5 km por las que pasa la
/// búsqueda: así una ruta en la ciudad no paga por el resto del país.
class Calles {
  new(this._bytes) {
    if (_bytes.length < _cabecera ||
        String.fromCharCodes(_bytes, 0, 4) != 'CAL1') {
      throw const FormatException('No es un archivo de calles');
    }
    final d = ByteData.sublistView(_bytes);
    int entero(int i) => d.getInt32(4 * i, Endian.little);
    fecha = entero(1);
    final cuantas = entero(2);
    sur = entero(3);
    oeste = entero(4);
    lado = entero(5);
    totalCruces = entero(6);
    totalTramos = entero(7);
    if (cuantas < 0 || _bytes.length < _cabecera + 16 * cuantas) {
      throw const FormatException('Archivo de calles cortado');
    }
    _tabla = Int32List(4 * cuantas);
    for (var i = 0; i < _tabla.length; i++) {
      _tabla[i] = entero(8 + i);
    }
    // La última celda tiene que caber: cada cruce y cada tramo ocupan al menos dos bytes.
    if (cuantas > 0 &&
        _tabla[4 * cuantas - 3] +
                2 * (_tabla[4 * cuantas - 2] + _tabla[4 * cuantas - 1]) >
            _bytes.length) {
      throw const FormatException('Archivo de calles cortado');
    }
    _montadas = List.filled(cuantas, null);
  }

  static const _cabecera = 32;

  /// Grados que vale una unidad.
  static const unidad = 1e-5;

  /// Metros por unidad de latitud.
  static const metrosUnidad = 1.11195;

  /// El generador parte los tramos más largos: todo punto de una calle tiene uno de sus dos cruces más cerca que esto.
  static const alcanceTramo = 1000.0;

  final Uint8List _bytes;

  /// De los datos: AAAAMMDD.
  late final int fecha;
  late final int sur;
  late final int oeste;
  late final int lado;
  late final int totalCruces;
  late final int totalTramos;

  /// Por celda: clave, dónde empieza, cruces y tramos.
  late final Int32List _tabla;
  late final List<Celda?> _montadas;

  /// Cruces de las celdas montadas ahora.
  int crucesMontados = 0;

  static double cosDe(int lat) => math.cos(lat * unidad * math.pi / 180);

  static double metros(int lat1, int lon1, int lat2, int lon2) {
    final x = (lon2 - lon1) * cosDe((lat1 + lat2) >> 1);
    final y = (lat2 - lat1).toDouble();
    return math.sqrt(x * x + y * y) * metrosUnidad;
  }

  Celda celda(int numero) => _montadas[numero] ??= _montar(numero);

  Celda _montar(int numero) {
    final c = Celda._(_bytes, _tabla, numero, sur, oeste, lado);
    crucesMontados += c.cruces;
    return c;
  }

  /// Suelta las celdas montadas: se vuelven a montar cuando hagan falta.
  void soltar() {
    _montadas.fillRange(0, _montadas.length, null);
    crucesMontados = 0;
  }

  /// Las celdas que tienen algo a [radio] metros o menos de un punto.
  List<Celda> alrededor(int lat, int lon, double radio) {
    final dLat = (radio / metrosUnidad).ceil();
    final dLon = (radio / metrosUnidad / cosDe(lat)).ceil();
    final (f0, f1) = ((lat - dLat - sur) ~/ lado, (lat + dLat - sur) ~/ lado);
    final (c0, c1) = (
      (lon - dLon - oeste) ~/ lado,
      (lon + dLon - oeste) ~/ lado,
    );
    return [
      for (var f = math.max(0, f0); f <= f1; f++)
        for (var c = math.max(0, c0); c <= math.min(4095, c1); c++)
          if (_numero(f * 4096 + c) case final numero when numero >= 0)
            celda(numero),
    ];
  }

  int _numero(int clave) {
    var (a, b) = (0, _montadas.length - 1);
    while (a <= b) {
      final m = (a + b) >> 1;
      final k = _tabla[4 * m];
      if (k == clave) return m;
      if (k < clave) {
        a = m + 1;
      } else {
        b = m - 1;
      }
    }
    return -1;
  }
}

/// Una celda montada. Un cruce se nombra con un solo número para toda Cuba: celda · 65536 + su puesto en ella.
class Celda {
  new _(this._bytes, Int32List tabla, this.numero, int sur, int oeste, int lado)
    : cruces = tabla[4 * numero + 2],
      tramos = tabla[4 * numero + 3] {
    lat = Int32List(cruces);
    lon = Int32List(cruces);
    a = Uint16List(tramos);
    b = Int32List(tramos);
    bLat = Int32List(tramos);
    bLon = Int32List(tramos);
    metros = Float32List(tramos);
    _como = Uint8List(tramos);
    _puntos = Int32List(tramos);
    primero = Int32List(cruces + 1);

    final clave = tabla[4 * numero];
    _i = tabla[4 * numero + 1];
    var y = sur + (clave >> 12) * lado;
    var x = oeste + (clave & 4095) * lado;
    for (var i = 0; i < cruces; i++) {
      lat[i] = y += _z();
      lon[i] = x += _z();
    }
    // En una celda de 5 km el coseno no cambia: se calcula una vez.
    final coseno = Calles.cosDe(sur + (clave >> 12) * lado + lado ~/ 2);
    double largo(int dy, int dx) {
      final e = dx * coseno;
      return math.sqrt(e * e + dy * dy) * Calles.metrosUnidad;
    }

    var de = 0;
    for (var t = 0; t < tramos; t++) {
      final como = _como[t] = _bytes[_i++];
      de += _n();
      a[t] = de;
      if (como & _fuera == 0) {
        final otro = de + _z();
        b[t] = numero << 16 | otro;
        bLat[t] = lat[otro];
        bLon[t] = lon[otro];
        primero[otro]++;
      } else {
        final celda = numero + _z();
        b[t] = celda << 16 | _n();
        bLat[t] = lat[de] + _z();
        bLon[t] = lon[de] + _z();
      }
      primero[de]++;
      _puntos[t] = _i;
      var (y0, x0, suma) = (lat[de], lon[de], 0.0);
      if (como & _curvas != 0) {
        for (var k = _n(); k > 0; k--) {
          final (dy, dx) = (_z(), _z());
          suma += largo(dy, dx);
          y0 += dy;
          x0 += dx;
        }
      }
      // Nunca 0: dos cruces pegados siguen siendo un paso.
      metros[t] = math.max(0.5, suma + largo(bLat[t] - y0, bLon[t] - x0));
    }
    // Los arcos de cada cruce, seguidos: `primero` pasa de contar a decir dónde empiezan.
    var suma = 0;
    for (var i = 0; i <= cruces; i++) {
      primero[i] = suma += primero[i];
    }
    arcos = Int32List(suma);
    for (var t = tramos - 1; t >= 0; t--) {
      if (_como[t] & _fuera == 0) arcos[--primero[b[t] & 0xffff]] = t << 1 | 1;
      arcos[--primero[a[t]]] = t << 1;
    }
  }

  static const _fuera = 64;
  static const _curvas = 128;

  final Uint8List _bytes;
  final int numero;
  final int cruces;
  final int tramos;
  int _i = 0;

  late final Int32List lat;
  late final Int32List lon;

  /// Por tramo: su cruce en esta celda, el otro (en toda Cuba) y dónde está.
  late final Uint16List a;
  late final Int32List b;
  late final Int32List bLat;
  late final Int32List bLon;
  late final Float32List metros;
  late final Uint8List _como;
  late final Int32List _puntos;

  /// Los arcos que tocan el cruce i van de primero[i] a primero[i + 1]. Cada uno es tramo · 2, más 1 si se mira desde su b.
  late final Int32List primero;
  late final Int32List arcos;

  // Lo que apunta la búsqueda en marcha: así no hace falta un mapa con miles de entradas.
  int busqueda = 0;
  late final Int32List coste = Int32List(cruces);
  late final Int32List antes = Int32List(cruces);
  late final Int32List porArco = Int32List(cruces);

  int _n() {
    var (v, k) = (0, 0);
    for (;;) {
      final x = _bytes[_i++];
      v |= (x & 127) << k;
      if (x < 128) return v;
      k += 7;
    }
  }

  int _z() {
    final v = _n();
    return (v >> 1) ^ -(v & 1);
  }

  /// La [Via] y, en el bit 3, si el firme es malo: el índice de las tablas del motor.
  int clase(int tramo) => _como[tramo] & 15;

  /// Si se puede ir por él de «a» a «b», o al revés.
  bool deja(int tramo, {required bool alReves}) =>
      _como[tramo] & (alReves ? 16 : 32) == 0;

  /// La línea de un tramo, de «a» a «b», como lat y lon seguidas.
  Int32List linea(int tramo) {
    final de = a[tramo];
    var (y, x) = (lat[de], lon[de]);
    var n = 0;
    if (_como[tramo] & _curvas != 0) {
      _i = _puntos[tramo];
      n = _n();
    }
    final l = Int32List(2 * n + 4);
    l[0] = y;
    l[1] = x;
    for (var k = 1; k <= n; k++) {
      l[2 * k] = y += _z();
      l[2 * k + 1] = x += _z();
    }
    l[2 * n + 2] = bLat[tramo];
    l[2 * n + 3] = bLon[tramo];
    return l;
  }
}
