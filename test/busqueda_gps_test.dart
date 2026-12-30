import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';
import 'package:soliciviajemoto/features/ubicacion/ubicacion.dart';

import 'falsos.dart';
import 'inicio_test.dart' as inicio;

const _aqui = LecturaGps(LatLng(22.41, -79.97), 15);
final _conPunto = {
  'copia.punto':
      '{"usuario":"u1","datos":{"punto":[22.4063,-79.9649],"en":${ahoraPrueba.millisecondsSinceEpoch},"nombre":"Parque Vidal","ciudad":"Santa Clara"}}',
};

final _satelites = find.textContaining('Buscando tu ubicación…');
final _largo = find.textContaining('Aún no llega.');

/// Un GPS que arranca en frío: hay permiso, pero a los 20 s no hay posición.
GpsFalso _frio() => GpsFalso(fallo: sinPosicion);

Future<void> _tocar(WidgetTester tester, String key) async {
  await tester.ensureVisible(find.byKey(Key(key)));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(Key(key)));
  await tester.pumpAndSettle();
}

double _latitud(WidgetTester tester) => tester
    .widget<FlutterMap>(find.byType(FlutterMap))
    .mapController!
    .camera
    .center
    .latitude;

void main() {
  Future<void> cliente(
    WidgetTester tester,
    GpsFalso gps, {
    CercaniaFalsa? cercania,
    PerfilFalso? perfil,
    Map<String, Object> memoria = const {},
    double escala = 1,
  }) async {
    movil(tester);
    await arrancar(
      tester,
      AuthFalso(conSesion: AuthFalso.yunior),
      gps: gps,
      cercania: cercania,
      perfil: perfil,
      memoria: memoria,
      escalaTexto: escala,
    );
  }

  testWidgets('la posición llega a los 70 s: se usa y el GPS se apaga', (
    tester,
  ) async {
    final gps = _frio();
    await cliente(tester, gps, memoria: _conPunto);
    expect(find.byKey(const Key('marcador-punto')), findsOneWidget);
    expect(gps.satelites.hasListener, isTrue);
    await tester.pump(const Duration(seconds: 70));
    gps.satelites.add(_aqui);
    await tester.pumpAndSettle();
    expect(gps.satelites.hasListener, isFalse);
    expect(gps.busquedas, 1);
    expect(find.text('Tú'), findsOneWidget);
    expect(find.byKey(const Key('marcador-punto')), findsNothing);
    expect(_latitud(tester), closeTo(_aqui.punto.latitude, 0.001));
  });

  testWidgets('sin red también: se ve y queda para la próxima vez', (
    tester,
  ) async {
    final gps = _frio();
    await cliente(
      tester,
      gps,
      cercania: CercaniaFalsa()..sinRed = true,
      perfil: PerfilFalso()..sinRedPosicion = true,
    );
    gps.satelites.add(_aqui);
    await tester.pumpAndSettle();
    expect(find.text('Tú'), findsOneWidget);
    expect(_latitud(tester), closeTo(_aqui.punto.latitude, 0.001));
    final otro = _frio();
    await tester.pumpWidget(const SizedBox());
    await cliente(tester, otro, memoria: await guardado());
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(_latitud(tester), closeTo(_aqui.punto.latitude, 0.001));
    expect(find.text('Tú'), findsNothing);
  });

  testWidgets('salir de la app apaga el GPS; al volver, sigue', (tester) async {
    final gps = _frio();
    await cliente(tester, gps);
    esconder(tester);
    await tester.pump();
    expect(gps.satelites.hasListener, isFalse);
    volver(tester);
    await tester.pumpAndSettle();
    expect(gps.satelites.hasListener, isTrue);
    gps.satelites.add(_aqui);
    await tester.pumpAndSettle();
    expect(find.text('Tú'), findsOneWidget);
    expect(gps.satelites.hasListener, isFalse);
  });

  testWidgets('a los 3 min cambia el consejo y se sigue buscando', (
    tester,
  ) async {
    final gps = _frio();
    await cliente(tester, gps);
    await irAPedir(tester);
    expect(_satelites, findsWidgets);
    expect(_largo, findsNothing);
    // Una sola escucha para las dos pantallas, y sin otra lectura.
    expect(gps.busquedas, 1);
    expect(gps.lecturas, 1);
    await tester.pump(const Duration(minutes: 3));
    expect(_largo, findsWidgets);
    expect(gps.satelites.hasListener, isTrue);
    await tester.pump(const Duration(minutes: 7));
    gps.satelites.add(_aqui);
    await tester.pumpAndSettle();
    expect(_satelites, findsNothing);
    expect(find.text('Te recogen en tu punto'), findsNothing);
    expect(gps.satelites.hasListener, isFalse);
  });

  testWidgets('la recogida elegida a mano no la pisa', (tester) async {
    final gps = _frio();
    await cliente(tester, gps, memoria: _conPunto);
    await irAPedir(tester);
    await _tocar(tester, 'corregir-recogida');
    await _tocar(tester, 'boton-usar-punto');
    gps.satelites.add(_aqui);
    await tester.pumpAndSettle();
    expect(find.text('Recogerme donde estoy'), findsOneWidget);
  });

  testWidgets('apagan la ubicación a mitad: se deja de buscar', (tester) async {
    final gps = _frio();
    await cliente(tester, gps);
    await irAPedir(tester);
    gps.satelites.addError(Exception('apagada'));
    await tester.pumpAndSettle();
    expect(_satelites, findsNothing);
    expect(gps.satelites.hasListener, isFalse);
    expect(find.text(sinPosicion.mensaje), findsWidgets);
  });

  group('el conductor', () {
    Future<PerfilFalso> conductor(
      WidgetTester tester,
      GpsFalso gps, {
      double escala = 1,
    }) async {
      movil(tester);
      final perfil = inicio.conductor();
      await arrancar(
        tester,
        AuthFalso(conSesion: AuthFalso.yunior),
        perfil: perfil,
        gps: gps,
        escalaTexto: escala,
        // Donde estuvo la última vez: ahí se abre el mapa.
        memoria: {
          'copia.ultimaLectura':
              '{"usuario":"u1","datos":{"punto":[22.4063,-79.9649],"en":${ahoraPrueba.millisecondsSinceEpoch}}}',
        },
      );
      await tester.tap(find.byKey(const Key('interruptor-disponible')));
      // Si tarda más de un segundo, ya se ve que busca. Antes, el botón da vueltas.
      await tester.pump(const Duration(milliseconds: 1100));
      await tester.pumpAndSettle();
      return perfil;
    }

    /// El turno escucha aquí: nada llega hasta que se ponga.
    GpsFalso callado(GpsFalso gps) {
      final flujo = StreamController<LecturaGps>.broadcast();
      addTearDown(flujo.close);
      return gps..flujo = flujo;
    }

    testWidgets('dice dónde está sin esperar los 20 s, y el GPS lo corrige', (
      tester,
    ) async {
      final gps = callado(GpsFalso()..espera = Completer());
      final perfil = await conductor(tester, gps);
      expect(find.byKey(const Key('buscando-satelites')), findsOneWidget);
      await _tocar(tester, 'decir-donde');
      await _tocar(tester, 'boton-usar-punto');
      expect(perfil.disponible, isTrue);
      expect(perfil.aMano, hasLength(1));
      expect(perfil.posiciones, isEmpty);
      final suyo = find.text('En el punto que pusiste');
      expect(suyo, findsOneWidget);
      final punto = perfil.aMano.single;
      // Peor que lo que dijo él.
      gps.flujo!.add(LecturaGps(punto, 90));
      await tester.pumpAndSettle();
      expect(suyo, findsOneWidget);
      await tester.pump(const Duration(minutes: 2));
      gps.flujo!.add(LecturaGps(_aqui.punto, 12));
      await tester.pumpAndSettle();
      expect(suyo, findsNothing);
      expect(perfil.posiciones.last, _aqui.punto);
      gps.espera!.complete();
      await tester.pumpAndSettle();
      expect(perfil.aMano, hasLength(1));
    });

    testWidgets('después de los 20 s también, y se deja de buscar', (
      tester,
    ) async {
      final gps = callado(_frio());
      final perfil = await conductor(tester, gps);
      await _tocar(tester, 'decir-donde');
      expect(gps.satelites.hasListener, isTrue);
      await _tocar(tester, 'boton-usar-punto');
      expect(perfil.disponible, isTrue);
      expect(perfil.aMano, hasLength(1));
      expect(gps.satelites.hasListener, isFalse);
    });

    testWidgets('una buena con el mapa abierto lo cierra y manda ella', (
      tester,
    ) async {
      final gps = callado(_frio());
      final perfil = await conductor(tester, gps);
      await _tocar(tester, 'decir-donde');
      gps.satelites.add(_aqui);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('boton-usar-punto')), findsNothing);
      expect(find.text('El GPS te encontró.'), findsOneWidget);
      expect(perfil.disponible, isTrue);
      expect(perfil.posiciones.first, _aqui.punto);
      expect(perfil.aMano, isEmpty);
    });

    testWidgets('una mala con el mapa abierto espera a lo que diga', (
      tester,
    ) async {
      final gps = callado(_frio());
      final perfil = await conductor(tester, gps);
      await _tocar(tester, 'decir-donde');
      gps.satelites.add(LecturaGps(_aqui.punto, 120));
      await tester.pump(const Duration(seconds: 1));
      expect(perfil.disponible, isFalse);
      await _tocar(tester, 'boton-usar-punto');
      expect(perfil.disponible, isTrue);
      expect(perfil.aMano, hasLength(1));
      expect(perfil.posiciones, isEmpty);
    });

    testWidgets('si el servidor no lo quiere, dice por qué', (tester) async {
      final perfil = await conductor(tester, callado(_frio()));
      perfil.falloAMano = const RegistroFallido('Ese punto está muy lejos.');
      await _tocar(tester, 'decir-donde');
      await _tocar(tester, 'boton-usar-punto');
      expect(find.text('Ese punto está muy lejos.'), findsOneWidget);
      expect(perfil.disponible, isFalse);
    });

    testWidgets('«Cancelar» en los primeros 20 s: no se sigue', (tester) async {
      final gps = _frio()..espera = Completer();
      final perfil = await conductor(tester, gps);
      await _tocar(tester, 'cancelar-busqueda');
      gps.espera!.complete();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('buscando-satelites')), findsNothing);
      expect(gps.satelites.hasListener, isFalse);
      expect(perfil.disponible, isFalse);
    });

    testWidgets('buscando, cabe con la letra al 200 %', (tester) async {
      await conductor(tester, _frio(), escala: 2);
      expect(
        find.byKey(const Key('decir-donde')).hitTestable(),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('espera y se pone disponible solo', (tester) async {
      final gps = _frio();
      final perfil = await conductor(tester, gps);
      expect(find.byKey(const Key('buscando-satelites')), findsOneWidget);
      expect(perfil.disponible, isFalse);
      await tester.pump(const Duration(seconds: 70));
      gps
        ..fallo = null
        ..satelites.add(_aqui);
      await tester.pumpAndSettle();
      expect(perfil.disponible, isTrue);
      expect(perfil.posiciones.first, _aqui.punto);
      expect(gps.satelites.hasListener, isFalse);
    });

    testWidgets('«Cancelar» apaga el GPS', (tester) async {
      final gps = _frio();
      final perfil = await conductor(tester, gps);
      await _tocar(tester, 'cancelar-busqueda');
      expect(find.byKey(const Key('buscando-satelites')), findsNothing);
      expect(find.text(sinPosicion.mensaje), findsNothing);
      expect(gps.satelites.hasListener, isFalse);
      expect(perfil.disponible, isFalse);
    });
  });

  for (final escala in [1.4, 2.0]) {
    testWidgets('cabe con la letra al ${escala * 100} %', (tester) async {
      await cliente(tester, _frio(), escala: escala);
      expect(tester.takeException(), isNull);
      await irAPedir(tester);
      expect(tester.takeException(), isNull);
      expect(_satelites, findsWidgets);
    });
  }
}
