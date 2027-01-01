import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/core/mapa/encuadre.dart';
import 'package:soliciviajemoto/core/mapa/mapa_cuba.dart';
import 'package:soliciviajemoto/features/pedidos/formato.dart';
import 'package:soliciviajemoto/features/pedidos/mi_dia.dart';
import 'package:soliciviajemoto/features/pedidos/pedido.dart';
import 'package:soliciviajemoto/features/pedidos/pedidos_repositorio.dart';

import 'conductor_test.dart' show conductor, deslizar, mia;
import 'falsos.dart';
import 'ofertas_test.dart' show plano;
import 'pedidos_falso.dart';
import 'pedir_test.dart' show tocar;

const _recogida = LatLng(22.4100, -79.9605);

SolicitudCercana conPuntos(
  String id, {
  LatLng recogida = _recogida,
  MiOferta? oferta,
}) => SolicitudCercana(
  id: id,
  distancia: 400,
  caducaEn: DateTime(2100),
  referencia: 'Portal de $id',
  destino: 'Destino de $id',
  recogida: recogida,
  destinoPunto: const LatLng(22.4325, -79.9605),
  oferta: oferta,
);

const _ganado = [
  Ganado(
    moneda: 'CUP',
    viajesHoy: 2,
    hoy: 450,
    viajesSemana: 6,
    semana: 1500.5,
  ),
  Ganado(moneda: 'USD', viajesHoy: 1, hoy: 5, viajesSemana: 1, semana: 5),
];

/// Está en su pestaña; mientras esta solo tenga un botón, detrás de él.
Future<void> _abrirDia(WidgetTester tester) async {
  await tocar(tester, 'destino-1');
  if (find.byKey(const Key('ir-a-mi-dia')).evaluate().isNotEmpty) {
    await tocar(tester, 'ir-a-mi-dia');
  }
}

