import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/features/pedidos/pedido.dart';

import 'conductor_test.dart' show conductor;
import 'falsos.dart';
import 'pedidos_falso.dart';
import 'pedir_test.dart' show tocar;

const cerca = LatLng(22.4100, -79.9605);
const lejos = LatLng(22.4400, -79.9900);

/// Siempre un objeto nuevo, como en cada refresco.
SolicitudCercana solicitud(String id, LatLng recogida) => SolicitudCercana(
  id: id,
  distancia: 400,
  caducaEn: DateTime(2100),
  referencia: 'Portal de $id',
  destino: 'Destino de $id',
  recogida: recogida,
  destinoPunto: const LatLng(22.3700, -79.9605),
);

void main() {
  (LatLng, double) camara(WidgetTester tester) {
    final c = tester
        .widget<FlutterMap>(find.byType(FlutterMap))
        .mapController!
        .camera;
    return (c.center, c.zoom);
  }

  Offset sitio(WidgetTester tester, String id) =>
      tester.getCenter(find.byKey(Key('punto-$id')));

  Future<PedidosFalso> abrir(
    WidgetTester tester,
    List<SolicitudCercana> lista,
  ) async {
    movil(tester);
    final pedidos = PedidosFalso()..cercanas = lista;
    await conductor(tester, pedidos);
    await tocar(tester, 'ver-solicitudes-en-mapa');
    return pedidos;
  }

  Future<void> refrescar(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 61));
    await tester.pumpAndSettle();
  }

  testWidgets('al abrir se ven todas y cuántas hay; al elegir, solo esa', (
    tester,
  ) async {
    await abrir(tester, [solicitud('s1', cerca), solicitud('s2', lejos)]);
    expect(find.text('2 solicitudes').hitTestable(), findsOneWidget);
    // Las dos en la parte del mapa que la hoja recogida no tapa.
    for (final id in ['s1', 's2']) {
      final p = sitio(tester, id);
      expect(p.dx, inInclusiveRange(0, 360), reason: id);
      expect(p.dy, inInclusiveRange(60, 420), reason: id);
    }
    final todas = camara(tester);

    await tester.tap(find.byKey(const Key('punto-s2')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ficha-s2')), findsOneWidget);
    expect(camara(tester), isNot(todas));
    // Sigue diciendo que hay otra.
    expect(find.text('2 solicitudes').hitTestable(), findsOneWidget);
  });

  testWidgets('el refresco no mueve el mapa si no cambió nada, ni antes ni '
      'después de elegir', (tester) async {
    final pedidos = await abrir(tester, [
      solicitud('s1', cerca),
      solicitud('s2', lejos),
    ]);
    final abierto = camara(tester);
    await tester.dragFrom(const Offset(180, 200), const Offset(60, 60));
    await tester.pumpAndSettle();
    final movido = camara(tester);
    expect(movido, isNot(abierto));
    // Las mismas en otro orden.
    pedidos.cercanas = [solicitud('s2', lejos), solicitud('s1', cerca)];
    await refrescar(tester);
    expect(pedidos.veces('cercanas'), 2);
    expect(camara(tester), movido);

    await tocar(tester, 'solicitud-siguiente');
    final elegida = camara(tester);
    expect(elegida, isNot(movido));
    pedidos.cercanas = [solicitud('s1', cerca), solicitud('s2', lejos)];
    await refrescar(tester);
    expect(camara(tester), elegida);
  });

  testWidgets('si llega otra sin haber elegido, se encuadra también; con una '
      'sola no se cuenta', (tester) async {
    final pedidos = await abrir(tester, [solicitud('s1', cerca)]);
    expect(find.textContaining('solicitudes'), findsNothing);
    final una = camara(tester);
    pedidos.cercanas = [solicitud('s1', cerca), solicitud('s2', lejos)];
    await refrescar(tester);
    expect(find.text('2 solicitudes'), findsOneWidget);
    expect(camara(tester), isNot(una));
    expect(sitio(tester, 's2').dy, inInclusiveRange(60, 420));
  });
}
