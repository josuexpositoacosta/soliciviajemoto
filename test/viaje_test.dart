import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/features/pedidos/compartir_viaje.dart';
import 'package:soliciviajemoto/features/pedidos/pedido.dart';
import 'package:soliciviajemoto/features/pedidos/pedidos_repositorio.dart';
import 'package:soliciviajemoto/features/pedidos/telefono.dart';

import 'falsos.dart';
import 'ofertas_test.dart' show conPedido, oferta, plano;
import 'pedido_sin_red_test.dart' show clave, reabrir;
import 'pedidos_falso.dart';
import 'pedir_test.dart' show tocar;

/// El cliente con el viaje s1 ya acordado y su pantalla abierta.
Future<PedidosFalso> enViaje(
  WidgetTester tester, {
  AvisosFalsos? avisos,
  TelefonoFalso? telefono,
  RutasFalsas? rutas,
  double escala = 1,
}) async {
  final pedidos = PedidosFalso()..ofertas['s1'] = [oferta('o1', 150)];
  await conPedido(
    tester,
    pedidos,
    avisos: avisos,
    telefono: telefono,
    rutas: rutas,
    escala: escala,
  );
  // Sin avisos en vivo, las ofertas se consultan a los 3 s.
  if (avisos?.conecta == false) await tester.pump(const Duration(seconds: 3));
  await tocar(tester, 'elegir-o1');
  expect(find.byKey(const Key('viaje-nombre')), findsOneWidget);
  return pedidos;
}

