import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soliciviajemoto/features/actividades/avisos.dart';
import 'package:soliciviajemoto/features/pedidos/pedido.dart';
import 'package:soliciviajemoto/features/pedidos/pedido_en_curso.dart';
import 'package:soliciviajemoto/features/pedidos/pedidos_repositorio.dart';

import 'falsos.dart';
import 'ofertas_test.dart' show conOfertas, conPedido, oferta;
import 'pedido_sin_red_test.dart' show reabrir;
import 'pedidos_falso.dart';
import 'pedir_test.dart' show tocar;

Finder clave(String c) => find.byKey(Key(c));

/// Un viaje acordado con [nombre], dentro de [en]; en la base, del más nuevo al más viejo como los cuenta la tabla.
void acordar(
  WidgetTester tester,
  PedidosFalso p,
  String id,
  String nombre,
  Duration en, {
  String destino = 'Hospital',
}) {
  final ahora = tester.binding.clock.now();
  final s = p.solicitudes[id] = Solicitud(
    id: id,
    estado: EstadoSolicitud.asignada,
    caducaEn: ahora,
    destino: destino,
    hora: ahora.add(en),
  );
  p.viajes[id] = p.viajeCon(oferta('o$id', 150, nombre: nombre), s);
}

/// El último que pidió es el de mañana; el de dentro de 20 min lo pidió antes.
PedidosFalso conDos(WidgetTester tester) {
  final p = PedidosFalso();
  acordar(tester, p, 'nuevo', 'Marcos Ruiz', const Duration(hours: 22));
  acordar(tester, p, 'viejo', 'Yunior Pérez', const Duration(minutes: 20));
  return p;
}

Future<void> abrir(
  WidgetTester tester,
  PedidosFalso p, {
  TelefonoFalso? telefono,
  double escala = 1,
}) => arrancar(
  tester,
  AuthFalso(conSesion: AuthFalso.yunior),
  pedidos: p,
  telefono: telefono,
  escalaTexto: escala,
);

const tope = PedidoFallido(
  MotivoFallo.yaNoSePuede,
  'Ya tienes 2 viajes acordados sin terminar: termina o cancela uno antes',
  campo: topeAcordados,
);

