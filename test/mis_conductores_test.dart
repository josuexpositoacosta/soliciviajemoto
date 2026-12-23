import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soliciviajemoto/features/pedidos/pedido.dart';
import 'package:soliciviajemoto/features/pedidos/pedidos_repositorio.dart';

import 'conductores_falso.dart';
import 'falsos.dart';
import 'ofertas_test.dart' show oferta;
import 'pedidos_falso.dart';
import 'pedir_test.dart' show tocar;

const clave = 'copia.conductores';

Finder en(String conductor, String clave) => find.descendant(
  of: find.byKey(Key('conductor-$conductor')),
  matching: find.byKey(Key(clave)),
);

Future<void> tocarEn(WidgetTester tester, String conductor, String c) async {
  await tester.ensureVisible(en(conductor, c));
  await tester.pumpAndSettle();
  await tester.tap(en(conductor, c));
  await tester.pumpAndSettle();
}

/// El cliente en su pestaña «Mis viajes».
Future<void> abrir(
  WidgetTester tester,
  ConductoresFalso conductores, {
  TelefonoFalso? telefono,
  Map<String, Object> memoria = const {},
  double escala = 1,
}) async {
  await tester.pumpWidget(const SizedBox());
  await arrancar(
    tester,
    AuthFalso(conSesion: AuthFalso.yunior),
    conductores: conductores,
    telefono: telefono,
    memoria: memoria,
    escalaTexto: escala,
  );
  await tocar(tester, 'destino-1');
}

/// El viaje s1 del cliente, recién terminado.
Future<void> terminado(
  WidgetTester tester,
  ConductoresFalso conductores, {
  double escala = 1,
}) async {
  final pedidos = PedidosFalso()
    ..ofertas['s1'] = [oferta('o1', 150)]
    ..solicitudes['s1'] = Solicitud(
      id: 's1',
      estado: EstadoSolicitud.abierta,
      caducaEn: tester.binding.clock.now().add(const Duration(minutes: 28)),
    );
  await arrancar(
    tester,
    AuthFalso(conSesion: AuthFalso.yunior),
    pedidos: pedidos,
    conductores: conductores,
    escalaTexto: escala,
  );
  await tocar(tester, 'elegir-o1');
  await tocar(tester, 'mas-opciones');
  await tocar(tester, 'boton-terminar');
  await tocar(tester, 'confirmar-si');
  expect(find.byKey(const Key('viaje-terminado')), findsOneWidget);
}

