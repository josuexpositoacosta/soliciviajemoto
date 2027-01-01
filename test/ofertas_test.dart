import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soliciviajemoto/features/conductores/mis_conductores.dart';
import 'package:soliciviajemoto/features/pedidos/formato.dart';
import 'package:soliciviajemoto/features/pedidos/ofertas_control.dart';
import 'package:soliciviajemoto/features/pedidos/ofertas_pantalla.dart';
import 'package:soliciviajemoto/features/pedidos/pedido.dart';
import 'package:soliciviajemoto/features/pedidos/pedidos_repositorio.dart';
import 'package:soliciviajemoto/features/pedidos/telefono.dart';
import 'package:soliciviajemoto/features/perfil/transporte.dart';

import 'conductores_falso.dart';
import 'falsos.dart';
import 'pedidos_falso.dart';
import 'pedir_test.dart' show opcion, tocar;

Oferta oferta(
  String id,
  double precio, {
  String moneda = 'CUP',
  String nombre = 'Yunior Pérez',
  int min = 3,
}) => Oferta(
  id: id,
  precio: precio,
  moneda: moneda,
  llegaMin: min,
  distancia: 400,
  nombre: nombre,
  tipo: TipoTransporte.moto,
  marca: 'Suzuki GN 125',
  color: 'Roja',
);

/// [texto] dentro de la tarjeta de la oferta [id].
Finder etiqueta(String id, String texto) => find.descendant(
  of: find.byKey(Key('oferta-$id')),
  matching: find.text(texto),
);

/// Si la tarjeta de la oferta [id] es la destacada.
bool destacada(WidgetTester tester, String id) =>
    tester.widget<TarjetaOferta>(find.byKey(Key('oferta-$id'))).mejor;

double altura(WidgetTester tester, String id) =>
    tester.getTopLeft(find.byKey(Key('oferta-$id'))).dy;

/// Abre la app con el pedido s1 ya abierto: tiene que volver sola a las ofertas.
Future<void> conPedido(
  WidgetTester tester,
  PedidosFalso pedidos, {
  AvisosFalsos? avisos,
  TelefonoFalso? telefono,
  ConductoresFalso? conductores,
  RutasFalsas? rutas,
  Duration queda = const Duration(minutes: 28),
  double escala = 1,
}) async {
  pedidos.solicitudes['s1'] ??= Solicitud(
    id: 's1',
    estado: EstadoSolicitud.abierta,
    caducaEn: tester.binding.clock.now().add(queda),
    referencia: 'Portal verde',
    destino: 'Hospital Arnaldo Milián',
    tipo: TipoTransporte.moto,
  );
  await arrancar(
    tester,
    AuthFalso(conSesion: AuthFalso.yunior),
    pedidos: pedidos,
    avisos: avisos,
    telefono: telefono,
    conductores: conductores,
    rutas: rutas,
    escalaTexto: escala,
  );
}

PedidosFalso conOfertas() => PedidosFalso()
  ..ofertas['s1'] = [
    oferta('o2', 180, nombre: 'Marcos Ruiz'),
    oferta('o1', 150),
  ];

