import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/features/lugares/buscador_indice.dart';
import 'package:soliciviajemoto/features/lugares/indice_lugares.dart';
import 'package:soliciviajemoto/features/lugares/lugar.dart';
import 'package:soliciviajemoto/features/lugares/municipios.dart';
import 'package:soliciviajemoto/features/lugares/texto_lugares.dart';
import 'package:soliciviajemoto/features/ubicacion/geocodificador_cuba.dart';

import 'falsos.dart';
import 'referencia_lugares.dart';

final _archivo = File(BuscadorIndice.archivo);
final _limites = File(BuscadorIndice.archivoMunicipios);

Uint8List _abre(File archivo) =>
    Uint8List.fromList(gzip.decode(archivo.readAsBytesSync()));

BuscadorIndice _buscador() => BuscadorIndice(
  leer: () async => ByteData.sublistView(_archivo.readAsBytesSync()),
  leerMunicipios: () async => ByteData.sublistView(_limites.readAsBytesSync()),
);

/// El orden en que salen los grupos; lo que no es de ninguno no cuenta.
int? _puesto(GrupoLugar? g) => switch (g) {
  null => null,
  GrupoLugar.tuMunicipio || GrupoLugar.muyCerca => 0,
  GrupoLugar.tuProvincia => 1,
  GrupoLugar.resto => 2,
  GrupoLugar.parecidos => 3,
};

const _parqueCespedes = LatLng(20.0215, -75.8295);