void main() {
  group('C5 · solicitudes en el mapa', () {
    testWidgets('el mapa es lo primero; tocar otra enseña solo la suya', (
      tester,
    ) async {
      movil(tester);
      final pedidos = PedidosFalso()
        ..cercanas = [
          conPuntos('s1'),
          conPuntos('s2', recogida: const LatLng(22.4100, -79.9900)),
        ];
      await conductor(tester, pedidos);
      expect(find.byType(FlutterMap), findsOneWidget);
      expect(pedidos.veces('cercanas'), 1);
      expect(find.byKey(const Key('ficha-s1')), findsOneWidget);
      // Solo se calcula en la que se queda mirando.
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect(
        find.textContaining(RegExp(r'^Viaje de unos .+ km · ahora$')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('ofrecer-en-mapa')).hitTestable(),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const Key('punto-s2')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ficha-s2')), findsOneWidget);
      expect(find.byKey(const Key('ficha-s1')), findsNothing);

      await tocar(tester, 'ofrecer-en-mapa');
      expect(find.text('¿Cuánto cobras?'), findsOneWidget);
      expect(find.text('Cerca de Calle Maceo'), findsWidgets);
      // El mapa pequeño, con los dos puntos.
      expect(find.byType(FlutterMap), findsOneWidget);
      expect(find.byIcon(Icons.location_on), findsWidgets);
      expect(pedidos.veces('cercanas'), 1);
    });

    testWidgets('se renueva cada minuto solo mientras se ve', (tester) async {
      movil(tester);
      final pedidos = PedidosFalso()
        ..cercanas = [conPuntos('s1'), conPuntos('s2')];
      await conductor(tester, pedidos);
      await tester.pump(const Duration(seconds: 61));
      await tester.pumpAndSettle();
      expect(pedidos.veces('cercanas'), 2);
      await plano(tester, delante: false);
      await tester.pump(const Duration(minutes: 5));
      expect(pedidos.veces('cercanas'), 2);
      await plano(tester, delante: true);
      await tocar(tester, 'ofrecer-en-mapa');
      final antes = pedidos.veces('cercanas');
      await tester.pump(const Duration(minutes: 5));
      expect(pedidos.veces('cercanas'), antes);
    });

    testWidgets('dos en el mismo punto: un marcador que las pasa', (
      tester,
    ) async {
      movil(tester);
      final pedidos = PedidosFalso()
        ..cercanas = [conPuntos('s1'), conPuntos('s2')];
      await conductor(tester, pedidos);
      expect(find.text('1 de 2'), findsOneWidget);
      await tester.tap(find.byKey(const Key('punto-s1')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ficha-s2')), findsOneWidget);
      await tocar(tester, 'solicitud-siguiente');
      expect(find.byKey(const Key('ficha-s1')), findsOneWidget);
      await deslizar(tester, 200);
      expect(find.byKey(const Key('ficha-s2')), findsOneWidget);
    });

    testWidgets('si la que mira desaparece, lo dice; sin ninguna, también', (
      tester,
    ) async {
      movil(tester);
      final pedidos = PedidosFalso()
        ..cercanas = [conPuntos('s1'), conPuntos('s2')];
      await conductor(tester, pedidos);
      await tocar(tester, 'solicitud-siguiente');
      pedidos.cercanas = [conPuntos('s1')];
      await tester.pump(const Duration(seconds: 61));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ya-no-esta')), findsOneWidget);
      // No pone otra debajo del dedo.
      expect(find.byKey(const Key('ficha-s1')), findsNothing);
      expect(find.byKey(const Key('ofrecer-en-mapa')), findsNothing);
      await tocar(tester, 'ver-otra');
      expect(find.byKey(const Key('ficha-s1')), findsOneWidget);
      pedidos.cercanas = const [];
      await tester.pump(const Duration(seconds: 61));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('sin-solicitudes')), findsOneWidget);
    });

    testWidgets('elegido mientras mira el mapa: se lo dice', (tester) async {
      movil(tester);
      final avisos = AvisosFalsos();
      final pedidos = PedidosFalso()
        ..cercanas = [conPuntos('s1', oferta: mia())];
      await conductor(tester, pedidos, avisos: avisos);
      pedidos.asignarme('s1');
      avisos.emitir(const Aviso(TipoAviso.viaje, 's1'));
      await tester.pumpAndSettle();
      expect(find.text('Ana te eligió'), findsOneWidget);
      // Ni mapa ni nada que distraiga.
      expect(find.byType(FlutterMap), findsNothing);
      await tocar(tester, 'abrir-elegido');
      expect(find.text('Ana Torres'), findsOneWidget);
      await tocar(tester, 'boton-volver');
      expect(find.text('Tu viaje con Ana'), findsOneWidget);
      expect(find.byKey(const Key('te-eligieron')), findsNothing);
    });
  });

  group('C6 · «Ya llegué»', () {
    testWidgets('avisa una vez, aguanta un corte y deja paso a terminar', (
      tester,
    ) async {
      movil(tester);
      final pedidos = PedidosFalso()
        ..cercanas = [conPuntos('s1')]
        ..fallos['yaLlegue'] = [sinRed]
        ..guardarAntesDeFallar = true
        ..asignarme('s1');
      await conductor(tester, pedidos);
      await tocar(tester, 'viaje-s1');
      expect(
        find.byKey(const Key('boton-ya-llegue')).hitTestable(),
        findsOneWidget,
      );
      await tocar(tester, 'boton-ya-llegue');
      expect(find.byKey(const Key('error-viaje')), findsOneWidget);
      expect(find.text('Reintentar'), findsOneWidget);
      final hora = pedidos.viajes['s1']!.llegadaEn;
      expect(hora, isNotNull);
      // Más tarde, y el servidor sigue con la primera hora.
      await tester.pump(const Duration(seconds: 30));
      await tocar(tester, 'boton-ya-llegue');
      expect(find.byKey(const Key('boton-ya-llegue')), findsNothing);
      expect(find.textContaining('Lo sabe desde la'), findsOneWidget);
      expect(pedidos.viajes['s1']!.llegadaEn, hora);
      await tocar(tester, 'boton-terminar');
      await tocar(tester, 'confirmar-si');
      expect(pedidos.viajesTerminados, ['s1']);
    });

    testWidgets('lejos de la recogida pregunta antes de avisar', (
      tester,
    ) async {
      movil(tester);
      final pedidos = PedidosFalso()
        ..cercanas = [conPuntos('s1')]
        ..asignarme('s1', recogida: const LatLng(22.4157, -79.9647));
      await conductor(tester, pedidos);
      await tocar(tester, 'viaje-s1');
      expect(find.bySemanticsLabel('Tú'), findsOneWidget);
      expect(find.bySemanticsLabel('Recogida'), findsWidgets);
      await tocar(tester, 'boton-ya-llegue');
      expect(find.text('¿Ya llegaste?'), findsOneWidget);
      expect(find.textContaining('estás a 1,0 km'), findsOneWidget);
      await tocar(tester, 'confirmar-no');
      expect(pedidos.veces('yaLlegue'), 0);
      await tocar(tester, 'boton-ya-llegue');
      await tocar(tester, 'confirmar-si');
      expect(pedidos.veces('yaLlegue'), 1);
      expect(find.byKey(const Key('boton-terminar')), findsOneWidget);
    });

    testWidgets('doble toque: una sola llamada', (tester) async {
      movil(tester);
      final pedidos = PedidosFalso()
        ..cercanas = [conPuntos('s1')]
        ..asignarme('s1');
      await conductor(tester, pedidos);
      await tocar(tester, 'viaje-s1');
      final freno = pedidos.freno = Completer<void>();
      final boton = find.byKey(const Key('boton-ya-llegue'));
      await tester.tap(boton);
      await tester.tap(boton, warnIfMissed: false);
      await tester.pump();
      expect(pedidos.veces('yaLlegue'), 1);
      expect(find.text('Avisando a Ana…'), findsOneWidget);
      pedidos.freno = null;
      freno.complete();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('boton-terminar')), findsOneWidget);
    });

    testWidgets('sin red, al reabrir se ve el viaje con su teléfono', (
      tester,
    ) async {
      movil(tester);
      final pedidos = PedidosFalso()
        ..cercanas = [conPuntos('s1')]
        ..asignarme('s1', telefono: '+53 5 765 4321');
      await conductor(tester, pedidos);
      expect(find.byKey(const Key('viaje-s1')), findsOneWidget);
      final memoria = await guardado();
      await tester.pumpWidget(const SizedBox());
      final telefono = TelefonoFalso();
      await conductor(
        tester,
        PedidosFalso()..fallos['viajes'] = [sinRed],
        avisos: AvisosFalsos()..conecta = false,
        telefono: telefono,
        memoria: memoria,
      );
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      await tocar(tester, 'viaje-s1');
      expect(find.byKey(const Key('viaje-sin-comprobar')), findsOneWidget);
      await tocar(tester, 'boton-llamar');
      expect(telefono.llamadas, ['tel +53 5 765 4321']);
    });
  });

  group('C7 · «Mi día»', () {
    testWidgets('se pide al abrir y al terminar un viaje, no en bucle', (
      tester,
    ) async {
      movil(tester);
      final pedidos = PedidosFalso()
        ..cercanas = [conPuntos('s1')]
        ..asignarme('s1');
      await conductor(tester, pedidos);
      expect(pedidos.veces('miDia'), 1);
      await tester.pump(const Duration(minutes: 10));
      await plano(tester, delante: false);
      await plano(tester, delante: true);
      expect(pedidos.veces('miDia'), 1);

      pedidos.ganado = _ganado;
      await tocar(tester, 'viaje-s1');
      await tocar(tester, 'mas-opciones');
      await tocar(tester, 'boton-terminar');
      await tocar(tester, 'confirmar-si');
      expect(pedidos.veces('miDia'), 2);
      expect(
        find.text('Hoy llevas 3 viajes y 450\u00A0CUP + 5\u00A0USD.'),
        findsOneWidget,
      );
      await tocar(tester, 'boton-al-inicio');

      await _abrirDia(tester);
      expect(find.text('450\u00A0CUP + 5\u00A0USD'), findsOneWidget);
      expect(find.text('3 viajes'), findsOneWidget);
      expect(find.text('7 viajes'), findsOneWidget);
      expect(find.text('1\u00A0500,50\u00A0CUP + 5\u00A0USD'), findsOneWidget);
      expect(pedidos.veces('miDia'), 2);
    });

    testWidgets('sin red enseña la copia y deja reintentar', (tester) async {
      movil(tester);
      await conductor(tester, PedidosFalso()..ganado = _ganado);
      final memoria = await guardado();
      await tester.pumpWidget(const SizedBox());
      final pedidos = PedidosFalso()..fallos['miDia'] = [sinRed];
      await conductor(tester, pedidos, memoria: memoria);
      await _abrirDia(tester);
      expect(find.text('450\u00A0CUP + 5\u00A0USD'), findsOneWidget);
      expect(find.byKey(const Key('fallo-mi-dia')), findsOneWidget);
      await tocar(tester, 'actualizar-mi-dia');
      expect(find.byKey(const Key('fallo-mi-dia')), findsNothing);
      expect(find.text('Sin viajes terminados'), findsNWidgets(2));
    });

    test('lo de ayer no pasa por hoy, ni lo de la otra semana por esta', () {
      // Domingo 20 y lunes 21.
      final domingo = MiDiaEstado(
        ganado: _ganado,
        hora: DateTime(2026, 12, 20, 23, 50),
      );
      expect(domingo.hoy(DateTime(2026, 12, 20, 23, 59))!.viajes, 3);
      expect(domingo.hoy(DateTime(2026, 12, 21, 0, 5)), isNull);
      expect(domingo.semana(DateTime(2026, 12, 21, 0, 5)), isNull);
      final martes = MiDiaEstado(ganado: _ganado, hora: DateTime(2026, 12, 22));
      expect(martes.hoy(DateTime(2026, 12, 23)), isNull);
      expect(martes.semana(DateTime(2026, 12, 27))!.viajes, 7);
      expect(const MiDiaEstado().hoy(DateTime(2026)), isNull);
    });
  });

  test('encuadra los puntos sin pasarse de zoom', () {
    const hueco = Size(260, 200);
    final uno = encuadrar([_recogida], hueco);
    expect(uno.zoom, MapaCuba.zoomInicial);
    expect(uno.centro.latitude, closeTo(_recogida.latitude, 1e-6));
    expect(uno.centro.longitude, closeTo(_recogida.longitude, 1e-6));
    final cerca = encuadrar([_recogida, const LatLng(22.42, -79.95)], hueco);
    final lejos = encuadrar([_recogida, const LatLng(22.9, -79.5)], hueco);
    expect(lejos.zoom, lessThan(cerca.zoom));
    expect(cerca.zoom, lessThan(MapaCuba.zoomInicial));
    expect(cerca.centro.longitude, closeTo(-79.95525, 1e-5));
    expect(encuadrar(const [], hueco).centro, MapaCuba.cuba);
  });

  test('la longitud del viaje se redondea y dice que es en línea recta', () {
    expect(largoTexto(80), 'Viaje de menos de 200 m en línea recta');
    expect(largoTexto(640), 'Viaje de unos 600 m en línea recta');
    expect(largoTexto(3180), 'Viaje de unos 3,2 km en línea recta');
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
        'mapa, oferta, viaje y «Mi día» caben: letra ${(escala * 100).round()} %, ${ancho.round()} × ${alto.round()}, ${tema.name}',
        (tester) async {
          movil(tester, alto: alto, ancho: ancho);
          tester.platformDispatcher.platformBrightnessTestValue = tema;
          addTearDown(
            tester.platformDispatcher.clearPlatformBrightnessTestValue,
          );
          final avisos = AvisosFalsos();
          final pedidos = PedidosFalso()
            ..ganado = _ganado
            ..cercanas = [conPuntos('s1', oferta: mia()), conPuntos('s2')];
          await conductor(tester, pedidos, avisos: avisos, escala: escala);
          expect(tester.takeException(), isNull);
          await _abrirDia(tester);
          expect(find.byKey(const Key('resumen-hoy')), findsOneWidget);
          expect(
            tester.getSize(find.byKey(const Key('actualizar-mi-dia'))).height,
            greaterThanOrEqualTo(48),
          );
          expect(tester.takeException(), isNull);
          await tester.binding.handlePopRoute();
          await tester.pumpAndSettle();
          await tocar(tester, 'destino-0');
          expect(tester.takeException(), isNull);
          for (final boton in [
            'ofrecer-en-mapa',
            'solicitud-siguiente',
            'punto-s1',
            'boton-centrar',
          ]) {
            expect(
              tester.getSize(find.byKey(Key(boton))).height,
              greaterThanOrEqualTo(48),
              reason: boton,
            );
          }
          await tocar(tester, 'ofrecer-en-mapa');
          expect(tester.takeException(), isNull);
          pedidos.asignarme('s1', telefono: '+53 5 765 4321');
          avisos.emitir(const Aviso(TipoAviso.viaje, 's1'));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          await tocar(tester, 'abrir-elegido');
          expect(tester.takeException(), isNull);
          await tocar(tester, 'boton-ya-llegue');
          expect(find.byKey(const Key('boton-ya-llegue')), findsNothing);
          expect(tester.takeException(), isNull);
        },
      );
    }
  }
}
