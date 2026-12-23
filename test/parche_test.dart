import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soliciviajemoto/features/actualizar/parche.dart';

import '../tool/publicar/crear_parche.dart';
import '../tool/publicar/sufijos.dart';

/// Un ZIP sin comprimir, con hueco para alinear y un «bloque de firma» antes del índice, como una APK.
Uint8List apk(Map<String, List<int>> dentro, {List<int> firma = const []}) {
  final b = BytesBuilder();
  final indice = BytesBuilder();
  Uint8List cabecera(int largo, Map<int, (int, int)> campos) {
    final d = ByteData(largo);
    campos.forEach(
      (donde, v) => v.$1 == 2
          ? d.setUint16(donde, v.$2, Endian.little)
          : d.setUint32(donde, v.$2, Endian.little),
    );
    return d.buffer.asUint8List();
  }

  dentro.forEach((nombre, datos) {
    final n = utf8.encode(nombre);
    final inicio = b.length;
    final relleno = -(inicio + 30 + n.length) & 63;
    b
      ..add(
        cabecera(30, {
          0: (4, 0x04034b50),
          18: (4, datos.length),
          22: (4, datos.length),
          26: (2, n.length),
          28: (2, relleno),
        }),
      )
      ..add(n)
      ..add(Uint8List(relleno))
      ..add(datos);
    indice
      ..add(
        cabecera(46, {
          0: (4, 0x02014b50),
          20: (4, datos.length),
          24: (4, datos.length),
          28: (2, n.length),
          42: (4, inicio),
        }),
      )
      ..add(n);
  });
  b.add(firma);
  final donde = b.length;
  final cuanto = indice.length;
  b
    ..add(indice.takeBytes())
    ..add(
      cabecera(22, {
        0: (4, 0x06054b50),
        8: (2, dentro.length),
        10: (2, dentro.length),
        12: (4, cuanto),
        16: (4, donde),
      }),
    );
  return b.takeBytes();
}

Uint8List alAzar(int semilla, int largo) {
  final r = Random(semilla);
  return Uint8List.fromList([for (var i = 0; i < largo; i++) r.nextInt(256)]);
}

