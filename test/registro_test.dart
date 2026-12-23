import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/features/conductores/datos_conductor.dart';
import 'package:soliciviajemoto/features/conductores/numeros_ficha.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';
import 'package:soliciviajemoto/features/registro/transporte_pantalla.dart';

import 'conductores_falso.dart' show ConductoresFalso;
import 'falsos.dart';
import 'inicio_test.dart' show conductor;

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
    expect(find.text('¿A dónde vas?'), findsOneWidget);
  });

  testWidgets('conductor: pide transporte y teléfono, valida y guarda', (
    tester,
  ) async {
    movil(tester);
    final perfil = await nuevo(tester);
    await tocar(tester, 'opcion-conductor');
    await tocar(tester, 'boton-continuar');
    expect(find.text('Tu transporte y tu teléfono'), findsOneWidget);

    // Vacío: dice qué falta en cada campo y no guarda.
    await tocar(tester, 'boton-guardar-transporte');
    expect(perfil.guardados, 0);
    expect(
      find.text('Escribe tu teléfono: lo verán tus clientes.'),
      findsOneWidget,
    );
    expect(find.text('Elige el color.'), findsOneWidget);
    expect(find.text('Elige tu tipo de transporte.'), findsOneWidget);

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
    await tocar(tester, 'boton-continuar');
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
    await tocar(tester, 'boton-continuar');
    await tocar(tester, 'tipo-bicitaxi');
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
    await tocar(tester, 'boton-continuar');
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
    await tocar(tester, 'boton-continuar');
    String plazas() => tester
        .widget<TextField>(find.byKey(const Key('campo-plazas')))
        .controller!
        .text;
    await tocar(tester, 'tipo-moto');
    expect(plazas(), '1');
    await tocar(tester, 'tipo-auto');
    expect(plazas(), '4');
    await escribir(tester, 'campo-plazas', '3');
    await tocar(tester, 'tipo-furgoneta');
    expect(plazas(), '3');
  });

  testWidgets('desde el transporte se puede volver a elegir el tipo', (
    tester,
  ) async {
    movil(tester);
    await nuevo(tester);
    await tocar(tester, 'opcion-conductor');
    await tocar(tester, 'boton-continuar');
    await tocar(tester, 'boton-volver');
    expect(find.text('Soy conductor'), findsOneWidget);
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
    expect(find.text('¿A dónde vas?'), findsOneWidget);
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
        await tocar(tester, 'boton-continuar');
        expect(tester.takeException(), isNull);
        await tocar(tester, 'boton-guardar-transporte');
        await tocar(tester, 'color-Otro');
        await tocar(tester, 'tipo-bicitaxi');
        await tocar(tester, 'tipo-furgoneta');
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
