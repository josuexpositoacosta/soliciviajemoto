import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soliciviajemoto/core/ui/barra.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';

import 'falsos.dart';

PerfilFalso conductor() => PerfilFalso()
  ..rol = Rol.conductor
  ..telefono = '+53 5 123 4567'
  ..telefonoVisible = true
  ..vehiculo = const Vehiculo(
    tipo: TipoTransporte.moto,
    marca: 'Suzuki GN 125',
    chapa: 'P123456',
    color: 'Rojo',
  );

Future<void> conSesion(
  WidgetTester tester, {
  PerfilFalso? perfil,
  CercaniaFalsa? cercania,
  double escala = 1,
}) => arrancar(
  tester,
  AuthFalso(conSesion: AuthFalso.yunior),
  perfil: perfil,
  cercania: cercania,
  escalaTexto: escala,
);

void main() {
  testWidgets('cliente: ve cuántos transportes hay cerca y el más cercano', (
    tester,
  ) async {
    movil(tester);
    final perfil = PerfilFalso();
    await conSesion(tester, perfil: perfil);
    expect(find.text('¿A dónde vas?'), findsOneWidget);
    expect(find.text('2 cerca de ti'), findsOneWidget);
    expect(
      find.text(
        'El más próximo a 400\u00A0m, unos 2\u00A0min. Actualizado ahora mismo.',
      ),
      findsOneWidget,
    );
    // Al abrir manda su posición (la búsqueda de conductores la necesita).
    expect(perfil.posiciones, hasLength(1));
  });

  testWidgets('cliente: sin transportes cerca lo dice', (tester) async {
    movil(tester);
    await conSesion(tester, cercania: CercaniaFalsa()..transportes = const []);
    expect(find.text('Nadie cerca ahora'), findsOneWidget);
  });

  testWidgets('cliente: sin red lo dice', (tester) async {
    movil(tester);
    await conSesion(tester, cercania: CercaniaFalsa()..sinRed = true);
    expect(find.textContaining('Sin conexión desde'), findsOneWidget);
    expect(find.textContaining('No podemos ver quién hay cerca'), findsOne);
  });

  testWidgets('conductor: «Disponible» manda su posición y se puede quitar', (
    tester,
  ) async {
    movil(tester);
    final perfil = conductor();
    await conSesion(tester, perfil: perfil);
    expect(find.text('Ahora no te ven'), findsOneWidget);
    expect(find.text('Solicitudes'), findsOneWidget);

    await tester.tap(find.byKey(const Key('interruptor-disponible')));
    await tester.pumpAndSettle();
    expect(perfil.disponible, isTrue);
    expect(find.text('Disponible'), findsOneWidget);
    // Una sola vez: la primera lectura del seguimiento no repite el envío.
    expect(perfil.posiciones, hasLength(1));

    await tester.tap(find.byKey(const Key('interruptor-disponible')));
    await tester.pumpAndSettle();
    expect(perfil.disponible, isFalse);
    expect(find.text('Ahora no te ven'), findsOneWidget);
  });

  testWidgets('conductor sin transporte: no puede estar disponible y lo dice', (
    tester,
  ) async {
    movil(tester);
    final perfil = conductor()..vehiculo = null;
    await conSesion(tester, perfil: perfil);
    await tester.tap(find.byKey(const Key('interruptor-disponible')));
    await tester.pumpAndSettle();
    expect(perfil.disponible, isFalse);
    expect(
      find.text('Para estar disponible hace falta registrar tu transporte'),
      findsOneWidget,
    );
  });

  testWidgets('con el teléfono oculto: lo dice antes de buscarle y, al '
      'mostrarlo, sigue solo', (tester) async {
    movil(tester);
    final perfil = conductor()..telefonoVisible = false;
    final gps = GpsFalso();
    await arrancar(
      tester,
      AuthFalso(conSesion: AuthFalso.yunior),
      perfil: perfil,
      gps: gps,
    );
    final lecturas = gps.lecturas;
    await tester.tap(find.byKey(const Key('interruptor-disponible')));
    await tester.pumpAndSettle();
    expect(gps.lecturas, lecturas);
    expect(perfil.posiciones, isEmpty);
    expect(find.byKey(const Key('error-disponible')), findsOneWidget);
    // Si se vuelve sin marcarlo, no pasa nada.
    await tester.tap(find.text('Mostrar mi teléfono'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('boton-volver')));
    await tester.pumpAndSettle();
    expect(perfil.disponible, isFalse);
    expect(gps.lecturas, lecturas);

    await tester.tap(find.text('Mostrar mi teléfono'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('casilla-telefono')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('boton-guardar-transporte')));
    await tester.pumpAndSettle();
    expect(perfil.telefonoVisible, isTrue);
    expect(perfil.disponible, isTrue);
    expect(find.text('Disponible'), findsOneWidget);
  });

  testWidgets('al salir, el conductor deja de estar disponible', (
    tester,
  ) async {
    movil(tester);
    final perfil = conductor()..disponible = true;
    await conSesion(tester, perfil: perfil);
    await tester.tap(find.byKey(const Key('destino-2')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('boton-salir')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('boton-salir')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('confirmar-si')));
    await tester.pumpAndSettle();
    expect(perfil.disponible, isFalse);
    expect(find.text('Continuar con Google'), findsOneWidget);
  });

  testWidgets('al llegar al inicio registra un arranque, solo uno', (
    tester,
  ) async {
    movil(tester);
    final uso = UsoFalso();
    await arrancar(tester, AuthFalso(conSesion: AuthFalso.yunior), uso: uso);
    await tester.tap(find.byKey(const Key('destino-2')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('destino-0')));
    await tester.pumpAndSettle();
    expect(uso.inicios, 1);
  });

  test('saludo según la hora', () {
    expect(saludo(DateTime(2026, 1, 1, 8)), 'Buenos días');
    expect(saludo(DateTime(2026, 1, 1, 15)), 'Buenas tardes');
    expect(saludo(DateTime(2026, 1, 1, 22)), 'Buenas noches');
    expect(saludo(DateTime(2026, 1, 1, 3)), 'Buenas noches');
  });

  for (final (escala, alto) in [(1.4, 640.0), (2.0, 780.0)]) {
    testWidgets(
      'inicios y pestañas con letra al ${(escala * 100).round()} % en 360 × ${alto.round()}',
      (tester) async {
        movil(tester, alto: alto);
        await conSesion(tester, escala: escala);
        expect(tester.takeException(), isNull);
        final mapa = opcionInicio('Lista');
        await tester.ensureVisible(mapa);
        await tester.pumpAndSettle();
        expect(tester.getSize(mapa).height, greaterThanOrEqualTo(48));
        await tester.tap(mapa);
        await tester.pumpAndSettle();
        expect(find.byType(FlutterMap), findsOneWidget);
        expect(tester.takeException(), isNull);
        for (final i in [1, 2, 0]) {
          await tester.tap(find.byKey(Key('destino-$i')));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        }
      },
    );
    testWidgets(
      'inicio del conductor con letra al ${(escala * 100).round()} % en 360 × ${alto.round()}',
      (tester) async {
        movil(tester, alto: alto);
        await conSesion(tester, perfil: conductor(), escala: escala);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
