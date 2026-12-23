import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:soliciviajemoto/features/lugares/texto_lugares.dart';
import 'package:soliciviajemoto/features/lugares/tipo_lugar.dart';

/// Un lugar del índice, con números sueltos para que esto funcione sin Flutter.
typedef Hallazgo = ({
  String nombre,
  TipoLugar tipo,
  double lat,
  double lon,

  /// Barrio o localidad; null si es el propio lugar.
  String? zona,

  /// Localidad de la zona: la propia [zona] si no es un barrio.
  String ciudad,
  double? metros,
});

/// Todos los nombres del mapa en memoria. Lo genera `tool/mapa/lugares.mjs`, donde está descrito el formato.
///
/// Se guarda en listas de números y no en objetos: son 94 000 lugares y tienen que caber en un teléfono modesto.
class IndiceLugares {
  /// Lee el archivo ya descomprimido.
  factory(Uint8List datos) => _Lector(datos).leer();

  new _({
    required this.fecha,
    required this._unidad,
    required this._tipos,
    required this._textos,
    required this._textoDesde,
    required this._zonaNombre,
    required this._zonaCiudad,
    required this._zonaLat,
    required this._zonaLon,
    required this._zonaAlcance,
    required this._zonaRango,
    required this._zonaLugares,
    required this._nombre,
    required this._tipo,
    required this._lat,
    required this._lon,
    required this._calleDesde,
    required this._lineaDesde,
    required this._puntoLat,
    required this._puntoLon,
  }) {
    _caja();
    _vocabulario();
  }

  /// Fecha del mapa del que salió.
  final String fecha;
  final int _unidad;
  final List<TipoLugar> _tipos;

  /// Los nombres en UTF-8, uno tras otro.
  final Uint8List _textos;
  final Uint32List _textoDesde;

  final Int32List _zonaNombre;
  final Int32List _zonaCiudad;
  final Int32List _zonaLat;
  final Int32List _zonaLon;

  /// Metros que abarca: a igual distancia manda la más grande.
  final Int32List _zonaAlcance;

  /// Su importancia en OpenStreetMap: 12 es La Habana; 6, un pueblo grande; 2, un caserío.
  final Uint8List _zonaRango;

  /// Los lugares de la zona z van de `_zonaLugares[z]` a `_zonaLugares[z + 1]`.
  final Int32List _zonaLugares;

  final Int32List _nombre;

  /// Número del tipo + 16 · importancia.
  final Uint16List _tipo;
  final Int32List _lat;
  final Int32List _lon;

  /// Las líneas del lugar i van de `_calleDesde[i]` a `_calleDesde[i + 1]` (ninguna si no es una calle), y los puntos de
  /// una línea, igual con [_lineaDesde].
  final Int32List _calleDesde;
  final Int32List _lineaDesde;
  final Int32List _puntoLat;
  final Int32List _puntoLon;

  int get total => _nombre.length;

  int get _nombres => _textoDesde.length - 1;

  String _textoDe(int n) => utf8.decode(
    Uint8List.sublistView(_textos, _textoDesde[n], _textoDesde[n + 1]),
  );

  // --- Palabras ---

  /// Las palabras distintas (como suenan), ordenadas, con su número.
  late final List<String> _palabras;

  /// Los nombres que llevan la palabra p: de `_enDesde[p]` a `_enDesde[p + 1]`.
  late final Int32List _enDesde;
  late final Int32List _en;

  /// Las palabras que llevan el trigrama t, igual.
  late final Int32List _triDesde;
  late final Int32List _tri;

  /// Lo que distingue una palabra: 1 si es rara y poco si está en todas partes («calle», «hospital»).
  late final Float32List _peso;
  late final Float32List _pesoNombre;

