import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/features/inicio/cercania.dart';
import 'package:soliciviajemoto/features/perfil/transporte.dart';
import 'package:soliciviajemoto/features/ubicacion/ubicacion.dart';

import 'falsos.dart';
import 'mapa_inicio_test.dart' show clave, marcador, tocar, tocarMapa;

/// R5 · El camino hasta lo que se elige en el inicio del cliente.
void main() {
  // La de las pruebas es mucho más ancha, y aquí importa lo que cabe.
  setUpAll(letraReal);

  late RutasFalsas rutas;
  final yo = GpsFalso().lectura.punto;

  Future<void> abrir(
    WidgetTester tester, {
    double alto = 780,
    double escala = 1,
    GpsFalso? gps,
    CercaniaFalsa? cercania,
  }) async {
    movil(tester, alto: alto);
    await arrancar(
      tester,
      AuthFalso(conSesion: AuthFalso.yunior),
      cercania: cercania ?? _dos(),
      rutas: rutas,
      gps: gps,
      escalaTexto: escala,
    );
  }

  setUp(() => rutas = RutasFalsas());

  int lineas(WidgetTester tester) =>
      tester.widget<PolylineLayer>(clave('trazo')).polylines.length;

  String texto(WidgetTester tester, String c) =>
      tester.widget<Text>(clave(c)).data!;

  testWidgets('un lugar: de ti a él, y al cerrar se quita', (tester) async {
    await abrir(tester);
    expect(lineas(tester), 0);
    expect(rutas.pedidas, isEmpty, reason: 'sin nada elegido no se calcula');

    final punto = await tocarMapa(tester);
    final (desde, hasta, tipo) = rutas.pedidas.single;
    expect((desde, tipo), (yo, TipoTransporte.moto));
    expect(hasta.latitude, closeTo(punto.latitude, 1e-6));
    expect(lineas(tester), greaterThan(0));
    expect(
      texto(tester, 'detalle-tarjeta'),
      matches(RegExp(r'^Unos .+ k?m · unos \d+ min en moto$')),
    );

    await tocar(tester, 'cerrar-tarjeta');
    expect(lineas(tester), 0);
    await tester.pump(const Duration(minutes: 1));
    expect(rutas.pedidas, hasLength(1));
  });

  testWidgets('un conductor: de él a ti, en lo suyo', (tester) async {
    await abrir(tester);
    await tester.tap(marcador(TipoTransporte.bicitaxi));
    await tester.pumpAndSettle();
    expect(rutas.pedidas, [
      (_dos().transportes.last.punto, yo, TipoTransporte.bicitaxi),
    ]);
    expect(lineas(tester), greaterThan(0));
    // S-F2 · La misma distancia que en la lista y el resumen, haya camino o no.
    expect(find.text('a unos 300 m en línea recta'), findsOneWidget);
    expect(find.textContaining('a unos 200 m'), findsNothing);

    await tocar(tester, 'cerrar-tarjeta');
    expect(lineas(tester), 0);
  });

  testWidgets('sin camino se dice «en línea recta»', (tester) async {
    rutas.sinCamino = true;
    await abrir(tester);
    await tester.tap(marcador(TipoTransporte.bicitaxi));
    await tester.pumpAndSettle();
    expect(find.text('a unos 300 m en línea recta'), findsOneWidget);
    await tocar(tester, 'cerrar-tarjeta');
    await tocarMapa(tester);
    expect(texto(tester, 'detalle-tarjeta'), endsWith('en línea recta'));
  });

  testWidgets('con el GPS impreciso no se inventa un camino', (tester) async {
    await abrir(tester, gps: GpsFalso()..lectura = LecturaGps(yo, 90));
    await tester.tap(marcador(TipoTransporte.bicitaxi));
    await tester.pumpAndSettle();
    expect(rutas.pedidas, isEmpty);
    expect(find.text('a unos 300 m en línea recta'), findsOneWidget);
  });

  testWidgets('elegir varios seguidos: el primero y el último', (tester) async {
    final freno = rutas.freno = Completer<void>();
    await abrir(tester);
    await tester.tap(marcador(TipoTransporte.bicitaxi));
    await tester.pumpAndSettle();
    await tester.tap(marcador(TipoTransporte.moto));
    await tester.pumpAndSettle();
    await tester.tap(marcador(TipoTransporte.bicitaxi));
    await tester.pumpAndSettle();
    await tester.tap(marcador(TipoTransporte.moto));
    await tester.pumpAndSettle();
    expect(rutas.pedidas, hasLength(1));
    // De momento, la recta, y lo dice.
    expect(find.text('a unos 100 m en línea recta'), findsOneWidget);
    freno.complete();
    await tester.pumpAndSettle();
    expect(rutas.pedidas, hasLength(2));
    expect(rutas.pedidas.last.$1, _dos().transportes.first.punto);
    // Con el camino ya calculado la distancia no cambia.
    expect(find.text('a unos 100 m en línea recta'), findsOneWidget);
  });

  testWidgets('cerrar mientras se calcula lo descarta', (tester) async {
    final freno = rutas.freno = Completer<void>();
    await abrir(tester);
    await tester.tap(marcador(TipoTransporte.moto));
    await tester.pumpAndSettle();
    await tocar(tester, 'cerrar-tarjeta');
    freno.complete();
    await tester.pumpAndSettle();
    expect(rutas.pedidas, hasLength(1));
    expect(lineas(tester), 0);
  });

  testWidgets('los minutos y el botón se ven, con letra grande o poco alto', (
    tester,
  ) async {
    for (final (alto, escala) in [(640.0, 1.0), (780.0, 1.4), (780.0, 2.0)]) {
      for (final sin in [false, true]) {
        rutas = RutasFalsas()..sinCamino = sin;
        await abrir(tester, alto: alto, escala: escala);
        await tester.tap(marcador(TipoTransporte.moto));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(clave('minutos-tarjeta').hitTestable(), findsOneWidget);
        expect(
          clave('boton-pedir').hitTestable(),
          findsOneWidget,
          reason: '$escala $sin',
        );
        await tester.pumpWidget(const SizedBox());
      }
    }
  });
}

CercaniaFalsa _dos() => CercaniaFalsa()
  ..transportes = const [
    TransporteEnMapa(LatLng(22.4075, -79.964), 100),
    TransporteEnMapa(
      LatLng(22.406, -79.9655),
      300,
      tipo: TipoTransporte.bicitaxi,
    ),
  ];
