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
    expect(find.text('Sueño · a 1,8 km'), findsOneWidget);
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
      find.text('Mis lugares · Calle 4 n.º 52, Vista Alegre · a 1,4 km'),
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
    expect(find.text('Sueño'), findsOneWidget);
  });

  test('distancias', () {
    expect(distanciaLugar(3), 'aquí mismo');
    expect(distanciaLugar(347), 'a 350 m');
    expect(distanciaLugar(998), 'a 1,0 km');
    expect(distanciaLugar(1234), 'a 1,2 km');
    expect(distanciaLugar(506700), 'a 507 km');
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
                    of: find.byType(ListView),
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