  void _vocabulario() {
    final numero = <String, int>{};
    // Palabra y nombre de cada aparición. Una palabra ocupa al menos una letra y su separación.
    final tope = (_textos.length + _nombres) ~/ 2;
    final suPalabra = Int32List(tope);
    final suNombre = Int32List(tope);
    var veces = 0;
    for (var n = 0; n < _nombres; n++) {
      for (final p in comoSuena(_textoDe(n)).toSet()) {
        suPalabra[veces] = numero.putIfAbsent(p, () => numero.length);
        suNombre[veces++] = n;
      }
    }
    _palabras = numero.keys.toList()..sort();
    final orden = Int32List(_palabras.length);
    for (final (i, p) in _palabras.indexed) {
      orden[numero[p]!] = i;
    }
    _enDesde = Int32List(_palabras.length + 1);
    for (var i = 0; i < veces; i++) {
      _enDesde[orden[suPalabra[i]] + 1]++;
    }
    _peso = Float32List(_palabras.length);
    for (var p = 0; p < _palabras.length; p++) {
      _peso[p] = _vacias.contains(_palabras[p])
          ? 0.04
          : _pesoSegun(_enDesde[p + 1]);
      _enDesde[p + 1] += _enDesde[p];
    }
    _en = Int32List(veces);
    _pesoNombre = Float32List(_nombres);
    final sitio = Int32List.fromList(_enDesde);
    for (var i = 0; i < veces; i++) {
      final p = orden[suPalabra[i]];
      _en[sitio[p]++] = suNombre[i];
      _pesoNombre[suNombre[i]] += _peso[p];
    }

    _triDesde = Int32List(totalTrigramas + 1);
    // Dos vueltas en vez de guardar todos los trigramas: ahorra memoria al arrancar.
    for (final p in _palabras) {
      for (final t in trigramas(p)) {
        _triDesde[t + 1]++;
      }
    }
    for (var t = 0; t < totalTrigramas; t++) {
      _triDesde[t + 1] += _triDesde[t];
    }
    _tri = Int32List(_triDesde[totalTrigramas]);
    final donde = Int32List.fromList(_triDesde);
    for (final (p, palabra) in _palabras.indexed) {
      for (final t in trigramas(palabra)) {
        _tri[donde[t]++] = p;
      }
    }
  }

  static double _pesoSegun(int nombres) =>
      (1 - math.log(math.max(1, nombres / 8)) / math.log(2500)).clamp(0.15, 1);

  /// Cuánto se parece cada palabra del mapa a [q], de 0 a 1; solo las que se parecen. Con [aMedias] se está escribiendo
  /// todavía: vale el principio.
  Map<int, double> _parecidas(String q, {required bool aMedias}) {
    final r = <int, double>{};
    final n = q.length;
    final cifras = q.codeUnitAt(0) < 58;
    var i = _posicion(q);
    if (i < _palabras.length && _palabras[i] == q) r[i++] = 1;
    // «23» no es «230», y una letra suelta es el nombre de la calle, no un principio.
    if (cifras) return r;
    if (n > 1) {
      for (; i < _palabras.length && _palabras[i].startsWith(q); i++) {
        final falta = 1 - n / _palabras[i].length;
        r[i] = aMedias ? 0.97 - 0.2 * falta : 0.85 - 0.6 * falta;
      }
    }
    final tope = n < 4
        ? 0
        : n < 6
        ? 1
        : n < 9
        ? 2
        : 3;
    if (tope == 0) return r;
    final suyos = trigramas(q);
    final comunes = Uint8List(_palabras.length);
    final minimo = math.max(2, suyos.length - 3 * tope);
    for (final t in suyos) {
      for (var k = _triDesde[t]; k < _triDesde[t + 1]; k++) {
        final p = _tri[k];
        if (++comunes[p] != minimo) continue;
        final palabra = _palabras[p];
        if (palabra.codeUnitAt(0) < 58) continue;
        final d = diferencias(q, palabra, tope);
        var s = d > tope ? 0.0 : 1 - 1.2 * d / math.max(n, palabra.length);
        if (aMedias && n > 4 && palabra.length > n) {
          final e = diferencias(q, palabra, tope - 1, principio: true);
          if (e < tope) s = math.max(s, 0.9 - 1.3 * e / n);
        }
        if (s > 0.5 && s > (r[p] ?? 0)) r[p] = s;
      }
    }
    return r;
  }

  /// Dónde está o estaría [p] en [_palabras].
  int _posicion(String p) {
    var (a, b) = (0, _palabras.length);
    while (a < b) {
      final m = (a + b) >> 1;
      if (_palabras[m].compareTo(p) < 0) {
        a = m + 1;
      } else {
        b = m;
      }
    }
    return a;
  }

  // --- Buscar ---

