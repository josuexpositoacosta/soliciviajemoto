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
  TeselasFalsas? teselas,
  double escala = 1,
}) async {
  final perfil = PerfilFalso()..ciudad = null;
  await arrancar(
    tester,
    AuthFalso(conSesion: AuthFalso.yunior),
    perfil: perfil,
    gps: gps,
    geo: geo,
    teselas: teselas,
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
    expect(find.text('GPS activo · precisión 12 m'), findsOneWidget);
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

  testWidgets('el mapa solo se abre al tocar «Corregir en el mapa»', (
    tester,
  ) async {
    movil(tester);
    final teselas = TeselasFalsas();
    await sinUbicacion(tester, teselas: teselas);
    expect(find.byType(FlutterMap), findsNothing);
    expect(teselas.pedidas, isEmpty);

    await tester.tap(find.byKey(const Key('boton-corregir-mapa')));
    await tester.pumpAndSettle();
    expect(find.byType(FlutterMap), findsOneWidget);
    expect(teselas.pedidas, isNotEmpty);

    await tester.drag(find.byType(FlutterMap), const Offset(80, 60));
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text('Punto elegido en el mapa'), findsOneWidget);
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
    expect(find.text('¿Dónde estás?'), findsOneWidget);

    await tester.tap(find.text('Abrir ajustes'));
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
    expect(find.textContaining('hace falta internet'), findsOneWidget);
    expect(find.text('GPS activo · precisión 12 m'), findsOneWidget);

    geo.sinRed = false;
    await tester.tap(find.byKey(const Key('boton-reintentar-direccion')));
    await tester.pumpAndSettle();
    expect(find.text('Estás en Santa Clara'), findsOneWidget);
  });

  for (final (escala, alto) in [(1.4, 640.0), (2.0, 780.0)]) {
    testWidgets(
      'P04 con letra al ${(escala * 100).round()} % en 360 × ${alto.round()}',
      (tester) async {
        movil(tester, alto: alto);
        await sinUbicacion(
          tester,
          escala: escala,
          geo: GeoFalso()..sinRed = true,
        );
        expect(tester.takeException(), isNull);
        final corregir = find.byKey(const Key('boton-corregir-mapa'));
        await tester.scrollUntilVisible(
          corregir,
          100,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(corregir);
        await tester.pumpAndSettle();
        expect(tester.getSize(corregir).height, greaterThanOrEqualTo(48));
        await tester.tap(corregir);
        await tester.pumpAndSettle();
        expect(find.byType(FlutterMap), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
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
        throwsA(isA<http.ClientException>()),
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
