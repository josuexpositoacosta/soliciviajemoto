import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/features/ubicacion/bajo_techo.dart';
import 'package:soliciviajemoto/features/ubicacion/ubicacion.dart';

import 'falsos.dart';
import 'inicio_sin_gps_test.dart' show LugaresSantaClara;

Finder _k(String clave) => find.byKey(Key(clave));
final _boton = _k('bajo-techo');

GpsFalso _bajoTecho() => GpsFalso(fallo: sinPosicion)..precisionApagada = true;

Future<void> _abrir(
  WidgetTester tester,
  GpsFalso gps, {
  double escala = 1,
}) async {
  movil(tester);
  sinAnimaciones(tester);
  await arrancar(
    tester,
    AuthFalso(conSesion: AuthFalso.yunior),
    gps: gps,
    lugares: LugaresSantaClara(),
    escalaTexto: escala,
  );
}

/// Un minuto sin ver ningún satélite.
Future<void> _sinSatelites(WidgetTester tester, GpsFalso gps) async {
  gps.senales.add(SenalGps.sinSatelites);
  await tester.pump();
  await tester.pump(const Duration(seconds: 61));
  await tester.pumpAndSettle();
}

Future<void> _tocar(WidgetTester tester, Finder que) async {
  await tester.ensureVisible(que);
  await tester.pumpAndSettle();
  await tester.tap(que);
  await tester.pumpAndSettle();
}

/// Sin búsqueda: empieza guardando el sitio.
class _Fijo extends BajoTecho {
  @override
  bool? build() => false;

  void ofrecer() => state = true;
}