  /// Lo que más se parece a [texto], contando también lo cerca que queda de [lat], [lon].
  List<Hallazgo> buscar(String texto, {double? lat, double? lon, int max = 8}) {
    var palabras = comoSuena(texto);
    if (palabras.isEmpty || max < 1) return const [];
    if (palabras.length > _maxPalabras) {
      palabras = palabras.sublist(0, _maxPalabras);
    }
    // Tras un espacio, la última palabra ya está entera.
    final escribiendo = !texto.endsWith(' ');
    final n = palabras.length;
    final genericas = [
      for (final (i, p) in palabras.indexed)
        _generica(p, aMedias: escribiendo && i == n - 1),
    ];

    final cerca = lat == null || lon == null ? null : _Cerca(lat, lon, _unidad);
    if (cerca != null) {
      final solo = _soloTipo(palabras, genericas);
      if (solo != null) return _delTipo(solo, cerca, max);
    }

    // parecido[i * nombres + nombre]: cuánto se parece la palabra i a alguna de ese nombre, de 0 a 255.
    final parecido = Uint8List(n * _nombres);
    final tocado = Uint8List(_nombres);
    final pesos = List.filled(n, 1.0);
    final vacias = [for (final p in palabras) _vacias.contains(p)];
    final hayPropia = [
      for (final (i, p) in palabras.indexed)
        genericas[i] == null && !_vacias.contains(p),
    ].contains(true);
    for (var i = 0; i < n; i++) {
      final parecidas = _parecidas(
        palabras[i],
        aMedias: escribiendo && i == n - 1,
      );
      if (_vacias.contains(palabras[i])) {
        pesos[i] = 0.04;
      } else {
        final exacta = _posicion(palabras[i]);
        if (parecidas[exacta] == 1) {
          pesos[i] = _peso[exacta];
        } else if (parecidas.isNotEmpty) {
          // Una falta no la hace más rara: «cale» pesa como «calle».
          final mejor = parecidas.entries.reduce(
            (a, b) =>
                b.value * (2 - _peso[b.key]) > a.value * (2 - _peso[a.key])
                ? b
                : a,
          );
          pesos[i] = _peso[mejor.key];
        }
        // «parque» no decide si además hay un nombre.
        if (genericas[i] != null && hayPropia) {
          pesos[i] = math.min(pesos[i], 0.35);
        }
      }
      final vacia = _vacias.contains(palabras[i]);
      final base = i * _nombres;
      for (final MapEntry(key: p, value: s) in parecidas.entries) {
        final v = (s * 255).round();
        for (var k = _enDesde[p]; k < _enDesde[p + 1]; k++) {
          final nombre = _en[k];
          if (parecido[base + nombre] < v) parecido[base + nombre] = v;
          if (!vacia) tocado[nombre] = 1;
        }
      }
    }
    final total = pesos.fold(0.0, (a, b) => a + b);

    // Por tipo: lo que ya cumple cada palabra genérica («hospital» en un hospital que no lo lleva en el nombre).
    final porTipo = List.generate(n, (i) => Uint8List(_tipos.length));
    for (final (i, g) in genericas.indexed) {
      if (g == null) continue;
      porTipo[i][_tipos.indexOf(g.tipo)] = (g.vale * 255).round();
    }

    final pedidos = {for (final g in genericas) ?g?.tipo};
    // «terminal santa clara»: qué es y, el resto, dónde.
    final tipoYSitio = pedidos.isNotEmpty && hayPropia;
    final mejores = <_Candidato>[];
    for (var z = 0; z < _zonaNombre.length; z++) {
      final zona = _zonaNombre[z];
      final ciudad = _zonaNombre[_zonaCiudad[z]];
      for (var l = _zonaLugares[z]; l < _zonaLugares[z + 1]; l++) {
        final nombre = _nombre[l];
        final tipo = _tipo[l] & 15;
        final suTipo = _tipos[tipo];
        final pedido = pedidos.contains(suTipo);
        if (tocado[nombre] == 0 && !pedido) continue;
        var propio = 0.0;
        var porZona = 0.0;
        var suma = 0.0;
        var loDice = false;
        var dichoCiudad = 0.0;
        var enSuSitio = tipoYSitio && _seLlamaPorTipo(suTipo);
        for (var i = 0; i < n; i++) {
          final base = i * _nombres;
          final suyo = parecido[base + nombre];
          propio += pesos[i] * suyo;
          var v = math.max(suyo, porTipo[i][tipo]);
          // «maceo bayamo»: la segunda palabra dice dónde.
          final deCiudad = parecido[base + ciudad];
          final sitio = math.max(parecido[base + zona], deCiudad);
          if (enSuSitio) {
            if (genericas[i]?.tipo == suTipo) {
              loDice = loDice || suyo >= _casiIgual;
            } else if (!vacias[i]) {
              enSuSitio = deCiudad >= _casiIgual;
              dichoCiudad += pesos[i];
            }
          }
          final donde = sitio * 4 ~/ 5;
          if (donde > v) {
            v = donde;
            porZona += pesos[i];
          }
          suma += pesos[i] * v;
        }
        propio /= 255;
        var valor = suma / 255 / total;
        // Estar en la zona que se dice no basta: algo tiene que coincidir con el propio sitio.
        if (valor < _minimo || (propio < 0.15 * total && !pedido)) continue;
        // Lo que sobra en el nombre resta poco: «Saturnino Lora» busca «Hospital Provincial Saturnino Lora».
        final sobra = 1 - math.min(1, propio / _pesoNombre[nombre]);
        valor -= (suTipo == TipoLugar.calle ? 0.05 : 0.1) * sobra;
        // Un pueblo o una ciudad cuentan más que una tienda con su nombre, y el hospital más que su parada.
        valor += 0.012 * (_tipo[l] >> 4) * (1 - sobra) + _antes(suTipo);
        if (pedido) valor += 0.1;
        // La terminal de Santa Clara antes que una parada que se llama «Santa Clara». La ciudad, entera: «villa clara» no es
        // una villa de Santa Clara.
        if (enSuSitio && loDice && dichoCiudad > 0.8 * _pesoNombre[ciudad]) {
          valor += 0.2 * porZona / total + 0.02;
        }
        final metros = cerca?.a(_lat[l], _lon[l]);
        if (metros != null) {
          // «La Habana» desde Santiago es la ciudad, no una calle Habana: lejos se nombra lo grande.
          final ciudadGrande = _tipo[l] >> 4 >= 7 && sobra < 0.1;
          // Y si se ha dicho dónde («hospital bayamo»), ya se sabe que está lejos.
          final dicho = porZona > 0.3 * total;
          valor -=
              _lejania(metros) *
              (dicho
                  ? 0.3
                  : ciudadGrande
                  ? 0.5
                  : 1);
        }
        mejores.add(_Candidato(l, z, valor, metros));
      }
    }
    return _elige(mejores, max);
  }