void main() {
  testWidgets('con la hoja recogida se ve quién viene, cuándo y Llamar', (
    tester,
  ) async {
    movil(tester, alto: 640);
    await enViaje(tester);
    for (final c in [
      'viaje-nombre',
      'que-buscar',
      'boton-llamar',
      'boton-sms',
      'boton-compartir',
      'mas-opciones',
    ]) {
      expect(find.byKey(Key(c)).hitTestable(), findsOneWidget, reason: c);
    }
    expect(find.text('© OpenStreetMap').hitTestable(), findsOneWidget);
    expect(find.byKey(const Key('boton-volver')).hitTestable(), findsOneWidget);
  });

  testWidgets('dice cuándo llega y el tiempo baja sin gastar datos', (
    tester,
  ) async {
    movil(tester);
    final pedidos = await enViaje(tester);
    expect(find.text('Yunior llega en 3 min'), findsOneWidget);
    final antes = pedidos.llamadas.length;
    await tester.pump(const Duration(seconds: 90));
    await tester.pump();
    expect(find.text('Yunior llega en 2 min'), findsOneWidget);
    await tester.pump(const Duration(minutes: 5));
    await tester.pump();
    expect(find.textContaining('Yunior dijo que llegaba a las'), findsOne);
    expect(pedidos.llamadas.length, antes);
  });

  testWidgets('«Tu conductor ya llegó» sale en vivo y también en el inicio', (
    tester,
  ) async {
    movil(tester);
    final avisos = AvisosFalsos();
    final pedidos = await enViaje(tester, avisos: avisos);
    expect(find.text('Yunior ya llegó'), findsNothing);
    expect(find.bySemanticsLabel(RegExp('Paso 1 de 3.*ahora')), findsOne);
    pedidos.llegar('s1', tester.binding.clock.now());
    avisos.emitir(const Aviso(TipoAviso.viaje, 's1'));
    await tester.pumpAndSettle();
    expect(find.text('Yunior ya llegó').hitTestable(), findsOneWidget);
    expect(find.text('P123456').hitTestable(), findsOneWidget);
    expect(find.textContaining('Desde la'), findsOneWidget);
    expect(find.byKey(const Key('conductor-llego')), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('Paso 2 de 3.*ahora')), findsOne);
    expect(find.byKey(const Key('estado-viaje')), findsNothing);
    await tocar(tester, 'boton-volver');
    expect(find.text('Tu conductor ya llegó'), findsOneWidget);
    expect(avisos.abiertos, 0);
  });

  testWidgets('sin avisos en vivo lo mira cada minuto; detrás, nunca', (
    tester,
  ) async {
    movil(tester);
    final avisos = AvisosFalsos()..conecta = false;
    final pedidos = await enViaje(tester, avisos: avisos);
    final antes = pedidos.veces('solicitud');
    pedidos.llegar('s1', tester.binding.clock.now());
    await tester.pump(const Duration(seconds: 61));
    await tester.pumpAndSettle();
    expect(pedidos.veces('solicitud'), antes + 1);
    expect(find.text('Yunior ya llegó'), findsOneWidget);
    await plano(tester, delante: false);
    await tester.pump(const Duration(minutes: 5));
    expect(pedidos.veces('solicitud'), antes + 1);
  });

  testWidgets('terminar pregunta, aguanta un corte y no se repite', (
    tester,
  ) async {
    movil(tester);
    final pedidos = await enViaje(tester);
    pedidos.fallos['terminar'] = [sinRed];
    // Está en «Más», para no tocarlo sin querer.
    expect(find.byKey(const Key('boton-terminar')), findsNothing);
    await tocar(tester, 'mas-opciones');
    await tocar(tester, 'boton-terminar');
    expect(find.text('¿Terminó el viaje?'), findsOneWidget);
    await tocar(tester, 'confirmar-no');
    expect(pedidos.veces('terminar'), 0);
    await tocar(tester, 'mas-opciones');
    await tocar(tester, 'boton-terminar');
    await tocar(tester, 'confirmar-si');
    expect(find.byKey(const Key('error-viaje')).hitTestable(), findsOneWidget);
    expect(find.byKey(const Key('viaje-nombre')), findsOneWidget);

    // Ya dijo que sí: «Reintentar» lo repite sin preguntar.
    final freno = pedidos.freno = Completer<void>();
    await tester.tap(find.byKey(const Key('boton-reintentar')).hitTestable());
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byKey(const Key('cerrando-viaje')), findsOneWidget);
    expect(find.byKey(const Key('boton-reintentar')), findsNothing);
    await tester.tap(
      find.byKey(const Key('mas-opciones')),
      warnIfMissed: false,
    );
    await tester.pump(const Duration(seconds: 1));
    expect(find.byKey(const Key('boton-terminar')), findsNothing);
    expect(pedidos.veces('terminar'), 2);
    pedidos.freno = null;
    freno.complete();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('viaje-terminado')), findsOneWidget);
    expect(find.text('150 CUP'), findsOneWidget);
    expect((await guardado()).keys, isNot(contains(clave)));
  });

  testWidgets('cancelar está en «Más opciones» y pregunta', (tester) async {
    movil(tester);
    final pedidos = await enViaje(tester);
    expect(find.byKey(const Key('boton-cancelar-viaje')), findsNothing);
    await tocar(tester, 'mas-opciones');
    await tocar(tester, 'boton-cancelar-viaje');
    expect(pedidos.veces('cancelar'), 0);
    await tocar(tester, 'confirmar-si');
    expect(pedidos.solicitudes['s1']!.estado, EstadoSolicitud.cancelada);
    expect(find.text('Este pedido está cancelado'), findsOneWidget);
  });

  testWidgets('si el conductor ya lo había cerrado, enseña cómo quedó', (
    tester,
  ) async {
    movil(tester);
    final pedidos = await enViaje(tester);
    pedidos.solicitudes['s1'] = pedidos.solicitudes['s1']!.conEstado(
      EstadoSolicitud.completada,
    );
    pedidos.fallos['cancelar'] = [
      const PedidoFallido(MotivoFallo.yaNoSePuede, 'Ese viaje ya terminó'),
    ];
    await tocar(tester, 'mas-opciones');
    await tocar(tester, 'boton-cancelar-viaje');
    await tocar(tester, 'confirmar-si');
    expect(find.byKey(const Key('viaje-terminado')), findsOneWidget);
  });

  testWidgets('sin red, al reabrir se ve el viaje y se puede llamar', (
    tester,
  ) async {
    movil(tester);
    await enViaje(tester);
    final memoria = await guardado();
    await tester.pumpWidget(const SizedBox());
    final telefono = TelefonoFalso();
    await arrancar(
      tester,
      AuthFalso(conSesion: AuthFalso.yunior),
      pedidos: PedidosFalso()..fallos['enCurso'] = [sinRed, sinRed, sinRed],
      avisos: AvisosFalsos()..conecta = false,
      telefono: telefono,
      memoria: memoria,
    );
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpAndSettle();
    await tocar(tester, 'pedido-en-curso');
    expect(find.text('P123456'), findsOneWidget);
    expect(find.byKey(const Key('viaje-sin-comprobar')), findsOneWidget);
    await tocar(tester, 'boton-llamar');
    expect(telefono.llamadas, ['tel +53 5 123 4567']);
  });

  testWidgets('la copia con los datos del conductor se va al cerrarse', (
    tester,
  ) async {
    movil(tester);
    await enViaje(tester);
    expect((await guardado())[clave].toString(), contains('P123456'));
    // El servidor ya no lo tiene.
    await reabrir(tester, PedidosFalso());
    expect((await guardado()).keys, isNot(contains(clave)));
  });

  testWidgets('compartir enseña el texto antes y lo manda tal cual', (
    tester,
  ) async {
    movil(tester);
    final telefono = TelefonoFalso();
    await enViaje(tester, telefono: telefono);
    await tocar(tester, 'boton-compartir');
    expect(find.textContaining('Solo este texto'), findsOneWidget);
    expect(find.textContaining('chapa P123456'), findsOneWidget);
    await tocar(tester, 'confirmar-no');
    expect(telefono.llamadas, isEmpty);
    await tocar(tester, 'boton-compartir');
    await tocar(tester, 'confirmar-si');
    expect(
      telefono.llamadas.single,
      startsWith(
        'compartir Voy en moto con Yunior Pérez (Suzuki GN 125, roja, chapa P123456) a Hospital Arnaldo Milián. Recogida: ',
      ),
    );
    // Ni enlaces ni el teléfono de otra persona.
    expect(telefono.llamadas.single, isNot(contains('http')));
    expect(telefono.llamadas.single, isNot(contains('+53')));
  });

  test('el texto para compartir aguanta los datos que falten', () {
    final v = Viaje(
      id: 's1',
      estado: EstadoSolicitud.asignada,
      soyConductor: false,
      nombre: 'Ana',
      precio: 100,
      moneda: 'CUP',
      recogidaEn: DateTime(2026, 12, 22, 15, 5),
      recogida: const LatLng(22.4, -79.9),
    );
    expect(
      textoParaCompartir(v, de24: true),
      'Voy de viaje con Ana. Recogida: 22/12 a las 15:05',
    );
  });

  test('la dirección para la app de mapas lleva el punto y el nombre', () {
    expect(
      uriMapa(const LatLng(22.4, -79.9), 'Hospital (nuevo)').toString(),
      'geo:22.4,-79.9?q=22.4,-79.9(Hospital%20%20nuevo)',
    );
  });

  for (final tema in Brightness.values) {
    for (final (escala, ancho, alto) in [
      (1.0, 360.0, 640.0),
      (1.4, 360.0, 640.0),
      (2.0, 360.0, 780.0),
      (1.4, 780.0, 360.0),
      (2.0, 780.0, 360.0),
    ]) {
      testWidgets(
        'P08 cabe: letra ${(escala * 100).round()} %, ${ancho.round()} × ${alto.round()}, ${tema.name}',
        (tester) async {
          movil(tester, alto: alto, ancho: ancho);
          tester.platformDispatcher.platformBrightnessTestValue = tema;
          addTearDown(
            tester.platformDispatcher.clearPlatformBrightnessTestValue,
          );
          final avisos = AvisosFalsos();
          final pedidos = await enViaje(tester, avisos: avisos, escala: escala);
          expect(tester.takeException(), isNull);
          // Llamar y la chapa, a la vista sin mover la hoja.
          if (alto > ancho) {
            for (final c in ['boton-llamar', 'que-buscar', 'mas-opciones']) {
              expect(
                find.byKey(Key(c)).hitTestable(),
                findsOneWidget,
                reason: c,
              );
            }
          }
          pedidos.llegar('s1', tester.binding.clock.now());
          avisos.emitir(const Aviso(TipoAviso.viaje, 's1'));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          for (final boton in [
            'boton-llamar',
            'boton-sms',
            'mas-opciones',
            'boton-compartir',
          ]) {
            expect(
              tester.getSize(find.byKey(Key(boton))).height,
              greaterThanOrEqualTo(48),
              reason: boton,
            );
          }
          await tocar(tester, 'boton-compartir');
          expect(tester.takeException(), isNull);
          await tocar(tester, 'confirmar-no');
          await tocar(tester, 'mas-opciones');
          expect(tester.takeException(), isNull);
          for (final fila in [
            'boton-terminar',
            'mapas-recogida',
            'boton-cancelar-viaje',
          ]) {
            expect(
              tester.getSize(find.byKey(Key(fila))).height,
              greaterThanOrEqualTo(48),
              reason: fila,
            );
          }
          // Y la pantalla de terminado.
          await tocar(tester, 'boton-terminar');
          await tocar(tester, 'confirmar-si');
          expect(tester.takeException(), isNull);
          expect(find.byKey(const Key('boton-al-inicio')), findsOneWidget);
        },
      );
    }
  }
}
