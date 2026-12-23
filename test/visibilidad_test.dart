import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';

import 'conductores_falso.dart';
import 'falsos.dart';
import 'inicio_test.dart' show conductor;
import 'pedir_test.dart' show tocar;

/// El conductor en su perfil.
Future<void> abrir(
  WidgetTester tester,
  ConductoresFalso conductores, {
  PerfilFalso? perfil,
  Map<String, Object> memoria = const {},
  double escala = 1,
}) async {
  await tester.pumpWidget(const SizedBox());
  await arrancar(
    tester,
    AuthFalso(conSesion: AuthFalso.yunior),
    perfil: perfil ?? conductor(),
    conductores: conductores,
    memoria: memoria,
    escalaTexto: escala,
  );
  await tocar(tester, 'destino-2');
}

bool encendido(WidgetTester tester, String clave) =>
    tester.widget<FilaInterruptor>(find.byKey(Key(clave))).valor;

void main() {
  testWidgets('apagada de fábrica; antes de activarla enseña cómo se verá y no '
      'enseña los números', (tester) async {
    movil(tester);
    final conductores = ConductoresFalso();
    await abrir(tester, conductores);
    expect(encendido(tester, 'interruptor-ficha'), isFalse);
    expect(encendido(tester, 'interruptor-guardarme'), isTrue);

    await tocar(tester, 'interruptor-ficha');
    final previa = find.byKey(const Key('previa-ficha'));
    for (final t in ['Yunior Pérez', 'No disponible ahora']) {
      expect(
        find.descendant(of: previa, matching: find.text(t)),
        findsOneWidget,
        reason: t,
      );
    }
    expect(
      find.descendant(
        of: previa,
        matching: find.textContaining('Moto · Suzuki GN 125 · rojo'),
      ),
      findsOneWidget,
    );
    expect(
      find.textContaining('por tu teléfono o tu chapa, si ya los saben'),
      findsOneWidget,
    );
    expect(find.textContaining('P123456'), findsNothing);
    expect(find.textContaining('123 4567'), findsNothing);

    await tocar(tester, 'cerrar-ficha');
    expect(conductores.llamadas, ['permisos']);

    await tocar(tester, 'interruptor-ficha');
    await tocar(tester, 'activar-ficha');
    expect(conductores.ficha, isTrue);
    expect(encendido(tester, 'interruptor-ficha'), isTrue);
    expect(previa, findsNothing);
    await tocar(tester, 'ver-ficha');
    expect(previa, findsOneWidget);
    expect(find.byKey(const Key('activar-ficha')), findsNothing);
  });

  testWidgets('sin chapa no se habla de ella', (tester) async {
    movil(tester);
    final perfil = conductor()
      ..vehiculo = const Vehiculo(
        tipo: TipoTransporte.bicitaxi,
        marca: 'Techo azul',
        color: 'Azul',
      );
    await abrir(tester, ConductoresFalso(), perfil: perfil);
    await tocar(tester, 'interruptor-ficha');
    expect(find.textContaining('chapa'), findsNothing);
  });

  testWidgets('se apaga con un toque', (tester) async {
    movil(tester);
    final conductores = ConductoresFalso()..ficha = true;
    await abrir(tester, conductores);
    await tocar(tester, 'interruptor-ficha');
    expect(conductores.ficha, isFalse);
    expect(encendido(tester, 'interruptor-ficha'), isFalse);
    expect(find.byKey(const Key('ficha-por-apagar')), findsNothing);
  });

  testWidgets('sin red se apaga al momento, lo avisa y se manda solo', (
    tester,
  ) async {
    movil(tester);
    final conductores = ConductoresFalso()..ficha = true;
    await abrir(tester, conductores);
    conductores.sinConexion = true;
    await tocar(tester, 'interruptor-ficha');
    expect(encendido(tester, 'interruptor-ficha'), isFalse);
    expect(find.byKey(const Key('ficha-por-apagar')), findsOneWidget);
    expect(conductores.ficha, isTrue);

    conductores.sinConexion = false;
    await tester.pump(const Duration(minutes: 1));
    await tester.pumpAndSettle();
    expect(conductores.ficha, isFalse);
    expect(find.byKey(const Key('ficha-por-apagar')), findsNothing);
    final veces = conductores.veces('ficha');
    await tester.pump(const Duration(hours: 1));
    expect(conductores.veces('ficha'), veces);
  });

  testWidgets('aunque se cierre la app: al abrirla se apaga, sin entrar en el '
      'perfil', (tester) async {
    movil(tester);
    final conductores = ConductoresFalso()..ficha = true;
    await abrir(tester, conductores);
    conductores.sinConexion = true;
    await tocar(tester, 'interruptor-ficha');
    final memoria = await guardado();

    conductores.sinConexion = false;
    await tester.pumpWidget(const SizedBox());
    await arrancar(
      tester,
      AuthFalso(conSesion: AuthFalso.yunior),
      perfil: conductor(),
      conductores: conductores,
      memoria: memoria,
    );
    expect(conductores.ficha, isFalse);
    expect(await guardado(), isNot(contains('marca.fichaPorApagar')));
  });

  testWidgets('si se pierde la respuesta al activar, sigue apagada también en '
      'el servidor', (tester) async {
    movil(tester);
    final conductores = ConductoresFalso();
    await abrir(tester, conductores);
    conductores
      ..sinConexion = true
      ..seGuardaPeroFalla = true;
    await tocar(tester, 'interruptor-ficha');
    await tocar(tester, 'activar-ficha');
    expect(find.byKey(const Key('fallo-activar-ficha')), findsOneWidget);
    expect(conductores.ficha, isTrue);

    conductores
      ..sinConexion = false
      ..seGuardaPeroFalla = false;
    await tocar(tester, 'cerrar-ficha');
    expect(encendido(tester, 'interruptor-ficha'), isFalse);
    await tester.pump(const Duration(minutes: 1));
    await tester.pumpAndSettle();
    expect(conductores.ficha, isFalse);
  });

  testWidgets('reintentar tras un corte la deja encendida', (tester) async {
    movil(tester);
    final conductores = ConductoresFalso();
    await abrir(tester, conductores);
    conductores.sinConexion = true;
    await tocar(tester, 'interruptor-ficha');
    await tocar(tester, 'activar-ficha');
    conductores.sinConexion = false;
    await tocar(tester, 'activar-ficha');
    expect(encendido(tester, 'interruptor-ficha'), isTrue);
    await tester.pump(const Duration(minutes: 20));
    await tester.pumpAndSettle();
    expect(conductores.ficha, isTrue);
  });

  testWidgets('«Que me guarden mis clientes» se quita y se vuelve a poner', (
    tester,
  ) async {
    movil(tester);
    final conductores = ConductoresFalso();
    await abrir(tester, conductores);
    await tocar(tester, 'interruptor-guardarme');
    expect(conductores.guardable, isFalse);
    conductores.sinConexion = true;
    await tocar(tester, 'interruptor-guardarme');
    expect(find.byKey(const Key('fallo-guardarme')), findsOneWidget);
    expect(encendido(tester, 'interruptor-guardarme'), isFalse);
    conductores.sinConexion = false;
    await tocar(tester, 'interruptor-guardarme');
    expect(conductores.guardable, isTrue);
    expect(find.byKey(const Key('fallo-guardarme')), findsNothing);
  });

  testWidgets('sin red enseña lo último que se supo; sin copia, reintentar', (
    tester,
  ) async {
    movil(tester);
    final conductores = ConductoresFalso()
      ..ficha = true
      ..sinConexion = true;
    await abrir(tester, conductores);
    expect(find.byKey(const Key('interruptor-ficha')), findsNothing);
    conductores.sinConexion = false;
    await tocar(tester, 'reintentar-visibilidad');
    expect(encendido(tester, 'interruptor-ficha'), isTrue);

    conductores.sinConexion = true;
    await abrir(tester, conductores, memoria: await guardado());
    expect(encendido(tester, 'interruptor-ficha'), isTrue);
    expect(
      find.textContaining('Esto es lo último que se sabe'),
      findsOneWidget,
    );
  });

  testWidgets('el cliente ni lo ve ni lo consulta', (tester) async {
    movil(tester);
    final conductores = ConductoresFalso();
    await abrir(tester, conductores, perfil: PerfilFalso());
    expect(find.byKey(const Key('visibilidad')), findsNothing);
    expect(conductores.llamadas, isEmpty);
  });

  for (final tema in Brightness.values) {
    for (final (escala, alto) in [
      (1.4, 640.0),
      (2.0, 780.0),
      (1.4, 360.0),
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
          final conductores = ConductoresFalso();
          await abrir(tester, conductores, escala: escala);
          await tocar(tester, 'interruptor-ficha');
          expect(tester.takeException(), isNull);
          await tocar(tester, 'activar-ficha');
          conductores.sinConexion = true;
          await tocar(tester, 'interruptor-ficha');
          await tocar(tester, 'interruptor-guardarme');
          expect(tester.takeException(), isNull);
          for (final c in ['interruptor-ficha', 'interruptor-guardarme']) {
            expect(
              tester.getSize(find.byKey(Key(c))).height,
              greaterThanOrEqualTo(48),
              reason: c,
            );
          }
        },
      );
    }
  }
}