  /// Sitios que suelen llevar en el nombre lo que son. Las calles y los barrios, no: «calle Santa Clara» es la que se llama así.
  static bool _seLlamaPorTipo(TipoLugar tipo) => switch (tipo) {
    TipoLugar.calle || TipoLugar.barrio || TipoLugar.localidad => false,
    _ => true,
  };

  /// A igual parecido, lo que más se usa para decir a dónde se va.
  static double _antes(TipoLugar tipo) => switch (tipo) {
    TipoLugar.calle => 0.03,
    TipoLugar.barrio || TipoLugar.hospital || TipoLugar.parque => 0.02,
    TipoLugar.parada => -0.04,
    TipoLugar.tienda ||
    TipoLugar.comida ||
    TipoLugar.hotel ||
    TipoLugar.otro => -0.02,
    _ => 0,
  };

  /// Lo que resta estar lejos: 0,03 a 1 km, 0,11 a 10 km, 0,24 a 100 km.
  static double _lejania(double metros) =>
      0.14 * math.log(1 + metros / 2000) / math.ln10;

  /// Los mejores sin repetir: el mismo nombre a unos pasos es el mismo sitio (o la otra parada).
  List<Hallazgo> _elige(List<_Candidato> candidatos, int max) {
    candidatos.sort((a, b) {
      final c = b.valor.compareTo(a.valor);
      return c != 0 ? c : a.lugar - b.lugar;
    });
    final salida = <Hallazgo>[];
    final claves = <String, List<_Candidato>>{};
    for (final c in candidatos) {
      final nombre = _textoDe(_nombre[c.lugar]);
      final iguales = claves.putIfAbsent(_clave(nombre), () => []);
      if (iguales.length >= _maxIguales) continue;
      final aqui = _Cerca.en(_lat[c.lugar], _lon[c.lugar], _unidad);
      final separa = _tipos[_tipo[c.lugar] & 15] == TipoLugar.calle
          ? 1500
          : 400;
      if (iguales.any((o) => aqui.a(_lat[o.lugar], _lon[o.lugar]) < separa)) {
        continue;
      }
      iguales.add(c);
      salida.add(_hallazgo(c.lugar, c.zona, c.metros, nombre: nombre));
      if (salida.length == max) break;
    }
    return salida;
  }

  /// «Avenida Victoriano Garzón» y «Victoriano Garzón» son la misma.
  static String _clave(String nombre) {
    final p = comoSuena(nombre);
    final propias = p.where(
      (x) => !_vacias.contains(x) && _genericas[x]?.tipo != TipoLugar.calle,
    );
    return (propias.isEmpty ? p : propias).join(' ');
  }

  /// Si todo lo escrito es un tipo de sitio, cuál.
  TipoLugar? _soloTipo(List<String> palabras, List<_Generica?> genericas) {
    TipoLugar? tipo;
    for (final (i, g) in genericas.indexed) {
      if (_vacias.contains(palabras[i])) continue;
      if (g == null || !g.sola || (tipo != null && tipo != g.tipo)) return null;
      tipo = g.tipo;
    }
    return tipo;
  }

