import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/features/conductores/datos_conductor.dart';
import 'package:soliciviajemoto/features/conductores/numeros_ficha.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';
import 'package:soliciviajemoto/features/registro/transporte_pantalla.dart';

import 'conductores_falso.dart' show ConductoresFalso, yunior;
import 'falsos.dart';
import 'inicio_test.dart' show conductor;
import 'pedidos_falso.dart' show TelefonoFalso;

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

/// Los menos comunes están detrás de «Más…».
Future<void> elegirTipo(WidgetTester tester, String tipo) async {
  if (find.byKey(Key('tipo-$tipo')).evaluate().isEmpty) {
    await tocar(tester, 'mas-tipos');
  }
  await tocar(tester, 'tipo-$tipo');
}

Future<void> escribir(WidgetTester tester, String clave, String texto) async {
  final f = find.byKey(Key(clave));
  await tester.ensureVisible(f);
  await tester.enterText(f, texto);
  await tester.pumpAndSettle();
}

Future<void> rellenarTransporte(WidgetTester tester) async {
  await tocar(tester, 'tipo-moto');
  await escribir(tester, 'campo-telefono', '+53 5 123 4567');
  await escribir(tester, 'campo-marca', 'Suzuki GN 125');
  await escribir(tester, 'campo-chapa', 'p123456');
  await tocar(tester, 'color-Rojo');
}

