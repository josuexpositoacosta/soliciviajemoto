/// El parche entre dos APK: qué trozos se copian de lo que ya hay en el teléfono y qué trozos vienen dentro.
///
/// Sin Flutter: lo usan la app, para armar la APK, y `tool/publicar/parches.dart`, para prepararlo. Formato en
/// docs/16-actualizar.md.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

enum FalloParche {
  /// El parche no se entiende, o lo que sale no es lo publicado.
  danado,

  /// Lo que hay en el teléfono no es aquello para lo que se hizo.
  otraBase,
  sinEspacio,
}

class ParcheFallido implements Exception {
  const new(this.fallo, [this.detalle = '']);

  final FalloParche fallo;
  final String detalle;

  @override
  String toString() => 'ParcheFallido(${fallo.name}: $detalle)';
}

/// Un archivo exacto: cuánto mide y su SHA-256.
class Huella {
  const new(this.tamano, this.sha256);

  final int tamano;
  final String sha256;

  @override
  bool operator ==(Object other) =>
      other is Huella && other.tamano == tamano && other.sha256 == sha256;

  @override
  int get hashCode => Object.hash(tamano, sha256);

  @override
  String toString() => '$sha256 ($tamano)';
}

/// Principio del parche. Tamaño fijo según cuántas bases haya, y nada más se lee antes de comprobarlo.
class CabeceraParche {
  const new({
    required this.bases,
    required this.resultado,
    required this.pasos,
    required this.pasosAbiertos,
    required this.sumas,
    required this.nuevos,
  });

  /// De lo que se parte, por orden: ninguna (la APK entera), la instalada, o la instalada y el mapa guardado.
  final List<Huella> bases;
  final Huella resultado;

  /// Lo que miden las tres partes en el parche. Los pasos, además, ya descomprimidos: es lo único que va entero en memoria.
  final int pasos;
  final int pasosAbiertos;
  final int sumas;
  final int nuevos;

  static const _marca = 'SVMPAR1\n';
  static const maximoBases = 2;
  static const int maximoPasos = 8 * 1024 * 1024;

  static int _largo(int bases) => 8 + 1 + (bases + 1) * 40 + 4 * 8;
  int get largo => _largo(bases.length);
  int get total => largo + pasos + sumas + nuevos;

  Uint8List aBytes() {
    final b = BytesBuilder()
      ..add(ascii.encode(_marca))
      ..addByte(bases.length);
    void numero(int n) =>
        b.add((ByteData(8)..setUint64(0, n)).buffer.asUint8List());
    for (final h in [...bases, resultado]) {
      numero(h.tamano);
      b.add([
        for (var i = 0; i < 64; i += 2)
          int.parse(h.sha256.substring(i, i + 2), radix: 16),
      ]);
    }
    [pasos, pasosAbiertos, sumas, nuevos].forEach(numero);
    return b.takeBytes();
  }

  static CabeceraParche leer(RandomAccessFile archivo) {
    const mal = ParcheFallido(FalloParche.danado, 'cabecera');
    archivo.setPositionSync(0);
    final inicio = archivo.readSync(9);
    if (inicio.length < 9 ||
        latin1.decode(inicio.sublist(0, 8)) != _marca ||
        inicio[8] > maximoBases) {
      throw mal;
    }
    final cuantas = inicio[8];
    final resto = archivo.readSync(_largo(cuantas) - 9);
    if (resto.length < _largo(cuantas) - 9) throw mal;
    final datos = ByteData.sublistView(resto);
    var p = 0;
    int numero() {
      final n = datos.getUint64(p);
      p += 8;
      // Cabe de sobra en un int y ninguna suma de unos pocos se desborda.
      if (n < 0 || n > 1 << 40) throw mal;
      return n;
    }

    Huella huella() {
      final n = numero();
      final suma = '${Digest(resto.sublist(p, p + 32))}';
      p += 32;
      return Huella(n, suma);
    }

    final bases = [for (var i = 0; i < cuantas; i++) huella()];
    final c = CabeceraParche(
      bases: bases,
      resultado: huella(),
      pasos: numero(),
      pasosAbiertos: numero(),
      sumas: numero(),
      nuevos: numero(),
    );
    if (c.pasosAbiertos > maximoPasos || c.total != archivo.lengthSync()) {
      throw mal;
    }
    return c;
  }
}

/// Un paso: moverse [salto] en la base, copiar [copia] bytes, copiar [suma] sumándoles lo que trae el parche, y añadir
/// [nuevo] bytes del parche.
class Paso {
  const new({
    required this.salto,
    required this.copia,
    required this.suma,
    required this.nuevo,
  });