  List<Hallazgo> _delTipo(TipoLugar tipo, _Cerca cerca, int max) {
    final numero = _tipos.indexOf(tipo);
    final todos = <_Candidato>[];
    for (var z = 0; z < _zonaNombre.length; z++) {
      for (var l = _zonaLugares[z]; l < _zonaLugares[z + 1]; l++) {
        if (_tipo[l] & 15 != numero) continue;
        final m = cerca.a(_lat[l], _lon[l]);
        todos.add(_Candidato(l, z, -m, m));
      }
    }
    // Hay 39 000 calles: si en 10 km sobran, no hace falta ordenar las de toda Cuba.
    final cercanos = [
      for (final c in todos)
        if (c.metros! < 10000) c,
    ];
    return _elige(cercanos.length < 20 * max ? todos : cercanos, max);
  }

  /// Los [max] sitios de [tipo] más próximos.
  List<Hallazgo> delTipo(
    TipoLugar tipo, {
    required double lat,
    required double lon,
    int max = 8,
  }) => _delTipo(tipo, _Cerca(lat, lon, _unidad), max);

  Hallazgo _hallazgo(int l, int z, double? metros, {String? nombre}) {
    final ciudad = _textoDe(_zonaNombre[_zonaCiudad[z]]);
    final propia =
        _lat[l] == _zonaLat[z] &&
        _lon[l] == _zonaLon[z] &&
        _nombre[l] == _zonaNombre[z];
    return (
      nombre: nombre ?? _textoDe(_nombre[l]),
      tipo: _tipos[_tipo[l] & 15],
      lat: _lat[l] / _unidad,
      lon: _lon[l] / _unidad,
      zona: propia
          ? (_zonaCiudad[z] == z ? null : ciudad)
          : _textoDe(_zonaNombre[z]),
      ciudad: ciudad,
      metros: metros,
    );
  }

  // --- Dónde está un punto ---

  /// Lo que ocupa cada zona, con sus calles enteras: sur, oeste, norte y este.
  late final Int32List _cajas;

  void _caja() {
    _cajas = Int32List(4 * _zonaNombre.length);
    for (var z = 0; z < _zonaNombre.length; z++) {
      var (s, o, n, e) = (_zonaLat[z], _zonaLon[z], _zonaLat[z], _zonaLon[z]);
      void mete(int lat, int lon) {
        if (lat < s) s = lat;
        if (lat > n) n = lat;
        if (lon < o) o = lon;
        if (lon > e) e = lon;
      }

      for (var l = _zonaLugares[z]; l < _zonaLugares[z + 1]; l++) {
        mete(_lat[l], _lon[l]);
        final fin = _lineaDesde[_calleDesde[l + 1]];
        for (var p = _lineaDesde[_calleDesde[l]]; p < fin; p++) {
          mete(_puntoLat[p], _puntoLon[p]);
        }
      }
      _cajas.setAll(4 * z, [s, o, n, e]);
    }
  }

  /// La calle o el sitio con nombre más próximo, a menos de [metros]. De una calle, su punto más próximo.
  Hallazgo? masCercano(
    double lat,
    double lon, {
    double metros = 150,
    bool soloCalles = false,
  }) {
    final aqui = _Cerca(lat, lon, _unidad);
    final (margenLat, margenLon) = aqui.margen(metros);
    var (mejor, menor, donde) = (-1, double.infinity, (0.0, 0.0));
    var suZona = 0;
    for (var z = 0; z < _zonaNombre.length; z++) {
      if (aqui.lat < _cajas[4 * z] - margenLat ||
          aqui.lon < _cajas[4 * z + 1] - margenLon ||
          aqui.lat > _cajas[4 * z + 2] + margenLat ||
          aqui.lon > _cajas[4 * z + 3] + margenLon) {
        continue;
      }
      for (var l = _zonaLugares[z]; l < _zonaLugares[z + 1]; l++) {
        final tipo = _tipos[_tipo[l] & 15];
        if (tipo == TipoLugar.barrio || tipo == TipoLugar.localidad) continue;
        if (tipo != TipoLugar.calle) {
          if (soloCalles) continue;
          final d = aqui.a(_lat[l], _lon[l]);
          // Un sitio solo gana a la calle si se está en él.
          final cuesta = d <= 30 ? d : d + 40;
          if (d <= metros && cuesta < menor) {
            (mejor, menor, suZona) = (l, cuesta, z);
            donde = (_lat[l] / _unidad, _lon[l] / _unidad);
          }
          continue;
        }
        for (var i = _calleDesde[l]; i < _calleDesde[l + 1]; i++) {
          for (var p = _lineaDesde[i] + 1; p < _lineaDesde[i + 1]; p++) {
            final (d, la, lo) = aqui.alTramo(
              _puntoLat[p - 1],
              _puntoLon[p - 1],
              _puntoLat[p],
              _puntoLon[p],
            );
            if (d <= metros && d + 15 < menor) {
              (mejor, menor, suZona) = (l, d + 15, z);
              donde = (la, lo);
            }
          }
        }
      }
    }
    if (mejor < 0) return null;
    final h = _hallazgo(mejor, suZona, aqui.a(_lat[mejor], _lon[mejor]));
    final zona = _zonaDe(aqui);
    return (
      nombre: h.nombre,
      tipo: h.tipo,
      lat: donde.$1,
      lon: donde.$2,
      // La del punto: una calle larga está guardada en la zona de su mitad.
      zona: _textoDe(_zonaNombre[zona]),
      ciudad: _textoDe(_zonaNombre[_zonaCiudad[zona]]),
      metros: h.tipo == TipoLugar.calle ? menor - 15 : h.metros,
    );
  }

