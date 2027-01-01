import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

import 'conductor_test.dart' show conductor;
import 'falsos.dart';
import 'pedidos_falso.dart';
import 'pedir_test.dart' show tocar;
import 'solicitudes_mapa_test.dart' show cerca, clave, lejos, solicitud;

/// Lo que dibuja el pin de destino en el mapa, y no el de la hoja.
final Finder _destino = find.byWidgetPredicate(
  (w) => w is Icon && w.icon == Icons.location_on && w.size == 40,
);

/// Entre lo de arriba (la tarjeta y el aviso, con lo que miden de verdad) y lo que va pegado a la hoja.
(double, double) _hueco(WidgetTester tester, {String? aviso}) {
  final tarjeta = tester.getRect(
    find
        .ancestor(
          of: clave('titulo-disponible'),
          matching: find.byType(DecoratedBox),
        )
        .first,
  );
  final arriba = aviso == null
      ? tarjeta.bottom
      : tester.getRect(clave(aviso)).bottom;
  return (arriba, tester.getRect(clave('boton-centrar')).top);
}

void _dentro(WidgetTester tester, Iterable<Finder> puntos, {String? aviso}) {
  final (arriba, abajo) = _hueco(tester, aviso: aviso);
  for (final f in puntos) {
    final r = tester.getRect(f);
    final cual = '$f en $r; hueco de $arriba a $abajo';
    expect(r.top, greaterThanOrEqualTo(arriba - 1), reason: cual);
    expect(r.bottom, lessThanOrEqualTo(abajo + 1), reason: cual);
    expect(r.left, greaterThanOrEqualTo(0), reason: cual);
    expect(r.right, lessThanOrEqualTo(tester.view.physicalSize.width));
  }
}

void main() {
  setUpAll(letraReal);

  for (final (ancho, alto, escala) in [
    (360.0, 640.0, 1.0),
    (360.0, 640.0, 1.4),
    (393.0, 851.0, 1.0),
    (393.0, 851.0, 1.4),
  ]) {
    final como =
        '${ancho.round()} × ${alto.round()}, letra ${(escala * 100).round()} %';

    testWidgets('recogida y destino, enteros en el mapa que se ve: $como', (
      tester,
    ) async {
      movil(tester, ancho: ancho, alto: alto);
      final pedidos = PedidosFalso()..cercanas = [solicitud('s1', cerca)];
      await conductor(tester, pedidos, escala: escala);
      _dentro(tester, [clave('punto-s1'), _destino]);

      // Llega otra: el aviso quita mapa y siguen a la vista.
      pedidos.cercanas = [solicitud('s1', cerca), solicitud('s2', lejos)];
      await tester.pump(const Duration(seconds: 61));
      await tester.pumpAndSettle();
      _dentro(tester, [clave('punto-s1'), _destino], aviso: 'ver-nuevas');
      expect(find.text('a 400 m').hitTestable(), findsOneWidget);
      expect(clave('ofrecer-en-mapa').hitTestable(), findsOneWidget);

      // Y al pasar a la nueva.
      await tocar(tester, 'ver-nuevas');
      _dentro(tester, [clave('punto-s2'), _destino]);
      expect(clave('solicitud-siguiente').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('con el destino al norte, el pin tampoco se tapa: $como', (
      tester,
    ) async {
      movil(tester, ancho: ancho, alto: alto);
      await conductor(
        tester,
        PedidosFalso()
          ..cercanas = [solicitud('s1', const LatLng(22.3500, -79.9605))],
        escala: escala,
      );
      _dentro(tester, [clave('punto-s1'), _destino]);
    });

    testWidgets('lo que no cabe en la hoja se ve al subirla: $como', (
      tester,
    ) async {
      movil(tester, ancho: ancho, alto: alto);
      await conductor(
        tester,
        PedidosFalso()..cercanas = [solicitud('s1', cerca)],
        escala: escala,
      );
      await tester.tap(clave('asa-hoja'));
      await tester.pumpAndSettle();
      for (final t in [
        'Recoger en',
        'Llevar a',
        'Las distancias son en línea recta. El punto exacto lo verás si te eligen.',
      ]) {
        await tester.ensureVisible(find.text(t));
        await tester.pumpAndSettle();
        expect(find.text(t).hitTestable(), findsOneWidget, reason: t);
      }
    });

    testWidgets('con un viaje en marcha se ve la recogida: $como', (
      tester,
    ) async {
      movil(tester, ancho: ancho, alto: alto);
      final pedidos = PedidosFalso(reloj: tester.binding.clock.now)
        ..cercanas = [solicitud('s1', cerca), solicitud('s2', lejos)]
        ..asignarme('s1', recogida: lejos);
      await conductor(tester, pedidos, escala: escala);
      _dentro(tester, [find.byIcon(Icons.hail)]);
    });
  }

  testWidgets('si él movió el mapa, el aviso no se lo cambia', (tester) async {
    movil(tester, alto: 640);
    final pedidos = PedidosFalso()..cercanas = [solicitud('s1', cerca)];
    await conductor(tester, pedidos, escala: 1.4);
    await tester.dragFrom(const Offset(120, 170), const Offset(70, 30));
    await tester.pumpAndSettle();
    final antes = tester.getCenter(clave('punto-s1')).dx;
    pedidos.cercanas = [solicitud('s1', cerca), solicitud('s2', lejos)];
    await tester.pump(const Duration(seconds: 61));
    await tester.pumpAndSettle();
    expect(clave('ver-nuevas'), findsOneWidget);
    expect(tester.getCenter(clave('punto-s1')).dx, antes);
  });

  testWidgets(
    'sin red caben el aviso y los puntos; el resto, al subir la hoja',
    (tester) async {
      movil(tester, alto: 640);
      final pedidos = PedidosFalso()..cercanas = [solicitud('s1', cerca)];
      await conductor(tester, pedidos, escala: 1.4);
      pedidos.fallos['cercanas'] = [sinRed];
      await tocar(tester, 'boton-actualizar-solicitudes');
      _dentro(tester, [clave('punto-s1'), _destino], aviso: 'sin-conexion');
      await tester.tap(clave('asa-hoja'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(clave('fallo-solicitudes'));
      await tester.pumpAndSettle();
      expect(clave('fallo-solicitudes').hitTestable(), findsOneWidget);
    },
  );
}