  final int salto;
  final int copia;
  final int suma;
  final int nuevo;
}

Uint8List escribirPasos(Iterable<Paso> pasos) {
  final b = BytesBuilder();
  void numero(int n) {
    var v = n;
    while (v > 127) {
      b.addByte(v & 127 | 128);
      v >>= 7;
    }
    b.addByte(v);
  }

  for (final p in pasos) {
    numero(p.salto < 0 ? -p.salto * 2 - 1 : p.salto * 2);
    numero(p.copia);
    numero(p.suma);
    numero(p.nuevo);
  }
  return b.takeBytes();
}

Iterable<Paso> _leerPasos(Uint8List datos) sync* {
  var p = 0;
  int numero() {
    var v = 0;
    for (var bits = 0; bits <= 42; bits += 7) {
      if (p >= datos.length) break;
      final b = datos[p++];
      v |= (b & 127) << bits;
      if (b < 128) return v;
    }
    throw const ParcheFallido(FalloParche.danado, 'pasos');
  }

  while (p < datos.length) {
    final salto = numero();
    yield Paso(
      salto: salto.isOdd ? -(salto + 1) ~/ 2 : salto ~/ 2,
      copia: numero(),
      suma: numero(),
      nuevo: numero(),
    );
  }
}

const int _trozo = 64 * 1024;

/// Descomprime un tramo del parche según se le va pidiendo: un parche hinchado a propósito no llena la memoria.
class _Tramo {
  new(this._archivo, this._pos, int largo) : _fin = _pos + largo;

  final RandomAccessFile _archivo;
  final int _fin;
  int _pos;
  final _filtro = RawZLibFilter.inflateFilter(raw: true);
  Uint8List _listo = Uint8List(0);
  int _usado = 0;

  /// Entre 1 y [max] bytes.
  Uint8List leer(int max) {
    while (_usado == _listo.length) {
      final List<int>? salen;
      try {
        salen = _filtro.processed();
      } on FormatException {
        throw const ParcheFallido(FalloParche.danado, 'comprimido');
      }
      if (salen != null && salen.isNotEmpty) {
        _listo = salen is Uint8List ? salen : Uint8List.fromList(salen);
        _usado = 0;
        break;
      }
      if (_pos >= _fin) {
        throw const ParcheFallido(FalloParche.danado, 'acaba antes');
      }
      _archivo.setPositionSync(_pos);
      final entra = _archivo.readSync(min(_trozo, _fin - _pos));
      if (entra.isEmpty) {
        throw const ParcheFallido(FalloParche.danado, 'cortado');
      }
      _pos += entra.length;
      _filtro.process(entra, 0, entra.length);
    }
    final n = min(max, _listo.length - _usado);
    final vista = Uint8List.sublistView(_listo, _usado, _usado + n);
    _usado += n;
    return vista;
  }
}

/// Varios archivos leídos como uno detrás de otro.
class _Bases {
  new(this._archivos, this._largos);

  final List<RandomAccessFile> _archivos;
  final List<int> _largos;

  late final int total = _largos.fold(0, (a, b) => a + b);

  void leer(int desde, Uint8List donde, int cuantos) {
    var p = desde;
    var hecho = 0;
    for (final (i, largo) in _largos.indexed) {
      if (hecho < cuantos && p < largo) {
        final fin = min(cuantos, hecho + largo - p);
        _archivos[i].setPositionSync(p);
        while (hecho < fin) {
          final n = _archivos[i].readIntoSync(donde, hecho, fin);
          if (n <= 0) throw const ParcheFallido(FalloParche.otraBase);
          hecho += n;
        }
        p = largo;
      }
      p -= largo;
    }
  }
}

