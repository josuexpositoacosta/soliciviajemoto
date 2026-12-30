import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soliciviajemoto/features/conductores/mis_conductores.dart';
import 'package:soliciviajemoto/features/pedidos/pedido.dart';
import 'package:soliciviajemoto/features/pedidos/pedidos_repositorio.dart';
import 'package:soliciviajemoto/features/perfil/transporte.dart';

import 'borrador_test.dart' show reabrir, sinEnviar;
import 'conductores_falso.dart';
import 'falsos.dart';
import 'mis_lugares_test.dart' show anadirCasa;
import 'ofertas_test.dart' show conOfertas, conPedido, oferta;
import 'pedidos_falso.dart';
import 'pedir_test.dart';

/// Un instante, sin esperar a que se pare lo que gira.
Future<void> pasar(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}

/// Contesta a lo que el servidor tiene entre manos y retiene lo siguiente.
Future<void> avanzar(WidgetTester tester, PedidosFalso pedidos) async {
  final ahora = pedidos.freno!;
  pedidos.freno = Completer<void>();
  ahora.complete();
  await pasar(tester);
}

Future<void> soltar(WidgetTester tester, PedidosFalso pedidos) async {
  final ahora = pedidos.freno!;
  pedidos.freno = null;
  ahora.complete();
  await tester.pumpAndSettle();
}

Iterable<Solicitud> abiertas(PedidosFalso pedidos) => pedidos.solicitudes.values
    .where((s) => s.estado == EstadoSolicitud.abierta);

ProviderContainer caja(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(Navigator).first));

/// Con s1 abierto, lo cambia para ir a la terminal y toca pedir, sin que el servidor conteste aún.
Future<void> cambiarAMedias(WidgetTester tester, PedidosFalso pedidos) async {
  await tocar(tester, 'mas-opciones');
  await tocar(tester, 'cambiar-pedido');
  await escribirDestino(tester, 'Terminal');
  pedidos.freno = Completer<void>();
  await tester.tap(find.byKey(const Key('boton-pedir-ofertas')));
  await pasar(tester);
}

/// Elige la recogida moviendo el mapa.
Future<void> recogerEnMapa(WidgetTester tester) async {
  await tocar(tester, 'corregir-recogida');
  await tester.drag(find.byType(FlutterMap), const Offset(80, 60));
  await tester.pumpAndSettle();
  await tocar(tester, 'boton-usar-punto');
}

