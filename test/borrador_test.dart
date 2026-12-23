import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soliciviajemoto/features/pedidos/borrador.dart';
import 'package:soliciviajemoto/features/pedidos/pedido.dart';
import 'package:soliciviajemoto/features/perfil/transporte.dart';

import 'falsos.dart';
import 'pedidos_falso.dart';
import 'pedir_test.dart';

const copia = 'copia.borrador';

/// Cierra la app y la abre otra vez con lo guardado en el teléfono.
Future<void> reabrir(
  WidgetTester tester,
  PedidosFalso pedidos, {
  AuthFalso? auth,
}) async {
  final memoria = await guardado();
  await tester.pumpWidget(const SizedBox());
  await arrancar(
    tester,
    auth ?? AuthFalso(conSesion: AuthFalso.yunior),
    pedidos: pedidos,
    memoria: memoria,
  );
}

PedidoSinEnviar? sinEnviar(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(Navigator).first))
        .read(pedidoSinEnviarProvider);

void main() {
  testWidgets('lo escrito sigue ahí al cerrar la app y abrirla otra vez', (
    tester,
  ) async {
    movil(tester);
    final pedidos = PedidosFalso();
    await abrirPedir(tester, pedidos: pedidos);
    await escribirDestino(tester, 'Terminal');
    await escribir(tester, 'campo-referencia', 'Portal verde');
    await opcion(tester, 'tipo', 'tipo-auto');
    await escribirNota(tester, 'Llevo una maleta');
    await tester.pump(const Duration(seconds: 1));

    await reabrir(tester, pedidos);
    expect(sinEnviar(tester)?.destino, 'Terminal');
    expect(sinEnviar(tester)?.dudoso, isFalse);
    await tocar(tester, 'boton-pedir');
    expect(find.text('Portal verde'), findsOneWidget);
    await tocar(tester, 'boton-pedir-ofertas');
    final p = pedidos.pedidos.values.single;
    expect(p.destino, 'Terminal');
    expect(p.referencia, 'Portal verde');
    expect(p.nota, 'Llevo una maleta');
    expect(p.tipo, TipoTransporte.auto);
    // Enviado: ya no hay nada a medias.
    expect((await guardado()).keys, isNot(contains(copia)));
    expect(sinEnviar(tester), isNull);
  });

  testWidgets('abrir y cerrar sin escribir no deja nada', (tester) async {
    movil(tester);
    await abrirPedir(tester);
    await tocar(tester, 'boton-volver');
    expect(sinEnviar(tester), isNull);
    expect((await guardado()).keys, isNot(contains(copia)));
  });

  testWidgets('un envío sin respuesta se reintenta igual tras cerrar la app', (
    tester,
  ) async {
    movil(tester);
    final pedidos = PedidosFalso()..fallos['pedir'] = [sinRed];
    await abrirPedir(tester, pedidos: pedidos);
    await escribirDestino(tester, 'Terminal');
    await tocar(tester, 'boton-pedir-ofertas');
    await reabrir(tester, pedidos);
    expect(sinEnviar(tester)?.dudoso, isTrue);
    await tocar(tester, 'boton-pedir');
    await tocar(tester, 'boton-pedir-ofertas');
    expect(pedidos.llamadas.where((l) => l.startsWith('pedir')), [
      'pedir p1',
      'pedir p1',
    ]);
    expect(pedidos.pedidos, hasLength(1));
  });

  testWidgets('si aquel envío sí llegó, al abrir está el pedido y nada a '
      'medias', (tester) async {
    movil(tester);
    final pedidos = PedidosFalso()
      ..fallos['pedir'] = [sinRed]
      ..guardarAntesDeFallar = true;
    await abrirPedir(tester, pedidos: pedidos);
    await escribirDestino(tester, 'Terminal');
    await tocar(tester, 'boton-pedir-ofertas');
    expect((await guardado()).keys, contains(copia));
    await reabrir(tester, pedidos);
    expect(find.text('Buscando ofertas'), findsOneWidget);
    expect(pedidos.solicitudes['p1']!.estado, EstadoSolicitud.abierta);
    expect((await guardado()).keys, isNot(contains(copia)));
  });

  testWidgets('se borra al salir de la cuenta, aunque esté a medio escribir', (
    tester,
  ) async {
    movil(tester);
    final auth = AuthFalso(conSesion: AuthFalso.yunior);
    await arrancar(tester, auth);
    await tocar(tester, 'boton-pedir');
    await escribirDestino(tester, 'Terminal');
    await escribir(tester, 'campo-referencia', 'Portal verde');
    await tester.pump(const Duration(seconds: 1));
    expect((await guardado()).keys, contains(copia));
    await escribir(tester, 'campo-referencia', 'Portal azul');
    await auth.salir();
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 1));
    expect((await guardado()).keys, isNot(contains(copia)));
  });

  testWidgets('descartar lo borra; lo de hace más de un día no vuelve', (
    tester,
  ) async {
    movil(tester);
    final pedidos = PedidosFalso();
    await abrirPedir(tester, pedidos: pedidos);
    await escribirDestino(tester, 'Terminal');
    await tocar(tester, 'boton-volver');
    expect(sinEnviar(tester)?.destino, 'Terminal');
    await tester.pump(const Duration(hours: 25));
    await reabrir(tester, pedidos);
    expect(sinEnviar(tester), isNull);

    await tocar(tester, 'boton-pedir');
    await escribirDestino(tester, 'Hospital');
    await tocar(tester, 'boton-volver');
    ProviderScope.containerOf(tester.element(find.byType(Navigator).first))
        .read(borradorProvider)
        .descartar();
    await tester.pumpAndSettle();
    expect(sinEnviar(tester), isNull);
    expect((await guardado()).keys, isNot(contains(copia)));
  });
}
