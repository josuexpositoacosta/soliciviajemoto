import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soliciviajemoto/features/ubicacion/ubicacion.dart';

import 'falsos.dart';
import 'inicio_test.dart' as inicio;

/// El permiso de ubicación se pide solo cuando el usuario lo toca. La ventana de Android quita y devuelve el foco aunque se
/// cierre sola: pedirlo al volver a primer plano fue un bucle de 4 peticiones por segundo en un Samsung.
void main() {
  late GpsFalso gps;
  AuthFalso sesion() => AuthFalso(conSesion: AuthFalso.yunior);

  /// La ventana del permiso: quita el foco y lo devuelve antes de contestar.
  Future<void> ventana(WidgetTester tester) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }

  Future<void> foco(WidgetTester tester) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump(const Duration(milliseconds: 50));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump(const Duration(milliseconds: 50));
  }

  Future<void> irYVolver(WidgetTester tester) async {
    for (final e in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(e);
      await tester.pump(const Duration(milliseconds: 20));
    }
    await tester.pumpAndSettle();
  }

  Future<void> tocar(WidgetTester tester, Finder boton) async {
    await tester.ensureVisible(boton);
    await tester.pumpAndSettle();
    await tester.tap(boton);
    await tester.pumpAndSettle();
  }

  setUp(() => gps = GpsFalso()..permiso = false);

  group('cliente', () {
    const boton = Key('activar-gps');

    testWidgets('al abrir, al volver y al pedir viaje no se pide nunca', (
      tester,
    ) async {
      movil(tester);
      gps.conVentana = () => ventana(tester);
      await arrancar(tester, sesion(), gps: gps);
      for (var i = 0; i < 5; i++) {
        await foco(tester);
      }
      await irYVolver(tester);
      await tester.pump(const Duration(minutes: 2));
      await irYVolver(tester);
      expect(gps.peticiones, 0);
      expect(find.text('Sin permiso de ubicación'), findsWidgets);
      await irAPedir(tester);
      expect(gps.peticiones, 0);
      expect(find.text('Dar permiso'), findsOneWidget);
    });

    testWidgets('un toque, una petición, aunque la niegue', (tester) async {
      movil(tester);
      gps
        ..loDa = false
        ..conVentana = () => ventana(tester);
      await arrancar(tester, sesion(), gps: gps);
      await tocar(tester, find.byKey(boton));
      expect(gps.peticiones, 1);
      await tocar(tester, find.byKey(boton));
      expect(gps.peticiones, 2);
    });

    testWidgets('si lo da, sigue', (tester) async {
      movil(tester);
      gps.conVentana = () => ventana(tester);
      final cercania = CercaniaFalsa();
      await arrancar(tester, sesion(), gps: gps, cercania: cercania);
      expect(cercania.consultas, 0);
      await tocar(tester, find.byKey(boton));
      expect(gps.peticiones, 1);
      expect(cercania.ultimoPunto, gps.lectura.punto);
    });

    testWidgets('negado para siempre: los ajustes, y al volver con él sigue', (
      tester,
    ) async {
      movil(tester);
      gps
        ..fijado = true
        ..conVentana = () => ventana(tester);
      final cercania = CercaniaFalsa();
      await arrancar(tester, sesion(), gps: gps, cercania: cercania);
      await tocar(tester, find.byKey(boton));
      expect(gps.peticiones, 1);
      await tocar(tester, find.text('Dar permiso en los ajustes'));
      expect(gps.ajustesAbiertos, [AjustesGps.app]);
      await irYVolver(tester);
      expect(cercania.consultas, 0);
      gps.permiso = true;
      await irYVolver(tester);
      expect(gps.peticiones, 1);
      expect(cercania.consultas, 1);
    });
  });

  group('conductor', () {
    const boton = Key('interruptor-disponible');

    testWidgets('disponible y sin permiso: no se pide solo, y se dice', (
      tester,
    ) async {
      movil(tester);
      gps.conVentana = () => ventana(tester);
      await arrancar(
        tester,
        sesion(),
        perfil: inicio.conductor()..disponible = true,
        gps: gps,
      );
      for (var i = 0; i < 5; i++) {
        await foco(tester);
      }
      await irYVolver(tester);
      await tester.pump(const Duration(minutes: 6));
      await tester.pump();
      expect(gps.peticiones, 0);
      expect(find.byKey(const Key('turno-sin-gps')), findsOneWidget);
      await tocar(tester, find.text('Dar permiso'));
      expect(gps.peticiones, 1);
      expect(find.byKey(const Key('turno-sin-gps')), findsNothing);
    });

    testWidgets('ponerse disponible: una por toque', (tester) async {
      movil(tester);
      gps
        ..loDa = false
        ..conVentana = () => ventana(tester);
      final perfil = inicio.conductor();
      await arrancar(tester, sesion(), perfil: perfil, gps: gps);
      expect(gps.peticiones, 0);
      await tocar(tester, find.byKey(boton));
      expect(gps.peticiones, 1);
      expect(perfil.disponible, isFalse);
    });

    testWidgets('con el permiso dado en los ajustes, se pone disponible solo', (
      tester,
    ) async {
      movil(tester);
      gps
        ..fijado = true
        ..conVentana = () => ventana(tester);
      final perfil = inicio.conductor();
      await arrancar(tester, sesion(), perfil: perfil, gps: gps);
      await tocar(tester, find.byKey(boton));
      await irYVolver(tester);
      expect(perfil.disponible, isFalse);
      gps.permiso = true;
      await irYVolver(tester);
      expect(perfil.disponible, isTrue);
      expect(gps.peticiones, 1);
    });
  });
}
