import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soliciviajemoto/features/ubicacion/ubicacion.dart';

import 'falsos.dart';
import 'inicio_test.dart' as inicio;

final _tira = find.byKey(const Key('mejorar-ubicacion'));

void main() {
  setUpAll(letraReal);

  Future<void> abrir(
    WidgetTester tester,
    GpsFalso gps, {
    PerfilFalso? perfil,
    double escala = 1,
    Map<String, Object> memoria = const {},
  }) async {
    movil(tester);
    sinAnimaciones(tester);
    await arrancar(
      tester,
      AuthFalso(conSesion: AuthFalso.yunior),
      gps: gps,
      perfil: perfil,
      escalaTexto: escala,
      memoria: memoria,
    );
  }

  Future<void> reabrir(WidgetTester tester) async {
    esconder(tester);
    await tester.pump();
    volver(tester);
    await tester.pumpAndSettle();
  }

  for (final (quien, escala) in [
    ('cliente', 1.0),
    ('conductor', 1.0),
    ('cliente', 2.0),
    ('conductor', 2.0),
  ]) {
    testWidgets('$quien, letra $escala: un toque la activa y se quita', (
      tester,
    ) async {
      final gps = GpsFalso()..precisionApagada = true;
      await abrir(
        tester,
        gps,
        perfil: quien == 'conductor' ? inicio.conductor() : null,
        escala: escala,
      );
      expect(tester.takeException(), isNull);
      expect(gps.cuadros, 0, reason: 'nunca se abre solo');
      expect(tester.getSize(_tira).height, greaterThanOrEqualTo(48));
      await tester.tap(_tira);
      await tester.pumpAndSettle();
      expect(gps.cuadros, 1);
      expect(_tira, findsNothing);
      await reabrir(tester);
      expect(_tira, findsNothing);
    });
  }

  testWidgets('cerrada no vuelve hasta los 7 días', (tester) async {
    final gps = GpsFalso()..precisionApagada = true;
    await abrir(tester, gps);
    await tester.tap(find.byKey(const Key('cerrar-mejorar-ubicacion')));
    await tester.pumpAndSettle();
    expect(gps.cuadros, 0);
    await reabrir(tester);
    expect(_tira, findsNothing);
    final memoria = await guardado();
    for (final (dias, sale) in [(6, findsNothing), (8, findsOneWidget)]) {
      final en = ahoraPrueba.subtract(Duration(days: dias));
      await tester.pumpWidget(const SizedBox());
      await abrir(
        tester,
        gps,
        memoria: {
          ...memoria,
          'copia.avisoUbicacion':
              '{"usuario":"u1","datos":{"en":${en.millisecondsSinceEpoch}}}',
        },
      );
      expect(_tira, sale, reason: '$dias días');
    }
  });

  testWidgets('si dice que no en el cuadro, es como cerrarla', (tester) async {
    final gps = GpsFalso()
      ..precisionApagada = true
      ..aceptaPrecision = false;
    await abrir(tester, gps);
    await tester.tap(_tira);
    await tester.pumpAndSettle();
    await reabrir(tester);
    expect(_tira, findsNothing);
  });

  testWidgets('no sale si ya está activada o falta el permiso', (tester) async {
    await abrir(tester, GpsFalso());
    expect(_tira, findsNothing);
    await tester.pumpWidget(const SizedBox());
    await abrir(
      tester,
      GpsFalso()
        ..precisionApagada = true
        ..permiso = false,
    );
    expect(_tira, findsNothing);
  });

  testWidgets('la ubicación apagada, solo al conductor', (tester) async {
    await abrir(
      tester,
      GpsFalso(fallo: gpsApagado)..prendida = false,
      perfil: inicio.conductor(),
    );
    expect(find.text('Tu ubicación está apagada'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await abrir(tester, GpsFalso(fallo: gpsApagado)..prendida = false);
    expect(_tira, findsNothing);
  });
}