void main() {
  testWidgets('sin el registro completo abre «¿Cómo vas a usar la app?»', (
    tester,
  ) async {
    movil(tester);
    await nuevo(tester);
    expect(find.text('Hola, Yunior. ¿Cómo vas a usar la app?'), findsOneWidget);
    expect(find.text('Paso 1'), findsOneWidget);
  });

  testWidgets('abrir la pantalla no guarda nada', (tester) async {
    movil(tester);
    final perfil = await nuevo(tester);
    expect(perfil.guardados, 0);
    expect(find.text('Necesito viajes'), findsOneWidget);
    expect(find.text('Soy conductor'), findsOneWidget);
  });

  testWidgets('cliente: tocarlo ya continúa, una sola vez, y llega al inicio', (
    tester,
  ) async {
    movil(tester);
    final perfil = await nuevo(tester)
      ..freno = Completer();
    final opcion = find.byKey(const Key('opcion-cliente'));
    await tester.tap(opcion);
    await tester.pump();
    expect(
      find.descendant(
        of: opcion,
        matching: find.byType(CircularProgressIndicator),
      ),
      findsOneWidget,
    );
    // Mientras se envía no se toca nada más.
    await tester.tap(opcion, warnIfMissed: false);
    await tester.tap(
      find.byKey(const Key('opcion-conductor')),
      warnIfMissed: false,
    );
    await tester.pump();
    perfil.freno!.complete();
    await tester.pumpAndSettle();
    expect(perfil.guardados, 1);
    expect(perfil.rol, Rol.cliente);
    expect(find.text('¿A dónde vas?'), findsOneWidget);
  });

  testWidgets('conductor: pide transporte y teléfono, valida y guarda', (
    tester,
  ) async {
    movil(tester);
    final perfil = await nuevo(tester);
    await tocar(tester, 'opcion-conductor');
    expect(find.text('Tu transporte'), findsOneWidget);
    expect(find.text('Paso 2 de 3'), findsOneWidget);

    // Vacío: dice qué falta en cada campo y no guarda.
    await tocar(tester, 'boton-guardar-transporte');
    expect(perfil.guardados, 0);
    expect(
      find.text('Escribe tu teléfono: lo verán tus clientes.'),
      findsOneWidget,
    );
    expect(find.text('Elige el color.'), findsOneWidget);
    expect(find.text('Elige tu tipo de transporte.'), findsOneWidget);
    expect(
      find.text('Revisa 6 datos: cada uno dice qué le falta.'),
      findsOneWidget,
    );

    await rellenarTransporte(tester);
    // F25 · La misma pieza que ven los clientes: iniciales, y ni chapa ni teléfono hasta que le elijan.
    final resumen = find.byKey(const Key('resumen-transporte'));
    expect(
      tester.widget<DatosConductor>(resumen),
      isA<DatosConductor>()
          .having((d) => d.nombre, 'nombre', AuthFalso.yunior.nombre)
          .having((d) => d.tipo, 'tipo', TipoTransporte.moto)
          .having((d) => d.marca, 'marca', 'Suzuki GN 125')
          .having((d) => d.color, 'color', 'Rojo'),
    );
    final previa = find.ancestor(of: resumen, matching: find.byType(Tarjeta));
    expect(
      find.descendant(of: previa, matching: find.byType(NumerosVista)),
      findsNothing,
    );
    expect(
      find.text('Tu chapa y tu teléfono los ve quien viaja contigo.'),
      findsOneWidget,
    );

    // Sin aceptar que vean su teléfono no se puede, y se dice bajo la casilla.
    await tocar(tester, 'boton-guardar-transporte');
    expect(perfil.guardados, 0);
    expect(find.byKey(const Key('error-casilla')), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);

    await tocar(tester, 'casilla-telefono');
    await tocar(tester, 'boton-guardar-transporte');
    expect(perfil.guardados, 1);
    expect(perfil.rol, Rol.conductor);
    expect(perfil.telefonoVisible, isTrue);
    expect(perfil.vehiculo?.chapa, 'P123456');
    expect(perfil.vehiculo?.color, 'Rojo');
    expect(perfil.vehiculo?.tipo, TipoTransporte.moto);
    expect(perfil.vehiculo?.plazas, 1);
    expect(find.text('No disponible'), findsOneWidget);
  });

  for (final escala in const [1.4, 2.0]) {
    testWidgets(
      'la casilla dice por qué hace falta antes de guardar, con letra al ${(escala * 100).round()} %',
      (tester) async {
        movil(tester);
        await arrancar(
          tester,
          AuthFalso(conSesion: AuthFalso.yunior),
          perfil: PerfilFalso(registroCompleto: false),
          escalaTexto: escala,
        );
        await tocar(tester, 'opcion-conductor');
        final porque = find.byKey(const Key('porque-casilla'));
        await tester.ensureVisible(porque);
        await tester.pumpAndSettle();
        expect(porque, findsOneWidget);
        expect(find.byKey(const Key('error-casilla')), findsNothing);
        expect(tester.takeException(), isNull);

        // Con todo puesto menos ella, «Continuar» la deja delante y sin marcar.
        await rellenarTransporte(tester);
        await tester.tap(find.byKey(const Key('boton-guardar-transporte')));
        await tester.pumpAndSettle();
        final falta = find.byKey(const Key('error-casilla'));
        expect(falta, findsOneWidget);
        expect(porque, findsNothing);
        expect(
          find.byKey(const Key('casilla-telefono')).hitTestable(),
          findsOneWidget,
        );
        expect(
          tester.widget<Casilla>(find.byType(Casilla)).valor,
          isFalse,
        );
        expect(tester.takeException(), isNull);

        await tocar(tester, 'casilla-telefono');
        expect(falta, findsNothing);
        expect(porque, findsNothing);
      },
    );
  }

  testWidgets(
    'F25 · con su ficha activa, la vista previa enseña lo que él enseña',
    (tester) async {
      movil(tester);
      await arrancar(
        tester,
        AuthFalso(conSesion: AuthFalso.yunior),
        perfil: conductor(),
        conductores: ConductoresFalso()
          ..ficha = true
          ..telefono = false,
      );
      await tocar(tester, 'destino-2');
      await tocar(tester, 'boton-datos-conductor');
      final numeros = tester.widget<NumerosVista>(find.byType(NumerosVista));
      expect((numeros.chapa, numeros.telefono), ('P123456', null));
      expect(
        find.text('Tu teléfono lo ve quien viaja contigo.'),
        findsOneWidget,
      );
    },
  );

  testWidgets('conductor: «Otro» color pide escribirlo', (tester) async {
    movil(tester);
    final perfil = await nuevo(tester);
    await tocar(tester, 'opcion-conductor');
    await rellenarTransporte(tester);
    await tocar(tester, 'color-Otro');
    await escribir(tester, 'campo-color', 'Verde');
    await tocar(tester, 'casilla-telefono');
    await tocar(tester, 'boton-guardar-transporte');
    expect(perfil.vehiculo?.color, 'Verde');
  });

  testWidgets('bicitaxi: cambia las etiquetas y se guarda sin chapa', (
    tester,
  ) async {
    movil(tester);
    final perfil = await nuevo(tester);
    await tocar(tester, 'opcion-conductor');
    await elegirTipo(tester, 'bicitaxi');
    expect(find.text('Chapa (opcional)'), findsOneWidget);
    expect(find.text('Cómo reconocerlo'), findsOneWidget);
    await escribir(tester, 'campo-telefono', '55123456');
    await escribir(tester, 'campo-marca', 'Techo verde');
    await tocar(tester, 'color-Azul');
    await tocar(tester, 'casilla-telefono');
    await tocar(tester, 'boton-guardar-transporte');
    expect(perfil.guardados, 1);
    expect(perfil.vehiculo?.tipo, TipoTransporte.bicitaxi);
    expect(perfil.vehiculo?.chapa, isNull);
    expect(perfil.vehiculo?.plazas, 2);
  });

  testWidgets('moto sin chapa: lo dice y no guarda', (tester) async {
    movil(tester);
    final perfil = await nuevo(tester);
    await tocar(tester, 'opcion-conductor');
    await rellenarTransporte(tester);
    await escribir(tester, 'campo-chapa', '');
    await tocar(tester, 'casilla-telefono');
    await tocar(tester, 'boton-guardar-transporte');
    expect(perfil.guardados, 0);
    expect(find.text('La chapa tiene al menos 3 caracteres.'), findsOneWidget);
  });

  testWidgets('las plazas propuestas cambian con el tipo; las escritas no', (
    tester,
  ) async {
    movil(tester);
    await nuevo(tester);
    await tocar(tester, 'opcion-conductor');
    String plazas() => tester
        .widget<TextField>(find.byKey(const Key('campo-plazas')))
        .controller!
        .text;
    await tocar(tester, 'tipo-moto');
    expect(plazas(), '1');
    await tocar(tester, 'tipo-auto');
    expect(plazas(), '4');
    await escribir(tester, 'campo-plazas', '3');
    await elegirTipo(tester, 'furgoneta');
    expect(plazas(), '3');
  });

  testWidgets('desde el transporte se puede volver a elegir el tipo', (
    tester,
  ) async {
    movil(tester);
    await nuevo(tester);
    await tocar(tester, 'opcion-conductor');
    await tocar(tester, 'boton-volver');
    expect(find.text('Soy conductor'), findsOneWidget);
  });

  testWidgets('el transporte a medias se conserva al salir y volver', (
    tester,
  ) async {
    movil(tester);
    await nuevo(tester);
    await tocar(tester, 'opcion-conductor');
    await tocar(tester, 'tipo-auto');
    await escribir(tester, 'campo-marca', 'Lada 2107');
    await escribir(tester, 'campo-telefono', '+53 5 123 4567');
    await tocar(tester, 'color-Azul');
    await tocar(tester, 'boton-volver');
    await tocar(tester, 'opcion-conductor');
    expect(find.text('Lada 2107'), findsWidgets);
    expect(find.text('+53 5 123 4567'), findsWidgets);
    await escribir(tester, 'campo-chapa', 'p123456');
    await tocar(tester, 'casilla-telefono');
    await tocar(tester, 'boton-guardar-transporte');
    // Guardado, ya no hay nada a medias.
    expect(await guardado(), isNot(contains('copia.transporte')));
  });

  testWidgets('la tecla del teclado pasa de marca a chapa y a teléfono', (
    tester,
  ) async {
    movil(tester);
    await nuevo(tester);
    await tocar(tester, 'opcion-conductor');
    bool enfocado(String clave) => tester
        .state<EditableTextState>(
          find.descendant(
            of: find.byKey(Key(clave)),
            matching: find.byType(EditableText),
          ),
        )
        .widget
        .focusNode
        .hasFocus;
    await tester.showKeyboard(find.byKey(const Key('campo-marca')));
    await tester.testTextInput.receiveAction(TextInputAction.next);
    await tester.pumpAndSettle();
    expect(enfocado('campo-chapa'), isTrue);
    await tester.testTextInput.receiveAction(TextInputAction.next);
    await tester.pumpAndSettle();
    expect(enfocado('campo-telefono'), isTrue);
    final telefono = tester.widget<TextField>(
      find.byKey(const Key('campo-telefono')),
    );
    expect(telefono.textInputAction, TextInputAction.done);
    expect(telefono.autofillHints, [AutofillHints.telephoneNumber]);
  });

  testWidgets('si falla al guardar lo dice y se queda', (tester) async {
    movil(tester);
    final perfil = PerfilFalso(
      registroCompleto: false,
      falloGuardar: const RegistroFallido('Sin conexión con el servidor.'),
    );
    await arrancar(
      tester,
      AuthFalso(conSesion: AuthFalso.yunior),
      perfil: perfil,
    );
    await tocar(tester, 'opcion-cliente');
    expect(
      find.textContaining('Sin conexión con el servidor.'),
      findsOneWidget,
    );
    expect(find.text('Necesito viajes'), findsOneWidget);
    perfil.falloGuardar = null;
    await tocar(tester, 'opcion-cliente');
    expect(find.text('¿A dónde vas?'), findsOneWidget);
  });

  testWidgets('el transporte: si falla lo dice, no pierde nada y reintenta', (
    tester,
  ) async {
    movil(tester);
    final perfil = await nuevo(tester)
      ..falloGuardar = const RegistroFallido('Sin conexión.');
    await tocar(tester, 'opcion-conductor');
    await rellenarTransporte(tester);
    await tocar(tester, 'mas-plazas');
    await tocar(tester, 'mas-plazas');
    await tocar(tester, 'menos-plazas');
    await tocar(tester, 'casilla-telefono');
    await tocar(tester, 'boton-guardar-transporte');
    expect(find.byKey(const Key('error-registro')), findsOneWidget);
    expect(find.text('Reintentar'), findsOneWidget);
    perfil.falloGuardar = null;
    await tocar(tester, 'boton-guardar-transporte');
    expect(perfil.vehiculo?.plazas, 2);
    expect(perfil.vehiculo?.chapa, 'P123456');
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
    expect(find.textContaining('No pudimos cargar tu perfil'), findsOneWidget);
    expect(find.text('El servidor no responde bien'), findsOneWidget);
    // Sin nadie guardado no se ofrece llamar.
    expect(find.byKey(const Key('llamar-a-un-conductor')), findsNothing);

    perfil.falloLeer = null;
    await tocar(tester, 'boton-reintentar');
    expect(find.text('¿A dónde vas?'), findsOneWidget);
  });

  testWidgets('sin red al entrar: se reintenta solo, y se puede llamar a uno '
      'guardado', (tester) async {
    movil(tester);
    final perfil = PerfilFalso(falloLeer: http.ClientException('sin red'));
    final red = AvisoRedFalso();
    final telefono = TelefonoFalso();
    await arrancar(
      tester,
      AuthFalso(conSesion: AuthFalso.yunior),
      perfil: perfil,
      red: red,
      telefono: telefono,
      memoria: {
        'copia.conductores': jsonEncode({
          'usuario': AuthFalso.yunior.id,
          'datos': {
            'hora': null,
            'lista': [yunior.aMapa()],
          },
        }),
      },
    );
    expect(find.text('Sin conexión'), findsOneWidget);
    await tocar(tester, 'llamar-a-un-conductor');
    await tocar(tester, 'boton-llamar');
    expect(telefono.llamadas, ['tel +53 5 123 4567']);
    await tester.tap(find.text('Cerrar'));
    await tester.pumpAndSettle();

    // Sin aviso de la red no se insiste.
    final antes = perfil.lecturas;
    await tester.pump(const Duration(minutes: 10));
    expect(perfil.lecturas, antes);
    perfil.falloLeer = null;
    red.avisar();
    await tester.pump();
    await tester.pumpAndSettle();
    expect(find.text('¿A dónde vas?'), findsOneWidget);
    expect(red.escuchando, isFalse);
  });

  // Letra grande en un móvil estrecho y bajo: nada se sale de la pantalla.
  for (final (escala, alto) in [(1.4, 640.0), (2.0, 780.0)]) {
    testWidgets(
      'registro con letra al ${(escala * 100).round()} % en 360 × ${alto.round()}',
      (tester) async {
        movil(tester, alto: alto);
        await nuevo(tester, escala: escala);
        expect(tester.takeException(), isNull);
        await tocar(tester, 'opcion-conductor');
        expect(tester.takeException(), isNull);
        await tocar(tester, 'boton-guardar-transporte');
        await tocar(tester, 'color-Otro');
        await elegirTipo(tester, 'bicitaxi');
        await elegirTipo(tester, 'furgoneta');
        for (final t in TipoTransporte.values) {
          expect(
            tester.getSize(find.byKey(Key('tipo-${t.name}'))).height,
            greaterThanOrEqualTo(48),
          );
        }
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

    test('plazas', () {
      for (final malo in ['', '0', '61', 'dos', '-1']) {
        expect(Validar.plazas(malo), isNotNull, reason: malo);
      }
      expect(Validar.plazas(' 4 '), isNull);
    });

    test('chapa y marca', () {
      expect(Validar.chapa('P1'), isNotNull);
      expect(Validar.chapa('P123456'), isNull);
      expect(Validar.chapa('', TipoTransporte.moto), isNotNull);
      expect(Validar.chapa('', TipoTransporte.bicitaxi), isNull);
      expect(Validar.chapa('P1', TipoTransporte.otro), isNotNull);
      expect(Validar.marca('S'), isNotNull);
      expect(Validar.marca('Suzuki'), isNull);
    });
  });
}
