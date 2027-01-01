/// Varios viajes acordados a la vez, y lo que se avisa de cada uno.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soliciviajemoto/features/avisos/avisos_firebase.dart';
import 'package:soliciviajemoto/features/funciones/funciones.dart';
import 'package:soliciviajemoto/features/pedidos/pedido.dart';
import 'package:soliciviajemoto/features/pedidos/pedido_en_curso.dart';

import 'falsos.dart';
import 'ofertas_test.dart' show conOfertas;
import 'pedidos_falso.dart';
import 'pedir_test.dart' show tocar;
import 'viajes_acordados_test.dart' show abrir, acordar, clave, conDos;

ProviderContainer _caja(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(MaterialApp)));

List<String> _orden(WidgetTester tester) => [
  for (final e in _caja(tester).read(todoEnCursoProvider)) e.solicitud.id,
];

/// Enciende los avisos de Firebase. [tocado]: la notificación que se tocó, una vez.
Future<void> _conAvisos(WidgetTester tester, {String? tocado}) async {
  var tipo = tocado;
  final canal = tester.binding.defaultBinaryMessenger;
  canal.setMockMethodCallHandler(canalAvisos, (l) async {
    if (l.method != 'tocado') return null;
    final t = tipo;
    tipo = null;
    return t;
  });
  addTearDown(() => canal.setMockMethodCallHandler(canalAvisos, null));
  await _caja(tester)
      .read(almacenFuncionesProvider)
      .recibir('u1', funciones: {'v': '1', 'avisos': <String, dynamic>{}});
  await tester.pumpAndSettle();
}

void _cancela(PedidosFalso p, String id) =>
    p.solicitudes[id] = Solicitud.desde({
      ...p.solicitudes[id]!.aMapa(),
      'estado': 'cancelada',
      'cancelada_por': 'conductor',
    });