void main() {
  late Directory carpeta;
  setUp(() => carpeta = Directory.systemTemp.createTempSync('parche'));
  tearDown(() => carpeta.deleteSync(recursive: true));

  String ruta(String nombre) => '${carpeta.path}/$nombre';
  String poner(String nombre, List<int> datos) {
    File(ruta(nombre)).writeAsBytesSync(datos);
    return ruta(nombre);
  }

  Matcher falla(FalloParche f) =>
      throwsA(isA<ParcheFallido>().having((e) => e.fallo, 'fallo', f));

  final codigo = alAzar(1, 150000);
  // Como al recompilar: algo metido en medio y direcciones sueltas que cambian de ahí en adelante.
  final recompilado = [
    ...codigo.sublist(0, 40000),
    ...alAzar(2, 700),
    for (var i = 40000; i < codigo.length; i++)
      i % 97 == 0 ? (codigo[i] + 3) & 255 : codigo[i],
  ];
  final mapa = alAzar(3, 300000);
  final comunes = {
    'res/icono.png': alAzar(4, 5000),
    'assets/letra.ttf': alAzar(5, 60000),
    'assets/vacio': <int>[],
  };
  final vieja = apk({
    'lib/libapp.so': codigo,
    ...comunes,
    'assets/se-va': alAzar(6, 900),
  }, firma: alAzar(7, 600));
  final viejaConMapa = apk({
    'lib/libapp.so': codigo,
    ...comunes,
    'mapa/cuba.pmtiles': mapa,
  }, firma: alAzar(8, 600));
  final dentroNueva = {
    'classes.dex': alAzar(9, 3000),
    'lib/libapp.so': recompilado,
    ...comunes,
  };
  final nueva = apk(dentroNueva, firma: alAzar(10, 600));
  final nuevaConMapa = apk({
    ...dentroNueva,
    'mapa/cuba.pmtiles': mapa,
  }, firma: alAzar(11, 600));

  /// Hace el parche, lo aplica y devuelve cuánto pesa.
  int idaYVuelta(List<int> aDonde, List<List<int>> desde) {
    final bases = [for (final (i, b) in desde.indexed) poner('base$i', b)];
    final n = poner('nueva', aDonde);
    final h = crearParche(nuevo: n, salida: ruta('p'), bases: bases);
    aplicarParche(parche: ruta('p'), bases: bases, destino: ruta('sale'));
    expect(File(ruta('sale')).readAsBytesSync(), aDonde);
    expect(File(ruta('sale.parcial')).existsSync(), isFalse);
    expect(h, Huella(File(ruta('p')).lengthSync(), resumirArchivo(ruta('p'))));
    return h.tamano;
  }

  group('sale igual byte a byte y pesa lo que cambió', () {
    test('entre dos sin mapa', () {
      expect(idaYVuelta(nueva, [vieja]), lessThan(12000));
    });

    test('de una con mapa a otra sin él', () {
      expect(idaYVuelta(nueva, [viejaConMapa]), lessThan(12000));
    });

    test('con el mapa, desde la que no lo lleva y el guardado', () {
      expect(idaYVuelta(nuevaConMapa, [nueva, mapa]), lessThan(2500));
    });

    test('entera, sin partir de nada', () {
      expect(idaYVuelta(nueva, []), lessThan(nueva.length + 500));
    });

    test('la misma', () {
      expect(idaYVuelta(vieja, [vieja]), lessThan(300));
    });
  });

  test('con lo mismo de entrada sale el mismo parche', () {
    final b = poner('b', vieja);
    final n = poner('n', nueva);
    final uno = crearParche(nuevo: n, salida: ruta('p1'), bases: [b]);
    expect(crearParche(nuevo: n, salida: ruta('p2'), bases: [b]), uno);
  });

  group('algo no cuadra: se rechaza y no quedan restos', () {
    late String base;
    late Uint8List bueno;
    setUp(() {
      base = poner('base', vieja);
      crearParche(nuevo: poner('n', nueva), salida: ruta('p'), bases: [base]);
      bueno = File(ruta('p')).readAsBytesSync();
    });

    void aplicar({List<String>? bases, Huella? esperado}) => aplicarParche(
      parche: ruta('p'),
      bases: bases ?? [base],
      destino: ruta('sale'),
      esperado: esperado,
    );
    void sinRestos() => expect(
      carpeta.listSync().where((f) => f.path.contains('sale')),
      isEmpty,
    );

    test('parche estropeado en cualquier sitio', () {
      for (var i = 0; i < bueno.length; i += bueno.length ~/ 60) {
        poner('p', [...bueno]..[i] ^= 0x15);
        expect(aplicar, throwsA(isA<ParcheFallido>()), reason: 'byte $i');
        sinRestos();
      }
    });

    test('parche cortado o con algo de más', () {
      for (final largo in [0, 5, 60, bueno.length ~/ 2, bueno.length - 1]) {
        poner('p', bueno.sublist(0, largo));
        expect(aplicar, falla(FalloParche.danado), reason: '$largo');
      }
      poner('p', [...bueno, 0]);
      expect(aplicar, falla(FalloParche.danado));
      sinRestos();
    });

    test('otra base: por el tamaño o por el contenido', () {
      expect(
        () => aplicar(bases: [poner('otra', viejaConMapa)]),
        falla(FalloParche.otraBase),
      );
      expect(() => aplicar(bases: []), falla(FalloParche.otraBase));
      // Mide lo mismo: lo descubre el resumen final.
      final parecida = [...vieja]..[50000] ^= 1;
      expect(
        () => aplicar(bases: [poner('otra', parecida)]),
        falla(FalloParche.danado),
      );
      sinRestos();
    });

    test('es para otra versión', () {
      expect(
        () => aplicar(esperado: Huella(nueva.length, '0' * 64)),
        falla(FalloParche.danado),
      );
    });

    test('sin espacio', () {
      // Todo lo que se escribe ahí falla como con el teléfono lleno.
      Link(ruta('sale.parcial')).createSync('/dev/full');
      expect(aplicar, falla(FalloParche.sinEspacio));
      sinRestos();
    }, skip: !File('/dev/full').existsSync());

    test('pasos que se salen de la base o de lo anunciado', () {
      Uint8List comprimir(List<int> d) =>
          Uint8List.fromList(ZLibCodec(raw: true).encode(d));
      void con(List<Paso> pasos, {int? abiertos}) {
        final datos = escribirPasos(pasos);
        final partes = [datos, <int>[], <int>[]].map(comprimir).toList();
        poner('p', [
          ...CabeceraParche(
            bases: [Huella(vieja.length, '${sha256.convert(vieja)}')],
            resultado: Huella(1000, '0' * 64),
            pasos: partes[0].length,
            pasosAbiertos: abiertos ?? datos.length,
            sumas: partes[1].length,
            nuevos: partes[2].length,
          ).aBytes(),
          for (final p in partes) ...p,
        ]);
        expect(aplicar, falla(FalloParche.danado));
        sinRestos();
      }

      Paso paso({int salto = 0, int copia = 0, int nuevo = 0}) =>
          Paso(salto: salto, copia: copia, suma: 0, nuevo: nuevo);
      con([paso(salto: -5, copia: 10)]);
      con([paso(salto: vieja.length, copia: 10)]);
      con([paso(copia: 1001)]);
      con([paso(nuevo: 1000)]);
      con([paso(copia: 10)], abiertos: CabeceraParche.maximoPasos + 1);
      con([paso(copia: 10)], abiertos: 5000);
    });
  });

  test('los sufijos salen en orden, también con muchas repeticiones', () {
    for (var semilla = 0; semilla < 30; semilla++) {
      final r = Random(semilla);
      final s = Uint8List.fromList([
        for (var i = 0; i < 1 + r.nextInt(300); i++)
          r.nextInt(semilla.isEven ? 3 : 256),
      ]);
      int comparar(int a, int b) {
        while (a < s.length && b < s.length) {
          if (s[a] != s[b]) return s[a] - s[b];
          a++;
          b++;
        }
        return b - a;
      }

      expect(
        ordenarSufijos(s),
        [for (var i = 0; i < s.length; i++) i]..sort(comparar),
      );
    }
  });
}
