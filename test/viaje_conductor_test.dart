import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/core/mapa/mapa_cuba.dart';
import 'package:soliciviajemoto/core/mapa/trazo.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_viaje.dart';
import 'package:soliciviajemoto/features/perfil/transporte.dart';
import 'package:soliciviajemoto/features/ubicacion/ubicacion.dart';

import 'conductor_test.dart' show conductor;
import 'dia_conductor_test.dart' show conPuntos;
import 'falsos.dart';
import 'pedidos_falso.dart';
import 'pedir_test.dart' show tocar;

const _recogida = LatLng(22.4157, -79.9647);
const _destino = LatLng(22.4325, -79.9605);

/// U2d y R4 · El viaje del conductor, a 1 km de la recogida.
void main() {
  late GpsFalso gps;
  late RutasFalsas rutas;
  late PedidosFalso pedidos;

  setUp(() {
    gps = GpsFalso();
    rutas = RutasFalsas();
    pedidos = PedidosFalso()
      ..cercanas = [conPuntos('s1')]
      ..asignarme('s1', recogida: _recogida, telefono: '+53 5 765 4321');
  });

  Future<void> abrir(WidgetTester tester) async {
    movil(tester);
    await conductor(tester, pedidos, gps: gps, rutas: rutas);
    await tocar(tester, 'viaje-s1');
  }

  TrazoMapa? trazo(WidgetTester tester) =>
      tester.widget<MapaCuba>(find.byType(MapaCuba)).trazo?.value;
  String? texto(WidgetTester tester, String clave) =>
      tester.widget<Text>(find.byKey(Key(clave))).data;

  testWidgets('el camino va a la recogida y, tras «Ya llegué», al destino', (
    tester,
  ) async {
    await abrir(tester);
    expect(texto(tester, 'estado-viaje'), 'Recoge a Ana');
    expect(texto(tester, 'estado-detalle'), 'Portal de s1');
    expect(trazo(tester)!.todo.last, _recogida);
    expect(rutas.pedidas.single.$3, TipoTransporte.moto);
    expect(texto(tester, 'camino-grande'), '4 min');
    expect(texto(tester, 'camino-detalle'), startsWith('1,0 km · '));

    await tocar(tester, 'boton-ya-llegue');
    await tocar(tester, 'confirmar-si');
    expect(texto(tester, 'estado-viaje'), 'Lleva a Ana');
    expect(texto(tester, 'estado-detalle'), 'Destino de s1');
    expect(trazo(tester)!.todo.last, _destino);
    expect(rutas.pedidas, hasLength(2));
    expect(find.byKey(const Key('como-llegar')), findsOneWidget);
    await tocar(tester, 'mas-opciones');
    // Cancelar está fuera: en «Más» no se repite.
    expect(find.byKey(const Key('boton-cancelar-viaje')), findsOneWidget);
    // Ya es el botón principal: en «Más» no se repite.
    expect(find.byKey(const Key('boton-terminar')), findsOneWidget);
  });

  testWidgets('al moverse avanza sin red, sin recalcular y sin rehacer la '
      'pantalla', (tester) async {
    await abrir(tester);
    final llamadas = pedidos.llamadas.length;
    final mapa = tester.widget(find.byType(MapaViaje));
    gps.pasos.add(const LecturaGps(LatLng(22.4110, -79.9647), 10));
    await tester.pumpAndSettle();
    expect(texto(tester, 'camino-grande'), '2 min');
    expect(texto(tester, 'camino-detalle'), startsWith('520 m · '));
    expect(trazo(tester)!.falta.first.latitude, closeTo(22.4110, 1e-6));
    expect(tester.widget(find.byType(MapaViaje)), same(mapa));
    expect(rutas.pedidas, hasLength(1));
    expect(pedidos.llamadas.length, llamadas);

    gps.pasos.add(const LecturaGps(LatLng(22.4156, -79.9647), 10));
    await tester.pumpAndSettle();
    expect(texto(tester, 'camino-grande'), 'Aquí');
    expect(texto(tester, 'camino-detalle'), 'estás en la recogida');
  });

  testWidgets('con el GPS malo o sin camino no inventa la hora', (
    tester,
  ) async {
    gps.lectura = const LecturaGps(LatLng(22.4067, -79.9647), 80);
    rutas.sinCamino = true;
    await abrir(tester);
    expect(
      texto(tester, 'camino-detalle'),
      'en línea recta · ubicación imprecisa',
    );
    gps.pasos.add(const LecturaGps(LatLng(22.4067, -79.9647), 10));
    await tester.pumpAndSettle();
    expect(texto(tester, 'camino-grande'), '1,0 km');
    expect(texto(tester, 'camino-detalle'), 'en línea recta');
  });

  testWidgets('«Cancelar», a la vista, pregunta siempre', (tester) async {
    await abrir(tester);
    await tocar(tester, 'boton-cancelar-viaje');
    await tocar(tester, 'confirmar-no');
    expect(pedidos.viajesCancelados, isEmpty);
    await tocar(tester, 'boton-cancelar-viaje');
    await tocar(tester, 'confirmar-si');
    expect(pedidos.viajesCancelados, ['s1']);
  });

  testWidgets('sin permiso de ubicación se puede trabajar igual', (
    tester,
  ) async {
    gps.fallo = const GpsNoDisponible('Sin permiso', ajustes: AjustesGps.app);
    await abrir(tester);
    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('boton-ya-llegue')), findsOneWidget);
  });

  testWidgets('sin red al decir «Ya llegué»: «Reintentar» no pregunta otra '
      'vez', (tester) async {
    pedidos.fallos['yaLlegue'] = [sinRed];
    await abrir(tester);
    await tocar(tester, 'boton-ya-llegue');
    await tocar(tester, 'confirmar-si');
    expect(
      find.text('Puede que Ana aún no lo sepa. Reintenta o llama.'),
      findsOneWidget,
    );
    for (final c in ['boton-ya-llegue', 'boton-llamar']) {
      expect(find.byKey(Key(c)).hitTestable(), findsOneWidget, reason: c);
    }
    final freno = pedidos.freno = Completer<void>();
    await tester.tap(find.text('Reintentar'));
    await tester.pump();
    expect(find.text('Avisando a Ana…'), findsOneWidget);
    pedidos.freno = null;
    freno.complete();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('error-viaje')), findsNothing);
    expect(find.byKey(const Key('boton-terminar')), findsOneWidget);
  });

  testWidgets('terminado: lo que le pagan, y de ahí a «Mi día»', (
    tester,
  ) async {
    await abrir(tester);
    await tocar(tester, 'boton-ya-llegue');
    await tocar(tester, 'confirmar-si');
    await tocar(tester, 'boton-terminar');
    await tocar(tester, 'confirmar-si');
    expect(find.text('Te paga'), findsOneWidget);
    expect(find.text('150 CUP'), findsOneWidget);
    expect(find.text('Con Ana Torres'), findsOneWidget);
    await tocar(tester, 'ver-mi-dia');
    expect(find.byKey(const Key('viaje-terminado')), findsNothing);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('sin-solicitudes')), findsOneWidget);
  });
}
