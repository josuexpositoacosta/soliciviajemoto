import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soliciviajemoto/features/conductores/conductores_repositorio.dart';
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

/// La lista solo construye lo que está cerca de verse.
Future<void> bajarA(WidgetTester tester, Finder f) async {
  if (f.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      f,
      60,
      scrollable: find.descendant(
        of: find.byKey(const Key('mis-conductores')),
        matching: find.byType(Scrollable),
      ),
    );
  }
}

Future<void> tocarEn(WidgetTester tester, String conductor, String c) async {
  await bajarA(tester, en(conductor, c));
  await tester.ensureVisible(en(conductor, c));
  await tester.pumpAndSettle();
  await tester.tap(en(conductor, c));
  await tester.pumpAndSettle();
}

/// «Quitar», en el menú de su tarjeta. Aún se puede deshacer.
Future<void> quitar(WidgetTester tester, String conductor) async {
  await tocarEn(tester, conductor, 'menu-conductor');
  await tocar(tester, 'quitar-conductor');
}

/// Pasa el tiempo de deshacer.
Future<void> esperar(WidgetTester tester, {int segundos = 6}) async {
  await tester.pump(Duration(seconds: segundos));
  await tester.pumpAndSettle();
}

/// El cliente en su pestaña «Conductores».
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
  testWidgets('con 1 000 guardados se construyen menos de 40', (tester) async {
    movil(tester);
    await abrir(
      tester,
      ConductoresFalso()
        ..lista = [
          for (var n = 0; n < 1000; n++)
            ConductorGuardado(id: 'm$n', nombre: 'Conductor $n'),
        ],
    );
    final construidas = find.byKey(
      const Key('menu-conductor'),
      skipOffstage: false,
    );
    expect(construidas, findsAtLeastNWidgets(1));
    expect(construidas.evaluate().length, lessThan(40));
  });

  for (final escala in const [1.4, 2.0]) {
    testWidgets(
      'las pestañas no parten «Conductores», con letra al ${(escala * 100).round()} %',
      (tester) async {
        await tester.runAsync(letraReal);
        movil(tester);
        await abrir(tester, ConductoresFalso(), escala: escala);
        final pestanas = find.byKey(const Key('conductores-o-viajes'));
        Finder texto(String t) =>
            find.descendant(of: pestanas, matching: find.text(t));
        for (final t in ['Conductores', 'Viajes']) {
          expect(
            tester.getSize(texto(t)).height,
            lessThan(15 * escala * 1.9),
            reason: t,
          );
        }
        // Una al lado de la otra mientras quepan; si no, una debajo de otra.
        final (uno, otro) = (
          tester.getCenter(texto('Conductores')),
          tester.getCenter(texto('Viajes')),
        );
        expect(otro.dy > uno.dy, escala == 2.0);
        expect(tester.takeException(), isNull);
      },
    );
  }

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
    expect(find.text('Aún no tienes ninguno'), findsOneWidget);
    expect(
      find.textContaining('Al terminar un viaje podrás guardar'),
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
    // Dayana no tiene ficha activa: de ella no se dice si está libre.
    expect(find.text('Libre · moto'), findsOneWidget);
    expect(find.textContaining('Ocupado'), findsNothing);
    await tocarEn(tester, 'g1', 'boton-llamar');
    // Lo demás, en su ficha.
    await tocarEn(tester, 'g1', 'menu-conductor');
    expect(find.textContaining('Moto · Suzuki GN 125 · roja'), findsOneWidget);
    expect(find.text('Disponible ahora'), findsOneWidget);
    await tocar(tester, 'menu-sms');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(telefono.llamadas, [
      'tel +53 5 123 4567',
      'sms +53 5 123 4567 Hola, soy Yunior, vi tu contacto en SoliciViajeMoto. ¿Puedes llevarme?',
    ]);
    expect(en('g2', 'boton-llamar'), findsNothing);
    expect(find.text('Su teléfono ahora no está disponible.'), findsOneWidget);
  });

  for (final encendida in [true, false]) {
    testWidgets(
      'en su ficha ${encendida ? 'sale' : 'no sale'} su nivel con la función ${encendida ? 'encendida' : 'apagada'}',
      (tester) async {
        movil(tester);
        final guardado = ConductorGuardado.desde({
          ...yunior.aMapa(),
          'nivel': 'Plata',
        });
        // La copia del teléfono también lo recuerda.
        expect(guardado.sinPreguntar.nivel, 'Plata');
        await abrir(
          tester,
          ConductoresFalso()..lista = [guardado],
          memoria: {
            'copia.funciones': jsonEncode({
              'usuario': 'u1',
              'datos': {
                'v': 'a',
                if (encendida) 'niveles': <String, dynamic>{},
              },
            }),
          },
        );
        await tocarEn(tester, 'g1', 'menu-conductor');
        expect(find.text('Plata'), encendida ? findsOneWidget : findsNothing);
      },
    );
  }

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
    expect(find.textContaining('Libre'), findsNothing);
    await tocarEn(tester, 'g1', 'boton-llamar');
    expect(telefono.llamadas, ['tel +53 5 123 4567']);

    conductores
      ..sinConexion = false
      ..lista = [dayana];
    // La lista solo construye lo cercano: se vuelve arriba, donde está «Reintentar».
    await tester.drag(
      find.byKey(const Key('mis-conductores')),
      const Offset(0, 1000),
    );
    await tester.pumpAndSettle();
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
    expect(find.text('Aún no tienes ninguno'), findsNothing);
    conductores.sinConexion = false;
    await tocar(tester, 'reintentar-mis-conductores');
    expect(find.text('Yunior Pérez Muñoz'), findsOneWidget);
  });

  testWidgets('quitar se puede deshacer, y hasta entonces no se envía nada', (
    tester,
  ) async {
    movil(tester);
    final conductores = ConductoresFalso()..lista = [yunior, dayana];
    await abrir(tester, conductores);
    await quitar(tester, 'g1');
    expect(find.text('Quitaste a Yunior'), findsOneWidget);
    await esperar(tester, segundos: 5);
    await tocar(tester, 'deshacer');
    await esperar(tester, segundos: 60);
    expect(conductores.veces('quitar'), 0);
    expect(find.text('Yunior Pérez Muñoz'), findsOneWidget);

    await quitar(tester, 'g1');
    await quitar(tester, 'g2');
    expect(find.text('Deshacer'), findsNWidgets(2));
    await esperar(tester);
    expect(conductores.veces('quitar'), 2);
    expect(find.text('Aún no tienes ninguno'), findsOneWidget);
  });

  testWidgets('si falla vuelve a la lista, y al final no queda nada', (
    tester,
  ) async {
    movil(tester);
    final conductores = ConductoresFalso()..lista = [yunior, dayana];
    await abrir(tester, conductores);
    conductores.fallo = sinRed;
    await quitar(tester, 'g1');
    await esperar(tester);
    expect(find.byKey(const Key('fallo-quitar')), findsOneWidget);
    expect(find.text('Yunior Pérez Muñoz'), findsOneWidget);

    await quitar(tester, 'g1');
    await esperar(tester);
    expect(find.text('Yunior Pérez Muñoz'), findsNothing);
    expect(find.text('Dayana Díaz'), findsOneWidget);
    expect('${(await guardado())[clave]}', isNot(contains('123 4567')));
  });

  testWidgets('al ir a otra pestaña se quita igual; con la app escondida la '
      'cuenta espera, y si se cierra sigue guardado', (tester) async {
    movil(tester);
    final conductores = ConductoresFalso()..lista = [yunior, dayana];
    await abrir(tester, conductores);
    await quitar(tester, 'g2');
    await tocar(tester, 'destino-0');
    await esperar(tester);
    expect(conductores.llamadas.last, 'quitar g2');

    await tocar(tester, 'destino-1');
    await quitar(tester, 'g1');
    for (final e in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(e);
    }
    await tester.pump(const Duration(minutes: 5));
    expect(conductores.veces('quitar'), 1);
    // Android la cierra: nada enviado y la copia intacta.
    expect('${(await guardado())[clave]}', contains('Yunior'));
    for (final e in [
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(e);
    }
    await tester.pumpAndSettle();
    expect(find.text('Deshacer'), findsOneWidget);
    await esperar(tester);
    expect(conductores.veces('quitar'), 2);
  });

  testWidgets('con el lector de pantalla hay más tiempo para deshacer', (
    tester,
  ) async {
    movil(tester);
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(accessibleNavigation: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final conductores = ConductoresFalso()..lista = [yunior];
    await abrir(tester, conductores);
    await quitar(tester, 'g1');
    await esperar(tester, segundos: 15);
    expect(conductores.veces('quitar'), 0);
    await esperar(tester);
    expect(conductores.veces('quitar'), 1);
  });

  testWidgets('a uno disponible se le pide desde su tarjeta', (tester) async {
    movil(tester);
    await abrir(tester, ConductoresFalso()..lista = [yunior, dayana]);
    expect(en('g2', 'pedirle'), findsNothing);
    await tocarEn(tester, 'g1', 'pedirle');
    expect(find.text('Lo ve primero'), findsOneWidget);
  });

  testWidgets('los libres van primero', (tester) async {
    // Con la letra de las pruebas cada fila es alta.
    movil(tester, alto: 2000);
    await abrir(tester, ConductoresFalso()..lista = [dayana, yunior]);
    expect(
      tester.getTopLeft(find.byKey(const Key('conductor-g1'))).dy,
      lessThan(tester.getTopLeft(find.byKey(const Key('conductor-g2'))).dy),
    );
  });

  testWidgets('el del último viaje se puede guardar más tarde', (tester) async {
    movil(tester);
    final conductores = ConductoresFalso();
    await terminado(tester, conductores);
    await tocar(tester, 'boton-al-inicio');
    expect('${await guardado()}', isNot(contains('123 4567')));
    // También otro día, con la app cerrada en medio.
    await abrir(tester, conductores, memoria: await guardado());
    expect(find.byKey(const Key('sugerido')), findsOneWidget);
    expect(find.text('Tu último viaje, hoy'), findsOneWidget);
    conductores.fallo = sinRed;
    await tocar(tester, 'guardar-sugerido');
    expect(find.byKey(const Key('fallo-guardar-sugerido')), findsOneWidget);
    await tocar(tester, 'guardar-sugerido');
    expect(find.byKey(const Key('sugerido')), findsNothing);
    expect(find.byKey(const Key('conductor-g1')), findsOneWidget);
    expect((await guardado()).keys, isNot(contains('copia.ultimoViaje')));
  });

  testWidgets('si no se quiere guardar no se vuelve a proponer, y si ya se '
      'guardó al terminar, tampoco', (tester) async {
    movil(tester);
    await terminado(tester, ConductoresFalso());
    await tocar(tester, 'boton-al-inicio');
    await tocar(tester, 'destino-1');
    await tocar(tester, 'no-guardar');
    expect(find.byKey(const Key('sugerido')), findsNothing);
    expect((await guardado()).keys, isNot(contains('copia.ultimoViaje')));

    await tester.pumpWidget(const SizedBox());
    await terminado(tester, ConductoresFalso());
    await tocar(tester, 'boton-guardar-conductor');
    await tocar(tester, 'boton-al-inicio');
    await tocar(tester, 'destino-1');
    expect(find.byKey(const Key('sugerido')), findsNothing);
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
        for (final c in ['menu-conductor', 'pedirle', 'boton-llamar']) {
          await bajarA(tester, en('g1', c));
          expect(
            tester.getSize(en('g1', c)).height,
            greaterThanOrEqualTo(48),
            reason: c,
          );
        }
        conductores.sinConexion = true;
        await quitar(tester, 'g1');
        expect(tester.takeException(), isNull);
        await bajarA(tester, find.byKey(const Key('deshacer')));
        expect(
          tester.getSize(find.byKey(const Key('deshacer'))).height,
          greaterThanOrEqualTo(48),
        );
        await esperar(tester);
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
