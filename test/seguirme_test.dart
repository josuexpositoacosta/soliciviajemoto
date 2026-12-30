import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/core/ui/viaje.dart';
import 'package:soliciviajemoto/features/ubicacion/ubicacion.dart';

import 'conductores_mapa_test.dart' show clave, mapa, tres;
import 'falsos.dart';
import 'mapa_vivo_test.dart' show centro, pasan, plano;
import 'pedir_test.dart' show tocar;

const inicio = LatLng(22.4067, -79.9647);

/// A unos 220 m al norte: dentro de lo que alcanza una corrección.
const cerca = LatLng(22.4087, -79.9647);

/// A unos 440 m: fuera.
const lejos = LatLng(22.4107, -79.9647);

void main() {
  late GpsFalso gps;
  late CercaniaFalsa cercania;
  late PerfilFalso perfil;

  setUp(() {
    gps = GpsFalso();
    cercania = tres();
    perfil = PerfilFalso();
  });

  Future<void> abrir(
    WidgetTester tester, {
    bool enMapa = true,
    Map<String, Object> memoria = const {},
  }) {
    movil(tester);
    return arrancar(
      tester,
      AuthFalso(conSesion: AuthFalso.yunior),
      gps: gps,
      perfil: perfil,
      cercania: cercania,
      mapaInicio: enMapa,
      memoria: memoria,
    );
  }

  Future<void> andar(
    WidgetTester tester,
    LatLng a, {
    double precision = 10,
  }) async {
    gps
      ..lectura = LecturaGps(a, precision)
      ..pasos.add(LecturaGps(a, precision));
    await tester.pumpAndSettle();
  }

  void estoyEn(WidgetTester tester, LatLng p) {
    expect(centro(tester).latitude, closeTo(p.latitude, 1e-6));
    expect(centro(tester).longitude, closeTo(p.longitude, 1e-6));
  }

  testWidgets('«Tú» se mueve, el mapa le sigue y no se manda nada', (
    tester,
  ) async {
    await abrir(tester);
    final enviadas = perfil.posiciones.length;
    estoyEn(tester, inicio);
    await andar(tester, cerca);
    estoyEn(tester, cerca);
    expect(cercania.consultas, 1);
    expect(perfil.posiciones, hasLength(enviadas));
    // La de cada minuto ya sale desde aquí.
    await pasan(tester, 1);
    expect(cercania.ultimoPunto, cerca);
    expect(perfil.posiciones, hasLength(enviadas));
  });

  testWidgets('las distancias cambian al andar, sin consultar', (tester) async {
    await abrir(tester);
    List<String> minutos() => [
      for (final t in tester.widgetList<Text>(find.textContaining(' min')))
        t.data!,
    ];
    final antes = minutos();
    expect(antes, hasLength(3));
    await andar(tester, lejos);
    expect(minutos(), hasLength(3));
    expect(minutos(), isNot(antes));
    expect(cercania.consultas, 1);
  });

  testWidgets('si movió el mapa no se recentra; «Centrar» vuelve a seguirle', (
    tester,
  ) async {
    await abrir(tester);
    await tester.dragFrom(const Offset(60, 180), const Offset(60, 40));
    await tester.pumpAndSettle();
    final suyo = centro(tester);
    final yo = tester.getCenter(find.byType(MarcadorYo));
    await andar(tester, cerca);
    expect(centro(tester), suyo);
    expect(tester.getCenter(find.byType(MarcadorYo)).dy, lessThan(yo.dy));
    await tester.tap(clave('centrar-mapa'));
    await tester.pumpAndSettle();
    estoyEn(tester, cerca);
    await andar(tester, inicio);
    estoyEn(tester, inicio);
  });

  testWidgets('el GPS solo está encendido con el mapa a la vista', (
    tester,
  ) async {
    await abrir(tester);
    expect(gps.seguimientos, 1);
    expect(gps.pasos.hasListener, isTrue);
    await tocar(tester, 'destino-2');
    expect(gps.pasos.hasListener, isFalse);
    await tocar(tester, 'destino-0');
    expect(gps.pasos.hasListener, isTrue);
    plano(tester, delante: false);
    await tester.pump();
    expect(gps.pasos.hasListener, isFalse);
    plano(tester, delante: true);
    await tester.pumpAndSettle();
    expect(gps.pasos.hasListener, isTrue);
    // En pausa tampoco, y el toque lo enciende.
    await pasan(tester, 6);
    expect(gps.pasos.hasListener, isFalse);
    await tester.tap(clave('mapa-en-pausa'));
    await tester.pumpAndSettle();
    expect(gps.pasos.hasListener, isTrue);
    expect(gps.aperturas, 0, reason: 'el del conductor no se toca');
  });

  testWidgets('con la lista, ni se enciende', (tester) async {
    await abrir(tester, enMapa: false);
    expect(gps.seguimientos, 0);
  });

  testWidgets('sin ubicación no se intenta; si se corta, no insiste', (
    tester,
  ) async {
    gps.fallo = const GpsNoDisponible(
      'La ubicación del teléfono está apagada.',
      ajustes: AjustesGps.ubicacion,
    );
    await abrir(tester);
    expect(gps.seguimientos, 0);
    gps.fallo = null;
    salirYVolver(tester);
    await tester.pumpAndSettle();
    expect(gps.seguimientos, 1);

    gps.pasos.addError(Exception('apagada'));
    await tester.pumpAndSettle();
    expect(gps.pasos.hasListener, isFalse);
    expect(mapa, findsOneWidget);
    await pasan(tester, 2);
    expect(gps.seguimientos, 1);
  });

  group('con el punto corregido a mano', () {
    const corregido = LatLng(22.4060, -79.9640);
    const memoria = <String, Object>{
      'ubicacion_corregida': '{"usuario":"u1","punto":[22.4060,-79.9640],"gps":[22.4067,-79.9647]}',
    };

    testWidgets('no se mueve hasta alejarse 300 m; después manda el GPS', (
      tester,
    ) async {
      await abrir(tester, memoria: memoria);
      estoyEn(tester, corregido);
      await andar(tester, cerca);
      estoyEn(tester, corregido);
      await andar(tester, lejos);
      estoyEn(tester, lejos);
      await andar(tester, cerca);
      estoyEn(tester, cerca);
      expect(await guardado(), isNot(contains('ubicacion_corregida')));
    });

    testWidgets('una lectura mala no la borra', (tester) async {
      await abrir(tester, memoria: memoria);
      await andar(tester, lejos, precision: 800);
      estoyEn(tester, corregido);
      expect(await guardado(), contains('ubicacion_corregida'));
    });
  });
}
