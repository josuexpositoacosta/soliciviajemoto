import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:soliciviajemoto/features/actualizar/parche.dart';

import 'sufijos.dart';

/// Un trozo de un APK: un archivo de dentro tal como está (comprimido o no), o lo que hay entre dos.
class Trozo {
  const new(this.nombre, this.inicio, this.largo);

  final String nombre;
  final int inicio;
  final int largo;
}

/// Un archivo del que se leen trozos sin cargarlo entero: con el mapa son 183 MB.
class Archivo {
  new(this.ruta) : _a = File(ruta).openSync() {
    largo = _a.lengthSync();
  }

  final String ruta;
  final RandomAccessFile _a;
  late final int largo;

  Uint8List leer(int desde, int cuantos) {
    _a.setPositionSync(desde);
    final b = _a.readSync(cuantos);
    if (b.length != cuantos) throw FormatException('$ruta acaba antes');
    return b;
  }

  String resumen(Trozo t) {
    Digest? d;
    final c = sha256.startChunkedConversion(
      ChunkedConversionSink<Digest>.withCallback((r) => d = r.single),
    );
    for (var p = 0; p < t.largo; p += 1 << 20) {
      c.add(leer(t.inicio + p, min(1 << 20, t.largo - p)));
    }
    c.close();
    return '${t.largo}:$d';
  }

  void cerrar() => _a.closeSync();
}

/// Parte un APK en trozos seguidos que lo cubren entero, por orden.
List<Trozo> partirApk(Archivo a) {
  final cola = a.leer(max(0, a.largo - 65557), min(a.largo, 65557));
  final d = ByteData.sublistView(cola);
  var fin = cola.length - 22;
  while (fin >= 0 && d.getUint32(fin, Endian.little) != 0x06054b50) {
    fin--;
  }
  if (fin < 0) throw FormatException('${a.ruta} no es un APK');
  final cuantos = d.getUint16(fin + 10, Endian.little);
  final indice = d.getUint32(fin + 16, Endian.little);
  final dir = a.leer(indice, d.getUint32(fin + 12, Endian.little));
  final v = ByteData.sublistView(dir);
  final dentro = <Trozo>[];
  for (var i = 0, p = 0; i < cuantos; i++) {
    int corto(int donde) => v.getUint16(p + donde, Endian.little);
    final cabecera = v.getUint32(p + 42, Endian.little);
    final nombre = String.fromCharCodes(dir, p + 46, p + 46 + corto(28));
    final local = ByteData.sublistView(a.leer(cabecera, 30));
    dentro.add(
      Trozo(
        nombre,
        cabecera +
            30 +
            local.getUint16(26, Endian.little) +
            local.getUint16(28, Endian.little),
        v.getUint32(p + 20, Endian.little),
      ),
    );
    p += 46 + corto(28) + corto(30) + corto(32);
  }
  dentro.sort((x, y) => x.inicio.compareTo(y.inicio));
  final todos = <Trozo>[];
  var p = 0;
  void hueco(String nombre, int hasta) {
    if (hasta > p) todos.add(Trozo('$nombre#', p, hasta - p));
    p = hasta;
  }

  for (final t in dentro) {
    hueco(t.nombre, t.inicio);
    todos.add(t);
    p = t.inicio + t.largo;
  }
  // La firma (bloque v2/v3) va justo antes del índice.
  hueco('firma', indice);
  hueco('indice', a.largo);
  return todos;
}

/// Junta los pasos y lo que llevan dentro.
class _Escritor {
  final pasos = <Paso>[];
  final sumas = BytesBuilder();
  final nuevos = BytesBuilder();
  int _pos = 0;

  void poner({int en = 0, int copia = 0, int suma = 0, int nuevo = 0}) {
    if (copia + suma + nuevo == 0) return;
    final hayBase = copia + suma > 0;
    final salto = hayBase ? en - _pos : 0;
    if (hayBase) _pos = en + copia + suma;
    final antes = pasos.lastOrNull;
    // Seguido del anterior: se alarga en vez de empezar otro.
    if (antes != null && salto == 0 && antes.nuevo == 0) {
      if (suma == 0 && (copia == 0 || antes.suma == 0)) {
        pasos.last = Paso(
          salto: antes.salto,
          copia: antes.copia + copia,
          suma: antes.suma,
          nuevo: nuevo,
        );
        return;
      }
    }
    pasos.add(Paso(salto: salto, copia: copia, suma: suma, nuevo: nuevo));
  }
}

