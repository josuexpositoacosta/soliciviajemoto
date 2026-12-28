import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/features/inicio/cercania.dart';
import 'package:soliciviajemoto/features/perfil/transporte.dart';

import 'conductores_mapa_test.dart' show abrir, clave, mapa, tres;
import 'falsos.dart';
import 'pedir_test.dart' show tocar;

const minuto = Duration(minutes: 1);

Finder marcador(TipoTransporte t) =>
    find.descendant(of: mapa, matching: find.byIcon(t.icono));

LatLng centro(WidgetTester tester) =>
    tester.widget<FlutterMap>(mapa).mapController!.camera.center;

Future<void> pasan(WidgetTester tester, int minutos) async {
  for (var i = 0; i < minutos; i++) {
    await tester.pump(minuto);
  }
  await tester.pumpAndSettle();
}

void plano(WidgetTester tester, {required bool delante}) =>
    (delante
            ? const [
                AppLifecycleState.hidden,
                AppLifecycleState.inactive,
                AppLifecycleState.resumed,
              ]
            : const [
                AppLifecycleState.inactive,
                AppLifecycleState.hidden,
                AppLifecycleState.paused,
              ])
        .forEach(tester.binding.handleAppLifecycleStateChanged);

/// Los de siempre, con los dos primeros en otro sitio.
List<TransporteEnMapa> movidos() => [
  const TransporteEnMapa(LatLng(22.4085, -79.964), 200, ficha: 'f1'),
  const TransporteEnMapa(
    LatLng(22.405, -79.9655),
    1000,
    tipo: TipoTransporte.bicitaxi,
  ),
  tres().transportes.last,
];

