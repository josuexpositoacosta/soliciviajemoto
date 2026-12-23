import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soliciviajemoto/core/ayuda/boton_ayuda.dart';
import 'package:soliciviajemoto/core/ayuda/memoria_ayuda.dart';
import 'package:soliciviajemoto/core/ayuda/pasos.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/features/pedidos/pedido.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';

import 'falsos.dart';
import 'inicio_test.dart' as inicio;
import 'pedidos_falso.dart';

const guia = GuiaAyuda(
  id: 'prueba',
  pantalla: 'Prueba',
  pasos: [
    PasoAyuda('uno', 'Primero', 'El primer botón.'),
    PasoAyuda('falta', 'No está', 'No debe salir.'),
    PasoAyuda('dos', 'Segundo', 'El segundo botón.'),
    PasoAyuda('lejos', 'Abajo del todo', 'Hay que bajar para verlo.'),
  ],
);

final globo = find.byKey(const Key('ayuda-globo'));
Finder clave(String c) => find.byKey(Key(c));

Future<void> tocar(WidgetTester tester, String c) async {
  await tester.tap(clave(c));
  await tester.pumpAndSettle();
}

/// Una pantalla encima de otra, para ver que «Atrás» no la quita.
Future<List<String>> pantalla(
  WidgetTester tester, {
  double escala = 1,
  ThemeMode tema = ThemeMode.light,
  GuiaAyuda de = guia,
  bool Function()? puedeSola,
  ValueNotifier<bool>? viaje,
  bool abrir = true,
}) async {
  final tocados = <String>[];
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        theme: Tema.claro,
        darkTheme: Tema.oscuro,
        themeMode: tema,
        builder: (context, hijo) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(escala)),
          child: hijo!,
        ),
        home: Scaffold(
          body: SingleChildScrollView(
            key: const Key('lista'),
            child: ValueListenableBuilder(
              valueListenable: viaje ?? ValueNotifier(false),
              builder: (context, enViaje, _) => Column(
                children: [
                  BotonAyuda(
                    guia: de,
                    puedeSola: puedeSola,
                    enViaje: () => viaje?.value ?? false,
                  ),
                  for (final c in ['uno', 'dos'])
                    TextButton(
                      key: Key(c),
                      onPressed: () => tocados.add(c),
                      child: Text(c),
                    ),
                  const SizedBox(height: 1500),
                  const SizedBox(key: Key('lejos'), width: 100, height: 48),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  if (abrir) await tocar(tester, 'boton-ayuda');
  return tocados;
}

double desplazado(WidgetTester tester) => tester
    .state<ScrollableState>(
      find.descendant(of: clave('lista'), matching: find.byType(Scrollable)),
    )
    .position
    .pixels;

Viaje viajeDelConductor(DateTime hora) => Viaje(
  id: 's1',
  estado: EstadoSolicitud.asignada,
  soyConductor: true,
  nombre: 'Ana Ruiz',
  telefono: '+53 5 123 4567',
  tipo: TipoTransporte.moto,
  marca: 'Suzuki GN 125',
  color: 'Roja',
  chapa: 'P123456',
  precio: 150,
  moneda: 'CUP',
  llegaMin: 5,
  recogidaEn: hora,
  recogida: const LatLng(22.4067, -79.9647),
  referencia: 'Portal verde',
  destino: 'Hospital',
);

Future<void> app(
  WidgetTester tester, {
  PerfilFalso? perfil,
  PedidosFalso? pedidos,
  double escala = 1,
  Map<String, Object> memoria = const {},
  GpsFalso? gps,
}) => arrancar(
  tester,
  AuthFalso(conSesion: AuthFalso.yunior),
  perfil: perfil,
  pedidos: pedidos,
  gps: gps,
  escalaTexto: escala,
  memoria: memoria,
  ayuda: const MemoriaAyuda(),
);

/// Pasa todos los pasos que salgan, mirando que la parte señalada quede en pantalla.
Future<void> recorrer(WidgetTester tester) async {
  var vueltas = 0;
  while (globo.evaluate().isNotEmpty) {
    expect(tester.takeException(), isNull);
    final ventana = Offset.zero & tester.view.physicalSize;
    final caja = tester.getRect(globo);
    expect(ventana.contains(caja.topLeft), isTrue);
    expect(caja.bottom, lessThanOrEqualTo(ventana.bottom));
    await tocar(tester, 'ayuda-siguiente');
    expect(++vueltas, lessThan(8));
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('el recorrido', () {
    testWidgets('avanza, vuelve atrás y se sale', (tester) async {
      movil(tester);
      await pantalla(tester);
      // El paso sin parte no cuenta.
      expect(find.text('1 de 3'), findsOneWidget);
      expect(find.text('Primero'), findsOneWidget);
      expect(clave('ayuda-atras'), findsNothing);
      await tocar(tester, 'ayuda-siguiente');
      expect(find.text('2 de 3'), findsOneWidget);
      expect(find.text('Segundo'), findsOneWidget);
      await tocar(tester, 'ayuda-atras');
      expect(find.text('1 de 3'), findsOneWidget);
      await tocar(tester, 'ayuda-salir');
      expect(globo, findsNothing);
    });

    testWidgets('baja hasta lo que no se ve y al acabar vuelve', (
      tester,
    ) async {
      movil(tester);
      await pantalla(tester);
      await tocar(tester, 'ayuda-siguiente');
      await tocar(tester, 'ayuda-siguiente');
      expect(find.text('Abajo del todo'), findsOneWidget);
      expect(tester.getRect(clave('lejos')).bottom, lessThanOrEqualTo(780));
      // El globo no lo tapa.
      expect(
        tester.getRect(globo).overlaps(tester.getRect(clave('lejos'))),
        isFalse,
      );
      expect(find.text('Listo'), findsOneWidget);
      await tocar(tester, 'ayuda-siguiente');
      expect(globo, findsNothing);
      expect(desplazado(tester), 0);
    });

    testWidgets('no deja tocar lo de debajo', (tester) async {
      movil(tester);
      final tocados = await pantalla(tester);
      await tester.tapAt(tester.getCenter(clave('uno')));
      await tester.pumpAndSettle();
      expect(tocados, isEmpty);
      expect(globo, findsOneWidget);
    });

    testWidgets('«Atrás» de Android cierra el recorrido, no la pantalla', (
      tester,
    ) async {
      movil(tester);
      await pantalla(tester);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(globo, findsNothing);
      expect(clave('uno'), findsOneWidget);
    });

    testWidgets('sin ninguna parte, el botón lo dice', (tester) async {
      movil(tester);
      await pantalla(
        tester,
        de: const GuiaAyuda(
          id: 'vacia',
          pantalla: 'Vacía',
          pasos: [PasoAyuda('falta', 'No está', 'Nada.')],
        ),
      );
      expect(globo, findsNothing);
      expect(find.textContaining('no hay nada que explicar'), findsOneWidget);
    });

    testWidgets('el lector oye cada paso y el botón se llama Ayuda', (
      tester,
    ) async {
      movil(tester);
      final lector = tester.ensureSemantics();
      await pantalla(tester, abrir: false);
      expect(find.bySemanticsLabel('Ayuda'), findsOneWidget);
      final lado = tester.getSize(clave('boton-ayuda'));
      expect(lado.width, greaterThanOrEqualTo(48));
      expect(lado.height, greaterThanOrEqualTo(48));
      await tocar(tester, 'boton-ayuda');
      expect(
        find.bySemanticsLabel(RegExp('Paso 1 de 3. Primero. El primer botón.')),
        findsOneWidget,
      );
      await tocar(tester, 'ayuda-siguiente');
      expect(
        find.bySemanticsLabel(RegExp('Paso 2 de 3. Segundo.')),
        findsOneWidget,
      );
      lector.dispose();
    });

    for (final escala in [1.4, 2.0]) {
      for (final tema in [ThemeMode.light, ThemeMode.dark]) {
        testWidgets(
          'letra al ${(escala * 100).round()} % en 360 dp, ${tema.name}',
          (tester) async {
            movil(tester, alto: 640);
            sinAnimaciones(tester);
            await pantalla(tester, escala: escala, tema: tema);
            await recorrer(tester);
          },
        );
      }
    }

    testWidgets('con el teléfono tumbado y la letra al 200 %', (tester) async {
      horizontal(tester);
      await pantalla(tester, escala: 2);
      expect(tester.takeException(), isNull);
      await tester.ensureVisible(clave('ayuda-siguiente'));
      await tocar(tester, 'ayuda-siguiente');
      expect(find.text('2 de 3'), findsOneWidget);
    });

    testWidgets('solo la primera vez, y nunca con la app inactiva', (
      tester,
    ) async {
      movil(tester);
      // Como con una ventana de permiso delante.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await pantalla(tester, puedeSola: () => true, abrir: false);
      expect(globo, findsNothing);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await pantalla(tester, puedeSola: () => true, abrir: false);
      expect(globo, findsOneWidget);
      await tocar(tester, 'ayuda-salir');
      await tester.pumpWidget(const SizedBox());
      await pantalla(tester, puedeSola: () => true, abrir: false);
      expect(globo, findsNothing);
    });

    testWidgets('si salió solo y empieza un viaje, se quita', (tester) async {
      movil(tester);
      final viaje = ValueNotifier(false);
      await pantalla(tester, puedeSola: () => true, viaje: viaje, abrir: false);
      expect(globo, findsOneWidget);
      viaje.value = true;
      await tester.pumpAndSettle();
      expect(globo, findsNothing);
    });
  });

  group('inicio del cliente', () {
    testWidgets('la primera vez sale solo, y solo esa vez', (tester) async {
      movil(tester);
      await app(tester);
      expect(find.text('1 de 5'), findsOneWidget);
      await tocar(tester, 'ayuda-salir');
      final memoria = await guardado();
      await tester.pumpWidget(const SizedBox());
      await app(tester, memoria: memoria);
      expect(find.text('¿A dónde vas?'), findsOneWidget);
      expect(globo, findsNothing);
      await tocar(tester, 'boton-ayuda');
      expect(find.text('1 de 5'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(globo, findsNothing);
      expect(find.text('¿A dónde vas?'), findsOneWidget);
    });

    for (final (escala, alto) in [(1.0, 780.0), (1.4, 640.0), (2.0, 640.0)]) {
      testWidgets(
        'se recorre con letra al ${(escala * 100).round()} % en 360 × ${alto.round()}',
        (tester) async {
          movil(tester, alto: alto);
          await app(tester, escala: escala);
          expect(globo, findsOneWidget);
          await recorrer(tester);
        },
      );
    }

    testWidgets('sin punto espera; al llegar salen los 5 pasos, una vez', (
      tester,
    ) async {
      movil(tester);
      sinAnimaciones(tester);
      final gps = GpsFalso()..espera = Completer<void>();
      await app(tester, gps: gps);
      await tester.pump(const Duration(seconds: 8));
      await tester.pumpAndSettle();
      expect(globo, findsNothing);
      // Tocándolo se abre igual.
      await tocar(tester, 'boton-ayuda');
      expect(globo, findsOneWidget);
      await tocar(tester, 'ayuda-salir');
      await tester.pumpWidget(const SizedBox());

      final otro = GpsFalso()..espera = Completer<void>();
      await app(tester, gps: otro);
      await tester.pump(const Duration(seconds: 25));
      await tester.pumpAndSettle();
      expect(globo, findsNothing);
      otro.espera!.complete();
      await tester.pumpAndSettle();
      expect(find.text('1 de 5'), findsOneWidget);
      await tocar(tester, 'ayuda-salir');
      await tester.pump(const Duration(minutes: 2));
      await tester.pumpAndSettle();
      expect(globo, findsNothing);
    });

    testWidgets('con un viaje acordado no sale solo', (tester) async {
      movil(tester);
      final reloj = tester.binding.clock.now;
      final pedidos = PedidosFalso(reloj: reloj);
      pedidos.solicitudes['s1'] = Solicitud(
        id: 's1',
        estado: EstadoSolicitud.asignada,
        caducaEn: reloj().add(const Duration(minutes: 20)),
        referencia: 'Portal verde',
        destino: 'Hospital',
      );
      await app(tester, pedidos: pedidos);
      expect(globo, findsNothing);
    });
  });

  group('inicio del conductor', () {
    testWidgets('la primera vez sale solo', (tester) async {
      movil(tester);
      await app(tester, perfil: inicio.conductor());
      expect(find.text('1 de 4'), findsOneWidget);
      expect(find.text('Tu estado'), findsOneWidget);
      await recorrer(tester);
    });

    testWidgets('con un viaje en marcha no sale solo', (tester) async {
      movil(tester);
      final pedidos = PedidosFalso(reloj: tester.binding.clock.now);
      pedidos.solicitudes['s1'] = Solicitud(
        id: 's1',
        estado: EstadoSolicitud.asignada,
        caducaEn: tester.binding.clock.now().add(const Duration(minutes: 20)),
        referencia: 'Portal verde',
        destino: 'Hospital',
      );
      pedidos.viajes['s1'] = viajeDelConductor(tester.binding.clock.now());
      await app(tester, perfil: inicio.conductor(), pedidos: pedidos);
      expect(clave('viaje-s1'), findsOneWidget);
      expect(globo, findsNothing);
    });

    testWidgets('con letra al 200 % en 360 × 640', (tester) async {
      movil(tester, alto: 640);
      await app(tester, perfil: inicio.conductor(), escala: 2);
      expect(globo, findsOneWidget);
      await recorrer(tester);
    });
  });

  group('las demás pantallas, con letra al 200 % en 360 × 640', () {
    Future<void> ir(WidgetTester tester, String c) async {
      await tester.ensureVisible(clave(c));
      await tester.pumpAndSettle();
      await tocar(tester, c);
    }

    /// No sale sola: se abre con «?», se recorre y se vuelve a la pantalla.
    Future<void> mirar(WidgetTester tester, String titulo) async {
      expect(globo, findsNothing);
      await ir(tester, 'boton-ayuda');
      expect(find.text(titulo), findsWidgets, reason: titulo);
      await recorrer(tester);
      expect(tester.takeException(), isNull);
    }

    for (final tema in [Brightness.light, Brightness.dark]) {
      testWidgets('del cliente, en ${tema.name}', (tester) async {
        movil(tester, alto: 640);
        tester.platformDispatcher.platformBrightnessTestValue = tema;
        addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
        await arrancar(
          tester,
          AuthFalso(conSesion: AuthFalso.yunior),
          escalaTexto: 2,
        );
        await tocar(tester, 'destino-1');
        await mirar(tester, 'Dos listas');
        await tocar(tester, 'destino-2');
        await mirar(tester, 'Mis lugares');
        await ir(tester, 'boton-mis-lugares');
        await mirar(tester, 'Toca uno');
        await ir(tester, 'boton-anadir-lugar');
        await mirar(tester, 'Por su nombre');
      });
    }

    testWidgets('del conductor', (tester) async {
      movil(tester, alto: 640);
      await arrancar(
        tester,
        AuthFalso(conSesion: AuthFalso.yunior),
        perfil: inicio.conductor(),
        escalaTexto: 2,
      );
      await tocar(tester, 'destino-1');
      await mirar(tester, 'Hoy');
      await tocar(tester, 'destino-2');
      await mirar(tester, 'Ficha pública');
      await ir(tester, 'boton-mi-licencia');
      await mirar(tester, 'Cómo vas');
    });
  });
}