/// Desde cuántos bytes iguales seguidos merece la pena copiarlos aparte, sin pasar por las sumas.
const int _igualesSeguidos = 256;

/// Diferencias de [nuevo] con [viejo], que en la base empieza en [en]. Es la búsqueda de bsdiff (Colin Percival): alinea
/// trozos parecidos aunque cambien direcciones sueltas, que es lo que le pasa al código al recompilarlo.
void _diferencias(_Escritor e, Uint8List viejo, Uint8List nuevo, int en) {
  final sa = ordenarSufijos(viejo);

  /// Un tramo parecido: lo igual se copia; lo demás se guarda como resta.
  void parecido(int posNuevo, int posViejo, int largo, int extra) {
    var i = 0;
    var desde = 0;
    void restar(int hasta) {
      if (hasta > desde) {
        final resta = Uint8List(hasta - desde);
        for (var k = desde; k < hasta; k++) {
          resta[k - desde] = nuevo[posNuevo + k] - viejo[posViejo + k];
        }
        e.sumas.add(resta);
        e.poner(en: en + posViejo + desde, suma: hasta - desde);
      }
    }

    while (i < largo) {
      var j = i;
      while (j < largo && nuevo[posNuevo + j] == viejo[posViejo + j]) {
        j++;
      }
      if (j - i >= _igualesSeguidos) {
        restar(i);
        e.poner(en: en + posViejo + i, copia: j - i);
        desde = j;
      }
      i = j + 1;
    }
    restar(largo);
    if (extra > 0) {
      e.nuevos.add(
        Uint8List.sublistView(
          nuevo,
          posNuevo + largo,
          posNuevo + largo + extra,
        ),
      );
      e.poner(nuevo: extra);
    }
  }

  var scan = 0;
  var largo = 0;
  var pos = 0;
  var ultScan = 0;
  var ultPos = 0;
  var ultSalto = 0;
  while (scan < nuevo.length) {
    var igualesAntes = 0;
    var mira = scan += largo;
    for (; scan < nuevo.length; scan++) {
      final r = buscarSufijo(sa, viejo, nuevo, scan);
      pos = r.pos;
      largo = r.largo;
      for (; mira < scan + largo; mira++) {
        if (mira + ultSalto < viejo.length &&
            mira + ultSalto >= 0 &&
            viejo[mira + ultSalto] == nuevo[mira]) {
          igualesAntes++;
        }
      }
      if (largo == igualesAntes && largo != 0 || largo > igualesAntes + 8) {
        break;
      }
      if (scan + ultSalto < viejo.length &&
          scan + ultSalto >= 0 &&
          viejo[scan + ultSalto] == nuevo[scan]) {
        igualesAntes--;
      }
    }
    if (largo == igualesAntes && scan != nuevo.length) continue;

    // Cuánto se alarga hacia delante lo anterior.
    var s = 0;
    var mejor = 0;
    var delante = 0;
    for (var i = 0; ultScan + i < scan && ultPos + i < viejo.length;) {
      if (viejo[ultPos + i] == nuevo[ultScan + i]) s++;
      i++;
      if (s * 2 - i > mejor * 2 - delante) {
        mejor = s;
        delante = i;
      }
    }
    // Y hacia atrás lo que se acaba de encontrar.
    var detras = 0;
    if (scan < nuevo.length) {
      s = 0;
      mejor = 0;
      for (var i = 1; scan >= ultScan + i && pos >= i; i++) {
        if (viejo[pos - i] == nuevo[scan - i]) s++;
        if (s * 2 - i > mejor * 2 - detras) {
          mejor = s;
          detras = i;
        }
      }
    }
    // Si se pisan, el corte que deje más iguales.
    if (ultScan + delante > scan - detras) {
      final pisan = ultScan + delante - (scan - detras);
      s = 0;
      mejor = 0;
      var corte = 0;
      for (var i = 0; i < pisan; i++) {
        if (nuevo[ultScan + delante - pisan + i] ==
            viejo[ultPos + delante - pisan + i]) {
          s++;
        }
        if (nuevo[scan - detras + i] == viejo[pos - detras + i]) s--;
        if (s > mejor) {
          mejor = s;
          corte = i + 1;
        }
      }
      delante += corte - pisan;
      detras -= corte;
    }
    parecido(ultScan, ultPos, delante, scan - detras - (ultScan + delante));
    ultScan = scan - detras;
    ultPos = pos - detras;
    ultSalto = pos - scan;
  }
}