  /// El barrio o la localidad que mejor dice dónde está el punto, igual que en `tool/mapa/lugares.mjs`.
  int _zonaDe(_Cerca aqui) {
    var (barrio, suBarrio) = (0, double.infinity);
    var (ciudad, suCiudad) = (0, double.infinity);
    for (var z = 0; z < _zonaNombre.length; z++) {
      final veces = aqui.a(_zonaLat[z], _zonaLon[z]) / _zonaAlcance[z];
      if (_zonaCiudad[z] == z) {
        if (veces < suCiudad) (ciudad, suCiudad) = (z, veces);
      } else if (veces < suBarrio) {
        (barrio, suBarrio) = (z, veces);
      }
    }
    return suBarrio < 1.5 && suBarrio <= math.max(1, suCiudad)
        ? barrio
        : ciudad;
  }

  /// Barrio o localidad de un punto y a qué localidad pertenece; null a más de 15 km de todo. `dentro`: en lo que abarca
  /// esa localidad, y no solo cerca. `rango`: su importancia.
  ({String zona, String ciudad, bool dentro, int rango})? zonaDe(
    double lat,
    double lon,
  ) {
    final aqui = _Cerca(lat, lon, _unidad);
    final z = _zonaDe(aqui);
    if (aqui.a(_zonaLat[z], _zonaLon[z]) > 15000) return null;
    final c = _zonaCiudad[z];
    return (
      zona: _textoDe(_zonaNombre[z]),
      ciudad: _textoDe(_zonaNombre[c]),
      dentro: aqui.a(_zonaLat[c], _zonaLon[c]) <= _zonaAlcance[c],
      rango: _zonaRango[c],
    );
  }

  static const _maxPalabras = 8;
  static const _maxIguales = 3;

  /// De 255: la palabra es esa, con una falta como mucho.
  static const _casiIgual = 215;

  /// Por debajo ya no se parece.
  static const _minimo = 0.55;
}

class _Candidato {
  const new(this.lugar, this.zona, this.valor, this.metros);

  final int lugar;
  final int zona;
  final double valor;
  final double? metros;
}

/// Distancias desde un punto en las unidades del índice. En plano: en Cuba el error no llega al 1 %.
class _Cerca {
  factory(double lat, double lon, int unidad) =>
      _Cerca._(lat * unidad, lon * unidad, unidad);

  factory en(int lat, int lon, int unidad) =>
      _Cerca._(lat.toDouble(), lon.toDouble(), unidad);

  new _(this.lat, this.lon, this.unidad)
    : porLat = 111195 / unidad,
      porLon = 111195 / unidad * math.cos(lat / unidad * math.pi / 180);

  final double lat;
  final double lon;
  final int unidad;
  final double porLat;
  final double porLon;

  double a(int la, int lo) {
    final y = (la - lat) * porLat;
    final x = (lo - lon) * porLon;
    return math.sqrt(x * x + y * y);
  }

  (double, double) margen(double metros) => (metros / porLat, metros / porLon);

  /// Metros al tramo a-b y su punto más próximo, en grados.
  (double, double, double) alTramo(int aLat, int aLon, int bLat, int bLon) {
    final ax = (aLon - lon) * porLon;
    final ay = (aLat - lat) * porLat;
    final dx = (bLon - aLon) * porLon;
    final dy = (bLat - aLat) * porLat;
    final largo = dx * dx + dy * dy;
    final t = largo == 0 ? 0.0 : (-(ax * dx + ay * dy) / largo).clamp(0.0, 1.0);
    final x = ax + t * dx;
    final y = ay + t * dy;
    return (
      math.sqrt(x * x + y * y),
      (aLat + t * (bLat - aLat)) / unidad,
      (aLon + t * (bLon - aLon)) / unidad,
    );
  }
}