void main() {
  testWidgets('dos a la misma hora no cambian de sitio al mirar uno', (
    tester,
  ) async {
    movil(tester);
    final p = PedidosFalso();
    acordar(tester, p, 'a', 'Marcos Ruiz', const Duration(hours: 3));
    acordar(tester, p, 'b', 'Yunior Pérez', const Duration(hours: 3));
    await abrir(tester, p);
    final antes = _orden(tester);
    final control = _caja(tester).read(pedidoEnCursoProvider.notifier);
    for (final id in ['b', 'a', 'b']) {
      await control.recomprobar(id);
      await tester.pumpAndSettle();
      expect(_orden(tester), antes, reason: 'tras mirar $id');
    }
  });

  testWidgets('el que ya llegó va delante del que toca antes', (tester) async {
    movil(tester);
    final p = conDos(tester);
    p.solicitudes['nuevo'] = Solicitud.desde({
      ...p.solicitudes['nuevo']!.aMapa(),
      'llegada_en': tester.binding.clock.now().toUtc().toIso8601String(),
    });
    await abrir(tester, p);
    expect(_orden(tester), ['nuevo', 'viejo']);
  });

  testWidgets('al volver otro día, sin internet, dice el día de hoy', (
    tester,
  ) async {
    movil(tester);
    final p = PedidosFalso();
    acordar(tester, p, 'a', 'Marcos Ruiz', const Duration(hours: 30));
    await abrir(tester, p);
    expect(find.textContaining('Hoy'), findsNothing);
    p.caido = true;
    esconder(tester);
    await tester.pump(const Duration(hours: 28));
    volver(tester);
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: clave('pedido-en-curso'),
        matching: find.textContaining('Hoy'),
      ),
      findsOneWidget,
    );
  });

  testWidgets(
    'cancelaron con la app escondida: al volver por su cuenta se ve, aunque haga un minuto',
    (tester) async {
      movil(tester);
      final p = conDos(tester);
      await abrir(tester, p);
      await _conAvisos(tester);
      esconder(tester);
      final antes = p.veces('enCurso');
      _cancela(p, 'viejo');
      await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
        canalAvisos.name,
        const StandardMethodCodec().encodeMethodCall(
          const MethodCall('llegado'),
        ),
        (_) {},
      );
      await tester.pump(const Duration(minutes: 1));
      // Escondida no gasta: la notificación ya lo dice.
      expect(p.veces('enCurso'), antes);
      volver(tester);
      await tester.pumpAndSettle();
      expect(p.veces('enCurso'), antes + 1);
      expect(find.text('Yunior canceló el viaje'), findsOneWidget);
    },
  );

  testWidgets('con dos viajes, tocar «Tu conductor llegó» no abre el de otro', (
    tester,
  ) async {
    movil(tester);
    final p = conDos(tester);
    await abrir(tester, p);
    p.solicitudes['nuevo'] = Solicitud.desde({
      ...p.solicitudes['nuevo']!.aMapa(),
      'llegada_en': tester.binding.clock.now().toUtc().toIso8601String(),
    });
    await _conAvisos(tester, tocado: 'llego');
    expect(find.text('Yunior Pérez'), findsNothing);
    expect(
      find.descendant(
        of: clave('pedido-en-curso'),
        matching: find.text('Marcos te espera'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('no pide permiso de avisos si ya no hay nada que recordar', (
    tester,
  ) async {
    movil(tester);
    final servicio = ServicioTurnoFalso()..conNotificaciones = false;
    final p = PedidosFalso();
    acordar(tester, p, 'a', 'Marcos Ruiz', const Duration(minutes: 20));
    await arrancar(
      tester,
      AuthFalso(conSesion: AuthFalso.yunior),
      pedidos: p,
      servicio: servicio,
    );
    expect(servicio.permisosPedidos, 0);
  });

  testWidgets('que acabe un viaje no cierra la lista que está mirando', (
    tester,
  ) async {
    movil(tester);
    final p = conDos(tester);
    await abrir(tester, p);
    await tester.tap(opcionInicio('Lista'));
    await tester.pumpAndSettle();
    expect(opcionInicio('Mapa'), findsOneWidget);
    _caja(tester).read(pedidoEnCursoProvider.notifier).quitar('viejo');
    await tester.pumpAndSettle();
    expect(opcionInicio('Mapa'), findsOneWidget);
  });

  testWidgets('abrir los precios antes de saber cuál es el pedido', (
    tester,
  ) async {
    movil(tester);
    final p = conOfertas()
      ..solicitudes['s1'] = Solicitud(
        id: 's1',
        estado: EstadoSolicitud.abierta,
        caducaEn: tester.binding.clock.now().add(const Duration(minutes: 20)),
        destino: 'Hospital',
      )
      ..fallos['enCurso'] = [sinRed];
    await abrir(tester, p);
    await _conAvisos(tester, tocado: 'precio');
    _caja(tester).invalidate(pedidoEnCursoProvider);
    await tester.pumpAndSettle();
    expect(find.text('2 precios'), findsOneWidget);
  });

  for (final (escala, alto) in [(1.0, 640.0), (1.4, 640.0), (2.0, 780.0)]) {
    for (final cuantos in [0, 1, 3, 5]) {
      testWidgets(
        'con $cuantos y la letra al ${escala * 100} % en 360 dp, se llega al último y a pedir otro',
        (tester) async {
          movil(tester, alto: alto);
          final p = PedidosFalso();
          for (var i = 0; i < cuantos; i++) {
            acordar(tester, p, 'v$i', 'Ana Inventada', Duration(hours: i + 1));
          }
          await abrir(tester, p, escala: escala);
          expect(tester.takeException(), isNull);
          if (cuantos > 0) {
            await traer(tester, 'cancelar-v${cuantos - 1}');
            await tocar(tester, 'cancelar-v${cuantos - 1}');
            await tocar(tester, 'confirmar-si');
            // Ese y ningún otro.
            expect(
              [
                for (final s in p.solicitudes.values)
                  if (s.estado == EstadoSolicitud.cancelada) s.id,
              ],
              ['v${cuantos - 1}'],
            );
          }
          await traer(tester, 'boton-pedir');
          expect(clave('boton-pedir').hitTestable(), findsOneWidget);
        },
      );
    }
  }

  testWidgets(
    'esperando precios con otro viaje acordado: también se pide el teléfono, y nada se tapa',
    (tester) async {
      movil(tester);
      final p = PedidosFalso()
        ..solicitudes['s1'] = Solicitud(
          id: 's1',
          estado: EstadoSolicitud.abierta,
          caducaEn: tester.binding.clock.now().add(const Duration(minutes: 20)),
          destino: 'Hospital',
        );
      acordar(tester, p, 'otro', 'Marcos Ruiz', const Duration(hours: 5));
      await arrancar(
        tester,
        AuthFalso(conSesion: AuthFalso.yunior),
        pedidos: p,
        perfil: PerfilFalso(),
        memoria: const {'marca.telefonoPreguntado': ''},
      );
      await tester.pumpAndSettle();
      expect(find.text('Esperando precios'), findsOneWidget);
      expect(find.text('Poner mi teléfono'), findsOneWidget);
      await tocar(tester, 'boton-volver');
      expect(clave('pedido-en-curso'), findsOneWidget);
      expect(clave('llamar-otro'), findsOneWidget);
    },
  );
}
