import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/features/pedidos/pedido.dart';
import 'package:soliciviajemoto/features/pedidos/pedidos_repositorio.dart';

import 'conductor_test.dart' show cercana, conductor, mia;
import 'falsos.dart';
import 'pedidos_falso.dart';
import 'pedir_test.dart' show tocar;

SolicitudCercana paraMi({DateTime? hasta, MiOferta? oferta}) =>
    SolicitudCercana(
      id: 'mia',
      distancia: 900,
      caducaEn: DateTime(2100),
      referencia: 'Portal azul',
      destino: 'Terminal de ómnibus',
      recogida: const LatLng(22.4100, -79.9605),
      destinoPunto: const LatLng(22.4325, -79.9605),
      oferta: oferta,
      paraTi: true,
      soloTuyaHasta: hasta,
    );

String ventaja(WidgetTester tester) => tester
    .widget<Text>(
      find.descendant(
        of: find.byKey(const Key('ventaja')),
        matching: find.byType(Text),
      ),
    )
    .data!;

/// Los de la etiqueta: «Te eligió a ti · 42 s».
int segundos(WidgetTester tester) => int.parse(
  RegExp(r'· (\d+) s$')
      .firstMatch(
        tester.widget<Etiqueta>(find.byKey(const Key('te-eligio'))).texto,
      )!
      .group(1)!,
);

