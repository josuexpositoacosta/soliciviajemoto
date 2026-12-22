import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soliciviajemoto/features/licencia/licencia.dart';
import 'package:soliciviajemoto/features/licencia/licencia_pantalla.dart';

import 'falsos.dart';

Future<LicenciaFalsa> conLicencia(
  WidgetTester tester,
  Licencia? l, {
  double escala = 1,
}) async {
  final falsa = LicenciaFalsa(l);
  await arrancar(
    tester,
    AuthFalso(conSesion: AuthFalso.yunior),
    licencia: falsa,
    escalaTexto: escala,
  );
  return falsa;
}

const caducada = Licencia(
  estado: EstadoLicencia.caducada,
  tipo: TipoLicencia.prueba,
  dias: 0,
);

void main() {
  testWidgets('con licencia válida entra al inicio sin aviso', (tester) async {
    movil(tester);
    await conLicencia(
      tester,
      const Licencia(
        estado: EstadoLicencia.activa,
        tipo: TipoLicencia.prueba,
        dias: 23,
      ),
    );
    expect(find.text('¿A dónde vas?'), findsOneWidget);
    expect(find.byKey(const Key('aviso-licencia')), findsNothing);
  });

  testWidgets('a falta de 5 días avisa en el inicio', (tester) async {
    movil(tester);
    await conLicencia(
      tester,
      const Licencia(
        estado: EstadoLicencia.activa,
        tipo: TipoLicencia.prueba,
        dias: 5,
      ),
    );
    expect(find.text('Te quedan 5 días de prueba'), findsOneWidget);
  });

  testWidgets('prueba terminada: P12 y al renovarla vuelve al inicio', (
    tester,
  ) async {
    movil(tester);
    final falsa = await conLicencia(tester, caducada);
    expect(find.text('Tus 30 días de prueba terminaron'), findsOneWidget);

    falsa.licencia = const Licencia(
      estado: EstadoLicencia.activa,
      tipo: TipoLicencia.suscripcion,
      dias: 30,
    );
    await tester.tap(find.byKey(const Key('boton-comprobar-licencia')));
    await tester.pumpAndSettle();
    expect(find.text('¿A dónde vas?'), findsOneWidget);
  });

  testWidgets('sin respuesta del servidor no bloquea', (tester) async {
    movil(tester);
    await conLicencia(tester, null);
    expect(find.text('¿A dónde vas?'), findsOneWidget);
  });

  test('textos de P12 según el motivo', () {
    expect(
      LicenciaPantalla.textos(
        const Licencia(
          estado: EstadoLicencia.activa,
          tipo: TipoLicencia.prueba,
          dias: 10,
          esteTelefono: false,
        ),
      ).$1,
      'Tu licencia está en otro teléfono',
    );
    expect(
      LicenciaPantalla.textos(
        const Licencia(
          estado: EstadoLicencia.desactivada,
          tipo: TipoLicencia.prueba,
          dias: 10,
          motivo: 'Este teléfono ya tiene la licencia de otra cuenta',
        ),
      ).$2,
      startsWith('Este teléfono ya tiene la licencia de otra cuenta.'),
    );
    expect(
      LicenciaPantalla.textos(
        const Licencia(
          estado: EstadoLicencia.caducada,
          tipo: TipoLicencia.suscripcion,
          dias: 0,
        ),
      ).$1,
      'Tu plan terminó',
    );
  });

  for (final (escala, alto) in [(1.4, 640.0), (2.0, 780.0)]) {
    testWidgets(
      'P12 con letra al ${(escala * 100).round()} % en 360 × ${alto.round()}',
      (tester) async {
        movil(tester, alto: alto);
        await conLicencia(tester, caducada, escala: escala);
        expect(tester.takeException(), isNull);
        expect(find.text('Tus 30 días de prueba terminaron'), findsOneWidget);
      },
    );
  }
}
