import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/features/auth/auth_repositorio.dart';
import 'package:soliciviajemoto/features/inicio/compartir_posicion.dart';
import 'package:soliciviajemoto/features/inicio/servicio_turno.dart';
import 'package:soliciviajemoto/features/inicio/turno.dart';
import 'package:soliciviajemoto/features/licencia/licencia.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';
import 'package:soliciviajemoto/features/ubicacion/ubicacion.dart';
import 'package:soliciviajemoto/features/uso/uso.dart';

import 'falsos.dart';
import 'inicio_test.dart' as inicio;

LecturaGps lectura(double metros) =>
    LecturaGps(LatLng(22.4 + metros / 111195, -79.96), 10);

const _minuto = Duration(minutes: 1);

void main() {
  late AuthFalso auth;
  late PerfilFalso perfil;
  late LicenciaFalsa licencia;
  late GpsFalso gps;
  late StreamController<LecturaGps> flujo;
  late ServicioTurnoFalso servicio;
  late ProviderContainer caja;

  EstadoTurno estado() => caja.read(compartirPosicionProvider);

  /// Deja que se resuelva lo que esté a medias.
  Future<void> asentar(WidgetTester tester) async {
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 10));
    }
  }

  /// Un conductor que ya estaba disponible abre la app.
  Future<void> abrir(
    WidgetTester tester, {
    Map<String, Object> memoria = const {},
  }) async {
    SharedPreferences.setMockInitialValues(memoria);
    auth = AuthFalso(conSesion: AuthFalso.yunior);
    perfil = inicio.conductor()..disponible = true;
    licencia = LicenciaFalsa();
    flujo = StreamController<LecturaGps>.broadcast();
    gps = GpsFalso()..flujo = flujo;
    servicio = ServicioTurnoFalso();
    caja = ProviderContainer(
      overrides: [
        authRepositorioProvider.overrideWithValue(auth),
        perfilRepositorioProvider.overrideWithValue(perfil),
        licenciaRepositorioProvider.overrideWithValue(licencia),
        usoProvider.overrideWithValue(UsoFalso()),
        gpsProvider.overrideWithValue(gps),
        servicioTurnoProvider.overrideWithValue(servicio),
        relojProvider.overrideWithValue(tester.binding.clock.now),
        arranqueProvider.overrideWithValue(() async => null),
      ],
    )..listen(compartirPosicionProvider, (_, _) {});
    await asentar(tester);
  }

  Future<void> leer(WidgetTester tester, double metros) async {
    flujo.add(lectura(metros));
    await asentar(tester);
  }

  testWidgets('disponible: servicio en marcha, y alarma para el «sigo aquí»', (
    tester,
  ) async {
    await abrir(tester);
    expect(servicio.enMarcha, isTrue);
    expect(servicio.aviso, AvisoTurno.disponible);
    expect(gps.cada, _minuto);
    await leer(tester, 0);
    expect(perfil.posiciones, hasLength(1));
    expect(servicio.alarma, const Duration(minutes: 10));
    // Parado, las lecturas no mandan nada.
    for (var i = 0; i < 5; i++) {
      await tester.pump(_minuto);
      await leer(tester, 0);
    }
    expect(perfil.intentosPosicion, 1);
    expect(servicio.empezados, 1);
    caja.dispose();
  });

  Map<String, Object> sitio(String parte, DateTime en) => {
    'copia.$parte':
        '{"usuario":"u1","datos":{"punto":[22.4,-79.96],"en":${en.millisecondsSinceEpoch}}}',
  };

  testWidgets('el punto a mano vuelve tras un corte, sin lecturas del GPS', (
    tester,
  ) async {
    await abrir(tester);
    final turno = caja.read(compartirPosicionProvider.notifier);
    await turno.ponerAMano(lectura(0).punto);
    await asentar(tester);
    expect(estado().aMano, isTrue);
    expect(perfil.aMano, hasLength(1));
    esconder(tester);
    servicio.suceder(SucesoTurno.sinRed);
    await asentar(tester);
    await tester.pump(const Duration(minutes: 5));
    servicio.suceder(SucesoTurno.hayRed);
    await asentar(tester);
    // Repetirlo es como cualquier «sigo aquí».
    expect(perfil.posiciones, [lectura(0).punto]);
    expect(perfil.aMano, hasLength(1));
    // Una lectura mala no lo toca; una buena, sí.
    flujo.add(LecturaGps(lectura(100).punto, 90));
    await asentar(tester);
    expect(estado().aMano, isTrue);
    await leer(tester, 100);
    expect(estado().aMano, isFalse);
    volver(tester);
    caja.dispose();
  });

  testWidgets('al reabrir la app sigue en el punto que puso', (tester) async {
    await abrir(tester, memoria: sitio('aMano', tester.binding.clock.now()));
    expect(estado().aMano, isTrue);
    expect(perfil.aMano, [lectura(0).punto]);
    caja.dispose();
  });

  testWidgets('a las 3 h sin respuesta deja de estar disponible y se le dice', (
    tester,
  ) async {
    await abrir(tester);
    await caja
        .read(compartirPosicionProvider.notifier)
        .ponerAMano(lectura(0).punto);
    esconder(tester);
    await tester.pump(const Duration(hours: 3));
    await asentar(tester);
    expect(servicio.aviso, AvisoTurno.sigues);
    await tester.pump(const Duration(minutes: 11));
    await asentar(tester);
    expect(perfil.disponible, isFalse);
    expect(servicio.despedidas, 1);
    expect(estado().dejado, isTrue);
    volver(tester);
    caja.dispose();
  });

  testWidgets('20 min sin GPS: pregunta y «Sigo aquí» manda su último sitio', (
    tester,
  ) async {
    await abrir(
      tester,
      memoria: sitio('ultimaLectura', tester.binding.clock.now()),
    );
    await tester.pump(const Duration(minutes: 21));
    await asentar(tester);
    expect(servicio.aviso, AvisoTurno.sinGps);
    servicio.suceder(SucesoTurno.seguir);
    await asentar(tester);
    expect(perfil.aMano, [lectura(0).punto]);
    expect(estado().aMano, isTrue);
    expect(servicio.aviso, AvisoTurno.disponible);
    caja.dispose();
  });

  testWidgets('sin red y a la vista: se ve dónde está, sin enviar', (
    tester,
  ) async {
    await abrir(tester);
    await leer(tester, 0);
    servicio.suceder(SucesoTurno.sinRed);
    await asentar(tester);
    await tester.pump(const Duration(minutes: 5));
    await leer(tester, 2000);
    expect(estado().lectura!.punto, lectura(2000).punto);
    expect(estado().aviso, AvisoTurno.sinConexion);
    expect(perfil.intentosPosicion, 1);
    esconder(tester);
    await asentar(tester);
    expect(flujo.hasListener, isFalse);
    volver(tester);
    await asentar(tester);
    expect(flujo.hasListener, isTrue);
    caja.dispose();
  });

  for (final (como, poner) in [
    (
      'yendo a recoger',
      (DateTime t) => caja.read(recogidasProvider.notifier).poner([t]),
    ),
    (
      'con el cliente a bordo',
      (DateTime t) => caja.read(clienteABordoProvider.notifier).poner(t),
    ),
  ]) {
    testWidgets('en segundo plano sin red, $como: el GPS sigue', (
      tester,
    ) async {
      await abrir(tester);
      poner(tester.binding.clock.now());
      await asentar(tester);
      await leer(tester, 0);
      esconder(tester);
      await asentar(tester);
      servicio.suceder(SucesoTurno.sinRed);
      await asentar(tester);
      await tester.pump(const Duration(minutes: 5));
      await leer(tester, 2000);
      expect(estado().lectura!.punto, lectura(2000).punto);
      expect(perfil.intentosPosicion, 1);

      servicio.suceder(SucesoTurno.hayRed);
      await asentar(tester);
      expect(perfil.posiciones, [lectura(0).punto, lectura(2000).punto]);
      volver(tester);
      await asentar(tester);
      caja.dispose();
    });
  }

  testWidgets('escondida y sin red no lee ni envía; al volver, uno', (
    tester,
  ) async {
    await abrir(tester);
    await leer(tester, 0);
    esconder(tester);
    await asentar(tester);
    servicio.suceder(SucesoTurno.sinRed);
    await asentar(tester);
    expect(flujo.hasListener, isFalse);
    expect(servicio.enMarcha, isTrue, reason: 'el servicio sigue en pie');
    expect(servicio.aviso, AvisoTurno.sinConexion);
    await tester.pump(const Duration(hours: 3));
    expect(perfil.intentosPosicion, 1);
    expect(flujo.hasListener, isFalse);

    servicio.suceder(SucesoTurno.hayRed);
    await asentar(tester);
    expect(flujo.hasListener, isTrue);
    expect(perfil.intentosPosicion, 1);
    await leer(tester, 700);
    await leer(tester, 710);
    expect(perfil.posiciones, [lectura(0).punto, lectura(700).punto]);
    expect(servicio.aviso, AvisoTurno.disponible);
    volver(tester);
    await asentar(tester);
    caja.dispose();
  });

  testWidgets(
    'datos sin internet: espera apagado hasta que Android lo valida',
    (tester) async {
      await abrir(tester);
      esconder(tester);
      await asentar(tester);
      perfil.sinRedPosicion = true;
      await leer(tester, 0);
      expect(flujo.hasListener, isFalse);
      expect(servicio.aviso, AvisoTurno.sinConexion);
      expect(servicio.alarma, lessThanOrEqualTo(_minuto));

      perfil.sinRedPosicion = false;
      servicio.suceder(SucesoTurno.hayRed);
      await asentar(tester);
      await leer(tester, 50);
      expect(perfil.posiciones, [lectura(50).punto]);
      volver(tester);
      await asentar(tester);
      caja.dispose();
    },
  );

  testWidgets('«Dejar de estar disponible» en la notificación', (tester) async {
    await abrir(tester);
    await leer(tester, 0);
    servicio.suceder(SucesoTurno.dejar);
    await asentar(tester);
    expect(perfil.disponible, isFalse);
    expect(servicio.enMarcha, isFalse);
    expect(flujo.hasListener, isFalse);
    await tester.pump(const Duration(hours: 1));
    expect(perfil.intentosPosicion, 1);
    caja.dispose();
  });

  testWidgets('dejarlo sin red: aquí al momento, en el servidor después', (
    tester,
  ) async {
    await abrir(tester);
    await leer(tester, 0);
    perfil.sinRedDisponible = true;
    servicio.suceder(SucesoTurno.dejar);
    await asentar(tester);
    expect(caja.read(perfilProvider).value?.disponible, isFalse);
    expect(servicio.enMarcha, isFalse);
    expect(perfil.disponible, isTrue);

    perfil.sinRedDisponible = false;
    await tester.pump(_minuto);
    await asentar(tester);
    expect(perfil.disponible, isFalse);
    expect(servicio.empezados, 1, reason: 'no vuelve a empezar solo');
    caja.dispose();
  });

  testWidgets('si se cerró la app antes de avisar al servidor, se cumple', (
    tester,
  ) async {
    await abrir(tester, memoria: {'marca.apagadoPendiente': 'u1'});
    expect(perfil.disponible, isFalse);
    expect(servicio.empezados, 0);
    caja.dispose();
  });

  testWidgets('al cerrar la sesión se para todo', (tester) async {
    await abrir(tester);
    await leer(tester, 0);
    await auth.salir();
    await asentar(tester);
    expect(servicio.enMarcha, isFalse);
    expect(flujo.hasListener, isFalse);
    await tester.pump(const Duration(hours: 1));
    expect(perfil.intentosPosicion, 1);
    caja.dispose();
  });

  testWidgets('si la licencia deja de valer, también', (tester) async {
    await abrir(tester);
    await leer(tester, 0);
    licencia.licencia = const Licencia(
      estado: EstadoLicencia.desactivada,
      tipo: TipoLicencia.prueba,
      dias: 0,
    );
    await caja.read(licenciaProvider.notifier).volverAComprobar();
    await asentar(tester);
    expect(servicio.enMarcha, isFalse);
    expect(flujo.hasListener, isFalse);
    caja.dispose();
  });

  testWidgets('a las 12 h pregunta; sin respuesta deja de estar disponible', (
    tester,
  ) async {
    await abrir(tester);
    await leer(tester, 0);
    await tester.pump(const Duration(hours: 12, minutes: 1));
    expect(servicio.aviso, AvisoTurno.preguntando);
    servicio.suceder(SucesoTurno.seguir);
    await asentar(tester);
    expect(servicio.aviso, AvisoTurno.disponible);

    await tester.pump(const Duration(hours: 12, minutes: 1));
    expect(servicio.aviso, AvisoTurno.preguntando);
    expect(perfil.disponible, isTrue);
    await tester.pump(const Duration(minutes: 16));
    await asentar(tester);
    expect(perfil.disponible, isFalse);
    expect(servicio.enMarcha, isFalse);
    caja.dispose();
  });

  testWidgets('no empieza el servicio con la app tapada; al volver, sí', (
    tester,
  ) async {
    [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ].forEach(tester.binding.handleAppLifecycleStateChanged);
    await abrir(tester);
    expect(servicio.empezados, 0);
    [
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ].forEach(tester.binding.handleAppLifecycleStateChanged);
    await asentar(tester);
    expect(servicio.enMarcha, isTrue);
    caja.dispose();
  });

  testWidgets('al quitarla de recientes vuelve a encender el GPS', (
    tester,
  ) async {
    await abrir(tester);
    expect(gps.aperturas, 1);
    [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.detached,
    ].forEach(tester.binding.handleAppLifecycleStateChanged);
    await asentar(tester);
    expect(gps.aperturas, 2);
    await leer(tester, 0);
    expect(perfil.posiciones, hasLength(1));
    expect(servicio.enMarcha, isTrue);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    caja.dispose();
  });

  testWidgets('sin permiso de ubicación: «sigo aquí» y vuelve a probar', (
    tester,
  ) async {
    await abrir(tester);
    await leer(tester, 0);
    flujo.addError(
      const GpsNoDisponible('apagada', ajustes: AjustesGps.ubicacion),
    );
    await asentar(tester);
    expect(gps.aperturas, 1);
    await tester.pump(const Duration(minutes: 5));
    await asentar(tester);
    expect(gps.aperturas, 2);
    await tester.pump(const Duration(minutes: 5));
    expect(perfil.posiciones, [lectura(0).punto, lectura(0).punto]);
    caja.dispose();
  });

  testWidgets('S-F13 · al encender la ubicación prueba ya, también escondida', (
    tester,
  ) async {
    await abrir(tester);
    await leer(tester, 0);
    expect(gps.encendidos.hasListener, isFalse);
    flujo.addError(
      const GpsNoDisponible('apagada', ajustes: AjustesGps.ubicacion),
    );
    await asentar(tester);
    esconder(tester);
    gps.encendidos.add(null);
    await asentar(tester);
    expect(gps.aperturas, 2);
    await leer(tester, 0);
    expect(estado().sinGps, isNull);
    expect(gps.encendidos.hasListener, isFalse);
    volver(tester);
    await asentar(tester);
    caja.dispose();
  });

  testWidgets('yendo a recoger, lee cada 30 s', (tester) async {
    await abrir(tester);
    caja.read(recogidasProvider.notifier).poner([tester.binding.clock.now()]);
    await asentar(tester);
    expect(gps.cada, const Duration(seconds: 30));
    // Pasada la hora vuelve solo al ritmo normal.
    await leer(tester, 0);
    await tester.pump(const Duration(hours: 1));
    expect(gps.cada, _minuto);
    caja.dispose();
  });

  testWidgets('si el teléfono cerró la app a mitad, se sabe al abrirla', (
    tester,
  ) async {
    await abrir(tester);
    expect(estado().cortado, isFalse);
    final memoria = await guardado();
    caja.dispose();
    await abrir(tester, memoria: memoria);
    expect(estado().cortado, isTrue);
    caja.dispose();
  });

  group('P10', () {
    Future<void> tocar(WidgetTester tester, String clave) async {
      await tester.ensureVisible(find.byKey(Key(clave)));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(Key(clave)));
      await tester.pumpAndSettle();
    }

    Future<void> conductor(
      WidgetTester tester, {
      bool disponible = false,
      Map<String, Object> memoria = const {},
    }) {
      movil(tester, alto: 1400);
      perfil = inicio.conductor()..disponible = disponible;
      return arrancar(
        tester,
        AuthFalso(conSesion: AuthFalso.yunior),
        perfil: perfil,
        servicio: servicio,
        gps: gps,
        memoria: memoria,
      );
    }

    setUp(() {
      servicio = ServicioTurnoFalso();
      gps = GpsFalso();
    });

    testWidgets('notificaciones: explica antes, y si las niega sigue igual', (
      tester,
    ) async {
      servicio.conNotificaciones = false;
      await conductor(tester);
      await tocar(tester, 'interruptor-disponible');
      expect(find.text('Un aviso mientras estés disponible'), findsOneWidget);
      expect(servicio.permisosPedidos, 0);
      await tocar(tester, 'confirmar-si');
      expect(servicio.permisosPedidos, 1);
      expect(perfil.disponible, isTrue);
      expect(servicio.enMarcha, isTrue);

      // No vuelve a preguntar.
      await tocar(tester, 'interruptor-disponible');
      expect(perfil.disponible, isFalse);
      await tocar(tester, 'interruptor-disponible');
      expect(perfil.disponible, isTrue);
      expect(servicio.permisosPedidos, 1);
    });

    testWidgets('«Seguir sin el aviso» no pide nada a Android', (tester) async {
      servicio.conNotificaciones = false;
      await conductor(tester);
      await tocar(tester, 'interruptor-disponible');
      await tocar(tester, 'confirmar-no');
      expect(servicio.permisosPedidos, 0);
      expect(perfil.disponible, isTrue);
    });

    testWidgets('sin permiso de ubicación no se activa', (tester) async {
      gps.fallo = const GpsNoDisponible(
        'Sin permiso de ubicación.',
        ajustes: AjustesGps.app,
      );
      await conductor(tester);
      await tocar(tester, 'interruptor-disponible');
      expect(find.text('Sin permiso de ubicación.'), findsOneWidget);
      expect(perfil.disponible, isFalse);
      expect(servicio.empezados, 0);
    });

    testWidgets('dice que no hay conexión y deja apagarlo sin red', (
      tester,
    ) async {
      await conductor(tester, disponible: true);
      servicio.suceder(SucesoTurno.sinRed);
      await tester.pumpAndSettle();
      expect(find.text('Sin conexión: pueden dejar de verte'), findsOneWidget);
      perfil.sinRedDisponible = true;
      await tocar(tester, 'interruptor-disponible');
      expect(find.text('Ahora no te ven'), findsOneWidget);
      expect(servicio.enMarcha, isFalse);
    });

    testWidgets('«¿Sigues trabajando?» se contesta también en la app', (
      tester,
    ) async {
      await conductor(tester, disponible: true);
      await tester.pump(const Duration(hours: 12, minutes: 1));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('aviso-sigues')), findsOneWidget);
      await tester.ensureVisible(find.text('Sigo trabajando'));
      await tester.tap(find.text('Sigo trabajando'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('aviso-sigues')), findsNothing);
      await tester.pump(const Duration(minutes: 20));
      expect(perfil.disponible, isTrue);
    });

    testWidgets('avisa si el teléfono cerró la app y lleva a los ajustes', (
      tester,
    ) async {
      await conductor(
        tester,
        disponible: true,
        memoria: {'marca.turnoAbierto': 'u1'},
      );
      expect(find.byKey(const Key('aviso-cortado')), findsOneWidget);
      await tester.tap(find.text('Abrir ajustes'));
      await tester.pumpAndSettle();
      expect(gps.ajustesAbiertos, [AjustesGps.app]);
      expect(find.byKey(const Key('aviso-cortado')), findsNothing);
    });
  });
}
