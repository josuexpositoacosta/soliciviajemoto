import 'package:flutter_test/flutter_test.dart';
import 'package:soliciviajemoto/features/pedidos/pedido.dart';
import 'package:soliciviajemoto/features/pedidos/pedido_en_curso.dart';

import 'conductores_mapa_test.dart' show abrir, clave, tres;
import 'falsos.dart';
import 'pedidos_falso.dart';
import 'pedir_test.dart' show escribir, opcion, senalarEnMapa, tocar;

Future<void> pedirAYunior(
  WidgetTester tester,
  PedidosFalso pedidos, {
  double escala = 1,
}) async {
  await arrancar(
    tester,
    AuthFalso(conSesion: AuthFalso.yunior),
    cercania: tres(),
    pedidos: pedidos,
    escalaTexto: escala,
    mapaInicio: false,
  );
  await tocar(tester, 'cerca-0');
  expect(find.text('¿A dónde te lleva?'), findsOneWidget);
  // Antes de pedir ya se sabe que después lo ven todos.
  expect(find.textContaining('Después lo ven todos'), findsOneWidget);
  await tocar(tester, 'pedir-a');
  // Se dice a dónde y el pedido ya sale con él puesto.
  await escribir(tester, 'campo-buscar-lugar', 'Terminal');
  await tester.pump(const Duration(milliseconds: 200));
  await tester.pumpAndSettle();
  await tocar(tester, 'boton-usar-escrito');
  await tocar(tester, 'senalar-destino');
  await senalarEnMapa(tester);
}

void main() {
  setUpAll(letraReal);

  for (final (escala, alto) in [(1.0, 640.0), (1.0, 780.0), (1.4, 780.0)]) {
    testWidgets(
      'al elegirlo, «¿A dónde te lleva?» se ve sin arrastrar: letra ${(escala * 100).round()} %, alto ${alto.round()}',
      (tester) async {
        movil(tester, alto: alto);
        await arrancar(
          tester,
          AuthFalso(conSesion: AuthFalso.yunior),
          cercania: tres(),
          pedidos: PedidosFalso(),
          escalaTexto: escala,
          mapaInicio: false,
        );
        await tocar(tester, 'cerca-0');
        expect(clave('pedir-a').hitTestable(), findsOneWidget);
        // Entero, no solo su centro.
        expect(
          tester.getBottomLeft(clave('pedir-a')).dy,
          lessThanOrEqualTo(tester.getTopLeft(clave('destino-0')).dy),
        );
      },
    );
  }

  testWidgets('él lo ve primero, con la cuenta, y al minuto todos', (
    tester,
  ) async {
    movil(tester);
    final pedidos = PedidosFalso()..puedenRecibir = {'f1'};
    await pedirAYunior(tester, pedidos);
    expect(clave('pides-a'), findsOneWidget);
    expect(clave('lo-ve-primero'), findsOneWidget);
    expect(find.text('Pedir a Yunior'), findsOneWidget);
    await tocar(tester, 'boton-pedir-ofertas');
    expect(pedidos.pedidos.values.single.ficha, 'f1');
    expect(find.textContaining('Yunior lo ve primero · '), findsOneWidget);
    expect(find.text('Esperando a Yunior'), findsOneWidget);
    expect(clave('cuenta-preferente'), findsOneWidget);

    for (var i = 0; i < 61; i++) {
      await tester.pump(const Duration(seconds: 1));
    }
    expect(clave('cuenta-preferente'), findsNothing);
    expect(find.textContaining('Ya lo ven todos'), findsOneWidget);
    expect(find.text('Esperando a Yunior'), findsNothing);
  });

  testWidgets('si no puede recibirlo, dice que salió para todos', (
    tester,
  ) async {
    movil(tester);
    await pedirAYunior(tester, PedidosFalso());
    await tocar(tester, 'boton-pedir-ofertas');
    expect(find.textContaining('Salió para todos'), findsOneWidget);
    expect(clave('cuenta-preferente'), findsNothing);
  });

  testWidgets('reintentar es el mismo pedido y sigue siendo para él', (
    tester,
  ) async {
    movil(tester);
    final pedidos = PedidosFalso()
      ..puedenRecibir = {'f1'}
      ..fallos['pedir'] = [sinRed]
      ..guardarAntesDeFallar = true;
    await pedirAYunior(tester, pedidos);
    await tocar(tester, 'boton-pedir-ofertas');
    await tocar(tester, 'boton-pedir-ofertas');
    expect(pedidos.llamadas.where((l) => l.startsWith('pedir')), [
      'pedir p1',
      'pedir p1',
    ]);
    expect(pedidos.pedidos.values.single.ficha, 'f1');
    expect(find.textContaining('Yunior lo ve primero · '), findsOneWidget);
  });

  testWidgets('se puede cambiar a todos antes de pedir', (tester) async {
    movil(tester);
    final pedidos = PedidosFalso()..puedenRecibir = {'f1'};
    await pedirAYunior(tester, pedidos);
    await tocar(tester, 'pedir-a-todos');
    expect(clave('pides-a'), findsNothing);
    await tocar(tester, 'boton-pedir-ofertas');
    expect(pedidos.pedidos.values.single.ficha, isNull);
    expect(clave('aviso-preferente'), findsNothing);
  });

  testWidgets('con otro transporte avisa de que irá a todos', (tester) async {
    movil(tester);
    await pedirAYunior(tester, PedidosFalso());
    await opcion(tester, 'tipo', 'tipo-bicitaxi');
    expect(find.text('Pedir precios'), findsOneWidget);
    expect(clave('otro-transporte'), findsOneWidget);
    expect(clave('lo-ve-primero'), findsNothing);
  });

  testWidgets('sin ficha no se le puede pedir a él', (tester) async {
    movil(tester);
    await abrir(tester);
    await tocar(tester, 'cerca-1');
    expect(clave('pedir-a'), findsNothing);
    expect(clave('boton-pedir'), findsOneWidget);
    expect(clave('para-todos'), findsOneWidget);
  });

  for (final (ancho, alto, escala) in [
    (360.0, 640.0, 1.4),
    (360.0, 780.0, 2.0),
    (780.0, 360.0, 1.4),
  ]) {
    testWidgets(
      'cabe en ${ancho.round()} × ${alto.round()}, letra ${(escala * 100).round()} %',
      (tester) async {
        movil(tester, ancho: ancho, alto: alto);
        await pedirAYunior(
          tester,
          PedidosFalso()..puedenRecibir = {'f1'},
          escala: escala,
        );
        expect(tester.takeException(), isNull);
        await tocar(tester, 'boton-pedir-ofertas');
        expect(clave('aviso-preferente'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  test('la cuenta sobrevive a cerrar la app y nunca pasa de un minuto', () {
    final ahora = DateTime(2026, 12, 22, 17);
    final antes = EnCurso(
      solicitud: Solicitud(
        id: 's1',
        estado: EstadoSolicitud.abierta,
        caducaEn: ahora,
      ),
      caduca: ahora,
      preferente: Preferente(
        nombre: 'Yunior',
        hasta: ahora.add(const Duration(seconds: 40)),
      ),
    );
    final leido = EnCurso.deCopia(antes.aCopia()).preferente!;
    expect(leido.nombre, 'Yunior');
    expect(leido.falta(ahora), const Duration(seconds: 40));
    expect(leido.falta(ahora.add(const Duration(hours: 1))), Duration.zero);
    expect(
      leido.falta(ahora.subtract(const Duration(hours: 1))),
      Preferente.ventaja,
    );
  });
}