/// Arma en [destino] el archivo publicado, partiendo de [bases]. Va por trozos de 64 KB: la memoria no depende de lo que
/// mida la APK.
///
/// Escribe en `destino.parcial` y solo le pone su nombre con el SHA-256 comprobado. Si algo falla no deja restos y lanza
/// [ParcheFallido]. Con [esperado], el parche tiene que ser el que lo produce.
void aplicarParche({
  required String parche,
  required List<String> bases,
  required String destino,
  Huella? esperado,
  void Function(int hecho)? avance,
}) {
  final abiertos = <RandomAccessFile>[];
  RandomAccessFile abrir(String ruta) {
    final a = File(ruta).openSync();
    abiertos.add(a);
    return a;
  }

  final parcial = File('$destino.parcial');
  RandomAccessFile? salida;
  var bien = false;
  try {
    final p = abrir(parche);
    final c = CabeceraParche.leer(p);
    if (esperado != null && c.resultado != esperado) {
      throw const ParcheFallido(FalloParche.danado, 'es para otra versión');
    }
    final base = _Bases(
      [for (final b in bases) abrir(b)],
      [for (final b in c.bases) b.tamano],
    );
    if (bases.length != c.bases.length) {
      throw const ParcheFallido(FalloParche.otraBase);
    }
    for (final (i, b) in c.bases.indexed) {
      if (File(bases[i]).lengthSync() != b.tamano) {
        throw const ParcheFallido(FalloParche.otraBase);
      }
    }

    final tramoPasos = _Tramo(p, c.largo, c.pasos);
    final pasos = Uint8List(c.pasosAbiertos);
    for (var i = 0; i < pasos.length;) {
      final t = tramoPasos.leer(pasos.length - i);
      pasos.setAll(i, t);
      i += t.length;
    }
    final sumas = _Tramo(p, c.largo + c.pasos, c.sumas);
    final nuevos = _Tramo(p, c.largo + c.pasos + c.sumas, c.nuevos);

    final s = salida = parcial.openSync(mode: FileMode.write);
    Digest? resumen;
    final cuenta = sha256.startChunkedConversion(
      ChunkedConversionSink<Digest>.withCallback((d) => resumen = d.single),
    );
    final hueco = Uint8List(_trozo);
    var lleno = 0;
    var hecho = 0;
    void vaciar() {
      final t = Uint8List.sublistView(hueco, 0, lleno);
      s.writeFromSync(t);
      cuenta.add(t);
      hecho += lleno;
      lleno = 0;
      avance?.call(hecho);
    }

    var pos = 0;
    for (final paso in _leerPasos(pasos)) {
      pos += paso.salto;
      final deBase = paso.copia + paso.suma;
      if (hecho + lleno + deBase + paso.nuevo > c.resultado.tamano ||
          deBase > 0 && (pos < 0 || pos + deBase > base.total)) {
        throw const ParcheFallido(FalloParche.danado, 'se sale');
      }
      for (var faltan = deBase; faltan > 0;) {
        // Hasta donde empieza lo que hay que sumar, o hasta el final.
        final sumando = faltan <= paso.suma;
        final n = min(sumando ? faltan : faltan - paso.suma, _trozo - lleno);
        base.leer(pos, Uint8List.sublistView(hueco, lleno, lleno + n), n);
        if (sumando) {
          for (var i = 0; i < n;) {
            final t = sumas.leer(n - i);
            for (var j = 0; j < t.length; j++) {
              // Al guardar en un Uint8List se queda el byte bajo.
              hueco[lleno + i + j] += t[j];
            }
            i += t.length;
          }
        }
        pos += n;
        faltan -= n;
        lleno += n;
        if (lleno == _trozo) vaciar();
      }
      for (var faltan = paso.nuevo; faltan > 0;) {
        final t = nuevos.leer(min(faltan, _trozo - lleno));
        hueco.setAll(lleno, t);
        lleno += t.length;
        faltan -= t.length;
        if (lleno == _trozo) vaciar();
      }
    }
    vaciar();
    s.flushSync();
    cuenta.close();
    if (Huella(hecho, '$resumen') != c.resultado) {
      throw const ParcheFallido(FalloParche.danado, 'no sale lo publicado');
    }
    bien = true;
  } on FileSystemException catch (e) {
    // ENOSPC y EDQUOT.
    final lleno = e.osError?.errorCode == 28 || e.osError?.errorCode == 122;
    throw ParcheFallido(
      lleno ? FalloParche.sinEspacio : FalloParche.danado,
      e.message,
    );
  } finally {
    salida?.closeSync();
    for (final a in abiertos) {
      a.closeSync();
    }
    if (bien) {
      parcial.renameSync(destino);
    } else {
      try {
        if (parcial.existsSync()) parcial.deleteSync();
      } on FileSystemException {
        // Lo que importa es por qué falló; el resto lo borra la próxima limpieza.
      }
    }
  }
}

/// SHA-256 de un archivo, por trozos.
String resumirArchivo(String ruta) {
  Digest? d;
  final cuenta = sha256.startChunkedConversion(
    ChunkedConversionSink<Digest>.withCallback((r) => d = r.single),
  );
  final a = File(ruta).openSync();
  try {
    final hueco = Uint8List(_trozo);
    for (var n = 0; (n = a.readIntoSync(hueco)) > 0;) {
      cuenta.add(Uint8List.sublistView(hueco, 0, n));
    }
  } finally {
    a.closeSync();
  }
  cuenta.close();
  return '$d';
}