void main() {
  group('una consulta por minuto', () {
    testWidgets('a los 5 min sin tocar se para y lo dice; un toque sigue', (
      tester,
    ) async {
      movil(tester);
      final cercania = tres();
      await abrir(tester, enMapa: true, cercania: cercania);
      expect(cercania.consultas, 1);
      await pasan(tester, 4);
      expect(cercania.consultas, 5);
      expect(clave('mapa-en-pausa'), findsNothing);
      await pasan(tester, 1);
      expect(clave('mapa-en-pausa'), findsOneWidget);
      await pasan(tester, 20);
      expect(cercania.consultas, 5);

      await tester.tap(clave('mapa-en-pausa'));
      await tester.pumpAndSettle();
      expect(clave('mapa-en-pausa'), findsNothing);
      expect(cercania.consultas, 6);
      await pasan(tester, 1);
      expect(cercania.consultas, 7);
      expect(cercania.fichasPedidas, isEmpty, reason: 'nadie las mira');
    });

    testWidgets('tocar la pantalla aplaza la pausa, sin consultar más', (
      tester,
    ) async {
      movil(tester);
      final cercania = tres();
      await abrir(tester, enMapa: true, cercania: cercania);
      await pasan(tester, 3);
      await tester.tap(clave('cerrar-pista'));
      await tester.pumpAndSettle();
      expect(cercania.consultas, 4);
      await pasan(tester, 4);
      expect(clave('mapa-en-pausa'), findsNothing);
      expect(cercania.consultas, 8);
      await pasan(tester, 2);
      expect(clave('mapa-en-pausa'), findsOneWidget);
    });

    testWidgets('con la lista no se consulta sola', (tester) async {
      movil(tester);
      final cercania = tres();
      await abrir(tester, cercania: cercania);
      await pasan(tester, 10);
      expect(cercania.consultas, 1);
      // Al pasar al mapa toca ya: lo que hay es viejo.
      await tocar(tester, 'cerca-0');
      await tester.pumpAndSettle();
      expect(cercania.consultas, 2);
    });

    testWidgets('los filtros abiertos desde la lista tampoco consultan', (
      tester,
    ) async {
      movil(tester);
      final cercania = tres();
      final gps = GpsFalso();
      await abrir(tester, cercania: cercania, gps: gps);
      await pasan(tester, 3);
      await tocar(tester, 'filtro-distancia');
      expect(clave('ver-filtrados'), findsOneWidget);
      await pasan(tester, 10);
      expect(cercania.consultas, 1);
      expect(gps.seguimientos, 0);
      await tocar(tester, 'ver-filtrados');
      await pasan(tester, 3);
      expect(cercania.consultas, 1);
      expect(gps.seguimientos, 0);
    });

    testWidgets('con otra pantalla encima el mapa se suelta, y vuelve igual', (
      tester,
    ) async {
      movil(tester);
      await abrir(tester, enMapa: true);
      await tester.tap(marcador(TipoTransporte.moto));
      await tester.pumpAndSettle();
      await tester.drag(mapa, const Offset(-40, 60), warnIfMissed: false);
      await tester.pumpAndSettle();
      ({LatLng centro, double zoom}) camara() {
        final c = tester.widget<FlutterMap>(mapa).mapController!.camera;
        return (centro: c.center, zoom: c.zoom);
      }

      final antes = camara();
      final navegador = tester.state<NavigatorState>(
        find.byType(Navigator).first,
      );
      unawaited(
        navegador.push(
          MaterialPageRoute<void>(builder: (_) => const Scaffold()),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(FlutterMap, skipOffstage: false), findsNothing);
      navegador.pop();
      await tester.pumpAndSettle();
      final despues = camara();
      expect(despues.zoom, closeTo(antes.zoom, 1e-6));
      expect(
        const Distance()(despues.centro, antes.centro),
        lessThanOrEqualTo(1),
      );
      expect(clave('tarjeta-transporte'), findsOneWidget);
      expect(clave('transporte-elegido'), findsOneWidget);
      // En otra pestaña se queda montado.
      await tocar(tester, 'destino-2');
      expect(find.byType(FlutterMap, skipOffstage: false), findsOneWidget);
    });

    testWidgets('en otra pestaña, detrás de otra pantalla o de otra app, no', (
      tester,
    ) async {
      movil(tester);
      final cercania = tres();
      await abrir(tester, enMapa: true, cercania: cercania);
      await tocar(tester, 'destino-2');
      await pasan(tester, 3);
      expect(cercania.consultas, 1);
      await tocar(tester, 'destino-0');
      await tester.pumpAndSettle();
      expect(cercania.consultas, 2);

      await irAPedir(tester);
      await pasan(tester, 3);
      expect(cercania.consultas, 2);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(cercania.consultas, 3);

      plano(tester, delante: false);
      await tester.pump(minuto * 3);
      expect(cercania.consultas, 3);
      plano(tester, delante: true);
      await tester.pumpAndSettle();
      expect(cercania.consultas, 4, reason: 'una, no dos');
    });

    testWidgets('sin red no insiste, y al volver sigue el ritmo', (
      tester,
    ) async {
      movil(tester);
      final cercania = tres();
      final red = AvisoRedFalso();
      await abrir(tester, enMapa: true, cercania: cercania, red: red);
      cercania.sinRed = true;
      await pasan(tester, 3);
      expect(cercania.consultas, 2);
      cercania.sinRed = false;
      red.avisar();
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(cercania.consultas, 3);
      await pasan(tester, 1);
      expect(cercania.consultas, 4);
    });
  });

  group('al moverse', () {
    testWidgets('quien tiene ficha se desliza; los demás cambian sin más', (
      tester,
    ) async {
      movil(tester);
      final cercania = tres();
      await abrir(tester, enMapa: true, cercania: cercania);
      double alto(TipoTransporte t) => tester.getCenter(marcador(t)).dy;
      final moto = alto(TipoTransporte.moto);
      final bici = alto(TipoTransporte.bicitaxi);
      final antes = centro(tester);

      cercania.transportes = movidos();
      await tester.pump(minuto);
      expect(alto(TipoTransporte.moto), closeTo(moto, 1));
      final biciYa = alto(TipoTransporte.bicitaxi);
      expect(biciYa, greaterThan(bici + 10));
      await tester.pump(const Duration(milliseconds: 400));
      final enMedio = alto(TipoTransporte.moto);
      expect(alto(TipoTransporte.bicitaxi), biciYa);
      await tester.pumpAndSettle();
      final fin = alto(TipoTransporte.moto);
      expect(enMedio, lessThan(moto - 5));
      expect(enMedio, greaterThan(fin + 5));
      expect(centro(tester), antes, reason: 'el mapa no se mueve');
    });

    testWidgets('sin animaciones en el teléfono, aparece en su sitio', (
      tester,
    ) async {
      movil(tester);
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      final cercania = tres();
      await abrir(tester, enMapa: true, cercania: cercania);
      cercania.transportes = movidos();
      await tester.pump(minuto);
      final ya = tester.getCenter(marcador(TipoTransporte.moto));
      await tester.pumpAndSettle();
      expect(tester.getCenter(marcador(TipoTransporte.moto)), ya);
    });

    testWidgets('la tarjeta abierta sigue abierta y se pone al día', (
      tester,
    ) async {
      movil(tester);
      final cercania = tres();
      await abrir(tester, enMapa: true, cercania: cercania);
      await tester.tap(marcador(TipoTransporte.moto));
      await tester.pumpAndSettle();
      expect(find.text('a unos 200 m en línea recta'), findsOneWidget);
      final antes = centro(tester);
      final hoja = tester.getTopLeft(clave('tarjeta-transporte'));

      cercania.transportes = movidos();
      await pasan(tester, 1);
      expect(cercania.consultas, 2);
      expect(find.text('Yunior Pérez'), findsOneWidget);
      expect(find.text('a unos 300 m en línea recta'), findsOneWidget);
      expect(clave('transporte-elegido'), findsOneWidget);
      expect(tester.getTopLeft(clave('tarjeta-transporte')), hoja);
      expect(centro(tester), antes);
      expect(cercania.fichasPedidas, hasLength(1));
    });

    testWidgets('sin ficha y movido no se sabe cuál es: la tarjeta lo dice', (
      tester,
    ) async {
      movil(tester);
      final cercania = tres();
      await abrir(tester, enMapa: true, cercania: cercania);
      await tester.tap(marcador(TipoTransporte.bicitaxi));
      await tester.pumpAndSettle();
      cercania.transportes = movidos();
      await pasan(tester, 1);
      expect(clave('tarjeta-transporte'), findsOneWidget);
      expect(find.textContaining('Ya no sale en el mapa'), findsOneWidget);
      expect(clave('transporte-elegido'), findsNothing);
      await tocar(tester, 'cerrar-tarjeta');
      expect(clave('tarjeta-transporte'), findsNothing);
    });

    testWidgets('quien deja de salir no deja su nombre en la tarjeta', (
      tester,
    ) async {
      movil(tester);
      final cercania = tres();
      await abrir(tester, enMapa: true, cercania: cercania);
      await tester.tap(marcador(TipoTransporte.moto));
      await tester.pumpAndSettle();
      expect(clave('pedir-a'), findsOneWidget);
      cercania.transportes = [tres().transportes.last];
      await pasan(tester, 1);
      expect(clave('tarjeta-transporte'), findsOneWidget);
      expect(find.text('Yunior Pérez'), findsNothing);
      expect(clave('pedir-a'), findsNothing);
      expect(clave('boton-pedir'), findsOneWidget);
    });
  });

  for (final (ancho, alto, escala) in [
    (360.0, 640.0, 1.4),
    (360.0, 780.0, 2.0),
    (780.0, 360.0, 1.4),
  ]) {
    testWidgets(
      'la pausa cabe en ${ancho.round()} × ${alto.round()}, letra ${(escala * 100).round()} %',
      (tester) async {
        movil(tester, ancho: ancho, alto: alto);
        await abrir(tester, enMapa: true, escala: escala);
        await pasan(tester, 6);
        expect(clave('mapa-en-pausa').hitTestable(), findsOneWidget);
        expect(
          tester.getSize(clave('mapa-en-pausa')).height,
          greaterThanOrEqualTo(48),
        );
        expect(tester.takeException(), isNull);
      },
    );
  }
}
