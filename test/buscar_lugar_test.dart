import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/core/mapa/archivo_mapa.dart';
import 'package:soliciviajemoto/core/mapa/motor_mapa.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/features/lugares/buscar_lugar_pantalla.dart';
import 'package:soliciviajemoto/features/lugares/lugar.dart';
import 'package:soliciviajemoto/features/lugares/mis_lugares.dart';
import 'package:soliciviajemoto/features/pedidos/elegir_punto_pantalla.dart';
import 'package:soliciviajemoto/features/ubicacion/sitio_sabido.dart';
import 'package:soliciviajemoto/features/ubicacion/ubicacion.dart';

import 'falsos.dart';

const _aqui = LatLng(20.0215, -75.8295);

const _lugares = [
  LugarMapa(
    nombre: 'Hospital Provincial Saturnino Lora',
    punto: LatLng(20.033, -75.818),
    tipo: TipoLugar.hospital,
    zona: 'Sueño',
  ),
  LugarMapa(
    nombre:
        'Hospital Provincial Docente Clínico Quirúrgico Lucía Íñiguez Landín',
    punto: LatLng(20.9, -76.25),
    tipo: TipoLugar.hospital,
    zona: 'Distrito Centro de la Ciudad (26 de Julio), Holguín',
  ),
  LugarMapa(
    nombre: 'Farmacia',
    punto: LatLng(20.0221, -75.8295),
    tipo: TipoLugar.farmacia,
  ),
];

const _casa = LugarMapa(
  nombre: 'Casa',
  punto: LatLng(20.03, -75.82),
  zona: 'Calle 4 n.º 52, Vista Alegre',
);

final _campo = find.byKey(const Key('campo-buscar-lugar'));
final _mapa = find.byKey(const Key('boton-buscar-mapa'));
final _escrito = find.byKey(const Key('boton-usar-escrito'));

/// La segunda línea de una fila, entera: lo que se ve puede ir acortado.
Finder _linea(String completa) => find.byWidgetPredicate(
  (w) => w is Text && w.semanticsLabel == completa,
  description: 'línea «$completa»',
);

/// Lo que devolvió la pantalla.
class _Vuelta {
  LugarMapa? lugar;
  bool cerrada = false;
}

/// Abre la pantalla como lo hará la app, en un móvil de 360 × 640.
Future<_Vuelta> _abrir(
  WidgetTester tester,
  LugaresFalso buscador, {
  double escala = 1,
  ThemeData? tema,
  bool tumbado = false,
  String? texto,
  LatLng? cerca = _aqui,
  List<LugarMapa> sugeridos = const [],
  SitioSabido sabido = SitioSabido.cuba,
  PedirAlBuscar? pedir,
}) async {
  tester.view
    ..physicalSize = tumbado ? const Size(640, 360) : const Size(360, 640)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final vuelta = _Vuelta();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        buscadorLugaresProvider.overrideWithValue(buscador),
        sitioSabidoProvider.overrideWith((ref) async => sabido),
        geocodificadorProvider.overrideWithValue(GeoFalso()),
        archivoMapaProvider.overrideWithValue(ArchivoMapaFalso()),
        motorMapaProvider.overrideWithValue(MotorFalso.new),
      ],
      child: MaterialApp(
        theme: tema ?? Tema.oscuro,
        builder: (context, hijo) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(escala)),
          child: hijo!,
        ),
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              vuelta
                ..lugar = await BuscarLugarPantalla.abrir(
                  context,
                  titulo: '¿A dónde vas?',
                  cerca: cerca,
                  texto: texto,
                  sugeridos: sugeridos,
                  pedir: pedir,
                )
                ..cerrada = true;
            },
            child: const Text('abrir'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('abrir'));
  await tester.pumpAndSettle();
  return vuelta;
}

Future<void> _escribir(WidgetTester tester, String texto) async {
  await tester.enterText(_campo, texto);
  await tester.pump(const Duration(milliseconds: 200));
  await tester.pump();
}