Future<void> plano(WidgetTester tester, {required bool delante}) async {
  const ida = [
    AppLifecycleState.inactive,
    AppLifecycleState.hidden,
    AppLifecycleState.paused,
  ];
  const vuelta = [
    AppLifecycleState.hidden,
    AppLifecycleState.inactive,
    AppLifecycleState.resumed,
  ];
  (delante ? vuelta : ida).forEach(
    tester.binding.handleAppLifecycleStateChanged,
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('al reabrir con un pedido abierto vuelve a sus ofertas', (
    tester,
  ) async {
    movil(tester);
    final pedidos = conOfertas();
    await conPedido(tester, pedidos);
    expect(find.text('2 precios'), findsOneWidget);
    expect(find.text('Quedan 28 min'), findsOneWidget);
    expect(find.text('En vivo'), findsOneWidget);
    // Una consulta al conectar, no dos.
    expect(pedidos.veces('ofertas'), 1);
    expect(pedidos.veces('enCurso'), 1);
    // La más barata, primero y destacada.
    expect(find.text('Más barato'), findsOneWidget);
    expect(destacada(tester, 'o1'), isTrue);
    expect(destacada(tester, 'o2'), isFalse);
    expect(altura(tester, 'o1'), lessThan(altura(tester, 'o2')));
  });

  testWidgets('al salir sigue a mano desde el inicio y no gasta datos', (
    tester,
  ) async {
    movil(tester);
    final avisos = AvisosFalsos();
    final pedidos = conOfertas();
    await conPedido(tester, pedidos, avisos: avisos);
    expect(avisos.abiertos, 1);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(avisos.abiertos, 0);
    final antes = pedidos.veces('ofertas');
    await tester.pump(const Duration(minutes: 2));
    expect(pedidos.veces('ofertas'), antes);

    await tocar(tester, 'pedido-en-curso');
    expect(find.text('2 precios'), findsOneWidget);
    expect(avisos.abiertos, 1);
  });

  testWidgets(
    'llega un aviso y aparece la oferta; los de otro pedido no cuentan',
    (tester) async {
      movil(tester);
      final avisos = AvisosFalsos();
      final pedidos = PedidosFalso();
      await conPedido(tester, pedidos, avisos: avisos);
      expect(find.text('Aquí sale el primero'), findsOneWidget);
      // En vivo no consulta sola.
      await tester.pump(const Duration(minutes: 5));
      expect(pedidos.veces('ofertas'), 1);

      pedidos.ofertas['s1'] = [oferta('o1', 150)];
      avisos.emitir(const Aviso(TipoAviso.ofertas, 'otra'));
      await tester.pumpAndSettle();
      expect(pedidos.veces('ofertas'), 1);
      avisos.emitir(const Aviso(TipoAviso.ofertas, 's1'));
      await tester.pumpAndSettle();
      expect(find.text('1 precio'), findsOneWidget);
      // Con una sola no hay nada que comparar.
      expect(find.text('Más barato'), findsNothing);
    },
  );

  for (final escala in [1.0, 2.0]) {
    testWidgets('dice qué conductor puso su ubicación (letra $escala)', (
      tester,
    ) async {
      await conPedido(
        tester,
        PedidosFalso()
          ..ofertas['s1'] = [
            Oferta.desde(const {
              'id': 'o1',
              'precio': 150,
              'moneda': 'CUP',
              'distancia_m': 400,
              'nombre': 'Yunior',
              'tipo': 'moto',
              'a_mano': true,
            }),
            oferta('o2', 180),
          ],
        escala: escala,
      );
      expect(etiqueta('o1', textoAMano), findsOneWidget);
      expect(etiqueta('o2', textoAMano), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('sin avisos en vivo consulta cada 20 s; al reconectar, una vez', (
    tester,
  ) async {
    movil(tester);
    final avisos = AvisosFalsos()..conecta = false;
    final pedidos = PedidosFalso();
    await conPedido(tester, pedidos, avisos: avisos);
    // No espera al canal más de 3 s.
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(pedidos.veces('ofertas'), 1);
    expect(find.text('Se actualiza cada 20 s'), findsOneWidget);
    // El canal avisa de cada reintento: eso no adelanta la consulta.
    for (var i = 0; i < 5; i++) {
      avisos.emitir(const Aviso(TipoAviso.caido));
      await tester.pump(const Duration(seconds: 1));
    }
    expect(pedidos.veces('ofertas'), 1);
    await tester.pump(const Duration(seconds: 15));
    await tester.pump(const Duration(seconds: 20));
    expect(pedidos.veces('ofertas'), 3);

    avisos.emitir(const Aviso(TipoAviso.conectado));
    await tester.pumpAndSettle();
    expect(pedidos.veces('ofertas'), 4);
    await tester.pump(const Duration(minutes: 2));
    expect(pedidos.veces('ofertas'), 4);

    avisos.emitir(const Aviso(TipoAviso.caido));
    await tester.pump(const Duration(seconds: 20));
    expect(pedidos.veces('ofertas'), 5);
  });

  testWidgets('con la app en segundo plano no hay canal ni consultas', (
    tester,
  ) async {
    movil(tester);
    final avisos = AvisosFalsos();
    final pedidos = conOfertas();
    await conPedido(tester, pedidos, avisos: avisos);
    await plano(tester, delante: false);
    expect(avisos.abiertos, 0);
    await tester.pump(const Duration(minutes: 5));
    expect(pedidos.veces('ofertas'), 1);

    await plano(tester, delante: true);
    expect(avisos.abiertos, 1);
    expect(pedidos.veces('ofertas'), 2);
  });

  testWidgets('sin red lo dice y lo vuelve a intentar a los 20 s', (
    tester,
  ) async {
    movil(tester);
    final pedidos = conOfertas()..fallos['ofertas'] = [sinRed];
    await conPedido(tester, pedidos);
    expect(find.text('Sin conexión'), findsOneWidget);
    expect(find.textContaining('no podemos ver tus precios'), findsOneWidget);
    await tester.pump(const Duration(seconds: 20));
    await tester.pumpAndSettle();
    expect(find.text('2 precios'), findsOneWidget);
    expect(find.text('En vivo'), findsOneWidget);
  });

  testWidgets('el doble toque acepta una sola vez y enseña al conductor', (
    tester,
  ) async {
    movil(tester);
    final pedidos = conOfertas();
    final telefono = TelefonoFalso();
    await conPedido(tester, pedidos, telefono: telefono);
    final freno = pedidos.freno = Completer<void>();
    await tester.tap(find.byKey(const Key('elegir-o1')));
    await tester.tap(find.byKey(const Key('elegir-o1')), warnIfMissed: false);
    await tester.pump();
    await tester.tap(find.byKey(const Key('elegir-o1')), warnIfMissed: false);
    await tester.tap(find.byKey(const Key('elegir-o2')), warnIfMissed: false);
    await tester.pump();
    expect(pedidos.veces('aceptar'), 1);
    expect(find.text('Avisando…'), findsOneWidget);
    freno.complete();
    pedidos.freno = null;
    await tester.pumpAndSettle();

    expect(find.text('Yunior Pérez'), findsOneWidget);
    expect(find.text('P123456'), findsOneWidget);
    expect(find.text('150 CUP'), findsOneWidget);
    await tocar(tester, 'boton-llamar');
    await tocar(tester, 'boton-sms');
    expect(telefono.llamadas, [
      'tel +53 5 123 4567',
      'sms +53 5 123 4567 Hola, soy Yunior, te elegí en SoliciViajeMoto para el viaje a Hospital Arnaldo Milián.',
    ]);
  });

  testWidgets('aceptar sin respuesta: repetir usa la misma oferta', (
    tester,
  ) async {
    movil(tester);
    final pedidos = conOfertas()
      ..fallos['aceptar'] = [sinRed]
      ..fallos['ofertas'] = [];
    await conPedido(tester, pedidos);
    pedidos.fallos['ofertas'] = [sinRed];
    await tester.tap(find.byKey(const Key('elegir-o1')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('aviso-ofertas')), findsOneWidget);
    expect(find.text('Reintentar'), findsOneWidget);
    expect(find.text('Elegir'), findsOneWidget);
    await tester.tap(find.byKey(const Key('elegir-o1')));
    await tester.pumpAndSettle();
    expect(pedidos.llamadas.where((l) => l.startsWith('aceptar')), [
      'aceptar o1',
      'aceptar o1',
    ]);
    expect(find.byKey(const Key('viaje-nombre')), findsOneWidget);
  });

  testWidgets(
    'si el servidor aceptó pero se perdió la respuesta, lo descubre al volver la red',
    (tester) async {
      movil(tester);
      final pedidos = conOfertas();
      await conPedido(tester, pedidos);
      pedidos
        ..guardarAntesDeFallar = true
        ..fallos['aceptar'] = [sinRed]
        ..fallos['ofertas'] = [sinRed];
      await tester.tap(find.byKey(const Key('elegir-o1')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('viaje-nombre')), findsNothing);
      await tester.pump(const Duration(seconds: 20));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('viaje-nombre')), findsOneWidget);
      expect(pedidos.veces('aceptar'), 1);
    },
  );

  testWidgets('la oferta ya no está (PT409): lo dice y refresca la lista', (
    tester,
  ) async {
    movil(tester);
    final pedidos = conOfertas();
    await conPedido(tester, pedidos);
    pedidos.fallos['aceptar'] = [
      const PedidoFallido(
        MotivoFallo.yaNoSePuede,
        'Ese precio ya no está disponible: elige otro',
      ),
    ];
    pedidos.ofertas['s1'] = [oferta('o2', 180, nombre: 'Marcos Ruiz')];
    await tester.tap(find.byKey(const Key('elegir-o1')));
    await tester.pumpAndSettle();
    expect(
      find.text('Ese precio ya no está disponible: elige otro'),
      findsOneWidget,
    );
    expect(find.text('1 precio'), findsOneWidget);
  });

  testWidgets(
    'rechazar está en el menú, dice cuántas y deja el pedido abierto',
    (tester) async {
      movil(tester);
      final pedidos = conOfertas();
      await conPedido(tester, pedidos);
      expect(find.byKey(const Key('boton-rechazar')), findsNothing);
      await tocar(tester, 'mas-opciones');
      expect(find.text('Rechazar estos 2 precios'), findsOneWidget);
      await tocar(tester, 'cerrar-menu');
      expect(pedidos.veces('rechazar'), 0);
      await tocar(tester, 'mas-opciones');
      await tocar(tester, 'boton-rechazar');
      expect(pedidos.veces('rechazar'), 1);
      expect(pedidos.ofertas['s1'], isEmpty);
      // Las tuvo: no se dice que no llegó ninguna.
      expect(find.text('Aquí sale el siguiente'), findsOneWidget);
      expect(pedidos.solicitudes['s1']!.estado, EstadoSolicitud.abierta);
    },
  );

  testWidgets(
    'si llega otra oferta con el menú abierto, no se rechaza y se enseña',
    (tester) async {
      movil(tester);
      final avisos = AvisosFalsos();
      final pedidos = conOfertas();
      await conPedido(tester, pedidos, avisos: avisos);
      await tocar(tester, 'mas-opciones');
      pedidos.ofertas['s1']!.add(oferta('o3', 90, nombre: 'Lázaro Gil'));
      avisos.emitir(const Aviso(TipoAviso.ofertas, 's1'));
      await tester.pumpAndSettle();
      await tocar(tester, 'boton-rechazar');
      expect(pedidos.ofertas['s1']!.map((o) => o.id), ['o3']);
      expect(find.text('1 precio'), findsOneWidget);
      expect(find.textContaining('Lázaro'), findsOneWidget);
    },
  );

  testWidgets('aunque el aviso no llegara, no rechaza la que no se ha visto', (
    tester,
  ) async {
    movil(tester);
    final pedidos = conOfertas();
    await conPedido(tester, pedidos);
    pedidos.ofertas['s1']!.add(oferta('o3', 90, nombre: 'Lázaro Gil'));
    final antes = pedidos.veces('ofertas');
    await tocar(tester, 'mas-opciones');
    await tocar(tester, 'boton-rechazar');
    expect(pedidos.ofertas['s1']!.map((o) => o.id), ['o3']);
    expect(find.textContaining('Lázaro'), findsOneWidget);
    // Las mismas consultas que antes: una.
    expect(pedidos.veces('ofertas'), antes + 1);
  });

  testWidgets('una oferta nueva no mueve la lista: espera a que la toquen', (
    tester,
  ) async {
    movil(tester);
    final avisos = AvisosFalsos();
    final pedidos = conOfertas();
    await conPedido(tester, pedidos, avisos: avisos);
    final o1 = tester.getRect(find.byKey(const Key('elegir-o1')));
    final o2 = tester.getRect(find.byKey(const Key('oferta-o2')));
    pedidos.ofertas['s1']!.add(oferta('o3', 90, nombre: 'Lázaro Gil'));
    avisos.emitir(const Aviso(TipoAviso.ofertas, 's1'));
    await tester.pumpAndSettle();
    expect(find.text('1 precio nuevo · verlo'), findsOneWidget);
    expect(find.textContaining('Lázaro'), findsNothing);
    expect(tester.getRect(find.byKey(const Key('elegir-o1'))), o1);
    expect(tester.getRect(find.byKey(const Key('oferta-o2'))), o2);

    // Cambiar el orden tampoco la mete.
    await tester.tap(find.text('Más rápido'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Lázaro'), findsNothing);
    await tester.tap(find.text('Más barato'));
    await tester.pumpAndSettle();

    await tocar(tester, 'ver-nuevas');
    expect(find.text('3 precios'), findsOneWidget);
    expect(find.byKey(const Key('ver-nuevas')), findsNothing);
    expect(destacada(tester, 'o3'), isTrue);
    expect(altura(tester, 'o3'), lessThan(altura(tester, 'o1')));
  });

  testWidgets('una oferta que se va se queda en su sitio, apagada', (
    tester,
  ) async {
    movil(tester);
    final avisos = AvisosFalsos();
    final pedidos = conOfertas();
    await conPedido(tester, pedidos, avisos: avisos);
    final o2 = tester.getRect(find.byKey(const Key('elegir-o2')));
    pedidos.ofertas['s1'] = [oferta('o2', 180, nombre: 'Marcos Ruiz')];
    avisos.emitir(const Aviso(TipoAviso.ofertas, 's1'));
    await tester.pumpAndSettle();
    expect(find.text('1 precio'), findsOneWidget);
    expect(find.text('Ya no está'), findsOneWidget);
    expect(tester.getRect(find.byKey(const Key('elegir-o2'))), o2);
    await tester.tap(find.byKey(const Key('elegir-o1')), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(pedidos.veces('aceptar'), 0);
  });

  testWidgets('se ordena por precio o por quien llega antes', (tester) async {
    movil(tester);
    final pedidos = PedidosFalso()
      ..ofertas['s1'] = [
        oferta('o1', 150, min: 9),
        oferta('o2', 180, nombre: 'Marcos Ruiz', min: 2),
      ];
    await conPedido(tester, pedidos);
    expect(destacada(tester, 'o1'), isTrue);
    final antes = pedidos.llamadas.length;
    await tester.tap(find.text('Más rápido'));
    await tester.pumpAndSettle();
    expect(destacada(tester, 'o2'), isTrue);
    expect(altura(tester, 'o2'), lessThan(altura(tester, 'o1')));
    // Ordenar no consulta.
    expect(pedidos.llamadas.length, antes);
  });

  testWidgets('con dos monedas no hay «Más barato»', (tester) async {
    movil(tester);
    final pedidos = PedidosFalso()
      ..ofertas['s1'] = [
        oferta('o1', 150, min: 9),
        oferta('o2', 2, moneda: 'USD', nombre: 'Marcos Ruiz', min: 2),
      ];
    await conPedido(tester, pedidos);
    expect(find.text('Más barato'), findsNothing);
    expect(destacada(tester, 'o2'), isTrue);
  });

  testWidgets('a los minutos sin precios dice cuánto lleva', (tester) async {
    movil(tester);
    final pedidos = PedidosFalso();
    await conPedido(tester, pedidos);
    // Las salidas están desde el principio.
    expect(find.byKey(const Key('cambiar-pedido')), findsOneWidget);
    expect(find.byKey(const Key('boton-cancelar-pedido')), findsOneWidget);
    await tester.pump(const Duration(minutes: 6));
    await tester.pumpAndSettle();
    expect(find.text('8 min sin precios todavía'), findsOneWidget);
    // Sin conductores guardados, llamar no lleva a nada.
    expect(find.byKey(const Key('llamar-guardado')), findsNothing);

    // Cambiarlo: el de antes sigue hasta que se envía el nuevo.
    await tocar(tester, 'cambiar-pedido');
    expect(find.text('Hospital Arnaldo Milián'), findsOneWidget);
    expect(pedidos.solicitudes['s1']!.estado, EstadoSolicitud.abierta);
    // Lo pidió en otro teléfono: este no sabe el punto.
    await tocar(tester, 'senalar-destino');
    await tocar(tester, 'boton-usar-punto');
    await opcion(tester, 'tipo', 'tipo-auto');
    await tocar(tester, 'boton-pedir-ofertas');
    expect(pedidos.solicitudes['s1']!.estado, EstadoSolicitud.cancelada);
    expect(pedidos.pedidos.values.single.tipo, TipoTransporte.auto);
    expect(find.text('Esperando precios'), findsOneWidget);
  });

  testWidgets('sin conexión se puede llamar a un guardado, sin consultar', (
    tester,
  ) async {
    movil(tester);
    final avisos = AvisosFalsos();
    final conductores = ConductoresFalso()..lista = const [yunior];
    await conPedido(
      tester,
      PedidosFalso(),
      avisos: avisos,
      conductores: conductores,
    );
    // Los tiene en el teléfono de haber abierto antes «Mis conductores».
    await ProviderScope.containerOf(
      tester.element(find.byType(Navigator).first),
    ).read(misConductoresProvider.notifier).actualizar();
    avisos.emitir(const Aviso(TipoAviso.sinRed));
    await tester.pumpAndSettle();
    final antes = conductores.llamadas.length;
    await tocar(tester, 'llamar-guardado');
    expect(find.textContaining('Yunior'), findsWidgets);
    expect(conductores.llamadas.length, antes);
    await tester.tap(find.text('Cerrar'));
    await tester.pumpAndSettle();
    expect(find.text('Tus precios'), findsOneWidget);
  });

  testWidgets('empezar a cambiarlo y arrepentirse no toca nada', (
    tester,
  ) async {
    movil(tester);
    final pedidos = conOfertas();
    await conPedido(tester, pedidos);
    await tocar(tester, 'mas-opciones');
    await tocar(tester, 'cambiar-pedido');
    expect(find.text('Tu pedido'), findsOneWidget);
    await tocar(tester, 'boton-volver');
    expect(pedidos.solicitudes['s1']!.estado, EstadoSolicitud.abierta);
    expect((await guardado()).keys, isNot(contains('copia.borrador')));
    // El inicio recuerda lo último que se vio, sin preguntar.
    expect(find.text('2 precios, desde 150 CUP'), findsOneWidget);
    await tocar(tester, 'pedido-en-curso');
    expect(find.text('2 precios'), findsOneWidget);
  });

  testWidgets('sin internet lo dice en cuanto lo sabe el canal', (
    tester,
  ) async {
    movil(tester);
    final avisos = AvisosFalsos();
    final pedidos = conOfertas();
    await conPedido(tester, pedidos, avisos: avisos);
    expect(find.text('En vivo'), findsOneWidget);
    pedidos.fallos['ofertas'] = [sinRed];
    avisos.emitir(const Aviso(TipoAviso.sinRed));
    await tester.pump();
    await tester.pump();
    expect(find.text('Sin conexión'), findsOneWidget);
    expect(find.textContaining('Se actualiza cada'), findsNothing);
    // Lo que ya se sabía sigue a la vista.
    expect(find.text('2 precios'), findsOneWidget);

    // Falla la consulta de los 3 s; la siguiente ya va.
    await tester.pump(const Duration(seconds: 3));
    await tester.pump();
    expect(find.text('Sin conexión'), findsOneWidget);
    await tester.pump(const Duration(seconds: 20));
    await tester.pumpAndSettle();
    expect(find.text('Se actualiza cada 20 s'), findsOneWidget);
  });

  testWidgets('una consulta sin respuesta también es «sin conexión»', (
    tester,
  ) async {
    movil(tester);
    final avisos = AvisosFalsos();
    final pedidos = conOfertas();
    await conPedido(tester, pedidos, avisos: avisos);
    final freno = pedidos.freno = Completer<void>();
    avisos.emitir(const Aviso(TipoAviso.caido));
    await tester.pump();
    // 3 s hasta consultar y 8 s sin respuesta.
    await tester.pump(const Duration(seconds: 3));
    await tester.pump(const Duration(seconds: 8));
    await tester.pump();
    expect(find.text('Sin conexión'), findsOneWidget);
    pedidos.freno = null;
    freno.complete();
    await tester.pumpAndSettle();
    expect(find.text('Sin conexión'), findsNothing);
  });

  testWidgets('sin novedad espacia las consultas; una oferta las acerca', (
    tester,
  ) async {
    movil(tester);
    final avisos = AvisosFalsos()..conecta = false;
    final pedidos = PedidosFalso();
    await conPedido(tester, pedidos, avisos: avisos);
    await tester.pump(const Duration(seconds: 3));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(seconds: 20));
    }
    await tester.pumpAndSettle();
    expect(pedidos.veces('ofertas'), 7);
    expect(find.text('Se actualiza cada 40 s'), findsOneWidget);
    await tester.pump(const Duration(seconds: 25));
    expect(pedidos.veces('ofertas'), 7);
    pedidos.ofertas['s1'] = [oferta('o1', 150)];
    await tester.pump(const Duration(seconds: 15));
    await tester.pumpAndSettle();
    expect(pedidos.veces('ofertas'), 8);
    expect(find.text('1 precio'), findsOneWidget);
    expect(find.text('Se actualiza cada 20 s'), findsOneWidget);
  });

  testWidgets('cancelar pregunta, cancela y vuelve al inicio', (tester) async {
    movil(tester);
    final avisos = AvisosFalsos();
    final pedidos = conOfertas();
    await conPedido(tester, pedidos, avisos: avisos);
    await tocar(tester, 'boton-cancelar-pedido');
    await tocar(tester, 'confirmar-no');
    expect(pedidos.veces('cancelar'), 0);
    await tocar(tester, 'boton-cancelar-pedido');
    await tocar(tester, 'confirmar-si');
    expect(pedidos.solicitudes['s1']!.estado, EstadoSolicitud.cancelada);
    expect(find.text('¿A dónde vas?'), findsOneWidget);
    expect(find.byKey(const Key('pedido-en-curso')), findsNothing);
    expect(avisos.abiertos, 0);
  });

  testWidgets('a los 30 min caduca, deja de gastar y se vuelve a pedir igual', (
    tester,
  ) async {
    movil(tester);
    final avisos = AvisosFalsos();
    final pedidos = conOfertas();
    await conPedido(
      tester,
      pedidos,
      avisos: avisos,
      queda: const Duration(minutes: 2),
    );
    await tester.pump(const Duration(seconds: 75));
    expect(find.text('Quedan 45 s'), findsOneWidget);
    await tester.pump(const Duration(seconds: 46));
    await tester.pumpAndSettle();
    expect(find.text('Tu pedido caducó'), findsOneWidget);
    expect(avisos.abiertos, 0);

    // El servidor aún la tiene abierta (la tarea de caducar no ha pasado): se cancela sola.
    await tocar(tester, 'boton-volver-a-pedir');
    expect(find.text('Hospital Arnaldo Milián'), findsOneWidget);
    expect(find.text('Portal verde'), findsOneWidget);
    await tocar(tester, 'senalar-destino');
    await tocar(tester, 'boton-usar-punto');
    await tocar(tester, 'boton-pedir-ofertas');
    expect(pedidos.solicitudes['s1']!.estado, EstadoSolicitud.cancelada);
    final nueva = pedidos.solicitudes.values.last;
    expect(nueva.id, isNot('s1'));
    expect(nueva.tipo, TipoTransporte.moto);
    expect(find.text('Esperando precios'), findsOneWidget);
    expect(find.text('Quedan 30 min · puedes salir'), findsOneWidget);
  });

  testWidgets('caduca con la app detrás: al volver ya lo dice', (tester) async {
    movil(tester);
    final avisos = AvisosFalsos();
    await conPedido(tester, conOfertas(), avisos: avisos);
    await plano(tester, delante: false);
    await tester.pump(const Duration(minutes: 40));
    await plano(tester, delante: true);
    expect(find.text('Tu pedido caducó'), findsOneWidget);
    expect(avisos.abiertos, 0);
  });

  testWidgets(
    'el conductor cancela el viaje: se avisa y se puede volver a pedir',
    (tester) async {
      movil(tester);
      final avisos = AvisosFalsos();
      final pedidos = conOfertas();
      await conPedido(tester, pedidos, avisos: avisos);
      await tester.tap(find.byKey(const Key('elegir-o1')));
      await tester.pumpAndSettle();
      expect(avisos.abiertos, 1);
      pedidos.solicitudes['s1'] = Solicitud(
        id: 's1',
        estado: EstadoSolicitud.cancelada,
        caducaEn: tester.binding.clock.now(),
        destino: 'Hospital',
        canceladaPor: ParteViaje.conductor,
      );
      avisos.emitir(const Aviso(TipoAviso.viaje, 's1'));
      await tester.pumpAndSettle();
      expect(find.text('Yunior canceló el viaje'), findsOneWidget);
      await tocar(tester, 'boton-volver-a-pedir');
      expect(find.text('Hospital'), findsOneWidget);
    },
  );

  testWidgets('con un viaje ya acordado, el inicio lleva al conductor', (
    tester,
  ) async {
    movil(tester);
    final pedidos = conOfertas();
    final s = pedidos.solicitudes['s1'] = Solicitud(
      id: 's1',
      estado: EstadoSolicitud.asignada,
      caducaEn: tester.binding.clock.now(),
      destino: 'Hospital',
    );
    pedidos.viajes['s1'] = pedidos.viajeCon(oferta('o1', 150), s);
    pedidos.fallos['viajes'] = [sinRed, sinRed, sinRed];
    await conPedido(tester, pedidos);
    expect(find.text('Tienes un viaje acordado'), findsOneWidget);
    await tocar(tester, 'pedido-en-curso');
    expect(find.byKey(const Key('reintentar-viaje')), findsOneWidget);
    pedidos.fallos.clear();
    await tocar(tester, 'reintentar-viaje');
    expect(find.text('Yunior Pérez'), findsOneWidget);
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
        'ofertas y viaje caben con letra al ${(escala * 100).round()} % en ${alto < 480 ? 'horizontal' : '360 × ${alto.round()}'}, tema ${tema.name}',
        (tester) async {
          movil(tester, alto: alto, ancho: alto < 480 ? 780 : 360);
          tester.platformDispatcher.platformBrightnessTestValue = tema;
          addTearDown(
            tester.platformDispatcher.clearPlatformBrightnessTestValue,
          );
          final pedidos = PedidosFalso()
            ..ofertas['s1'] = [
              oferta('o1', 10000000),
              oferta('o2', 1500.5, nombre: 'Maximiliano Hernández de la Cruz'),
            ];
          await conPedido(tester, pedidos, escala: escala);
          expect(tester.takeException(), isNull);
          pedidos.fallos['aceptar'] = [sinRed];
          await tocar(tester, 'elegir-o2');
          expect(tester.takeException(), isNull);
          for (final clave in ['elegir-o2', 'mas-opciones']) {
            expect(
              tester
                  .getSize(find.byKey(Key(clave), skipOffstage: false))
                  .height,
              greaterThanOrEqualTo(48),
              reason: clave,
            );
          }
          await tocar(tester, 'mas-opciones');
          expect(tester.takeException(), isNull);
          await tocar(tester, 'cerrar-menu');
          await tocar(tester, 'boton-cancelar-pedido');
          expect(tester.takeException(), isNull);
          await tocar(tester, 'confirmar-no');
          await tocar(tester, 'elegir-o2');
          expect(find.byKey(const Key('viaje-nombre')), findsOneWidget);
          expect(tester.takeException(), isNull);
        },
      );
    }
  }

  for (final (escala, alto) in [(1.4, 640.0), (2.0, 780.0), (1.4, 360.0)]) {
    testWidgets(
      'la espera cabe con letra al ${(escala * 100).round()} %, alto ${alto.round()}, con red y sin ella',
      (tester) async {
        movil(tester, alto: alto, ancho: alto < 480 ? 780 : 360);
        final avisos = AvisosFalsos();
        final pedidos = PedidosFalso();
        await conPedido(tester, pedidos, avisos: avisos, escala: escala);
        await tester.pump(const Duration(minutes: 6));
        await tester.pumpAndSettle();
        expect(find.text('8 min sin precios todavía'), findsOneWidget);
        expect(tester.takeException(), isNull);
        for (final clave in ['cambiar-pedido', 'boton-cancelar-pedido']) {
          final r = tester.getRect(find.byKey(Key(clave)));
          expect(r.height, greaterThanOrEqualTo(48), reason: clave);
          if (alto > 480) expect(r.bottom, lessThanOrEqualTo(alto));
        }
        avisos.emitir(const Aviso(TipoAviso.sinRed));
        await tester.pumpAndSettle();
        expect(find.text('Tus precios'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('caben tres precios sin bajar', (tester) async {
    movil(tester, alto: 760);
    await conPedido(
      tester,
      conOfertas()
        ..ofertas['s1']!.add(oferta('o3', 320, nombre: 'Dayana Ruiz')),
    );
    for (final id in ['o1', 'o2', 'o3']) {
      final r = tester.getRect(find.byKey(Key('oferta-$id')));
      final pie = tester.getTopLeft(
        find.byKey(const Key('boton-cancelar-pedido')),
      );
      expect(r.bottom, lessThanOrEqualTo(pie.dy), reason: id);
    }
  });

  testWidgets('esperando, los tuyos se llaman de un toque', (tester) async {
    movil(tester, alto: 760);
    final telefono = TelefonoFalso();
    await conPedido(
      tester,
      PedidosFalso(),
      telefono: telefono,
      conductores: ConductoresFalso()..lista = const [yunior],
      escala: 1.4,
    );
    await ProviderScope.containerOf(
      tester.element(find.byType(Navigator).first),
    ).read(misConductoresProvider.notifier).actualizar();
    await tester.pumpAndSettle();
    await tocar(tester, 'llamar-${yunior.id}');
    expect(telefono.llamadas, ['tel ${yunior.telefono}']);
    for (final clave in ['cambiar-pedido', 'boton-cancelar-pedido']) {
      expect(find.byKey(Key(clave)).hitTestable(), findsOneWidget);
    }
    expect(tester.takeException(), isNull);
  });

  test('ordena por precio y, con varias monedas, por quien llega antes', () {
    List<String> ids(List<Oferta> l) => [for (final o in l) o.id];
    final cup = [oferta('b', 180, min: 1), oferta('a', 150)];
    expect(ids(ordenarOfertas(cup)), ['a', 'b']);
    expect(ids(ordenarOfertas(cup, Orden.antes)), ['b', 'a']);
    expect(
      ids(ordenarOfertas([oferta('usd', 1, moneda: 'USD', min: 2), ...cup])),
      ['b', 'usd', 'a'],
    );
  });

  test('textos de precio, distancia, día, hora y tiempo que queda', () {
    expect(precioTexto(150), '150');
    expect(precioTexto(1500.5), '1\u00A0500,50');
    expect(precioTexto(10000000), '10\u00A0000\u00A0000');
    expect(distanciaTexto(0), 'a menos de 100 m');
    expect(distanciaTexto(400), 'a 400 m');
    expect(distanciaTexto(1200), 'a 1,2 km');
    final ahora = DateTime(2026, 12, 22, 23, 50);
    expect(diaTexto(DateTime(2026, 12, 22), ahora), 'Hoy');
    expect(diaTexto(DateTime(2026, 12, 23, 0, 5), ahora), 'Mañana');
    expect(diaTexto(DateTime(2026, 12, 25), ahora), 'Viernes 25');
    expect(horaTexto(DateTime(2026, 1, 1, 15, 5), de24: true), '15:05');
    expect(horaTexto(DateTime(2026, 1, 1, 15, 5), de24: false), '3:05 p. m.');
    expect(horaTexto(DateTime(2026), de24: false), '12:00 a. m.');
    expect(restanteTexto(const Duration(minutes: 28)), '28 min');
    expect(restanteTexto(const Duration(seconds: 45)), '45 s');
    expect(inicialesDe('Yunior Pérez Gil'), 'YP');
    expect(uriTelefono('tel', '+53 5 123 4567').toString(), 'tel:+5351234567');
  });
}