void main() {
  setUpAll(letraReal);

  testWidgets('sale al no llegar satélites, y nunca se abre solo', (
    tester,
  ) async {
    final gps = _bajoTecho();
    await _abrir(tester, gps, escala: 1.4);
    expect(_boton, findsNothing);
    await _sinSatelites(tester, gps);
    expect(_boton, findsOneWidget);
    expect(tester.getSize(_boton).height, greaterThanOrEqualTo(48));
    // Esconder y volver a la app tampoco abre nada.
    for (final estado in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(estado);
      await tester.pump();
    }
    await tester.pumpAndSettle();
    expect(gps.cuadros, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('con satélites o sin poder afinar, no sale', (tester) async {
    final gps = _bajoTecho();
    await _abrir(tester, gps);
    gps.senales.add(SenalGps.conSatelites);
    await tester.pumpAndSettle();
    expect(_boton, findsNothing);
    // Sin red, sin Google o con la precisión ya activada.
    gps.precisionApagada = false;
    await _sinSatelites(tester, gps);
    expect(_boton, findsNothing);
  });

  testWidgets('si acepta, sigue buscando y llega la posición', (tester) async {
    final gps = _bajoTecho();
    await _abrir(tester, gps);
    await _sinSatelites(tester, gps);
    await _tocar(tester, _boton);
    expect(gps.cuadros, 1);
    expect(_boton, findsNothing);
    expect(_k('anillo-buscando'), findsOneWidget);
    gps.satelites.add(const LecturaGps(LatLng(22.4067, -79.9647), 80));
    await tester.pumpAndSettle();
    expect(_k('anillo-buscando'), findsNothing);
    expect(_k('pildora-gps'), findsOneWidget);
  });

  testWidgets('si dice que no, no insiste y la búsqueda sigue', (tester) async {
    final gps = _bajoTecho()..aceptaPrecision = false;
    await _abrir(tester, gps);
    await _sinSatelites(tester, gps);
    await _tocar(tester, _boton);
    expect(_boton, findsNothing);
    expect(_k('anillo-buscando'), findsOneWidget);
    await tester.pump(const Duration(minutes: 3));
    await _tocar(tester, _k('centrar-mapa'));
    expect(find.text('Ubicarme bajo techo'), findsNothing);
    expect(gps.cuadros, 1);
  });

  testWidgets('al tocar el anillo se ofrece junto a elegir en el mapa', (
    tester,
  ) async {
    final gps = _bajoTecho();
    await _abrir(tester, gps, escala: 1.4);
    await _sinSatelites(tester, gps);
    await _tocar(tester, _k('centrar-mapa'));
    expect(find.text('Elegir en el mapa'), findsOneWidget);
    expect(gps.cuadros, 0);
    await tester.tap(_k('otra-accion-aviso'));
    await tester.pumpAndSettle();
    expect(gps.cuadros, 1);
    expect(tester.takeException(), isNull);
  });

  for (final escala in [1.0, 1.4]) {
    testWidgets('al pedir sin satélites se ve a dónde vas ($escala)', (
      tester,
    ) async {
      movil(tester, alto: 760);
      sinAnimaciones(tester);
      final gps = _bajoTecho();
      final geo = GeoFalso();
      await arrancar(
        tester,
        AuthFalso(conSesion: AuthFalso.yunior),
        gps: gps,
        geo: geo,
        escalaTexto: escala,
        // Con su punto ya dicho, como al pedir sin señal.
        memoria: {
          'copia.punto':
              '{"usuario":"u1","datos":{"punto":[22.4063,-79.9649],"en":${ahoraPrueba.millisecondsSinceEpoch},"nombre":"Gimnasio de Boxeo","ciudad":"Santa Clara"}}',
        },
      );
      await irAPedir(tester);
      geo.lugar = const Lugar(
        ciudad: 'Santa Clara',
        direccion: 'Calle Maceo 9',
      );
      await _tocar(tester, _k('buscar-destino'));
      await _tocar(tester, _k('boton-buscar-mapa'));
      await _tocar(tester, _k('boton-usar-punto'));
      await _sinSatelites(tester, gps);

      final destino = find.descendant(
        of: _k('buscar-destino'),
        matching: find.text('Calle Maceo 9'),
      );
      expect(destino, findsOneWidget);
      final abajo = tester.getRect(destino).bottom;
      final boton = _k('boton-pedir-ofertas');
      expect(
        abajo,
        lessThanOrEqualTo(tester.getRect(boton).top),
        reason:
            'recogida ${tester.getRect(_k('corregir-recogida'))}, '
            'destino ${tester.getRect(destino)}, botón ${tester.getRect(boton)}',
      );
      expect(destino.hitTestable(), findsOneWidget);
      expect(tester.getRect(_boton).top, greaterThanOrEqualTo(abajo));
    });
  }

  testWidgets('al pedir guarda su sitio: al salir no empuja nada', (
    tester,
  ) async {
    movil(tester);
    final contenedor = ProviderContainer(
      overrides: [bajoTechoProvider.overrideWith(_Fijo.new)],
    );
    addTearDown(contenedor.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: contenedor,
        child: MaterialApp(
          theme: Tema.claro,
          home: const Scaffold(
            body: Column(children: [BotonBajoTecho(guardarSitio: true)]),
          ),
        ),
      ),
    );
    final antes = tester.getSize(find.byType(BotonBajoTecho));
    expect(antes.height, greaterThan(48));
    expect(_boton, findsNothing);
    (contenedor.read(bajoTechoProvider.notifier) as _Fijo).ofrecer();
    await tester.pumpAndSettle();
    expect(_boton, findsOneWidget);
    expect(tester.getSize(find.byType(BotonBajoTecho)), antes);
  });

  group('en el teléfono', () {
    const canal = MethodChannel('soliciviajemoto/gps');

    Future<List<String>> preguntas(
      WidgetTester tester, {
      required bool google,
      required bool internet,
    }) async {
      final hechas = <String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(canal, (
        llamada,
      ) async {
        hechas.add(llamada.method);
        return switch (llamada.method) {
          'conGoogle' => google,
          'conInternet' => internet,
          _ => true,
        };
      });
      expect(await const GeolocatorGps().puedeAfinar(), google && internet);
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        canal,
        null,
      );
      return hechas;
    }

    testWidgets('sin Google o sin internet no se ofrece', (tester) async {
      expect(await preguntas(tester, google: false, internet: true), [
        'conGoogle',
      ]);
      expect(await preguntas(tester, google: true, internet: false), [
        'conGoogle',
        'conInternet',
      ]);
      expect(await preguntas(tester, google: true, internet: true), [
        'conGoogle',
        'conInternet',
        'puedeAfinar',
      ]);
    });
  });
}
