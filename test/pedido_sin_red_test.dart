import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soliciviajemoto/features/pedidos/pedido.dart';
import 'package:soliciviajemoto/features/pedidos/pedido_en_curso.dart';

import 'falsos.dart';
import 'pedidos_falso.dart';
import 'pedir_test.dart' show tocar;

const clave = 'copia.pedido';

PedidosFalso conAbierta(WidgetTester tester) =>
    PedidosFalso()
      ..solicitudes['s1'] = Solicitud(
        id: 's1',
        estado: EstadoSolicitud.abierta,
        caducaEn: tester.binding.clock.now().add(const Duration(minutes: 28)),
        referencia: 'Portal verde',
        destino: 'Hospital',
      );

/// Cierra la app y la abre otra vez con lo guardado en el teléfono.
Future<void> reabrir(WidgetTester tester, PedidosFalso pedidos) async {
  final memoria = await guardado();
  await tester.pumpWidget(const SizedBox());
  await arrancar(
    tester,
    AuthFalso(conSesion: AuthFalso.yunior),
    pedidos: pedidos,
    memoria: memoria,
  );
  // La copia se comprueba justo después de enseñarla.
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'sin red enseña el pedido guardado, lo avisa y no deja pedir otro',
    (tester) async {
      movil(tester);
      await arrancar(
        tester,
        AuthFalso(conSesion: AuthFalso.yunior),
        pedidos: conAbierta(tester),
      );
      expect((await guardado()).keys, contains(clave));

      final pedidos = conAbierta(tester)
        ..fallos['enCurso'] = [sinRed]
        ..fallos['ofertas'] = [sinRed];
      await reabrir(tester, pedidos);
      expect(find.text('Tienes un pedido abierto'), findsOneWidget);
      expect(find.byKey(const Key('pedido-sin-comprobar')), findsOneWidget);
      expect(find.text('Pedir viaje aquí'), findsNothing);
      await tocar(tester, 'boton-pedir');
      expect(find.text('Buscando ofertas'), findsOneWidget);
      expect(find.text('Sin conexión'), findsOneWidget);
      expect(pedidos.veces('pedir'), 0);
    },
  );

  testWidgets('al volver la red se comprueba solo y se quita el aviso', (
    tester,
  ) async {
    movil(tester);
    await arrancar(
      tester,
      AuthFalso(conSesion: AuthFalso.yunior),
      pedidos: conAbierta(tester),
    );
    final pedidos = conAbierta(tester)..fallos['enCurso'] = [sinRed];
    await reabrir(tester, pedidos);
    expect(find.byKey(const Key('pedido-sin-comprobar')), findsOneWidget);
    await tester.pump(PedidoEnCursoControl.reintentos.first);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('pedido-sin-comprobar')), findsNothing);
    // Sigue en el inicio: no se le cambia de pantalla más tarde.
    expect(find.byKey(const Key('pedido-en-curso')), findsOneWidget);
    expect(pedidos.veces('enCurso'), 2);
  });

  testWidgets('con red, la copia no estorba: vuelve a sus ofertas', (
    tester,
  ) async {
    movil(tester);
    await arrancar(
      tester,
      AuthFalso(conSesion: AuthFalso.yunior),
      pedidos: conAbierta(tester),
    );
    final pedidos = conAbierta(tester);
    await reabrir(tester, pedidos);
    expect(find.text('Buscando ofertas'), findsOneWidget);
    expect(pedidos.veces('enCurso'), 1);
  });

  testWidgets('si el servidor ya no lo tiene, desaparece y se borra la copia', (
    tester,
  ) async {
    movil(tester);
    await arrancar(
      tester,
      AuthFalso(conSesion: AuthFalso.yunior),
      pedidos: conAbierta(tester),
    );
    await reabrir(tester, PedidosFalso());
    expect(find.byKey(const Key('pedido-en-curso')), findsNothing);
    expect(find.text('Pedir viaje aquí'), findsOneWidget);
    expect((await guardado()).keys, isNot(contains(clave)));
  });

  testWidgets('la copia se borra al cancelar y al salir de la cuenta', (
    tester,
  ) async {
    movil(tester);
    await arrancar(
      tester,
      AuthFalso(conSesion: AuthFalso.yunior),
      pedidos: conAbierta(tester),
    );
    await tocar(tester, 'boton-cancelar-pedido');
    await tocar(tester, 'confirmar-si');
    expect((await guardado()).keys, isNot(contains(clave)));

    await tester.pumpWidget(const SizedBox());
    final auth = AuthFalso(conSesion: AuthFalso.yunior);
    await arrancar(tester, auth, pedidos: conAbierta(tester));
    expect((await guardado()).keys, contains(clave));
    await auth.salir();
    await tester.pumpAndSettle();
    expect((await guardado()).keys, isNot(contains(clave)));
  });

  test('la copia conserva lo que se ve y no lleva datos del conductor', () {
    final antes = EnCurso(
      solicitud: Solicitud(
        id: 's1',
        estado: EstadoSolicitud.abierta,
        caducaEn: DateTime(2026, 12, 22, 17),
        hora: DateTime(2026, 12, 22, 18, 30),
        destino: 'Hospital',
        nota: 'Llevo una maleta',
      ),
      caduca: DateTime(2026, 12, 22, 17, 5),
    );
    final copia = antes.aCopia();
    final leido = EnCurso.deCopia(copia);
    expect(leido.pendiente, isTrue);
    expect(leido.caduca, antes.caduca);
    expect(leido.solicitud.hora, antes.solicitud.hora);
    expect(leido.solicitud.destino, 'Hospital');
    expect(leido.solicitud.nota, 'Llevo una maleta');
    expect(copia.keys, ['solicitud', 'caduca']);
  });
}
