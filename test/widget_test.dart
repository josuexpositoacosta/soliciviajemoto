import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soliciviajemoto/app.dart';
import 'package:soliciviajemoto/features/auth/auth_repositorio.dart';

/// Repositorio falso: entra y sale sin Google ni red.
class AuthFalso implements AuthRepositorio {
  new({this.fallo});

  /// Si no es null, entrarConGoogle lanza esto.
  final Exception? fallo;
  final _cambios = StreamController<Usuario?>.broadcast();
  Usuario? _actual;
  int entradas = 0;

  static const yunior = Usuario(
    id: 'u1',
    nombre: 'Yunior Pérez',
    email: 'yunior@prueba.test',
  );

  @override
  Usuario? get actual => _actual;

  @override
  Stream<Usuario?> get cambios => _cambios.stream;

  @override
  Future<Usuario> entrarConGoogle() async {
    entradas++;
    if (fallo != null) throw fallo!;
    _actual = yunior;
    _cambios.add(_actual);
    return yunior;
  }

  @override
  Future<void> salir() async {
    _actual = null;
    _cambios.add(null);
  }
}

Future<void> arrancar(
  WidgetTester tester,
  AuthFalso auth, {
  double escalaTexto = 1,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [authRepositorioProvider.overrideWithValue(auth)],
      child: MediaQuery(
        data: MediaQueryData.fromView(tester.view)
            .copyWith(textScaler: TextScaler.linear(escalaTexto)),
        child: const SoliciViajeMotoApp(),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('sin sesión muestra la entrada con Google', (tester) async {
    await arrancar(tester, AuthFalso());

    expect(find.text('SoliciViajeMoto'), findsOneWidget);
    expect(find.text('Continuar con Google'), findsOneWidget);
  });

  testWidgets('al entrar va al inicio con el nombre, y al salir vuelve', (
    tester,
  ) async {
    final auth = AuthFalso();
    await arrancar(tester, auth);

    await tester.tap(find.byKey(const Key('boton-google')));
    await tester.pumpAndSettle();

    expect(auth.entradas, 1);
    expect(find.text('Hola, Yunior'), findsOneWidget);
    expect(find.text('YP'), findsOneWidget);

    await tester.tap(find.byKey(const Key('boton-salir')));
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

    expect(find.text('Sin conexión con el servidor.'), findsOneWidget);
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
        expect(find.textContaining('Hola,'), findsOneWidget);
      },
    );
  }
}
