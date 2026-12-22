import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soliciviajemoto/features/pedidos/pedido.dart';
import 'package:soliciviajemoto/features/pedidos/pedidos_repositorio.dart';
import 'package:soliciviajemoto/features/perfil/transporte.dart';
import 'package:soliciviajemoto/features/ubicacion/ubicacion.dart';

import 'falsos.dart';
import 'pedidos_falso.dart';

Future<void> abrirPedir(
  WidgetTester tester, {
  PedidosFalso? pedidos,
  GpsFalso? gps,
  GeoFalso? geo,
  TeselasFalsas? teselas,
  double escala = 1,
}) async {
  await arrancar(
    tester,
    AuthFalso(conSesion: AuthFalso.yunior),
    pedidos: pedidos,
    gps: gps,
    geo: geo,
    teselas: teselas,
    escalaTexto: escala,
  );
  await tocar(tester, 'boton-pedir-moto');
}

Future<void> tocar(WidgetTester tester, String clave) async {
  final f = find.byKey(Key(clave));
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

Future<void> escribir(WidgetTester tester, String clave, String texto) async {
  final f = find.byKey(Key(clave));
  await tester.ensureVisible(f);
  await tester.enterText(f, texto);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('pide con lo escrito y pasa a las ofertas', (tester) async {
    movil(tester);
    final pedidos = PedidosFalso();
    await abrirPedir(tester, pedidos: pedidos);
    expect(find.text('Calle Independencia 52'), findsOneWidget);

    await escribir(tester, 'campo-destino', ' Hospital Arnaldo Milián ');
    await escribir(tester, 'campo-referencia', 'Portal verde');
    await tocar(tester, 'tipo-bicitaxi');
    await tocar(tester, 'anadir-nota');
    await escribir(tester, 'campo-nota', 'Llevo una maleta');
    await tocar(tester, 'boton-pedir-ofertas');

    final p = pedidos.pedidos.values.single;
    expect(p.destino, 'Hospital Arnaldo Milián');
    expect(p.referencia, 'Portal verde');
    expect(p.nota, 'Llevo una maleta');
    expect(p.tipo, TipoTransporte.bicitaxi);
    expect(p.hora, isNull);
    expect(p.ciudad, 'Santa Clara');
    expect(p.recogida, GpsFalso().lectura.punto);
    expect(find.text('Buscando ofertas'), findsOneWidget);
    expect(find.textContaining('Hay 4 conductores cerca'), findsOneWidget);
  });

  testWidgets('sin destino no se envía y lo dice', (tester) async {
    movil(tester);
    final pedidos = PedidosFalso();
    await abrirPedir(tester, pedidos: pedidos);
    await tocar(tester, 'boton-pedir-ofertas');
    expect(find.byKey(const Key('falta-pedir')), findsOneWidget);
    expect(pedidos.veces('pedir'), 0);
  });

  testWidgets('sin red conserva lo escrito y reintenta con el mismo id', (
    tester,
  ) async {
    movil(tester);
    final pedidos = PedidosFalso()
      ..fallos['pedir'] = [sinRed, sinRed]
      ..guardarAntesDeFallar = true;
    await abrirPedir(tester, pedidos: pedidos);
    await escribir(tester, 'campo-destino', 'Terminal');
    await tocar(tester, 'boton-pedir-ofertas');

    expect(find.byKey(const Key('error-pedir')), findsOneWidget);
    expect(find.text('Reintentar'), findsOneWidget);
    expect(find.text('Terminal'), findsOneWidget);

    // Salir y volver a entrar tampoco lo pierde.
    await tocar(tester, 'boton-volver');
    await tocar(tester, 'boton-pedir-moto');
    expect(find.text('Terminal'), findsOneWidget);
    await tocar(tester, 'boton-pedir-ofertas');
    await tocar(tester, 'boton-pedir-ofertas');

    expect(pedidos.llamadas.where((l) => l.startsWith('pedir')), [
      'pedir p1',
      'pedir p1',
      'pedir p1',
    ]);
    expect(pedidos.pedidos, hasLength(1));
    expect(find.text('Buscando ofertas'), findsOneWidget);
  });

  testWidgets(
    'si tras un envío sin respuesta cambia lo escrito, cancela el de antes y pide otro',
    (tester) async {
      movil(tester);
      final pedidos = PedidosFalso()
        ..fallos['pedir'] = [sinRed]
        ..guardarAntesDeFallar = true;
      await abrirPedir(tester, pedidos: pedidos);
      await escribir(tester, 'campo-destino', 'Terminal');
      await tocar(tester, 'boton-pedir-ofertas');
      await escribir(tester, 'campo-destino', 'Hospital');
      await tocar(tester, 'boton-pedir-ofertas');

      expect(pedidos.solicitudes['p1']!.estado, EstadoSolicitud.cancelada);
      expect(pedidos.solicitudes['p2']!.estado, EstadoSolicitud.abierta);
      expect(pedidos.solicitudes['p2']!.destino, 'Hospital');
    },
  );

  testWidgets('el doble toque en pedir manda un solo pedido', (tester) async {
    movil(tester);
    final pedidos = PedidosFalso();
    await abrirPedir(tester, pedidos: pedidos);
    await escribir(tester, 'campo-destino', 'Terminal');
    final boton = find.byKey(const Key('boton-pedir-ofertas'));
    await tester.tap(boton);
    await tester.tap(boton, warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(pedidos.veces('pedir'), 1);
  });

  testWidgets(
    'la licencia caducada (23514) se dice con el texto del servidor',
    (tester) async {
      movil(tester);
      final pedidos = PedidosFalso()
        ..fallos['pedir'] = [
          const PedidoFallido(
            MotivoFallo.noValido,
            'Tu licencia no está activa: no puedes pedir viajes',
          ),
        ];
      await abrirPedir(tester, pedidos: pedidos);
      await escribir(tester, 'campo-destino', 'Terminal');
      await tocar(tester, 'boton-pedir-ofertas');
      expect(
        find.text('Tu licencia no está activa: no puedes pedir viajes'),
        findsOneWidget,
      );
      expect(find.text('Pedir ofertas'), findsOneWidget);
    },
  );

  testWidgets('con otro pedido ya abierto (PT409) lleva a ese', (tester) async {
    movil(tester);
    final pedidos = PedidosFalso();
    await abrirPedir(tester, pedidos: pedidos);
    // Se abrió desde otro teléfono con la misma cuenta.
    pedidos.solicitudes['otro'] = Solicitud(
      id: 'otro',
      estado: EstadoSolicitud.abierta,
      caducaEn: tester.binding.clock.now().add(const Duration(minutes: 10)),
      destino: 'Parque Vidal',
    );
    await escribir(tester, 'campo-destino', 'Terminal');
    await tocar(tester, 'boton-pedir-ofertas');
    expect(find.text('Parque Vidal'), findsOneWidget);
    expect(find.textContaining('Ya tenías este pedido'), findsOneWidget);
  });

  testWidgets('más tarde: propone una hora futura y deja elegir el día', (
    tester,
  ) async {
    movil(tester);
    final pedidos = PedidosFalso();
    await abrirPedir(tester, pedidos: pedidos);
    await escribir(tester, 'campo-destino', 'Terminal');
    await tester.ensureVisible(find.text('Más tarde'));
    await tester.tap(find.text('Más tarde'));
    await tester.pumpAndSettle();
    await tocar(tester, 'dia-2');
    await tocar(tester, 'boton-pedir-ofertas');
    final hora = pedidos.pedidos.values.single.hora!;
    final falta = hora.difference(tester.binding.clock.now());
    expect(falta.inHours, inInclusiveRange(24, 72));
  });

  testWidgets('el mapa solo se abre si se pide y rellena el destino', (
    tester,
  ) async {
    movil(tester);
    final teselas = TeselasFalsas();
    final geo = GeoFalso();
    final pedidos = PedidosFalso();
    await abrirPedir(tester, pedidos: pedidos, teselas: teselas, geo: geo);
    expect(find.byType(FlutterMap), findsNothing);
    expect(teselas.pedidas, isEmpty);

    geo.lugar = const Lugar(ciudad: 'Santa Clara', direccion: 'Calle Maceo 9');
    await tocar(tester, 'destino-en-mapa');
    expect(find.byType(FlutterMap), findsOneWidget);
    await tocar(tester, 'boton-usar-punto');
    expect(find.text('Calle Maceo 9'), findsOneWidget);
    expect(find.text('Marcado en el mapa · cambiar'), findsOneWidget);

    await tocar(tester, 'boton-pedir-ofertas');
    expect(pedidos.pedidos.values.single.destinoPunto, isNotNull);
  });

  testWidgets('sin GPS lo dice y se puede elegir la recogida en el mapa', (
    tester,
  ) async {
    movil(tester);
    final gps = GpsFalso(
      fallo: const GpsNoDisponible(
        'La ubicación del teléfono está apagada.',
        ajustes: AjustesGps.ubicacion,
      ),
    );
    await abrirPedir(tester, gps: gps);
    expect(
      find.text('La ubicación del teléfono está apagada.'),
      findsOneWidget,
    );
    expect(find.text('Elegir en el mapa'), findsOneWidget);
    await escribir(tester, 'campo-destino', 'Terminal');
    await tocar(tester, 'boton-pedir-ofertas');
    expect(find.text('Falta el punto de recogida.'), findsOneWidget);
  });

  testWidgets('sin dirección (geocodificador sin red) se pide igual', (
    tester,
  ) async {
    movil(tester);
    final pedidos = PedidosFalso();
    await abrirPedir(tester, pedidos: pedidos, geo: GeoFalso()..sinRed = true);
    expect(find.text('Tu posición por GPS'), findsOneWidget);
    await escribir(tester, 'campo-destino', 'Terminal');
    await tocar(tester, 'boton-pedir-ofertas');
    expect(pedidos.pedidos.values.single.ciudad, 'Santa Clara');
  });

  for (final tema in Brightness.values) {
    for (final (escala, alto) in [
      (1.0, 640.0),
      (1.4, 640.0),
      (2.0, 780.0),
      (1.0, 360.0),
      (2.0, 360.0),
    ]) {
      testWidgets(
        'cabe con letra al ${(escala * 100).round()} % en ${alto < 480 ? 'horizontal' : '360 × ${alto.round()}'}, tema ${tema.name}',
        (tester) async {
          movil(tester, alto: alto, ancho: alto < 480 ? 780 : 360);
          tester.platformDispatcher.platformBrightnessTestValue = tema;
          addTearDown(
            tester.platformDispatcher.clearPlatformBrightnessTestValue,
          );
          final pedidos = PedidosFalso()..fallos['pedir'] = [sinRed];
          await abrirPedir(tester, pedidos: pedidos, escala: escala);
          expect(tester.takeException(), isNull);
          await escribir(tester, 'campo-destino', 'Hospital Arnaldo Milián');
          await tester.ensureVisible(find.text('Más tarde'));
          await tester.tap(find.text('Más tarde'));
          await tester.pumpAndSettle();
          await tocar(tester, 'anadir-nota');
          await tocar(tester, 'boton-pedir-ofertas');
          expect(tester.takeException(), isNull);
          for (final clave in [
            'boton-pedir-ofertas',
            'destino-en-mapa',
            'corregir-recogida',
            'boton-hora',
            'dia-1',
            'tipo-moto',
          ]) {
            expect(
              tester.getSize(find.byKey(Key(clave))).height,
              greaterThanOrEqualTo(48),
              reason: clave,
            );
          }
          // Con el teclado abierto tampoco desborda.
          tester.view.viewInsets = const FakeViewPadding(bottom: 200);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          tester.view.resetViewInsets();
          await tester.pumpAndSettle();
          await tocar(tester, 'destino-en-mapa');
          expect(tester.takeException(), isNull);
        },
      );
    }
  }
}
