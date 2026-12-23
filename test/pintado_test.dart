import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show debugOnProfilePaint;
import 'package:flutter_map/flutter_map.dart' show FlutterMap;
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/core/ui/viaje.dart';
import 'package:soliciviajemoto/features/inicio/cliente_inicio.dart';
import 'package:soliciviajemoto/features/inicio/conductor_inicio.dart';
import 'package:soliciviajemoto/features/inicio/mapa_cerca.dart';
import 'package:soliciviajemoto/features/perfil/transporte.dart';
import 'package:soliciviajemoto/features/ubicacion/ubicacion.dart';

import 'conductor_test.dart' show conductor;
import 'conductores_mapa_test.dart' show mapa, tres;
import 'falsos.dart';
import 'mapa_vivo_test.dart' show marcador, minuto;
import 'pedidos_falso.dart';
import 'pedir_test.dart' show tocar;

/// Cuántas veces se reconstruye un widget de tipo [T] mientras dura [que].
Future<int> reconstrucciones<T extends Widget>(
  Future<void> Function() que,
) async {
  var veces = 0;
  debugOnRebuildDirtyWidget = (e, _) {
    if (e.widget is T) veces++;
  };
  try {
    await que();
  } finally {
    debugOnRebuildDirtyWidget = null;
  }
  return veces;
}

void main() {
  late GpsFalso gps;
  late CercaniaFalsa cercania;

  setUp(() {
    gps = GpsFalso();
    cercania = tres();
  });

  Future<void> abrir(WidgetTester tester, {bool enMapa = true}) {
    movil(tester);
    return arrancar(
      tester,
      AuthFalso(conSesion: AuthFalso.yunior),
      gps: gps,
      cercania: cercania,
      mapaInicio: enMapa,
    );
  }

  testWidgets('el inicio tapado no se rehace cada minuto; a la vista, sí', (
    tester,
  ) async {
    // Con la lista no hay consultas: solo queda el minutero.
    await abrir(tester, enMapa: false);
    Future<void> tresMinutos() async {
      for (var i = 0; i < 3; i++) {
        await tester.pump(minuto);
      }
    }

    expect(
      await reconstrucciones<ClienteInicio>(tresMinutos),
      greaterThanOrEqualTo(3),
    );
    await tocar(tester, 'destino-2');
    await tester.pumpAndSettle();
    expect(await reconstrucciones<ClienteInicio>(tresMinutos), 0);
    // Al volver se ve la hora de ahora, no la de cuando se tapó.
    expect(
      await reconstrucciones<ClienteInicio>(() => tocar(tester, 'destino-0')),
      greaterThan(0),
    );
  });

  testWidgets('una lectura del GPS igual a la anterior no rehace la pantalla', (
    tester,
  ) async {
    await abrir(tester);
    Future<void> leer(LecturaGps l) async {
      gps.pasos.add(l);
      await tester.pumpAndSettle();
    }

    final misma = gps.lectura;
    expect(await reconstrucciones<ClienteInicio>(() => leer(misma)), 0);
    final otra = LecturaGps(const LatLng(22.4087, -79.9647), misma.precision);
    expect(
      await reconstrucciones<ClienteInicio>(() => leer(otra)),
      greaterThan(0),
    );
  });

  testWidgets('si solo cambia «Tú», los conductores no se rehacen', (
    tester,
  ) async {
    await abrir(tester);
    expect(find.byType(MarcadorTransporte), findsWidgets);
    final marcadores = await reconstrucciones<MarcadorTransporte>(() async {
      // Otra precisión en el mismo sitio.
      gps.pasos.add(LecturaGps(gps.lectura.punto, 30));
      await tester.pumpAndSettle();
    });
    final visto = tester.widget<MapaCerca>(find.byType(MapaCerca));
    expect(visto.precision, 30, reason: 'el mapa sí se reconstruyó');
    expect(marcadores, 0);
  });

  testWidgets('al mover el mapa, los conductores se recolocan sin repintarse', (
    tester,
  ) async {
    await abrir(tester);
    final moto = marcador(TipoTransporte.moto);
    final antes = tester.getCenter(moto);
    final dibujo = tester.renderObject(moto);
    var pintados = 0;
    debugOnProfilePaint = (o) {
      if (identical(o, dibujo)) pintados++;
    };
    try {
      final control = tester.widget<FlutterMap>(mapa).mapController!;
      for (var i = 1; i <= 5; i++) {
        control.move(
          LatLng(gps.lectura.punto.latitude + i * 0.0001, -79.9647),
          control.camera.zoom,
        );
        await tester.pump();
      }
    } finally {
      debugOnProfilePaint = null;
    }
    expect(tester.getCenter(moto), isNot(antes));
    expect(pintados, 0);
  });

  testWidgets('el inicio del conductor solo se rehace si cambia lo que enseña '
      'del GPS', (tester) async {
    movil(tester);
    final flujo = gps.flujo = StreamController<LecturaGps>.broadcast();
    addTearDown(flujo.close);
    await conductor(tester, PedidosFalso(), gps: gps);
    Future<void> leer(double latitud, double precision) async {
      flujo.add(LecturaGps(LatLng(latitud, -79.9647), precision));
      await tester.pumpAndSettle();
    }

    await leer(22.4067, 12);
    expect(find.textContaining('GPS ±12 m'), findsOneWidget);
    // A pocos metros, y sin que cambie la cifra.
    expect(
      await reconstrucciones<ConductorInicio>(() => leer(22.4068, 12.3)),
      0,
    );
    await leer(22.4068, 20);
    expect(find.textContaining('GPS ±20 m'), findsOneWidget);
  });
}