void main() {
  test('la ventaja se cuenta desde que se preguntó, y sin dato no hay', () {
    const base = {
      'id': 's1',
      'distancia_m': 400,
      'caduca_en': '2026-12-22T15:30:00+00:00',
    };
    final pedida = DateTime(2026, 12, 22, 11);
    final s = SolicitudCercana.desde(const {
      ...base,
      'para_ti': true,
      'ventaja_s': 42,
    }, pedida: pedida);
    expect(s.paraTi, isTrue);
    expect(s.soloTuyaHasta, pedida.add(const Duration(seconds: 42)));
    // Al ofrecer no se olvida.
    expect(s.conOferta(mia()).paraTi, isTrue);
    expect(s.conOferta(mia()).soloTuyaHasta, s.soloTuyaHasta);

    // La base sin la columna nueva, y la de quien no fue elegido.
    final sinDato = SolicitudCercana.desde(const {
      ...base,
      'para_ti': true,
    }, pedida: pedida);
    expect((sinDato.paraTi, sinDato.soloTuyaHasta), (true, null));
    final otra = SolicitudCercana.desde(const {
      ...base,
      'para_ti': false,
      'ventaja_s': null,
    }, pedida: pedida);
    expect((otra.paraTi, otra.soloTuyaHasta), (false, null));
  });

  testWidgets('el aviso la trae al momento, primera y con la cuenta; al acabar '
      'lo dice', (tester) async {
    movil(tester, alto: 1400);
    final avisos = AvisosFalsos();
    final pedidos = PedidosFalso()..cercanas = [cercana('s1')];
    await conductor(tester, pedidos, avisos: avisos, lista: true);
    expect(find.byKey(const Key('te-eligio')), findsNothing);

    pedidos.cercanas = [
      paraMi(
        hasta: tester.binding.clock.now().add(const Duration(seconds: 50)),
      ),
      cercana('s1'),
    ];
    avisos.emitir(const Aviso(TipoAviso.pedido, 'mia'));
    await tester.pumpAndSettle();
    expect(pedidos.veces('cercanas'), 2);
    // Se dice al momento, sin mover lo que miraba.
    expect(find.text('Te eligió a ti, a 900 m · ver'), findsOneWidget);
    expect(find.byKey(const Key('solicitud-mia')), findsNothing);
    await tocar(tester, 'ver-nuevas');
    expect(find.byKey(const Key('ver-nuevas')), findsNothing);
    expect(
      tester.getTopLeft(find.byKey(const Key('solicitud-mia'))).dy,
      lessThan(tester.getTopLeft(find.byKey(const Key('solicitud-s1'))).dy),
    );
    expect(segundos(tester), inInclusiveRange(48, 50));

    await tester.pump(const Duration(seconds: 10));
    expect(segundos(tester), inInclusiveRange(38, 41));
    await tester.pump(const Duration(seconds: 45));
    await tester.pumpAndSettle();
    expect(find.text('Te eligió a ti'), findsOneWidget);
    // Al abrirla, suyo es el botón amarillo.
    await tocar(tester, 'solicitud-mia');
    expect(find.byKey(const Key('ficha-mia')), findsOneWidget);
    expect(
      tester.widget<Boton>(find.byKey(const Key('ofrecer-en-mapa'))).tipo,
      TipoBoton.primario,
    );
  });

  testWidgets(
    'si no se sabe cuánto queda, no se dice; y ya ofrecida, tampoco',
    (tester) async {
      movil(tester, alto: 1400);
      final pedidos = PedidosFalso()..cercanas = [paraMi()];
      await conductor(tester, pedidos);
      expect(find.text('Te eligió a ti'), findsOneWidget);

      pedidos.cercanas = [
        paraMi(
          hasta: tester.binding.clock.now().add(const Duration(minutes: 1)),
          oferta: mia(),
        ),
      ];
      await tocar(tester, 'boton-actualizar-solicitudes');
      expect(find.text('Te eligió a ti'), findsOneWidget);
      // Ni al volver a la oferta enviada.
      await tocar(tester, 'ofrecer-en-mapa');
      expect(find.byKey(const Key('te-eligio')), findsOneWidget);
      expect(find.byKey(const Key('ventaja')), findsNothing);
    },
  );

  testWidgets('si llega el aviso durante una consulta, se repite', (
    tester,
  ) async {
    movil(tester);
    final avisos = AvisosFalsos();
    final pedidos = PedidosFalso()..cercanas = [cercana('s1')];
    await conductor(tester, pedidos, avisos: avisos);
    final freno = pedidos.freno = Completer();
    await tester.pump(const Duration(seconds: 61));
    expect(pedidos.veces('cercanas'), 2);
    avisos
      ..emitir(const Aviso(TipoAviso.pedido, 'mia'))
      ..emitir(const Aviso(TipoAviso.pedido, 'mia'));
    await tester.pump();
    expect(pedidos.veces('cercanas'), 2);
    pedidos.freno = null;
    freno.complete();
    await tester.pumpAndSettle();
    expect(pedidos.veces('cercanas'), 3);
  });

  testWidgets('con la lista tapada no gasta; al volver se pide aunque sea '
      'reciente', (tester) async {
    movil(tester);
    final avisos = AvisosFalsos();
    final pedidos = PedidosFalso()..cercanas = [cercana('s1')];
    await conductor(tester, pedidos, avisos: avisos);
    await tocar(tester, 'destino-2');
    await tocar(tester, 'destino-0');
    expect(pedidos.veces('cercanas'), 1);

    await tocar(tester, 'destino-2');
    avisos.emitir(const Aviso(TipoAviso.pedido, 'mia'));
    await tester.pumpAndSettle();
    expect(pedidos.veces('cercanas'), 1);
    pedidos.cercanas = [paraMi(), cercana('s1')];
    await tocar(tester, 'destino-0');
    expect(pedidos.veces('cercanas'), 2);
    expect(find.byKey(const Key('ver-nuevas')), findsOneWidget);
    await tocar(tester, 'ver-nuevas');
    expect(find.text('Te eligió a ti'), findsOneWidget);
    expect(find.byKey(const Key('ficha-mia')), findsOneWidget);
  });

  testWidgets('lo dicen también el mapa y la pantalla de ofrecer', (
    tester,
  ) async {
    movil(tester);
    final pedidos = PedidosFalso()
      ..cercanas = [
        paraMi(
          hasta: tester.binding.clock.now().add(const Duration(minutes: 1)),
        ),
      ];
    await conductor(tester, pedidos);
    expect(find.byKey(const Key('te-eligio')), findsOneWidget);
    expect(segundos(tester), greaterThan(40));
    // La acción sigue a la vista con la hoja recogida.
    expect(
      find.byKey(const Key('ofrecer-en-mapa')).hitTestable(),
      findsOneWidget,
    );
    await tocar(tester, 'ofrecer-en-mapa');
    expect(find.byKey(const Key('te-eligio')), findsOneWidget);
    expect(ventaja(tester), startsWith('Solo tú la ves durante'));
    await tester.pump(const Duration(seconds: 61));
    expect(ventaja(tester), 'Los demás conductores ya pueden verla.');
  });

  for (final tema in Brightness.values) {
    for (final (escala, ancho, alto) in [
      (1.4, 360.0, 640.0),
      (2.0, 360.0, 780.0),
      (1.4, 780.0, 360.0),
      (2.0, 780.0, 360.0),
    ]) {
      testWidgets(
        'cabe: letra ${(escala * 100).round()} %, ${ancho.round()} × ${alto.round()}, ${tema.name}',
        (tester) async {
          movil(tester, alto: alto, ancho: ancho);
          tester.platformDispatcher.platformBrightnessTestValue = tema;
          addTearDown(
            tester.platformDispatcher.clearPlatformBrightnessTestValue,
          );
          final pedidos = PedidosFalso()
            ..cercanas = [
              paraMi(
                hasta: tester.binding.clock.now().add(
                  const Duration(minutes: 1),
                ),
              ),
            ];
          await conductor(tester, pedidos, escala: escala);
          expect(tester.takeException(), isNull);
          expect(find.byKey(const Key('te-eligio')), findsOneWidget);
          expect(tester.takeException(), isNull);
          await tocar(tester, 'ofrecer-en-mapa');
          expect(find.byKey(const Key('te-eligio')), findsOneWidget);
          expect(tester.takeException(), isNull);
        },
      );
    }
  }
}