void main() {
  for (final (paso, donde) in [
    'antes de saber que el de antes sigue abierto',
    'al mirar cuál es el abierto',
    'antes de cancelar el de antes',
    'entre cancelar y crear',
    'recién creado',
  ].indexed) {
    testWidgets('salir a mitad del cambio, $donde: se hace entero', (
      tester,
    ) async {
      movil(tester);
      final pedidos = conOfertas();
      await conPedido(tester, pedidos);
      await cambiarAMedias(tester, pedidos);
      for (var i = 0; i < paso; i++) {
        await avanzar(tester, pedidos);
      }
      if (paso < 4) {
        expect(find.text('Enviando…'), findsOneWidget);
        // La hoja quedó desplazada al tocar el destino.
        await tester.ensureVisible(find.byKey(const Key('boton-volver')));
        await pasar(tester);
        await tester.tap(find.byKey(const Key('boton-volver')));
        await pasar(tester);
        expect(find.byKey(const Key('boton-pedir')), findsOneWidget);
      }
      await soltar(tester, pedidos);
      expect(tester.takeException(), isNull);
      expect(pedidos.solicitudes['s1']!.estado, EstadoSolicitud.cancelada);
      expect(abiertas(pedidos).single.destino, 'Terminal');
      expect(sinEnviar(tester), isNull);
      if (paso < 4) {
        // El inicio lleva al nuevo.
        await tocar(tester, 'boton-pedir');
      }
      expect(find.text('Esperando precios'), findsOneWidget);
      expect(find.textContaining('a Terminal'), findsOneWidget);
    });
  }

  testWidgets('salir a mitad y tocar otro acceso no cambia lo que se envía', (
    tester,
  ) async {
    movil(tester);
    final pedidos = PedidosFalso();
    await arrancar(
      tester,
      AuthFalso(conSesion: AuthFalso.yunior),
      pedidos: pedidos,
    );
    await anadirCasa(tester);
    await irAPedir(tester);
    await escribirDestino(tester, 'Terminal');
    pedidos.freno = Completer<void>();
    await tester.tap(find.byKey(const Key('boton-pedir-ofertas')));
    await pasar(tester);
    await tester.tap(find.byKey(const Key('boton-volver')));
    await pasar(tester);
    // El inicio lo dice, y no deja borrarlo a medias.
    expect(find.text('Enviando tu pedido…'), findsOneWidget);
    expect(find.byKey(const Key('borrar-borrador')), findsNothing);

    // Por otro sitio: tocando un conductor salen sus destinos.
    await tester.tap(
      find.descendant(
        of: find.byType(FlutterMap),
        matching: find.byIcon(TipoTransporte.moto.icono),
      ),
    );
    await pasar(tester);
    await tester.ensureVisible(find.byKey(const Key('acceso-Casa')));
    await tester.tap(find.byKey(const Key('acceso-Casa')));
    await pasar(tester);
    expect(find.text('Enviando…'), findsOneWidget);
    expect(find.text('Terminal'), findsOneWidget);
    await tester.tap(find.byKey(const Key('boton-pedir-ofertas')));
    await soltar(tester, pedidos);
    expect(pedidos.llamadas.where((l) => l.startsWith('pedir')), ['pedir p1']);
    expect(pedidos.pedidos.values.single.destino, 'Terminal');
    // Quien volvió a mitad también acaba en las ofertas.
    expect(find.text('Esperando precios'), findsOneWidget);
    expect(find.text('A Terminal'), findsOneWidget);
  });

  testWidgets('si falla con la pantalla cerrada, no se pierde y se reintenta', (
    tester,
  ) async {
    movil(tester);
    final pedidos = PedidosFalso()..fallos['pedir'] = [sinRed];
    await abrirPedir(tester, pedidos: pedidos);
    await escribirDestino(tester, 'Terminal');
    pedidos.freno = Completer<void>();
    await tester.tap(find.byKey(const Key('boton-pedir-ofertas')));
    await pasar(tester);
    await tester.tap(find.byKey(const Key('boton-volver')));
    await pasar(tester);
    await soltar(tester, pedidos);
    expect(sinEnviar(tester)?.dudoso, isTrue);
    await tocar(tester, 'boton-pedir');
    await tocar(tester, 'boton-pedir-ofertas');
    expect(pedidos.llamadas.where((l) => l.startsWith('pedir')), [
      'pedir p1',
      'pedir p1',
    ]);
    expect(abiertas(pedidos), hasLength(1));
  });

  testWidgets('cambio sin respuesta al cancelar: no se pierde, y al volver la '
      'red se mira una vez', (tester) async {
    movil(tester);
    final red = AvisoRedFalso();
    final pedidos = conOfertas()
      ..solicitudes['s1'] = Solicitud(
        id: 's1',
        estado: EstadoSolicitud.abierta,
        caducaEn: tester.binding.clock.now().add(const Duration(minutes: 28)),
        destino: 'Hospital',
      );
    await arrancar(
      tester,
      AuthFalso(conSesion: AuthFalso.yunior),
      pedidos: pedidos,
      red: red,
    );
    await cambiarAMedias(tester, pedidos);
    await avanzar(tester, pedidos);
    await avanzar(tester, pedidos);
    // Se canceló, pero la respuesta no llegó.
    pedidos
      ..fallos['cancelar'] = [sinRed]
      ..guardarAntesDeFallar = true;
    await soltar(tester, pedidos);
    pedidos.guardarAntesDeFallar = false;
    expect(find.byKey(const Key('error-pedir')), findsOneWidget);
    await tocar(tester, 'boton-volver');
    final antes = pedidos.veces('enCurso');
    red.avisar();
    await tester.pumpAndSettle();
    expect(pedidos.veces('enCurso'), antes + 1);
    expect(sinEnviar(tester)?.destino, 'Terminal');
    await tocar(tester, 'boton-pedir');
    await tocar(tester, 'boton-pedir-ofertas');
    expect(abiertas(pedidos).single.destino, 'Terminal');
  });

  testWidgets('cambiarlo tras cerrar la app conserva la recogida del mapa y el '
      'punto del destino', (tester) async {
    movil(tester);
    final pedidos = PedidosFalso()..ofertas['p1'] = [oferta('o1', 150)];
    await abrirPedir(tester, pedidos: pedidos);
    await tocar(tester, 'buscar-destino');
    await escribir(tester, 'campo-buscar-lugar', 'Maceo');
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    // Ya es el marcado.
    await tocar(tester, 'mas-del-pedido');
    await recogerEnMapa(tester);
    await tocar(tester, 'boton-pedir-ofertas');
    final antes = pedidos.pedidos['p1']!;
    expect(antes.destinoPunto, isNotNull);

    await reabrir(tester, pedidos);
    // De verdad los ids no se repiten; aquí la cuenta empieza otra vez.
    caja(tester).read(nuevoIdProvider)();
    await tocar(tester, 'mas-opciones');
    await tocar(tester, 'cambiar-pedido');
    expect(find.byKey(const Key('revisar-recogida')), findsNothing);
    await opcion(tester, 'tipo', 'tipo-auto');
    await tocar(tester, 'boton-pedir-ofertas');
    final nuevo = pedidos.pedidos.values.last;
    expect(nuevo.tipo, TipoTransporte.auto);
    expect(nuevo.recogida, antes.recogida);
    expect(nuevo.destinoPunto, antes.destinoPunto);

    // Cerrado, sus puntos no se quedan en el teléfono.
    expect(
      (await guardado()).toString(),
      contains('${nuevo.recogida.latitude}'),
    );
    await tocar(tester, 'boton-cancelar-pedido');
    await tocar(tester, 'confirmar-si');
    expect((await guardado()).keys, isNot(contains('copia.pedido')));
  });

  testWidgets('si no se sabe dónde se recogía, pide revisarlo', (tester) async {
    movil(tester);
    await conPedido(tester, conOfertas());
    await tocar(tester, 'mas-opciones');
    await tocar(tester, 'cambiar-pedido');
    expect(find.byKey(const Key('revisar-recogida')), findsOneWidget);
    await recogerEnMapa(tester);
    expect(find.byKey(const Key('revisar-recogida')), findsNothing);
  });

  testWidgets('llamar sin conexión no abre otro Pedir encima', (tester) async {
    movil(tester);
    final conductores = ConductoresFalso()..lista = const [yunior];
    final avisos = AvisosFalsos();
    await conPedido(
      tester,
      PedidosFalso(),
      avisos: avisos,
      conductores: conductores,
    );
    await caja(tester).read(misConductoresProvider.notifier).actualizar();
    avisos.emitir(const Aviso(TipoAviso.sinRed));
    await tester.pumpAndSettle();
    final antes = conductores.llamadas.length;
    await tocar(tester, 'llamar-guardado');
    expect(find.textContaining('Yunior'), findsWidgets);
    expect(find.text('Buscar conductor'), findsNothing);
    expect(conductores.llamadas.length, antes);
    await tester.tap(find.text('Cerrar'));
    await tester.pumpAndSettle();
    expect(find.text('Tus precios'), findsOneWidget);

    // Quien se acaba de quitar no se ofrece.
    caja(tester).read(misConductoresProvider.notifier).quitar(yunior);
    await tester.pump();
    expect(find.byKey(const Key('llamar-guardado')), findsNothing);
    await tester.pump(const Duration(seconds: 7));
  });

  testWidgets(
    'sin red, el inicio no ofrece llamar a quien se acaba de quitar',
    (tester) async {
      movil(tester);
      await arrancar(
        tester,
        AuthFalso(conSesion: AuthFalso.yunior),
        cercania: CercaniaFalsa()..sinRed = true,
        conductores: ConductoresFalso()..lista = const [yunior],
      );
      await caja(tester).read(misConductoresProvider.notifier).actualizar();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('llamar-sin-red')), findsOneWidget);
      caja(tester).read(misConductoresProvider.notifier).quitar(yunior);
      await tester.pump();
      expect(find.byKey(const Key('llamar-sin-red')), findsNothing);
      await tester.pump(const Duration(seconds: 7));
    },
  );

  testWidgets('descartar sin red un envío que sí llegó: al volver la red se '
      'mira una vez y sale', (tester) async {
    movil(tester);
    final red = AvisoRedFalso();
    final pedidos = PedidosFalso()
      ..fallos['pedir'] = [sinRed]
      ..guardarAntesDeFallar = true;
    await arrancar(
      tester,
      AuthFalso(conSesion: AuthFalso.yunior),
      pedidos: pedidos,
      red: red,
    );
    await irAPedir(tester);
    await escribirDestino(tester, 'Terminal');
    await tocar(tester, 'boton-pedir-ofertas');
    await tocar(tester, 'boton-volver');
    pedidos
      ..guardarAntesDeFallar = false
      ..fallos['cancelar'] = [sinRed];
    await tocar(tester, 'borrar-borrador');
    expect(abiertas(pedidos), hasLength(1));
    final antes = pedidos.veces('enCurso');
    expect(find.byKey(const Key('pedido-en-curso')), findsNothing);

    red.avisar();
    await tester.pumpAndSettle();
    expect(pedidos.veces('enCurso'), antes + 1);
    expect(find.byKey(const Key('pedido-en-curso')), findsOneWidget);
    red.avisar();
    await tester.pump(const Duration(minutes: 1));
    await tester.pumpAndSettle();
    expect(pedidos.veces('enCurso'), antes + 1);
  });

  testWidgets('descartar con red no pregunta nada después', (tester) async {
    movil(tester);
    final red = AvisoRedFalso();
    final pedidos = PedidosFalso()..fallos['pedir'] = [sinRed];
    await arrancar(
      tester,
      AuthFalso(conSesion: AuthFalso.yunior),
      pedidos: pedidos,
      red: red,
    );
    await irAPedir(tester);
    await escribirDestino(tester, 'Terminal');
    await tocar(tester, 'boton-pedir-ofertas');
    await tocar(tester, 'boton-volver');
    await tocar(tester, 'borrar-borrador');
    final antes = pedidos.veces('enCurso');
    red.avisar();
    await tester.pumpAndSettle();
    expect(pedidos.veces('enCurso'), antes);
  });
}