/// L1 · El índice de lugares de verdad, el que va en la app.
void main() {
  late final IndiceLugares indice;

  late final Municipios limites;

  setUpAll(() {
    limites = Municipios(_abre(_limites));
    indice = IndiceLugares(_abre(_archivo), municipios: limites);
  });

  List<Hallazgo> busca(String texto, {int max = 8}) =>
      indice.buscar(texto, lat: santiago.lat, lon: santiago.lon, max: max);

  group('Archivo', () {
    test('pesa alrededor de 1 MB y trae casi todo', () {
      // Con el municipio de cada lugar son 6 KB más.
      expect(_archivo.lengthSync(), lessThan(1050 * 1000));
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

    for (final q in const ['parque cespedes', 'parke sespedes']) {
      test('«$q»: los que se llaman así, antes que un parque de Céspedes', () {
        // El parque Infantil del municipio Céspedes, a más de 300 km, salía el segundo.
        final r = busca(q);
        expect(r.take(4).map((l) => l.nombre).toSet(), {'Parque Céspedes'});
        expect(r.first.grupo, GrupoLugar.tuMunicipio);
      });
    }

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

  group('Municipios', () {
    test('están los 168 y las 16 provincias, en menos de 150 KB', () {
      expect(limites.municipios, hasLength(168));
      expect(limites.provincias, hasLength(16));
      expect(_limites.lengthSync(), lessThan(150 * 1000));
    });

    for (final (lat, lon, municipio, provincia) in const [
      (22.4175, -83.6981, 'Pinar del Río', 'Pinar del Río'),
      (22.8136, -82.7619, 'Artemisa', 'Artemisa'),
      (23.137, -82.352, 'La Habana Vieja', 'La Habana'),
      (22.961, -82.151, 'San José de las Lajas', 'Mayabeque'),
      (23.0411, -81.5775, 'Matanzas', 'Matanzas'),
      (23.157, -81.245, 'Cárdenas', 'Matanzas'),
      (22.146, -80.4364, 'Cienfuegos', 'Cienfuegos'),
      (22.4069, -79.9649, 'Santa Clara', 'Villa Clara'),
      (21.929, -79.443, 'Sancti Spíritus', 'Sancti Spíritus'),
      (21.805, -79.983, 'Trinidad', 'Sancti Spíritus'),
      (21.84, -78.76, 'Ciego de Ávila', 'Ciego de Ávila'),
      (21.381, -77.917, 'Camagüey', 'Camagüey'),
      (20.96, -76.954, 'Las Tunas', 'Las Tunas'),
      (20.887, -76.263, 'Holguín', 'Holguín'),
      (20.379, -76.643, 'Bayamo', 'Granma'),
      (20.0215, -75.8295, 'Santiago de Cuba', 'Santiago de Cuba'),
      (20.17, -75.69, 'Songo - La Maya', 'Santiago de Cuba'),
      (20.145, -75.209, 'Guantánamo', 'Guantánamo'),
      (20.347, -74.496, 'Baracoa', 'Guantánamo'),
      (21.885, -82.803, 'Isla de la Juventud', 'Isla de la Juventud'),
    ]) {
      test('$municipio, $provincia', () {
        final m = limites.de(lat, lon)!;
        expect(limites.municipios[m].nombre, municipio);
        expect(limites.provincias[limites.provinciaDe(m)].nombre, provincia);
      });
    }

    test('en el mar, ninguno', () {
      expect(limites.de(24.2, -80), isNull);
      expect(indice.donde(24.5, -80), isNull);
    });

    test('dónde está un punto, sin repetir nombres', () {
      final d = indice.donde(20.0215, -75.8295)!;
      expect(d.municipio, 'Santiago de Cuba');
      expect(d.calle, isNotNull);
      expect(d.partes().where((p) => p == 'Santiago de Cuba'), hasLength(1));
      expect(
        d.partes(ya: 'Calle 4, Santiago de Cuba'),
        isNot(contains(d.ciudad)),
      );
    });
  });

  group('Primero lo tuyo', () {
    void enOrden(List<Hallazgo> r) {
      final puestos = [for (final l in r) ?_puesto(l.grupo)];
      expect(puestos, [...puestos]..sort());
    }

    for (final (donde, lat, lon) in const [
      ('Cienfuegos', 22.146, -80.4364),
      ('Guantánamo', 20.145, -75.209),
    ]) {
      test('el mismo nombre en dos provincias: desde $donde, el suyo', () {
        final r = indice.buscar('parque marti', lat: lat, lon: lon);
        expect(r.first.municipio, donde);
        expect(r.first.grupo, GrupoLugar.tuMunicipio);
        expect(r.where((l) => l.provincia != donde), isNotEmpty);
        enOrden(r);
      });
    }

    test('lo exacto de lejos gana a lo flojo de aquí', () {
      final r = indice.buscar(
        'hospital saturnino lora',
        lat: 22.4069,
        lon: -79.9649,
      );
      expect(r.first.nombre, 'Hospital Provincial Saturnino Lora');
      expect(r.first.grupo, GrupoLugar.resto);
      enOrden(r);
    });

    for (final (texto, tipo, municipio) in const [
      ('hospital bayamo', TipoLugar.hospital, 'Bayamo'),
      ('hospital holguin', TipoLugar.hospital, 'Holguín'),
      ('farmacia palma soriano', TipoLugar.farmacia, 'Palma Soriano'),
      ('parque songo', TipoLugar.parque, 'Songo - La Maya'),
    ]) {
      test('manda lo escrito: «$texto»', () {
        final r = busca(texto).first;
        expect((r.tipo, r.municipio), (tipo, municipio));
      });
    }

    test('manda lo escrito: una ciudad va la primera', () {
      final r = busca('trinidad').first;
      expect(
        (r.tipo, r.municipio, r.grupo),
        (TipoLugar.localidad, 'Trinidad', null),
      );
    });

    test('lo del municipio de al lado, a pocos km, no queda enterrado', () {
      // Desde La Habana Vieja: el Ameijeiras está en Centro Habana.
      final r = indice.buscar('ameijeiras', lat: 23.137, lon: -82.352);
      expect(r.first.nombre, contains('Ameijeiras'));
      expect(r.first.municipio, 'Centro Habana');
      expect(r.first.grupo, GrupoLugar.muyCerca);
    });

    test('cada sitio dice su municipio, provincia y la calle pegada', () {
      final r = busca('farmacia');
      expect(
        r.every((l) => l.municipio != null && l.provincia != null),
        isTrue,
      );
      expect(r.where((l) => l.calle != null), isNotEmpty);
      // Por tipo, solo cuenta la distancia.
      expect(r.every((l) => l.grupo == null), isTrue);
    });

    test('sin punto no hay grupos', () {
      expect(
        indice.buscar('parque marti').every((l) => l.grupo == null),
        isTrue,
      );
    });

    for (final (texto, clase, nombre) in const [
      ('palma soriano', ClaseAmbito.municipio, 'Palma Soriano'),
      ('municipio songo', ClaseAmbito.municipio, 'Songo - La Maya'),
      ('villa clara', ClaseAmbito.provincia, 'Villa Clara'),
      ('stgo', ClaseAmbito.provincia, 'Santiago de Cuba'),
      ('isla de pinos', ClaseAmbito.municipio, 'Isla de la Juventud'),
    ]) {
      test('«$texto» ofrece ${clase.name} $nombre', () {
        final r = busca(texto);
        expect(
          r.where((l) => l.ambito == clase).map((l) => l.nombre),
          contains(nombre),
        );
      });
    }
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