/// Palabra que dice qué es y no cómo se llama. [vale] es cuánto cuenta el tipo si el nombre no la lleva; [sola], que
/// escrita sin nada más pide los más próximos de ese tipo.
typedef _Generica = ({TipoLugar tipo, double vale, bool sola});

/// Tal como suenan ([comoSuena]). «Terminal» o «mercado» no van solas: se buscan por su nombre.
final Map<String, _Generica> _genericas = {
  for (final (tipo, vale, sola, palabras) in const [
    (TipoLugar.calle, 0.9, true, 'calle calles'),
    (TipoLugar.calle, 0.85, false, 'avenida carretera callejón pasaje calzada'),
    (TipoLugar.barrio, 0.9, true, 'barrio barrios reparto repartos'),
    (TipoLugar.localidad, 0.9, true, 'pueblo pueblos'),
    (TipoLugar.hospital, 0.9, true, 'hospital hospitales'),
    (TipoLugar.policlinico, 0.9, true, 'policlínico policlínicos'),
    (TipoLugar.farmacia, 0.9, true, 'farmacia farmacias'),
    (TipoLugar.escuela, 0.9, true, 'escuela escuelas colegio'),
    (TipoLugar.escuela, 0.6, false, 'primaria secundaria universidad círculo'),
    (TipoLugar.parada, 0.9, true, 'parada paradas guagua guaguas paradero'),
    (
      TipoLugar.parada,
      0.6,
      false,
      'terminal estación piquera ómnibus tren aeropuerto',
    ),
    (TipoLugar.gasolinera, 0.9, true, 'gasolinera gasolineras servicentro'),
    (TipoLugar.gasolinera, 0.9, true, 'cupet gasolina'),
    (TipoLugar.hotel, 0.9, true, 'hotel hoteles hospedaje alojamiento'),
    (TipoLugar.hotel, 0.8, false, 'hostal villa'),
    (TipoLugar.comida, 0.9, true, 'comida restaurante restaurantes paladar'),
    (TipoLugar.comida, 0.7, false, 'cafetería pizzería heladería bar'),
    (TipoLugar.tienda, 0.9, true, 'tienda tiendas'),
    (TipoLugar.tienda, 0.6, false, 'mercado bodega shopping mipyme'),
    (TipoLugar.parque, 0.9, true, 'parque parques'),
    (TipoLugar.iglesia, 0.9, true, 'iglesia iglesias'),
    (TipoLugar.iglesia, 0.7, false, 'templo catedral parroquia'),
  ])
    for (final p in comoSuena(palabras))
      p: (tipo: tipo, vale: vale, sola: sola),
};

_Generica? _generica(String palabra, {required bool aMedias}) {
  final exacta = _genericas[palabra];
  if (exacta != null || palabra.length < 5) return exacta;
  for (final MapEntry(key: p, value: g) in _genericas.entries) {
    if (aMedias && p.startsWith(palabra)) return g;
    final tope = palabra.length < 8 ? 1 : 2;
    if (p.length > 4 && diferencias(palabra, p, tope) <= tope) return g;
  }
  return null;
}

final Set<String> _vacias = comoSuena(
  'de la el los las del y e en a al lo un una mi no',
).toSet();

/// Un trozo del archivo con enteros LEB128.
class _Columna {
  new(this._b, this._i, this.largo);

  final Uint8List _b;
  final int largo;
  int _i;

  int n() {
    var v = 0;
    for (var s = 0; ; s += 7) {
      final c = _b[_i++];
      v |= (c & 127) << s;
      if (c < 128) return v;
    }
  }

  int z() {
    final v = n();
    return v.isOdd ? -(v >> 1) - 1 : v >> 1;
  }

  Uint8List bytes(int largo) {
    _i += largo;
    return Uint8List.sublistView(_b, _i - largo, _i);
  }

  String texto() => utf8.decode(bytes(n()));
}

class _Lector {
  new(this._datos);

  final Uint8List _datos;