void main() {
  testWidgets(
    'salen todos los viajes acordados, el más urgente primero, y desde cada uno se llama, se mira y se cancela',
    (tester) async {
      movil(tester);
      final p = conDos(tester);
      final telefono = TelefonoFalso();
      await abrir(tester, p, telefono: telefono);
      // El más urgente, no el último que pidió.
      expect(
        find.descendant(
          of: clave('pedido-en-curso'),
          matching: find.textContaining('Yunior'),
        ),
        findsOneWidget,
      );
      expect(
        tester.getTopLeft(clave('acordado-nuevo')).dy,
        greaterThan(tester.getTopLeft(clave('pedido-en-curso')).dy),
      );
      // Los datos de los dos conductores, en una sola consulta.
      expect(p.veces('viajes'), 1);

      await tocar(tester, 'llamar-nuevo');
      expect(telefono.llamadas, ['tel +53 5 123 4567']);

      await tocar(tester, 'acordado-nuevo');
      expect(find.text('Marcos Ruiz'), findsOneWidget);
      await tocar(tester, 'boton-volver');

      await tocar(tester, 'cancelar-viejo');
      expect(p.veces('cancelar'), 0);
      await tocar(tester, 'confirmar-si');
      expect(p.solicitudes['viejo']!.estado, EstadoSolicitud.cancelada);
      // El otro sube al primer puesto.
      expect(
        find.descendant(
          of: clave('pedido-en-curso'),
          matching: find.textContaining('Marcos'),
        ),
        findsOneWidget,
      );
      expect(clave('acordado-viejo'), findsNothing);
    },
  );

  testWidgets('sin internet siguen saliendo todos, con su teléfono', (
    tester,
  ) async {
    movil(tester);
    await abrir(tester, conDos(tester));
    await reabrir(tester, PedidosFalso()..caido = true);
    expect(clave('llamar-viejo'), findsOneWidget);
    expect(clave('llamar-nuevo'), findsOneWidget);
    expect(clave('pedido-sin-comprobar'), findsNWidgets(2));
  });

  testWidgets(
    'con un servidor que solo cuenta uno al abrir la app, también salen todos',
    (tester) async {
      movil(tester);
      final p = conDos(tester)..soloUna = true;
      await abrir(tester, p);
      expect(clave('llamar-viejo'), findsOneWidget);
      expect(clave('llamar-nuevo'), findsOneWidget);
      await reabrir(tester, p);
      expect(clave('llamar-viejo'), findsOneWidget);
      expect(clave('llamar-nuevo'), findsOneWidget);
    },
  );

  testWidgets('al aceptar un precio el viaje de antes no se pierde', (
    tester,
  ) async {
    movil(tester);
    final p = conOfertas();
    acordar(tester, p, 'otro', 'Marcos Ruiz', const Duration(hours: 5));
    await conPedido(tester, p);
    await tocar(tester, 'elegir-o1');
    await tester.pumpAndSettle();
    expect(find.text('Yunior Pérez'), findsOneWidget);
    await tocar(tester, 'boton-volver');
    expect(clave('llamar-s1'), findsOneWidget);
    expect(clave('llamar-otro'), findsOneWidget);
  });

  testWidgets('si se cancela el pedido abierto, los acordados siguen', (
    tester,
  ) async {
    movil(tester);
    final p = conOfertas();
    acordar(tester, p, 'otro', 'Marcos Ruiz', const Duration(hours: 5));
    await conPedido(tester, p);
    final caja = ProviderScope.containerOf(
      tester.element(find.byType(MaterialApp)),
    );
    expect(caja.read(todoEnCursoProvider).first.abierta, isTrue);
    caja.read(pedidoEnCursoProvider.notifier).quitar('s1');
    await tester.pumpAndSettle();
    // Vuelve al inicio, no al viaje de otra persona.
    expect(clave('llamar-otro'), findsOneWidget);
  });

  testWidgets(
    'si al aceptar no caben más, lo dice y enseña los que tiene para cancelar uno',
    (tester) async {
      movil(tester);
      final p = conOfertas()..fallos['aceptar'] = [tope];
      acordar(tester, p, 'otro', 'Marcos Ruiz', const Duration(hours: 5));
      await conPedido(tester, p);
      await tocar(tester, 'elegir-o1');
      await tester.pumpAndSettle();
      expect(find.text('Ya tienes 2 viajes acordados'), findsOneWidget);
      await tocar(tester, 'cancelar-otro');
      await tocar(tester, 'confirmar-si');
      expect(p.solicitudes['otro']!.estado, EstadoSolicitud.cancelada);
      await tocar(tester, 'cerrar-acordados');
      await tocar(tester, 'elegir-o1');
      await tester.pumpAndSettle();
      expect(p.solicitudes['s1']!.estado, EstadoSolicitud.asignada);
    },
  );

  testWidgets('si el conductor cancela uno, se dice cuál sin abrirlo', (
    tester,
  ) async {
    movil(tester);
    final p = conDos(tester);
    await abrir(tester, p);
    final despues = conDos(tester);
    despues.solicitudes['nuevo'] = Solicitud.desde({
      ...despues.solicitudes['nuevo']!.aMapa(),
      'estado': 'cancelada',
      'cancelada_por': 'conductor',
    });
    await reabrir(tester, despues);
    expect(find.text('Marcos canceló el viaje'), findsOneWidget);
    expect(clave('llamar-viejo'), findsOneWidget);
    expect(clave('llamar-nuevo'), findsNothing);
  });

  testWidgets('si no se ve al conductor, pregunta antes de elegirlo', (
    tester,
  ) async {
    movil(tester);
    final p = conOfertas()
      ..sinSenal['o1'] = const PedidoFallido(
        MotivoFallo.yaNoSePuede,
        'No vemos al conductor',
        campo: sinSenal,
        minutos: 25,
      );
    final telefono = TelefonoFalso();
    await conPedido(tester, p, telefono: telefono);
    await tocar(tester, 'elegir-o1');
    await tester.pumpAndSettle();
    expect(find.text('No vemos a Yunior desde hace 25 min'), findsOneWidget);
    await tocar(tester, 'ver-otros-precios');
    expect(p.solicitudes['s1']!.estado, EstadoSolicitud.abierta);

    await tocar(tester, 'elegir-o1');
    await tester.pumpAndSettle();
    await tocar(tester, 'elegir-y-llamar');
    expect(p.solicitudes['s1']!.estado, EstadoSolicitud.asignada);
    expect(telefono.llamadas, ['tel +53 5 123 4567']);
  });

  testWidgets(
    'recuerda los viajes con hora 30 min antes, y los quita al cancelar',
    (tester) async {
      movil(tester);
      final puestos = <List<AvisoTelefono>>[];
      await arrancar(
        tester,
        AuthFalso(conSesion: AuthFalso.yunior),
        pedidos: conDos(tester),
        avisarViajes: (a) async => puestos.add(a),
      );
      final nuevo = puestos.last.singleWhere((a) => a.clave == 'nuevo');
      expect(nuevo.hasta.difference(nuevo.cuando), const Duration(minutes: 30));
      expect(nuevo.titulo, startsWith('Tienes un viaje a la'));
      await tocar(tester, 'cancelar-nuevo');
      await tocar(tester, 'confirmar-si');
      expect(puestos.last.map((a) => a.clave), ['viejo']);
    },
  );

  for (final (minutos, acuerdos) in [
    (45, {'acu_recordar_min': 45}),
    (0, {'acu_recordar_min': 0}),
    // Encendida sin decir cuánto, o un servidor que aún no lo sabe.
    (30, <String, dynamic>{}),
  ]) {
    testWidgets('desde control se recuerda $minutos min antes ($acuerdos)', (
      tester,
    ) async {
      movil(tester);
      final puestos = <List<AvisoTelefono>>[];
      final servicio = ServicioTurnoFalso()..conNotificaciones = false;
      await arrancar(
        tester,
        AuthFalso(conSesion: AuthFalso.yunior),
        pedidos: conDos(tester),
        servicio: servicio,
        avisarViajes: (a) async => puestos.add(a),
        memoria: {
          'copia.funciones': jsonEncode({
            'usuario': 'u1',
            'datos': {'v': '1', 'acuerdos': acuerdos},
          }),
        },
      );
      if (minutos == 0) {
        expect(puestos.last, isEmpty);
        expect(servicio.permisosPedidos, 0);
        return;
      }
      for (final a in puestos.last) {
        expect(a.hasta.difference(a.cuando), Duration(minutes: minutos));
      }
      expect(puestos.last, hasLength(2));
      expect(servicio.permisosPedidos, 1);
    });
  }

  testWidgets('sin saber aún sus viajes no toca los recordatorios puestos', (
    tester,
  ) async {
    movil(tester);
    final puestos = <List<AvisoTelefono>>[];
    await arrancar(
      tester,
      AuthFalso(conSesion: AuthFalso.yunior),
      pedidos: PedidosFalso()..caido = true,
      avisarViajes: (a) async => puestos.add(a),
    );
    expect(puestos, isEmpty);
  });

  for (final (escala, alto) in [(1.4, 640.0), (2.0, 780.0)]) {
    testWidgets('caben a 360 dp con la letra al ${escala * 100} %', (
      tester,
    ) async {
      movil(tester, alto: alto);
      await abrir(tester, conDos(tester), escala: escala);
      expect(tester.takeException(), isNull);
      for (final b in ['llamar-viejo', 'cancelar-viejo', 'pedido-en-curso']) {
        final t = tester.getSize(clave(b));
        expect(t.height, greaterThanOrEqualTo(48), reason: b);
        expect(t.width, greaterThanOrEqualTo(48), reason: b);
      }
    });
  }
}
