import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';
import 'package:soliciviajemoto/features/registro/moto_pantalla.dart';

import 'falsos.dart';

/// Arranca con sesión y el registro sin completar: debe abrir P02.
Future<PerfilFalso> nuevo(WidgetTester tester, {double escala = 1}) async {
  final perfil = PerfilFalso(registroCompleto: false);
  await arrancar(
    tester,
    AuthFalso(conSesion: AuthFalso.yunior),
    perfil: perfil,
    escalaTexto: escala,
  );
  return perfil;
}

Future<void> tocar(WidgetTester tester, String clave) async {
  final f = find.byKey(Key(clave));
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

Future<void> escribir(WidgetTester tester, String clave, String texto) async {
  final f = find.byKey(Key(clave));
  await tester.ensureVisible(f);
  await tester.enterText(f, texto);
  await tester.pumpAndSettle();
}

Future<void> rellenarMoto(WidgetTester tester) async {
  await escribir(tester, 'campo-telefono', '+53 5 123 4567');
  await escribir(tester, 'campo-marca', 'Suzuki GN 125');
  await escribir(tester, 'campo-chapa', 'p123456');
  await tocar(tester, 'color-Roja');
}

void main() {
  testWidgets('sin el registro completo abre «¿Cómo vas a usar la app?»', (
    tester,
  ) async {
    movil(tester);
    await nuevo(tester);
    expect(find.text('Hola, Yunior. ¿Cómo vas a usar la app?'), findsOneWidget);
    expect(find.text('Paso 1 de 3'), findsOneWidget);
  });

  testWidgets('sin elegir, «Continuar» no hace nada', (tester) async {
    movil(tester);
    final perfil = await nuevo(tester);
    await tocar(tester, 'boton-continuar');
    expect(perfil.guardados, 0);
    expect(find.text('Necesito viajes'), findsOneWidget);
  });

  testWidgets('cliente: elige, continúa y llega al inicio', (tester) async {
    movil(tester);
    final perfil = await nuevo(tester);
    await tocar(tester, 'opcion-cliente');
    await tocar(tester, 'boton-continuar');
    expect(perfil.guardados, 1);
    expect(perfil.rol, Rol.cliente);
    expect(find.text('Registrado como cliente'), findsOneWidget);
  });

  testWidgets('motorista: pide moto y teléfono, valida y guarda', (
    tester,
  ) async {
    movil(tester);
    final perfil = await nuevo(tester);
    await tocar(tester, 'opcion-motorista');
    await tocar(tester, 'boton-continuar');
    expect(find.text('Tu moto y tu teléfono'), findsOneWidget);

    // Vacío: dice qué falta en cada campo y no guarda.
    await tocar(tester, 'boton-guardar-moto');
    expect(perfil.guardados, 0);
    expect(
      find.text('Escribe tu teléfono: lo verán tus clientes.'),
      findsOneWidget,
    );
    expect(find.text('Elige el color de la moto.'), findsOneWidget);

    await rellenarMoto(tester);
    expect(find.text('Yunior · Suzuki GN 125 roja · P123456'), findsOneWidget);

    // Sin aceptar que vean su teléfono no se puede, y se dice bajo la casilla.
    await tocar(tester, 'boton-guardar-moto');
    expect(perfil.guardados, 0);
    expect(find.byKey(const Key('error-casilla')), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);

    await tocar(tester, 'casilla-telefono');
    await tocar(tester, 'boton-guardar-moto');
    expect(perfil.guardados, 1);
    expect(perfil.rol, Rol.motorista);
    expect(perfil.telefonoVisible, isTrue);
    expect(perfil.moto?.chapa, 'P123456');
    expect(perfil.moto?.color, 'Roja');
    expect(find.text('Registrado como motorista'), findsOneWidget);
  });

  testWidgets('motorista: «Otro» color pide escribirlo', (tester) async {
    movil(tester);
    final perfil = await nuevo(tester);
    await tocar(tester, 'opcion-motorista');
    await tocar(tester, 'boton-continuar');
    await rellenarMoto(tester);
    await tocar(tester, 'color-Otro');
    await escribir(tester, 'campo-color', 'Verde');
    await tocar(tester, 'casilla-telefono');
    await tocar(tester, 'boton-guardar-moto');
    expect(perfil.moto?.color, 'Verde');
  });

  testWidgets('desde la moto se puede volver a elegir el tipo', (tester) async {
    movil(tester);
    await nuevo(tester);
    await tocar(tester, 'opcion-motorista');
    await tocar(tester, 'boton-continuar');
    await tocar(tester, 'boton-volver');
    expect(find.text('Soy motorista'), findsOneWidget);
  });

  testWidgets('si falla al guardar lo dice y se queda', (tester) async {
    movil(tester);
    await arrancar(
      tester,
      AuthFalso(conSesion: AuthFalso.yunior),
      perfil: PerfilFalso(
        registroCompleto: false,
        falloGuardar: const RegistroFallido('Sin conexión con el servidor.'),
      ),
    );
    await tocar(tester, 'opcion-cliente');
    await tocar(tester, 'boton-continuar');
    expect(find.text('Sin conexión con el servidor.'), findsOneWidget);
    expect(find.text('Necesito viajes'), findsOneWidget);
  });

  testWidgets('si no se puede leer el perfil ofrece reintentar', (
    tester,
  ) async {
    movil(tester);
    final perfil = PerfilFalso(falloLeer: Exception('sin red'));
    await arrancar(
      tester,
      AuthFalso(conSesion: AuthFalso.yunior),
      perfil: perfil,
    );
    expect(find.text('No pudimos cargar tu perfil'), findsOneWidget);

    perfil.falloLeer = null;
    await tocar(tester, 'boton-reintentar');
    expect(find.textContaining('Hola,'), findsOneWidget);
  });

  // Letra grande en un móvil estrecho y bajo: nada se sale de la pantalla.
  for (final (escala, alto) in [(1.4, 640.0), (2.0, 780.0)]) {
    testWidgets(
      'registro con letra al ${(escala * 100).round()} % en 360 × ${alto.round()}',
      (tester) async {
        movil(tester, alto: alto);
        await nuevo(tester, escala: escala);
        expect(tester.takeException(), isNull);
        await tocar(tester, 'opcion-motorista');
        await tocar(tester, 'boton-continuar');
        expect(tester.takeException(), isNull);
        await tocar(tester, 'boton-guardar-moto');
        await tocar(tester, 'color-Otro');
        expect(tester.takeException(), isNull);
      },
    );
  }

  group('Validar', () {
    test('teléfono', () {
      expect(Validar.telefono('+53 5 123 4567'), isNull);
      expect(Validar.telefono('55123456'), isNull);
      expect(Validar.telefono(''), isNotNull);
      expect(Validar.telefono('12345'), isNotNull);
      expect(Validar.telefono('llámame'), isNotNull);
      expect(Validar.telefono('5-123-4567'), isNotNull);
    });

    test('chapa y marca', () {
      expect(Validar.chapa('P1'), isNotNull);
      expect(Validar.chapa('P123456'), isNull);
      expect(Validar.marca('S'), isNotNull);
      expect(Validar.marca('Suzuki'), isNull);
    });
  });
}
