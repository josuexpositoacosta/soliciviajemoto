import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/features/ubicacion/ubicacion.dart';

import 'falsos.dart';

/// Registro hecho pero sin ciudad: debe abrir P04.
Future<PerfilFalso> sinUbicacion(
  WidgetTester tester, {
  GpsFalso? gps,
  GeoFalso? geo,
  double escala = 1,
}) async {
  final perfil = PerfilFalso()..ciudad = null;
  await arrancar(
    tester,
    AuthFalso(conSesion: AuthFalso.yunior),
    perfil: perfil,
    gps: gps,
    geo: geo,
    escalaTexto: escala,
  );
  return perfil;
}

void main() {
  testWidgets('sin ciudad abre P04 con el GPS y la ciudad', (tester) async {
    movil(tester);
    await sinUbicacion(tester);
    expect(find.text('Estás en Santa Clara'), findsOneWidget);
    expect(find.text('Calle Independencia 52'), findsOneWidget);
    expect(find.text('Ubicación activa · precisión 12 m'), findsOneWidget);
  });

  testWidgets('confirmar guarda el punto y la ciudad y va al inicio', (
    tester,
  ) async {
    movil(tester);
    final perfil = await sinUbicacion(tester);
    await tester.tap(find.byKey(const Key('boton-confirmar-ubicacion')));
    await tester.pumpAndSettle();
    expect(perfil.ciudad, 'Santa Clara');
    expect(perfil.punto?.latitude, closeTo(22.4067, 0.0001));
    expect(find.text('¿A dónde vas?'), findsOneWidget);
  });

  testWidgets('el punto se corrige moviendo el mapa, que ya está a la vista', (
    tester,
  ) async {
    movil(tester);
    final geo = GeoFalso();
    final perfil = await sinUbicacion(tester, geo: geo);
    expect(find.byType(FlutterMap), findsOneWidget);
    expect(geo.consultas, 1);
    await tester.drag(find.byType(FlutterMap), const Offset(80, 60));
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text('Punto elegido en el mapa'), findsOneWidget);
    expect(geo.consultas, 2);
    await tester.tap(find.byKey(const Key('boton-confirmar-ubicacion')));
    await tester.pumpAndSettle();
    expect(perfil.punto?.latitude, isNot(closeTo(22.4067, 0.00001)));
  });

  testWidgets('el permiso se explica antes de pedirlo', (tester) async {
    movil(tester);
    final gps = GpsFalso()..permiso = false;
    await sinUbicacion(tester, gps: gps);
    expect(find.text('Usamos tu ubicación para:'), findsOneWidget);
    expect(find.text('Paso 2 de 2'), findsOneWidget);
    expect(gps.lecturas, 0);
    await tester.tap(find.byKey(const Key('boton-usar-ubicacion')));
    await tester.pumpAndSettle();
    expect(gps.lecturas, 1);
    expect(find.text('Estás en Santa Clara'), findsOneWidget);
  });

  testWidgets('«Escribir mi calle» sirve sin dar permiso', (tester) async {
    movil(tester);
    final gps = GpsFalso()..permiso = false;
    final perfil = await sinUbicacion(tester, gps: gps);
    await tester.tap(find.byKey(const Key('boton-escribir-calle')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('campo-calle')), 'maceo');
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Calle Maceo'));
    await tester.pumpAndSettle();
    expect(find.text('Estás en Santa Clara'), findsOneWidget);
    expect(find.text('Punto elegido en el mapa'), findsOneWidget);
    await tester.tap(find.byKey(const Key('boton-confirmar-ubicacion')));
    await tester.pump();
    await tester.pump();
    expect(perfil.punto?.latitude, closeTo(22.4, 0.0001));
  });

  testWidgets('elegir en el mapa: de lejos no se pregunta qué hay ahí', (
    tester,
  ) async {
    movil(tester);
    final geo = GeoFalso();
    final gps = GpsFalso(
      fallo: const GpsNoDisponible('Sin permiso.', ajustes: AjustesGps.ninguno),
    )..permiso = false;
    await sinUbicacion(tester, gps: gps, geo: geo);
    await tester.tap(find.byKey(const Key('boton-usar-ubicacion')));
    await tester.pumpAndSettle();
    expect(find.text('Sin permiso de ubicación'), findsOneWidget);
    await tester.tap(find.byKey(const Key('boton-elegir-mapa')));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(FlutterMap), const Offset(40, 30));
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.text('Acerca el mapa hasta tu calle.'), findsOneWidget);
    expect(geo.consultas, 0);
  });

  testWidgets('con el punto puesto, si el GPS falla se dice sin perderlo', (
    tester,
  ) async {
    movil(tester);
    final gps = GpsFalso();
    await sinUbicacion(tester, gps: gps);
    gps.fallo = const GpsNoDisponible(
      'La ubicación del teléfono está apagada.',
      ajustes: AjustesGps.ubicacion,
    );
    await tester.tap(find.byKey(const Key('boton-mi-ubicacion')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('error-gps')), findsOneWidget);
    expect(find.text('Estás en Santa Clara'), findsOneWidget);
  });

  group('con un punto puesto y la ubicación apagada', () {
    const aviso = Key('error-gps');
    const apagada = GpsNoDisponible(
      'La ubicación del teléfono está apagada.',
      ajustes: AjustesGps.ubicacion,
    );
    const otro = LecturaGps(LatLng(22.4167, -79.9547), 9);

    LatLng centro(WidgetTester tester) => tester
        .widget<FlutterMap>(find.byType(FlutterMap))
        .mapController!
        .camera
        .center;

    /// Ya encontrado; se apaga y se toca «Buscar mi ubicación».
    Future<GpsFalso> avisado(WidgetTester tester) async {
      movil(tester);
      final gps = GpsFalso();
      await sinUbicacion(tester, gps: gps, escala: 1.4);
      gps.fallo = apagada;
      await tester.tap(find.byKey(const Key('boton-mi-ubicacion')));
      await tester.pumpAndSettle();
      expect(find.byKey(aviso), findsOneWidget);
      return gps;
    }

    for (final fuera in [false, true]) {
      testWidgets(
        'al encenderla ${fuera ? 'en los ajustes' : 'con la app delante'} se '
        'quita el aviso y sigue la búsqueda',
        (tester) async {
          final gps = await avisado(tester);
          gps
            ..fallo = null
            ..lectura = otro;
          if (fuera) {
            salirYVolver(tester);
          } else {
            gps.encendidos.add(null);
          }
          await tester.pumpAndSettle();
          expect(find.byKey(aviso), findsNothing);
          expect(centro(tester).latitude, closeTo(22.4167, 0.0001));
        },
      );
    }

    testWidgets('si después movió el mapa, encenderla no le cambia el punto', (
      tester,
    ) async {
      final gps = await avisado(tester);
      // Arriba del todo: con el aviso, la hoja sube más.
      await tester.dragFrom(const Offset(180, 130), const Offset(60, 40));
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(find.byKey(aviso), findsNothing);
      final suyo = centro(tester);
      final lecturas = gps.lecturas;
      gps
        ..fallo = null
        ..lectura = otro
        ..encendidos.add(null);
      await tester.pumpAndSettle();
      expect(centro(tester), suyo);
      expect(gps.lecturas, lecturas);
    });
  });

  testWidgets('sin permiso lo explica, ofrece ajustes y reintentar', (
    tester,
  ) async {
    movil(tester);
    final gps = GpsFalso(
      fallo: const GpsNoDisponible(
        'Diste «No permitir» a la ubicación.',
        ajustes: AjustesGps.app,
      ),
    );
    await sinUbicacion(tester, gps: gps);
    expect(find.text('Diste «No permitir» a la ubicación.'), findsOneWidget);
    expect(find.text('Sin permiso de ubicación'), findsOneWidget);
    expect(find.byKey(const Key('boton-escribir-calle')), findsOneWidget);

    await tester.tap(find.byKey(const Key('boton-ajustes-gps')));
    expect(gps.ajustesAbiertos, [AjustesGps.app]);

    gps.fallo = null;
    await tester.tap(find.byKey(const Key('boton-reintentar-gps')));
    await tester.pumpAndSettle();
    expect(find.text('Estás en Santa Clara'), findsOneWidget);
  });

  testWidgets('sin ciudad en ese punto no deja confirmar', (tester) async {
    movil(tester);
    final geo = GeoFalso()..lugar = null;
    final perfil = await sinUbicacion(tester, geo: geo);
    expect(find.text('Aquí no hay una ciudad'), findsOneWidget);
    await tester.tap(find.byKey(const Key('boton-confirmar-ubicacion')));
    await tester.pumpAndSettle();
    expect(perfil.ciudad, isNull);
  });

  testWidgets('sin red dice qué hacer y deja reintentar', (tester) async {
    movil(tester);
    final geo = GeoFalso()..sinRed = true;
    await sinUbicacion(tester, geo: geo);
    expect(find.text('Sin conexión'), findsOneWidget);
    expect(find.textContaining('Falta internet un momento'), findsOneWidget);
    expect(find.text('Ubicación activa · precisión 12 m'), findsOneWidget);

    geo.sinRed = false;
    await tester.tap(find.byKey(const Key('boton-reintentar-direccion')));
    await tester.pumpAndSettle();
    expect(find.text('Estás en Santa Clara'), findsOneWidget);
  });

  for (final tema in Brightness.values) {
    for (final (escala, alto) in [(1.4, 640.0), (2.0, 780.0)]) {
      testWidgets(
        'P04 con letra al ${(escala * 100).round()} % en 360 × ${alto.round()}, tema ${tema.name}',
        (tester) async {
          await tester.runAsync(letraReal);
          movil(tester, alto: alto);
          tester.platformDispatcher.platformBrightnessTestValue = tema;
          addTearDown(
            tester.platformDispatcher.clearPlatformBrightnessTestValue,
          );
          final gps = GpsFalso(
            fallo: const GpsNoDisponible(
              'Diste «No permitir» a la ubicación. Actívala en los ajustes de la app.',
              ajustes: AjustesGps.app,
            ),
          )..permiso = false;
          await sinUbicacion(
            tester,
            escala: escala,
            gps: gps,
            geo: GeoFalso()..sinRed = true,
          );
          void aLaVista(String clave) {
            final boton = find.byKey(Key(clave));
            expect(boton.hitTestable(), findsOneWidget, reason: clave);
            expect(tester.getSize(boton).height, greaterThanOrEqualTo(48));
            expect(tester.takeException(), isNull);
          }

          aLaVista('boton-usar-ubicacion');
          aLaVista('boton-escribir-calle');
          await tester.tap(find.byKey(const Key('boton-usar-ubicacion')));
          await tester.pumpAndSettle();
          aLaVista('boton-elegir-mapa');
          gps
            ..fallo = null
            ..permiso = true;
          await tester.ensureVisible(
            find.byKey(const Key('boton-reintentar-gps')),
          );
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const Key('boton-reintentar-gps')));
          await tester.pumpAndSettle();
          expect(find.byType(FlutterMap), findsOneWidget);
          aLaVista('boton-reintentar-direccion');
        },
      );
    }
  }

  for (final escala in [1.0, 1.4, 2.0]) {
    testWidgets('con el aviso de la ubicación apagada, los dos botones se ven '
        'sin subir la hoja, letra al ${(escala * 100).round()} %', (
      tester,
    ) async {
      await tester.runAsync(letraReal);
      // El alto que deja libre un teléfono de 360 dp con sus barras.
      movil(tester, alto: 737);
      final gps = GpsFalso();
      await sinUbicacion(tester, gps: gps, escala: escala);
      gps.fallo = gpsApagado;
      await tester.tap(find.byKey(const Key('boton-mi-ubicacion')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('boton-ajustes-gps')), findsOneWidget);
      for (final clave in [
        'boton-confirmar-ubicacion',
        'boton-escribir-calle',
      ]) {
        final boton = find.byKey(Key(clave));
        expect(boton.hitTestable(), findsOneWidget, reason: clave);
        expect(
          tester.getRect(boton).bottom,
          lessThanOrEqualTo(737),
          reason: clave,
        );
      }
      expect(tester.takeException(), isNull);
    });
  }

  group('Nominatim', () {
    test('ciudad, calle y barrio', () {
      final l = lugarDeNominatim({
        'address': {
          'road': 'Calle Independencia',
          'house_number': '52',
          'neighbourhood': 'Centro',
          'city': 'Santa Clara',
        },
      });
      expect(l?.ciudad, 'Santa Clara');
      expect(l?.direccion, 'Calle Independencia 52, Centro');
    });

    test('pueblo sin calle', () {
      final l = lugarDeNominatim({
        'address': {'village': 'Manicaragua'},
      });
      expect(l?.ciudad, 'Manicaragua');
      expect(l?.direccion, 'Manicaragua');
    });

    test('si el servicio falla no dice que ahí no hay ciudad', () {
      final geo = NominatimGeocodificador(
        MockClient((_) async => http.Response('', 503)),
      );
      expect(
        geo.inverso(const LatLng(22.4, -79.9)),
        throwsA(isA<ServicioNoResponde>()),
      );
    });

    test('en el mar no hay ciudad', () {
      expect(lugarDeNominatim({'error': 'Unable to geocode'}), isNull);
      expect(
        lugarDeNominatim({
          'address': {'country': 'Cuba'},
        }),
        isNull,
      );
    });
  });
}
