import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soliciviajemoto/features/auth/auth_repositorio.dart';

import 'falsos.dart';

void main() {
  testWidgets('sin sesión muestra la entrada con Google', (tester) async {
    await arrancar(tester, AuthFalso());

    expect(find.text('SoliciViajeMoto'), findsOneWidget);
    expect(find.text('Continuar con Google'), findsOneWidget);
  });

  testWidgets('los textos del sistema salen en español', (tester) async {
    await arrancar(tester, AuthFalso());

    final textos = MaterialLocalizations.of(
      tester.element(find.text('Continuar con Google')),
    );
    expect(textos.pasteButtonLabel, 'Pegar');
    // Lo que TalkBack lee en la sombra de una hoja.
    expect(textos.scrimLabel, 'Sombreado');
  });

  testWidgets('al entrar va al inicio con el nombre, y al salir vuelve', (
    tester,
  ) async {
    final auth = AuthFalso();
    await arrancar(tester, auth);

    await tester.tap(find.byKey(const Key('boton-google')));
    await tester.pumpAndSettle();

    expect(auth.entradas, 1);
    expect(find.text('¿A dónde vas?'), findsOneWidget);

    await tester.tap(find.byKey(const Key('destino-2')));
    await tester.pumpAndSettle();
    expect(find.text('Yunior Pérez'), findsOneWidget);
    expect(find.text('Cliente'), findsOneWidget);
    expect(find.text('Estoy en Santa Clara'), findsOneWidget);

    await tester.ensureVisible(find.byKey(const Key('boton-salir')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('boton-salir')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('confirmar-si')));
    await tester.pumpAndSettle();

    expect(find.text('Continuar con Google'), findsOneWidget);
  });

  testWidgets('si se cancela el selector de cuentas no muestra ningún error', (
    tester,
  ) async {
    await arrancar(tester, AuthFalso(fallo: const EntradaCancelada()));

    await tester.tap(find.byKey(const Key('boton-google')));
    await tester.pumpAndSettle();

    expect(find.byType(SnackBar), findsNothing);
    expect(find.text('Continuar con Google'), findsOneWidget);
  });

  testWidgets('si falla muestra el motivo', (tester) async {
    await arrancar(
      tester,
      AuthFalso(fallo: const EntradaFallida('Sin conexión con el servidor.')),
    );

    await tester.tap(find.byKey(const Key('boton-google')));
    await tester.pumpAndSettle();

    // En la hoja, no en un aviso que se va solo.
    expect(find.text('Sin conexión con el servidor.'), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
    expect(find.text('Reintentar con Google'), findsOneWidget);
  });

  test('iniciales del nombre', () {
    expect(AuthFalso.yunior.iniciales, 'YP');
    expect(const Usuario(id: 'x', nombre: '  ana  ', email: '').iniciales, 'A');
    expect(const Usuario(id: 'x', nombre: '', email: '').iniciales, '?');
  });

  // Móviles con letra grande (el Redmi de pruebas la tiene al 140 %): nada se sale de la pantalla.
  for (final (escala, alto) in [(1.4, 780.0), (2.0, 780.0), (1.4, 640.0)]) {
    testWidgets(
      'con letra al ${(escala * 100).round()} % en 360 × ${alto.round()} '
      'nada se desborda',
      (tester) async {
        tester.view
          ..physicalSize = Size(360, alto)
          ..devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final auth = AuthFalso();
        await arrancar(tester, auth, escalaTexto: escala);
        expect(tester.takeException(), isNull);

        await tester.ensureVisible(find.byKey(const Key('boton-google')));
        await tester.tap(find.byKey(const Key('boton-google')));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(
          find.text(escala > 1.5 ? '¿A dónde?' : '¿A dónde vas?'),
          findsOneWidget,
        );
        await tester.tap(find.byKey(const Key('destino-2')));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );
  }
}