  IndiceLugares leer() {
    const columnasQueHay = 8;
    const cabecera = 4 + 4 * (columnasQueHay + 1);
    if (_datos.length < cabecera ||
        String.fromCharCodes(_datos, 0, 4) != 'LUG1') {
      throw const FormatException('No es un índice de lugares');
    }
    final numeros = ByteData.sublistView(_datos, 4, cabecera);
    final unidad = numeros.getUint32(0, Endian.little);
    var desde = cabecera;
    final columnas = <_Columna>[];
    for (var i = 1; i <= columnasQueHay; i++) {
      final largo = numeros.getUint32(4 * i, Endian.little);
      columnas.add(_Columna(_datos, desde, largo));
      desde += largo;
    }
    if (desde != _datos.length) {
      throw const FormatException('El índice de lugares está incompleto');
    }
    final [textos, iguales, zonas, nombres, tipos, formas, lat, lon] = columnas;

    final fecha = textos.texto();
    final tiposLugar = [
      for (var i = textos.n(); i > 0; i--)
        TipoLugar.values.byName(textos.texto()),
    ];
    final cuantosNombres = textos.n();
    final texto = BytesBuilder(copy: false);
    final textoDesde = Uint32List(cuantosNombres + 1);
    var anterior = Uint8List(0);
    for (var i = 0; i < cuantosNombres; i++) {
      final comun = iguales.n();
      final resto = textos.bytes(iguales.n());
      final b = Uint8List(comun + resto.length)
        ..setRange(0, comun, anterior)
        ..setRange(comun, comun + resto.length, resto);
      texto.add(b);
      textoDesde[i + 1] = textoDesde[i] + b.length;
      anterior = b;
    }

    final cuantasZonas = zonas.n();
    final zonaNombre = Int32List(cuantasZonas);
    final zonaCiudad = Int32List(cuantasZonas);
    final zonaLat = Int32List(cuantasZonas);
    final zonaLon = Int32List(cuantasZonas);
    final zonaAlcance = Int32List(cuantasZonas);
    final zonaRango = Uint8List(cuantasZonas);
    final zonaLugares = Int32List(cuantasZonas + 1);
    for (var z = 0; z < cuantasZonas; z++) {
      zonaNombre[z] = zonas.n();
      zonaCiudad[z] = z + zonas.z();
      zonaAlcance[z] = zonas.n() * 100;
      zonaRango[z] = zonas.n();
      zonaLugares[z + 1] = zonaLugares[z] + zonas.n();
    }

    final total = zonaLugares[cuantasZonas];
    final nombre = Int32List(total);
    final tipo = Uint16List(total);
    final suLat = Int32List(total);
    final suLon = Int32List(total);
    final calleDesde = Int32List(total + 1);
    final lineaDesde = <int>[0];
    // Cada número ocupa al menos un byte: no puede haber más puntos.
    final puntoLat = Int32List(lat.largo);
    final puntoLon = Int32List(lat.largo);
    var puntos = 0;
    final calle = tiposLugar.indexOf(TipoLugar.calle);
    var (la, lo) = (0, 0);
    for (var z = 0; z < cuantasZonas; z++) {
      zonaLat[z] = (z == 0 ? 0 : zonaLat[z - 1]) + lat.z();
      zonaLon[z] = (z == 0 ? 0 : zonaLon[z - 1]) + lon.z();
      var n = 0;
      for (var l = zonaLugares[z]; l < zonaLugares[z + 1]; l++) {
        n += nombres.n();
        nombre[l] = n;
        tipo[l] = tipos.n();
        (la, lo) = (zonaLat[z], zonaLon[z]);
        if (tipo[l] & 15 == calle) {
          final lineas = formas.n();
          final mitad = puntos + formas.n();
          for (var i = 0; i < lineas; i++) {
            for (var p = formas.n(); p > 0; p--) {
              puntoLat[puntos] = la += lat.z();
              puntoLon[puntos++] = lo += lon.z();
            }
            lineaDesde.add(puntos);
          }
          suLat[l] = puntoLat[mitad];
          suLon[l] = puntoLon[mitad];
        } else {
          suLat[l] = la + lat.z();
          suLon[l] = lo + lon.z();
        }
        calleDesde[l + 1] = lineaDesde.length - 1;
      }
    }
    return IndiceLugares._(
      fecha: fecha,
      unidad: unidad,
      tipos: tiposLugar,
      textos: texto.takeBytes(),
      textoDesde: textoDesde,
      zonaNombre: zonaNombre,
      zonaCiudad: zonaCiudad,
      zonaLat: zonaLat,
      zonaLon: zonaLon,
      zonaAlcance: zonaAlcance,
      zonaRango: zonaRango,
      zonaLugares: zonaLugares,
      nombre: nombre,
      tipo: tipo,
      lat: suLat,
      lon: suLon,
      calleDesde: calleDesde,
      lineaDesde: Int32List.fromList(lineaDesde),
      puntoLat: puntoLat.sublist(0, puntos),
      puntoLon: puntoLon.sublist(0, puntos),
    );
  }
}