void main() {
  testWidgets('vacía explica cómo se llena, y no se consulta en bucle', (
    tester,
  ) async {
    movil(tester);
    final conductores = ConductoresFalso();
    await arrancar(
      tester,
      AuthFalso(conSesion: AuthFalso.yunior),
      conductores: conductores,
    );
    expect(conductores.llamadas, isEmpty);
    await tocar(tester, 'destino-1');
    expect(find.text('Aún no has guardado conductores'), findsOneWidget);
    expect(
      find.textContaining('toca «Guardar en Mis conductores»'),
      findsOneWidget,
    );
    await tocar(tester, 'destino-0');
    await tocar(tester, 'destino-1');
    expect(conductores.veces('lista'), 1);
    await tester.pump(const Duration(minutes: 30));
    expect(conductores.veces('lista'), 1);
    await tocar(tester, 'destino-0');
    await tocar(tester, 'destino-1');
    expect(conductores.veces('lista'), 2);
  });

  testWidgets('enseña transporte y disponibilidad; Llamar y SMS solo con '
      'permiso', (tester) async {
    movil(tester);
    final telefono = TelefonoFalso();
    await abrir(
      tester,
      ConductoresFalso()..lista = [yunior, dayana],
      telefono: telefono,
    );
    expect(find.text('Yunior Pérez Muñoz'), findsOneWidget);
    expect(find.textContaining('Moto · Suzuki GN 125 · roja'), findsOneWidget);
    // Dayana no tiene ficha activa: de ella no se dice nada.
    expect(find.text('Disponible ahora'), findsOneWidget);
    expect(find.text('No disponible ahora'), findsNothing);
    await tocarEn(tester, 'g1', 'boton-llamar');
    await tocarEn(tester, 'g1', 'boton-sms');
    expect(telefono.llamadas, ['tel +53 5 123 4567', 'sms +53 5 123 4567']);
    expect(en('g2', 'boton-llamar'), findsNothing);
    expect(find.text('No tiene el teléfono visible.'), findsOneWidget);
  });

  testWidgets('sin red llama igual; al conectar se borra lo que ya no está', (
    tester,
  ) async {
    movil(tester);
    final conductores = ConductoresFalso()..lista = [yunior, dayana];
    await abrir(tester, conductores);

    conductores.sinConexion = true;
    final telefono = TelefonoFalso();
    await abrir(
      tester,
      conductores,
      telefono: telefono,
      memoria: await guardado(),
    );
    expect(
      find.textContaining('Llamar y SMS funcionan sin internet'),
      findsOneWidget,
    );
    expect(find.text('Disponible ahora'), findsNothing);
    await tocarEn(tester, 'g1', 'boton-llamar');
    expect(telefono.llamadas, ['tel +53 5 123 4567']);

    conductores
      ..sinConexion = false
      ..lista = [dayana];
    await tocar(tester, 'reintentar-mis-conductores');
    expect(find.text('Yunior Pérez Muñoz'), findsNothing);
    expect(find.text('Dayana Díaz'), findsOneWidget);
    expect('${(await guardado())[clave]}', isNot(contains('123 4567')));
  });

  testWidgets('la primera vez sin red lo dice y deja reintentar', (
    tester,
  ) async {
    movil(tester);
    final conductores = ConductoresFalso()
      ..lista = [yunior]
      ..sinConexion = true;
    await abrir(tester, conductores);
    expect(find.byKey(const Key('fallo-mis-conductores')), findsOneWidget);
    // No se sabe si tiene: no se dice que esté vacía.
    expect(find.text('Aún no has guardado conductores'), findsNothing);
    conductores.sinConexion = false;
    await tocar(tester, 'reintentar-mis-conductores');
    expect(find.text('Yunior Pérez Muñoz'), findsOneWidget);
  });

  testWidgets('quitar pregunta; si falla sigue ahí, y al final no queda nada', (
    tester,
  ) async {
    movil(tester);
    final conductores = ConductoresFalso()..lista = [yunior, dayana];
    await abrir(tester, conductores);
    await tocarEn(tester, 'g1', 'quitar-conductor');
    await tocar(tester, 'confirmar-no');
    expect(conductores.veces('quitar'), 0);

    conductores.fallo = sinRed;
    await tocarEn(tester, 'g1', 'quitar-conductor');
    await tocar(tester, 'confirmar-si');
    expect(find.byKey(const Key('fallo-quitar')), findsOneWidget);
    expect(find.text('Yunior Pérez Muñoz'), findsOneWidget);

    await tocarEn(tester, 'g1', 'quitar-conductor');
    await tocar(tester, 'confirmar-si');
    expect(find.text('Yunior Pérez Muñoz'), findsNothing);
    expect(find.text('Dayana Díaz'), findsOneWidget);
    expect('${(await guardado())[clave]}', isNot(contains('123 4567')));
  });

  testWidgets('al salir de la cuenta se borra, y la de otro no se enseña', (
    tester,
  ) async {
    movil(tester);
    final conductores = ConductoresFalso()..lista = [yunior];
    await abrir(tester, conductores);
    final copia = await guardado();
    expect(copia.keys, contains(clave));
    await tocar(tester, 'destino-2');
    await tocar(tester, 'boton-salir');
    await tocar(tester, 'confirmar-si');
    expect((await guardado()).keys, isNot(contains(clave)));

    conductores.sinConexion = true;
    await abrir(
      tester,
      conductores,
      memoria: {clave: '${copia[clave]}'.replaceFirst('"u1"', '"otro"')},
    );
    expect(find.text('Yunior Pérez Muñoz'), findsNothing);
  });

  testWidgets(
    'al terminar un viaje se guarda y queda para cuando no haya red',
    (tester) async {
      movil(tester);
      final conductores = ConductoresFalso()..fallo = sinRed;
      await terminado(tester, conductores);
      await tocar(tester, 'boton-guardar-conductor');
      expect(find.byKey(const Key('fallo-guardar-conductor')), findsOneWidget);
      await tocar(tester, 'boton-guardar-conductor');
      expect(find.byKey(const Key('conductor-guardado')), findsOneWidget);
      expect(find.byKey(const Key('boton-guardar-conductor')), findsNothing);
      expect(conductores.llamadas, ['guardar s1', 'guardar s1']);

      conductores.sinConexion = true;
      await tocar(tester, 'boton-al-inicio');
      await tocar(tester, 'destino-1');
      expect(find.text('Yunior Pérez'), findsOneWidget);
      expect(en('g1', 'boton-llamar'), findsOneWidget);
    },
  );

  testWidgets('guardar uno no pierde los que ya había en el teléfono', (
    tester,
  ) async {
    movil(tester);
    await abrir(tester, ConductoresFalso()..lista = [dayana]);
    final antes = await guardado();
    await tester.pumpWidget(const SizedBox());
    final pedidos = PedidosFalso()
      ..ofertas['s1'] = [oferta('o1', 150)]
      ..solicitudes['s1'] = Solicitud(
        id: 's1',
        estado: EstadoSolicitud.abierta,
        caducaEn: tester.binding.clock.now().add(const Duration(minutes: 28)),
      );
    await arrancar(
      tester,
      AuthFalso(conSesion: AuthFalso.yunior),
      pedidos: pedidos,
      conductores: ConductoresFalso(),
      memoria: antes,
    );
    await tocar(tester, 'elegir-o1');
    await tocar(tester, 'mas-opciones');
    await tocar(tester, 'boton-terminar');
    await tocar(tester, 'confirmar-si');
    await tocar(tester, 'boton-guardar-conductor');
    expect(
      '${(await guardado())[clave]}',
      allOf(contains('Yunior Pérez'), contains('Dayana Díaz')),
    );
  });

  testWidgets(
    'si el conductor no quiere que le guarden, lo dice y no insiste',
    (tester) async {
      movil(tester);
      await terminado(
        tester,
        ConductoresFalso()
          ..fallo = const PedidoFallido(
            MotivoFallo.yaNoSePuede,
            'Ese conductor prefiere que no le guarden',
          ),
      );
      await tocar(tester, 'boton-guardar-conductor');
      expect(
        find.text('Ese conductor prefiere que no le guarden'),
        findsOneWidget,
      );
      expect(find.byKey(const Key('boton-guardar-conductor')), findsNothing);
    },
  );

  for (final tema in Brightness.values) {
    for (final (escala, alto) in [
      (1.4, 640.0),
      (2.0, 780.0),
      (1.4, 360.0),
      (2.0, 360.0),
    ]) {
      final como =
          'letra al ${(escala * 100).round()} % en ${alto < 480 ? 'horizontal' : '360 × ${alto.round()}'}, tema ${tema.name}';
      void preparar(WidgetTester tester) {
        movil(tester, alto: alto, ancho: alto < 480 ? 780 : 360);
        tester.platformDispatcher.platformBrightnessTestValue = tema;
        addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
      }

      testWidgets('la lista cabe con $como', (tester) async {
        preparar(tester);
        final conductores = ConductoresFalso();
        await abrir(tester, conductores, escala: escala);
        expect(tester.takeException(), isNull);
        conductores.lista = [yunior, dayana];
        await tester.pump(const Duration(minutes: 2));
        await tocar(tester, 'destino-0');
        await tocar(tester, 'destino-1');
        for (final c in ['boton-llamar', 'boton-sms', 'quitar-conductor']) {
          expect(
            tester.getSize(en('g1', c)).height,
            greaterThanOrEqualTo(48),
            reason: c,
          );
        }
        conductores.sinConexion = true;
        await tocarEn(tester, 'g1', 'quitar-conductor');
        await tocar(tester, 'confirmar-si');
        expect(tester.takeException(), isNull);
        await tester.scrollUntilVisible(
          find.textContaining('Actualizado:'),
          200,
          scrollable: find.descendant(
            of: find.byKey(const Key('mis-conductores')),
            matching: find.byType(Scrollable),
          ),
        );
        expect(tester.takeException(), isNull);
      });

      testWidgets('guardar al terminar cabe con $como', (tester) async {
        preparar(tester);
        await terminado(
          tester,
          ConductoresFalso()..fallo = sinRed,
          escala: escala,
        );
        await tocar(tester, 'boton-guardar-conductor');
        await tocar(tester, 'boton-guardar-conductor');
        expect(tester.takeException(), isNull);
      });
    }
  }
}