Uint8List _comprimir(Uint8List datos) => Uint8List.fromList(
  ZLibCodec(raw: true, level: 9, memLevel: 9).encode(datos),
);

/// Crea en [salida] el parche que arma [nuevo] partiendo de [bases]: ninguna, un APK, o un APK y su mapa guardado. Con lo
/// mismo de entrada sale siempre el mismo parche.
Huella crearParche({
  required String nuevo,
  required String salida,
  List<String> bases = const [],
}) {
  final n = Archivo(nuevo);
  final abiertas = [for (final b in bases) Archivo(b)];
  // Todos los trozos de las bases, con su sitio contando las anteriores.
  final viejos = <({Archivo a, Trozo t, int en})>[];
  var antes = 0;
  for (final (i, a) in abiertas.indexed) {
    final trozos = i == 0 ? partirApk(a) : [Trozo('mapa', 0, a.largo)];
    for (final t in trozos) {
      viejos.add((a: a, t: t, en: antes + t.inicio));
    }
    antes += a.largo;
  }
  final porNombre = {for (final v in viejos) v.t.nombre: v};
  final tamanos = {for (final v in viejos) v.t.largo};
  final porResumen = <String, ({Archivo a, Trozo t, int en})>{};
  final trozosNuevos = partirApk(n);
  final interesan = {for (final t in trozosNuevos) t.largo}..retainAll(tamanos);
  for (final v in viejos) {
    // Solo hace falta el resumen de lo que mide como algo nuevo.
    if (interesan.contains(v.t.largo)) porResumen[v.a.resumen(v.t)] = v;
  }

  final e = _Escritor();
  for (final t in trozosNuevos) {
    final igual = interesan.contains(t.largo) ? porResumen[n.resumen(t)] : null;
    final parecido = porNombre[t.nombre];
    if (igual != null) {
      e.poner(en: igual.en, copia: t.largo);
    } else if (parecido != null && parecido.t.largo > 0 && t.largo > 0) {
      _diferencias(
        e,
        parecido.a.leer(parecido.t.inicio, parecido.t.largo),
        n.leer(t.inicio, t.largo),
        parecido.en,
      );
    } else {
      e.nuevos.add(n.leer(t.inicio, t.largo));
      e.poner(nuevo: t.largo);
    }
  }

  final pasos = escribirPasos(e.pasos);
  final partes = [
    pasos,
    e.sumas.takeBytes(),
    e.nuevos.takeBytes(),
  ].map(_comprimir).toList();
  final cabecera = CabeceraParche(
    bases: [for (final a in abiertas) Huella(a.largo, resumirArchivo(a.ruta))],
    resultado: Huella(n.largo, resumirArchivo(nuevo)),
    pasos: partes[0].length,
    pasosAbiertos: pasos.length,
    sumas: partes[1].length,
    nuevos: partes[2].length,
  );
  if (pasos.length > CabeceraParche.maximoPasos) {
    throw const FormatException('Demasiados pasos: la app no lo aceptaría');
  }
  final f = File(salida).openSync(mode: FileMode.write);
  [cabecera.aBytes(), ...partes].forEach(f.writeFromSync);
  f.closeSync();
  n.cerrar();
  for (final a in abiertas) {
    a.cerrar();
  }
  return Huella(cabecera.total, resumirArchivo(salida));
}
