import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/features/lugares/buscador_indice.dart';
import 'package:soliciviajemoto/features/lugares/indice_lugares.dart';
import 'package:soliciviajemoto/features/lugares/lugar.dart';
import 'package:soliciviajemoto/features/lugares/texto_lugares.dart';
import 'package:soliciviajemoto/features/ubicacion/geocodificador_cuba.dart';

import 'falsos.dart';
import 'referencia_lugares.dart';

final _archivo = File(BuscadorIndice.archivo);

BuscadorIndice _buscador() => BuscadorIndice(
  leer: () async => ByteData.sublistView(_archivo.readAsBytesSync()),
);

const _parqueCespedes = LatLng(20.0215, -75.8295);

/// L1 · El índice de lugares de verdad, el que va en la app.
void main() {
  late final IndiceLugares indice;

  setUpAll(() {
    indice = IndiceLugares(
      Uint8List.fromList(gzip.decode(_archivo.readAsBytesSync())),
    );
  });

  List<Hallazgo> busca(String texto, {int max = 8}) =>
      indice.buscar(texto, lat: santiago.lat, lon: santiago.lon, max: max);

  group('Archivo', () {
    test('pesa menos de 1 MB y trae casi todo', () {
      expect(_archivo.lengthSync(), lessThan(1000 * 1000));
      expect(indice.total, greaterThan(90000));
    });

    test('es del mismo mapa que va en la app', () {
      final guion = File('tool/mapa/generar.sh').readAsStringSync();
      expect(
        guion,
        contains('FECHA=${indice.fecha}'),
        reason: 'Cambió el mapa: repite tool/mapa/lugares.mjs',
      );
    });

    test('estropeado o cortado, lo dice', () {
      expect(() => IndiceLugares(Uint8List(100)), throwsFormatException);
      final entero = gzip.decode(_archivo.readAsBytesSync());
      expect(
        () => IndiceLugares(Uint8List.fromList(entero.sublist(0, 500000))),
        throwsFormatException,
      );
    });
  });

  group('Cómo suena', () {
    for (final (mal, bien) in const [
      ('ospital provinsial', 'Hospital Provincial'),
      ('garson', 'Garzón'),
      ('eredia', 'Heredia'),
      ('cuva', 'Cuba'),
      ('kalle', 'Calle'),
      ('jeneral', 'General'),
      ('fereiro', 'Ferreiro'),
      ('sueno', 'SUEÑO'),
      ('inbierno', 'invierno'),
      ('ave 4ta', 'Avenida 4'),
      ('tercera', '3ra'),
      ('coche', 'cóche'),
    ]) {
      test('«$mal» = «$bien»', () => expect(comoSuena(mal), comoSuena(bien)));
    }

    test('lo que suena distinto sigue distinto', () {
      expect(comoSuena('coche'), isNot(comoSuena('coke')));
      expect(comoSuena('C'), isNot(comoSuena('K')));
      expect(comoSuena('23'), isNot(comoSuena('230')));
    });

    test('solo signos no es nada', () {
      expect(comoSuena(' ¿?… '), isEmpty);
    });

    test('faltas entre dos palabras', () {
      expect(diferencias('lola', 'lora', 1), 1);
      expect(diferencias('garosn', 'garson', 2), 1);
      expect(diferencias('abc', 'xyz', 1), 2);
      expect(diferencias('ospit', 'hospital', 1, principio: true), 1);
    });
  });

  group('Buscar', () {
    for (final (desde, lista, donde) in [
      (santiago, desdeSantiago, 'Santiago'),
      (laHabana, desdeLaHabana, 'La Habana'),
    ]) {
      for (final q in lista) {
        test('«${q.busca}» desde $donde', () {
          final r = indice.buscar(q.busca, lat: desde.lat, lon: desde.lon);
          expect(r.take(q.puesto).map((l) => l.nombre), contains(q.da));
        });
      }
    }

    for (final (texto, tipo) in const [
      ('hospital', TipoLugar.hospital),
      ('ospitales', TipoLugar.hospital),
      ('farmasia', TipoLugar.farmacia),
      ('gasolinera', TipoLugar.gasolinera),
      ('parada', TipoLugar.parada),
      ('la guagua', TipoLugar.parada),
      ('policlinico', TipoLugar.policlinico),
    ]) {
      test('«$texto» da los más próximos de ese tipo', () {
        final r = busca(texto);
        expect(r, hasLength(8));
        expect(r.map((l) => l.tipo).toSet(), {tipo});
        final metros = [for (final l in r) l.metros!];
        expect(metros, [...metros]..sort());
        expect(metros.first, lessThan(3000));
      });
    }

    test('lo muy parecido y cercano gana a lo exacto y lejano', () {
      final r = busca('garson');
      expect(r.first.metros, lessThan(3000));
    });

    test('se puede decir dónde: «hospital bayamo»', () {
      final r = busca('hospital bayamo').first;
      expect((r.tipo, r.ciudad), (TipoLugar.hospital, 'Bayamo'));
    });

    test('la terminal de una ciudad, antes que lo que se llama como ella', () {
      const terminal = 'Terminal de Ómnibus Intermunicipal. Villa Clara';
      for (final q in ['terminal santa clara', 'terminal de santa clara']) {
        for (final r in [indice.buscar(q), busca(q)]) {
          expect(r.first.nombre, startsWith('Terminal'));
          expect(r.first.ciudad, 'Santa Clara');
          expect(r.take(2).map((l) => l.nombre), contains(terminal));
        }
      }
      expect(
        indice.buscar('iglesia santa clara').take(2).map((l) => l.nombre),
        contains('Iglesia de Santa Clara'),
      );
      expect(indice.buscar('calle santa clara').first.nombre, 'Santa Clara');
    });

    test('el mismo sitio no sale dos veces', () {
      final r = busca('ferreiro');
      final paradas = r.where((l) => l.nombre == 'Ferreiro');
      expect(paradas.length, lessThan(2));
    });

    test('sin resultados', () {
      for (final t in ['', '   ', '¿?', 'xkwjrtp', 'bnmtrq']) {
        expect(busca(t), isEmpty, reason: '«$t»');
      }
    });

    test('sin saber dónde se está también encuentra', () {
      expect(indice.buscar('santa clara').first.nombre, 'Santa Clara');
      expect(indice.buscar('hospital'), isNotEmpty);
    });

    test('respeta el máximo y aguanta textos larguísimos', () {
      expect(busca('calle', max: 3), hasLength(3));
      busca('hospital provincial ' * 40);
    });
  });

  group('Más cercano', () {
    test('la calle de un punto', () {
      final l = indice.masCercano(22.4129, -83.6885, soloCalles: true);
      expect(l?.tipo, TipoLugar.calle);
      expect(l?.metros, lessThan(150));
    });

    test('un sitio, si se está en él', () {
      final parque = busca('plaza de marte').first;
      final l = indice.masCercano(parque.lat, parque.lon);
      expect(l?.metros, lessThan(30));
    });

    test('en una calle larga vale cualquier punto, no solo su mitad', () {
      final calle = busca('avenida de los libertadores').first;
      expect(calle.tipo, TipoLugar.calle);
      final l = indice.masCercano(calle.lat, calle.lon, soloCalles: true);
      expect(l?.metros, lessThan(20));
    });

    test('en el mar no hay nada', () {
      expect(indice.masCercano(24.2, -80), isNull);
      expect(indice.zonaDe(24.5, -80), isNull);
    });
  });

  group('En otro hilo', () {
    test('busca, dice la calle y dónde cae', () async {
      final b = _buscador();
      addTearDown(b.cerrar);
      final (varios, aqui, donde) = await (
        b.buscar('ospital provinsial', cerca: _parqueCespedes),
        b.masCercano(_parqueCespedes),
        b.situacion(_parqueCespedes),
      ).wait;
      expect(varios.first.nombre, 'Hospital Provincial Saturnino Lora');
      expect(varios.first.zona, 'Sueño');
      expect(aqui, isNotNull);
      expect(donde?.ciudad, 'Santiago de Cuba');
      expect(donde?.dentro, isTrue);
      expect(donde?.calle, isNotNull);
    });

    test('lejos, la zona lleva también la ciudad', () async {
      final b = _buscador();
      addTearDown(b.cerrar);
      final r = await b.buscar('hospital bayamo', cerca: _parqueCespedes);
      expect(r.first.zona, endsWith('Bayamo'));
    });

    test('el archivo se lee una vez, aunque se pregunte a la vez', () async {
      var lecturas = 0;
      final b = BuscadorIndice(
        leer: () async {
          lecturas++;
          return ByteData.sublistView(_archivo.readAsBytesSync());
        },
      );
      addTearDown(b.cerrar);
      expect(lecturas, 0);
      await Future.wait([b.buscar('trocha'), b.buscar('garzon')]);
      expect(lecturas, 1);
    });

    test('sin índice no encuentra nada, pero no falla', () async {
      final b = BuscadorIndice(leer: () async => ByteData(10));
      addTearDown(b.cerrar);
      expect(await b.buscar('garzon'), isEmpty);
      expect(await b.masCercano(_parqueCespedes), isNull);
    });
  });

  test('un lugar escrito a mano no tiene punto', () {
    const l = LugarEscrito('Casa de mi tía');
    expect(l.puntoConocido, isNull);
    expect(() => l.punto, throwsUnsupportedError);
  });

  group('Ciudad y calle (M3)', () {
    Situacion sitio(
      String ciudad, {
      bool dentro = true,
      int importancia = 9,
      String? zona,
      String? calle,
    }) => Situacion(
      ciudad: ciudad,
      zona: zona ?? ciudad,
      dentro: dentro,
      importancia: importancia,
      calle: calle,
    );

    test('sin red, dentro de una ciudad comprobada', () {
      final l = lugarSinRed(
        sitio('Santa Clara', zona: 'Virginia', calle: 'Maceo'),
      );
      expect((l?.ciudad, l?.direccion), ('Santa Clara', 'Maceo, Virginia'));
      expect(lugarSinRed(sitio('Santa Clara'))?.direccion, 'Santa Clara');
    });

    test('da el nombre que hay en la base, no el del mapa', () {
      String? ciudad(String c) => lugarSinRed(sitio(c))?.ciudad;
      expect(ciudad('Santiago de Cuba'), 'Santiago de Cuba');
      expect(ciudad('Pinar del Río'), 'Ciudad de Pinar del Río');
      expect(ciudad('Varadero'), 'Cárdenas');
    });

    test('si puede llamarse de otra manera, no dice nada', () {
      expect(lugarSinRed(null), isNull);
      expect(lugarSinRed(sitio('Charco Redondo', importancia: 2)), isNull);
      // Un caserío que se llama como un pueblo de la lista.
      expect(lugarSinRed(sitio('Esperanza', importancia: 2)), isNull);
      expect(lugarSinRed(sitio('Santa Clara', dentro: false)), isNull);
    });

    test('manda Nominatim; el índice solo cuando no contesta', () async {
      final red = GeoFalso();
      var preguntas = 0;
      final geo = GeocodificadorCuba(red, (_) async {
        preguntas++;
        return sitio('Santiago de Cuba', calle: 'Heredia');
      });
      expect((await geo.inverso(_parqueCespedes))?.ciudad, 'Santa Clara');
      expect(preguntas, 0);
      red.sinRed = true;
      final l = await geo.inverso(_parqueCespedes);
      expect((l?.ciudad, l?.direccion), ('Santiago de Cuba', 'Heredia'));
    });

    test('sin red y sin seguridad, el fallo es el de la red', () {
      final geo = GeocodificadorCuba(
        GeoFalso()..sinRed = true,
        (_) async => null,
      );
      expect(
        geo.inverso(_parqueCespedes),
        throwsA(isA<http.ClientException>()),
      );
    });

    test('el índice real cae dentro de las ciudades de la lista', () {
      for (final (lat, lon, ciudad) in const [
        (20.0215, -75.8295, 'Santiago de Cuba'),
        (22.4069, -79.9649, 'Santa Clara'),
        (23.137, -82.382, 'La Habana'),
        (20.8872, -76.2631, 'Holguín'),
      ]) {
        final z = indice.zonaDe(lat, lon);
        expect((z?.ciudad, z?.dentro), (ciudad, true));
        expect(ciudadesComprobadas[z?.ciudad], ciudad);
      }
    });
  });
}