/// C2 · El buscador «¿A dónde vas?».
void main() {
  testWidgets('los últimos destinos, también los escritos a mano', (
    tester,
  ) async {
    const mios = MisLugares(
      recientes: [
        DestinoViaje(texto: 'Terminal'),
        DestinoViaje(texto: 'Parque Vidal', punto: LatLng(20.02, -75.83)),
      ],
    );
    final vuelta = await _abrir(
      tester,
      LugaresFalso(_lugares),
      sugeridos: mios.sugeridos,
    );
    expect(find.text('Últimos destinos'), findsOneWidget);
    expect(find.text('Parque Vidal'), findsOneWidget);
    await tester.tap(find.text('Terminal'));
    await tester.pumpAndSettle();
    expect(vuelta.lugar!.nombre, 'Terminal');
    expect(vuelta.lugar!.puntoConocido, isNull);
  });

  testWidgets('se abre con el teclado, los sugeridos y los tipos de sitio', (
    tester,
  ) async {
    await _abrir(tester, LugaresFalso(_lugares), sugeridos: [_casa]);
    expect(tester.testTextInput.isVisible, isTrue);
    expect(find.text('Casa'), findsOneWidget);
    expect(find.text('En el mapa'), findsOneWidget);
    expect(find.text('Lugares'), findsOneWidget);
    await tester.tap(find.text('Sitios cerca'));
    await tester.pumpAndSettle();
    expect(find.text('Hospital'), findsOneWidget);
    // «Atrás» vuelve al buscador, no sale de él.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Casa'), findsOneWidget);
  });

  testWidgets('busca al escribir y devuelve lo elegido', (tester) async {
    final buscador = LugaresFalso(_lugares);
    final vuelta = await _abrir(tester, buscador);
    await _escribir(tester, 'saturnino');
    expect(_linea('Hospital · a 1,8 km · Sueño'), findsOneWidget);
    await tester.tap(find.text('Hospital Provincial Saturnino Lora'));
    await tester.pumpAndSettle();
    expect(vuelta.lugar, _lugares.first);
  });

  testWidgets('no busca con cada letra: espera a que se pare', (tester) async {
    final buscador = LugaresFalso(_lugares);
    await _abrir(tester, buscador);
    for (final t in ['h', 'ho', 'hos']) {
      await tester.enterText(_campo, t);
      await tester.pump(const Duration(milliseconds: 80));
    }
    expect(buscador.busquedas, isEmpty);
    await tester.pump(const Duration(milliseconds: 100));
    expect(buscador.busquedas, ['hos']);
  });

  testWidgets('una respuesta que llega tarde no pisa a la nueva', (
    tester,
  ) async {
    final lenta = Completer<void>();
    final buscador = LugaresFalso(_lugares)..freno = lenta;
    await _abrir(tester, buscador);
    await _escribir(tester, 'hospital');
    expect(find.text('Buscando…'), findsOneWidget);
    buscador.freno = null;
    await _escribir(tester, 'farmacia');
    expect(find.text('Farmacia'), findsOneWidget);
    lenta.complete();
    await tester.pump();
    expect(find.text('Farmacia'), findsOneWidget);
    expect(find.text('Hospital Provincial Saturnino Lora'), findsNothing);
  });

  testWidgets('tocar un tipo de sitio lo busca', (tester) async {
    final buscador = LugaresFalso(_lugares);
    await _abrir(tester, buscador);
    await tester.tap(find.byKey(const Key('sitios-cerca')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('tipo-hospital')));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();
    expect(buscador.busquedas.last, 'Hospital');
    expect(find.text('Hospital Provincial Saturnino Lora'), findsOneWidget);
  });

  testWidgets('los de Mis lugares salen también al escribir', (tester) async {
    final vuelta = await _abrir(
      tester,
      LugaresFalso(_lugares),
      sugeridos: [_casa],
    );
    await _escribir(tester, 'vista');
    expect(
      _linea('Mis lugares · a 1,4 km · Calle 4 n.º 52, Vista Alegre'),
      findsOneWidget,
    );
    await tester.tap(find.text('Casa'));
    await tester.pumpAndSettle();
    expect(vuelta.lugar, _casa);
  });

  testWidgets('sin resultados se puede usar lo escrito, sin punto', (
    tester,
  ) async {
    final vuelta = await _abrir(tester, LugaresFalso(_lugares));
    await _escribir(tester, ' casa de mi tía ');
    expect(find.text('No encontramos «casa de mi tía»'), findsOneWidget);
    await tester.tap(_escrito);
    await tester.pumpAndSettle();
    expect(vuelta.lugar, isA<LugarEscrito>());
    expect(vuelta.lugar?.nombre, 'casa de mi tía');
    expect(vuelta.lugar?.puntoConocido, isNull);
  });

  testWidgets('sin resultados se puede señalar en el mapa', (tester) async {
    final vuelta = await _abrir(tester, LugaresFalso(_lugares));
    await _escribir(tester, 'casa de mi tía');
    await tester.tap(_mapa);
    await tester.pumpAndSettle();
    expect(find.byType(ElegirPuntoPantalla), findsOneWidget);
    await tester.tap(find.byKey(const Key('boton-usar-punto')));
    await tester.pumpAndSettle();
    expect(vuelta.lugar?.nombre, 'casa de mi tía');
    expect(vuelta.lugar?.zona, 'Calle Independencia 52');
    expect(vuelta.lugar?.puntoConocido, _aqui);
  });

  testWidgets('volver no elige nada', (tester) async {
    final vuelta = await _abrir(tester, LugaresFalso(_lugares));
    await tester.tap(find.byKey(const Key('boton-volver')));
    await tester.pumpAndSettle();
    expect(vuelta.cerrada, isTrue);
    expect(vuelta.lugar, isNull);
  });

  testWidgets('con texto de antes busca al abrir; borrar vuelve al principio', (
    tester,
  ) async {
    final buscador = LugaresFalso(_lugares);
    await _abrir(tester, buscador, texto: 'farmacia');
    expect(buscador.busquedas, ['farmacia']);
    await tester.tap(find.byKey(const Key('boton-borrar-busqueda')));
    await tester.pump();
    expect(find.text('Sitios cerca'), findsOneWidget);
  });

  testWidgets('sin saber dónde está no inventa distancias', (tester) async {
    await _abrir(tester, LugaresFalso(_lugares), cerca: null);
    expect(find.text('Tipos de sitio'), findsOneWidget);
    await _escribir(tester, 'saturnino');
    expect(_linea('Hospital · Sueño'), findsOneWidget);
  });

  const santiago = Donde(
    calle: 'Heredia',
    barrio: 'Sueño',
    ciudad: 'Santiago de Cuba',
    municipio: 'Santiago de Cuba',
    provincia: 'Santiago de Cuba',
  );
  const songo = Donde(
    ciudad: 'La Maya',
    municipio: 'Songo - La Maya',
    provincia: 'Santiago de Cuba',
  );
  const bayamo = Donde(
    ciudad: 'Bayamo',
    municipio: 'Bayamo',
    provincia: 'Granma',
  );
  LugarMapa parque(Donde donde, GrupoLugar? grupo, double lat) => LugarMapa(
    nombre: 'Parque Central',
    punto: LatLng(lat, -75.8295),
    tipo: TipoLugar.parque,
    donde: donde,
    grupo: grupo,
  );

  testWidgets('los resultados van por grupos con su título', (tester) async {
    final semantica = tester.ensureSemantics();
    await _abrir(
      tester,
      LugaresFalso([
        parque(santiago, GrupoLugar.tuMunicipio, 20.022),
        parque(songo, GrupoLugar.tuProvincia, 20.17),
        parque(bayamo, GrupoLugar.resto, 20.38),
      ]),
    );
    await _escribir(tester, 'parque');
    for (final titulo in [
      'En tu municipio',
      'En tu provincia',
      'En el resto de Cuba',
    ]) {
      expect(find.text(titulo), findsOneWidget);
      expect(
        tester.getSemantics(find.text(titulo)).flagsCollection.isHeader,
        isTrue,
      );
    }
    // Cada uno dice dónde está, sin repetir, también el de tu municipio.
    expect(
      _linea('Parque · a 60 m · Sueño, Santiago de Cuba · por Heredia'),
      findsOneWidget,
    );
    expect(
      _linea('Parque · a 16 km · La Maya, Songo - La Maya, Santiago de Cuba'),
      findsOneWidget,
    );
    expect(_linea('Parque · a 40 km · Bayamo, Granma'), findsOneWidget);
    semantica.dispose();
  });

  testWidgets('con un solo grupo no hay títulos', (tester) async {
    await _abrir(
      tester,
      LugaresFalso([parque(santiago, GrupoLugar.tuMunicipio, 20.022)]),
    );
    await _escribir(tester, 'parque');
    expect(find.text('En tu municipio'), findsNothing);
  });

  testWidgets('lo del municipio de al lado muy cerca lo dice el título', (
    tester,
  ) async {
    await _abrir(
      tester,
      LugaresFalso([
        parque(songo, GrupoLugar.muyCerca, 20.022),
        parque(bayamo, GrupoLugar.resto, 20.38),
      ]),
    );
    await _escribir(tester, 'parque');
    expect(find.text('En tu municipio o muy cerca'), findsOneWidget);
  });

  testWidgets('un municipio no es un destino: abre el mapa allí', (
    tester,
  ) async {
    const municipio = LugarMapa(
      nombre: 'Bayamo',
      punto: LatLng(20.379, -76.643),
      tipo: TipoLugar.localidad,
      donde: Donde(municipio: 'Bayamo', provincia: 'Granma'),
      ambito: ClaseAmbito.municipio,
    );
    final vuelta = await _abrir(tester, LugaresFalso([municipio]));
    await _escribir(tester, 'bayamo');
    await tester.tap(find.text('Bayamo').last);
    await tester.pumpAndSettle();
    expect(find.byType(ElegirPuntoPantalla), findsOneWidget);
    expect(vuelta.cerrada, isFalse);
    await tester.tap(find.byKey(const Key('boton-usar-punto')));
    await tester.pumpAndSettle();
    expect(vuelta.lugar?.nombre, isNot('bayamo'));
    expect(vuelta.lugar?.puntoConocido, municipio.punto);
  });

  testWidgets('antes de escribir, primero lo de tu provincia', (tester) async {
    const lejos = LatLng(20.38, -76.64);
    const cerca = LatLng(20.17, -75.69);
    final buscador = LugaresFalso(_lugares)
      ..sitios = {_aqui: santiago, lejos: bayamo, cerca: songo};
    const mios = MisLugares(
      recientes: [
        DestinoViaje(texto: 'En Bayamo', punto: lejos),
        DestinoViaje(texto: 'En Songo', punto: cerca),
      ],
    );
    await _abrir(tester, buscador, sugeridos: mios.sugeridos);
    expect(
      tester.getTopLeft(find.text('En Songo')).dy,
      lessThan(tester.getTopLeft(find.text('En Bayamo')).dy),
    );
  });

  test('distancias', () {
    expect(distanciaLugar(3), 'aquí mismo');
    expect(distanciaLugar(347), 'a 350 m');
    expect(distanciaLugar(998), 'a 1,0 km');
    expect(distanciaLugar(1234), 'a 1,2 km');
    expect(distanciaLugar(506700), 'a 507 km');
  });

  group('para pedir desde aquí', () {
    PedirAlBuscar paraPedir({String? para, bool seguir = false}) =>
        PedirAlBuscar(
          recogida: Future.value((
            punto: _aqui,
            enMapa: false,
            direccion: 'Calle Enramadas',
            ciudad: 'Santiago de Cuba',
            de: null,
          )),
          para: para,
          seguir: seguir,
        );
    final marcado = find.byKey(const Key('lugar-marcado'));
    final pedirYa = find.byKey(const Key('pedir-ya'));

    /// Escribe y espera a que la marca valga.
    Future<void> escribir(WidgetTester tester, String texto) async {
      await _escribir(tester, texto);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
    }

    Finder enMarcado(String texto) =>
        find.descendant(of: marcado, matching: find.text(texto));

    testWidgets('el primero sale marcado, con su tiempo, y se pide ese', (
      tester,
    ) async {
      final pedir = paraPedir();
      final vuelta = await _abrir(tester, LugaresFalso(_lugares), pedir: pedir);
      expect(pedirYa, findsNothing);
      await escribir(tester, 'hosp');
      expect(enMarcado('Hospital Provincial Saturnino Lora'), findsOneWidget);
      expect(find.byKey(const Key('tiempo-marcado')), findsOneWidget);
      expect(find.text('Calle Enramadas'), findsOneWidget);
      await tester.tap(pedirYa);
      await tester.pumpAndSettle();
      expect(vuelta.lugar, _lugares.first);
      expect(pedir.mandar, isTrue);
      expect(pedir.puesta?.punto, _aqui);
    });

    testWidgets('tocar otro lo marca, sin salir, y se pide el que se ve', (
      tester,
    ) async {
      final pedir = paraPedir(para: 'Yunior');
      final vuelta = await _abrir(tester, LugaresFalso(_lugares), pedir: pedir);
      await escribir(tester, 'hosp');
      await tester.tap(find.text(_lugares[1].nombre));
      await tester.pumpAndSettle();
      expect(vuelta.cerrada, isFalse);
      expect(enMarcado(_lugares[1].nombre), findsOneWidget);
      expect(find.text('Pedir a Yunior'), findsOneWidget);
      await tester.tap(pedirYa);
      await tester.pumpAndSettle();
      expect(vuelta.lugar, _lugares[1]);
    });

    testWidgets('si los resultados cambian justo al tocar, no sale otro', (
      tester,
    ) async {
      final pedir = paraPedir();
      final buscador = LugaresFalso(_lugares);
      final vuelta = await _abrir(tester, buscador, pedir: pedir);
      await escribir(tester, 'hosp');
      // El dedo ya está en el botón cuando llegan otros.
      final dedo = await tester.startGesture(tester.getCenter(pedirYa));
      await tester.pump(const Duration(milliseconds: 20));
      await _escribir(tester, 'farm');
      expect(enMarcado('Farmacia'), findsOneWidget);
      await dedo.up();
      await tester.pumpAndSettle();
      expect(vuelta.cerrada, isFalse);
      // Un toque que ya iba de camino cuando salieron, tampoco.
      await _escribir(tester, 'hosp');
      expect(marcado, findsOneWidget);
      await tester.tap(pedirYa);
      await tester.pump();
      expect(vuelta.cerrada, isFalse);
      // Con la marca ya a la vista, sí.
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(pedirYa);
      await tester.pumpAndSettle();
      expect(vuelta.lugar, _lugares.first);
    });

    testWidgets('buscando, o si nada coincide, no hay marca ni manda', (
      tester,
    ) async {
      final buscador = LugaresFalso(_lugares);
      final vuelta = await _abrir(tester, buscador, pedir: paraPedir());
      await escribir(tester, 'hosp');
      final lenta = buscador.freno = Completer<void>();
      await _escribir(tester, 'farm');
      expect(marcado, findsNothing);
      await tester.tap(pedirYa, warnIfMissed: false);
      buscador.freno = null;
      lenta.complete();
      await tester.pump(const Duration(milliseconds: 400));
      expect(marcado, findsOneWidget);
      await escribir(tester, 'nada de nada');
      expect(marcado, findsNothing);
      await tester.tap(pedirYa, warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(vuelta.cerrada, isFalse);
    });

    testWidgets('con algo por ver antes, el botón solo sigue', (tester) async {
      final pedir = paraPedir(seguir: true);
      final vuelta = await _abrir(tester, LugaresFalso(_lugares), pedir: pedir);
      await escribir(tester, 'hosp');
      expect(find.text('Seguir'), findsOneWidget);
      await tester.tap(pedirYa);
      await tester.pumpAndSettle();
      expect(vuelta.lugar, _lugares.first);
      expect(pedir.mandar, isFalse);
    });

    for (final escala in [1.0, 1.4, 2.0]) {
      for (final (nombreTema, tema) in [
        ('claro', Tema.claro),
        ('oscuro', Tema.oscuro),
      ]) {
        for (final tumbado in [false, true]) {
          testWidgets(
            'cabe con la letra al ${(escala * 100).round()} %, $nombreTema${tumbado ? ', tumbado' : ''}, y se oye lo marcado',
            (tester) async {
              final semantica = tester.ensureSemantics();
              await _abrir(
                tester,
                LugaresFalso(_lugares),
                escala: escala,
                tema: tema,
                tumbado: tumbado,
                sugeridos: [_casa],
                pedir: paraPedir(),
              );
              expect(tester.takeException(), isNull);
              await escribir(tester, 'hosp');
              expect(tester.takeException(), isNull);
              await tester.scrollUntilVisible(
                tumbado ? pedirYa : marcado,
                60,
                scrollable: find
                    .descendant(
                      of: find.byType(CustomScrollView),
                      matching: find.byType(Scrollable),
                    )
                    .first,
              );
              await tester.pumpAndSettle();
              if (!tumbado) {
                expect(
                  tester.getSemantics(marcado),
                  isSemantics(isButton: true, isSelected: true),
                );
                expect(pedirYa.hitTestable(), findsOneWidget);
              }
              await expectLater(
                tester,
                meetsGuideline(androidTapTargetGuideline),
              );
              semantica.dispose();
            },
          );
        }
      }
    }
  });

  for (final escala in [1.4, 2.0]) {
    for (final (nombreTema, tema) in [
      ('claro', Tema.claro),
      ('oscuro', Tema.oscuro),
    ]) {
      for (final tumbado in [false, true]) {
        testWidgets(
          'cabe con la letra al ${(escala * 100).round()} %, $nombreTema${tumbado ? ', tumbado' : ''}',
          (tester) async {
            final semantica = tester.ensureSemantics();
            await _abrir(
              tester,
              LugaresFalso(_lugares),
              escala: escala,
              tema: tema,
              tumbado: tumbado,
              sugeridos: [_casa],
            );
            // Un desborde saltaría como excepción en cada paso.
            expect(tester.takeException(), isNull);
            await expectLater(
              tester,
              meetsGuideline(androidTapTargetGuideline),
            );
            await _escribir(tester, 'hospital');
            expect(tester.takeException(), isNull);
            await expectLater(
              tester,
              meetsGuideline(androidTapTargetGuideline),
            );
            await _escribir(tester, 'nada de nada');
            expect(tester.takeException(), isNull);
            await tester.scrollUntilVisible(
              _escrito,
              80,
              scrollable: find
                  .descendant(
                    of: find.byType(CustomScrollView),
                    matching: find.byType(Scrollable),
                  )
                  .first,
            );
            await tester.pumpAndSettle();
            expect(_escrito.hitTestable(), findsOneWidget);
            semantica.dispose();
          },
        );
      }
    }
  }
}
