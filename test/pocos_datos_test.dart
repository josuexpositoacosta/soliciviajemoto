import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/features/auth/auth_repositorio.dart';
import 'package:soliciviajemoto/features/inicio/compartir_posicion.dart';
import 'package:soliciviajemoto/features/inicio/resumen_cerca.dart';
import 'package:soliciviajemoto/features/licencia/licencia.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';
import 'package:soliciviajemoto/features/ubicacion/ubicacion.dart';
import 'package:soliciviajemoto/features/uso/uso.dart';

import 'falsos.dart';

LecturaGps lectura(double metros) =>
    LecturaGps(LatLng(22.4 + metros / 111195, -79.96), 10);

void main() {
  group('posición del conductor', () {
    late PerfilFalso perfil;
    late StreamController<LecturaGps> gps;
    late ProviderContainer caja;

    Future<void> conducir(WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({});
      perfil = PerfilFalso()
        ..rol = Rol.conductor
        ..disponible = true;
      gps = StreamController<LecturaGps>.broadcast();
      caja = ProviderContainer(
        overrides: [
          authRepositorioProvider.overrideWithValue(
            AuthFalso(conSesion: AuthFalso.yunior),
          ),
          perfilRepositorioProvider.overrideWithValue(perfil),
          gpsProvider.overrideWithValue(GpsFalso()..flujo = gps),
          usoProvider.overrideWithValue(UsoFalso()),
          licenciaRepositorioProvider.overrideWithValue(LicenciaFalsa()),
          relojProvider.overrideWithValue(tester.binding.clock.now),
          arranqueProvider.overrideWithValue(() async => null),
        ],
      )..listen(compartirPosicionProvider, (_, _) {});
      await tester.pump(const Duration(milliseconds: 10));
      await tester.pump(const Duration(milliseconds: 10));
      await tester.pump(const Duration(milliseconds: 10));
    }

    testWidgets('parado, moviéndose y dentro del minuto', (tester) async {
      await conducir(tester);
      gps.add(lectura(0));
      await tester.pump();
      expect(perfil.posiciones, hasLength(1));

      // 9 min parado: nada. A los 10: «sigo aquí».
      await tester.pump(const Duration(minutes: 9));
      expect(perfil.posiciones, hasLength(1));
      await tester.pump(const Duration(minutes: 1));
      expect(perfil.posiciones, hasLength(2));

      // Se mueve dentro del minuto: espera y manda la más reciente.
      gps
        ..add(lectura(400))
        ..add(lectura(600));
      await tester.pump(const Duration(seconds: 50));
      expect(perfil.posiciones, hasLength(2));
      await tester.pump(const Duration(seconds: 11));
      expect(perfil.posiciones, hasLength(3));
      expect(perfil.posiciones.last, lectura(600).punto);
      caja.dispose();
    });

    testWidgets('sin red reintenta espaciado y al volver manda una', (
      tester,
    ) async {
      await conducir(tester);
      esconder(tester);
      perfil.sinRedPosicion = true;
      gps.add(lectura(0));
      await tester.pump();
      expect(perfil.intentosPosicion, 1);
      expect(gps.hasListener, isFalse, reason: 'el GPS espera apagado');

      // Al minuto se enciende, y se intenta con la lectura nueva.
      await tester.pump(const Duration(minutes: 1));
      expect(gps.hasListener, isTrue);
      expect(perfil.intentosPosicion, 1);
      gps.add(lectura(500));
      await tester.pump();
      expect(perfil.intentosPosicion, 2);

      // La segunda espera es de 2 min.
      await tester.pump(const Duration(minutes: 1));
      expect(gps.hasListener, isFalse);
      perfil.sinRedPosicion = false;
      await tester.pump(const Duration(minutes: 1));
      gps.add(lectura(2000));
      await tester.pump();
      expect(perfil.posiciones, [lectura(2000).punto]);
      volver(tester);
      caja.dispose();
    });

    testWidgets('al dejar de estar disponible no se manda nada más', (
      tester,
    ) async {
      await conducir(tester);
      gps.add(lectura(0));
      await tester.pump();
      await caja
          .read(perfilProvider.notifier)
          .cambiarDisponible(disponible: false);
      await tester.pump();
      gps.add(lectura(900));
      await tester.pump(const Duration(minutes: 30));
      expect(perfil.intentosPosicion, 1);
      caja.dispose();
    });

    testWidgets('al salir desde Perfil, con el inicio tapado, tampoco', (
      tester,
    ) async {
      movil(tester);
      final perfil = PerfilFalso()
        ..rol = Rol.conductor
        ..disponible = true;
      await arrancar(
        tester,
        AuthFalso(conSesion: AuthFalso.yunior),
        perfil: perfil,
      );
      expect(perfil.intentosPosicion, 1);
      await tester.tap(find.byKey(const Key('destino-2')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('boton-salir')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('boton-salir')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('confirmar-si')));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(minutes: 30));
      expect(perfil.intentosPosicion, 1);
    });
  });

  group('inicio del cliente', () {
    testWidgets('el mapa se carga una vez; la elección queda', (tester) async {
      movil(tester);
      final mapa = ArchivoMapaFalso();
      final auth = AuthFalso(conSesion: AuthFalso.yunior);
      await arrancar(tester, auth, mapa: mapa, mapaInicio: false);
      for (final i in [1, 2, 0]) {
        await tester.tap(find.byKey(Key('destino-$i')));
        await tester.pumpAndSettle();
      }
      expect(find.byKey(const Key('cerca-0')), findsOneWidget);
      expect(mapa.busquedas, 1);

      await cambiarInicio(tester, 'Mapa');
      expect(find.byType(FlutterMap), findsOneWidget);
      expect(mapa.busquedas, 1);

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool('inicio_mapa_abierto'), isTrue);

      await cambiarInicio(tester, 'Lista');
      expect(find.byKey(const Key('cerca-0')), findsOneWidget);
      expect(mapa.busquedas, 1);
      expect(prefs.getBool('inicio_mapa_abierto'), isFalse);
    });

    testWidgets('si dejó el mapa abierto, se abre con él', (tester) async {
      movil(tester);
      await arrancar(
        tester,
        AuthFalso(conSesion: AuthFalso.yunior),
        memoria: {'inicio_mapa_abierto': true},
      );
      expect(find.byType(FlutterMap), findsOneWidget);
    });

    testWidgets('mapa abierto sin GPS: no enseña otro sitio', (tester) async {
      movil(tester);
      final mapa = ArchivoMapaFalso();
      await arrancar(
        tester,
        AuthFalso(conSesion: AuthFalso.yunior),
        mapa: mapa,
        memoria: {'inicio_mapa_abierto': true},
        gps: GpsFalso(
          fallo: const GpsNoDisponible(
            'La ubicación está apagada.',
            ajustes: AjustesGps.ubicacion,
          ),
        ),
      );
      expect(find.text('Tú'), findsNothing);
      expect(find.text('La ubicación está apagada'), findsOneWidget);
    });

    testWidgets('consulta al abrir, al volver y al tocar; nunca sola', (
      tester,
    ) async {
      movil(tester);
      final cercania = CercaniaFalsa();
      final perfil = PerfilFalso();
      await arrancar(
        tester,
        AuthFalso(conSesion: AuthFalso.yunior),
        cercania: cercania,
        perfil: perfil,
        mapaInicio: false,
      );
      expect(cercania.consultas, 1);

      salirYVolver(tester);
      await tester.pumpAndSettle();
      expect(cercania.consultas, 1, reason: 'aún no han pasado 60 s');

      await tester.pump(const Duration(minutes: 10));
      expect(cercania.consultas, 1, reason: 'no consulta sola');
      expect(
        find.textContaining('Actualizado hace 10\u00A0min'),
        findsOneWidget,
      );

      salirYVolver(tester);
      await tester.pumpAndSettle();
      expect(cercania.consultas, 2);

      await cambiarInicio(tester, 'Lista');
      await tester.ensureVisible(find.byKey(const Key('boton-actualizar')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('boton-actualizar')));
      await tester.pumpAndSettle();
      expect(cercania.consultas, 3);
      expect(perfil.posiciones, hasLength(1));
      await cambiarInicio(tester, 'Mapa');

      // Con otra pestaña delante no consulta hasta volver al inicio.
      await tester.tap(find.byKey(const Key('destino-2')));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(minutes: 2));
      salirYVolver(tester);
      await tester.pumpAndSettle();
      expect(cercania.consultas, 3);
      await tester.tap(find.byKey(const Key('destino-0')));
      await tester.pumpAndSettle();
      expect(cercania.consultas, 4);
    });

    testWidgets('al cambiar de ciudad vuelve a consultar', (tester) async {
      movil(tester);
      final cercania = CercaniaFalsa();
      final geo = GeoFalso()
        ..lugar = const Lugar(ciudad: 'Placetas', direccion: 'Calle 1');
      await arrancar(
        tester,
        AuthFalso(conSesion: AuthFalso.yunior),
        cercania: cercania,
        geo: geo,
      );
      await tester.tap(find.byKey(const Key('destino-2')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('boton-cambiar-ubicacion')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('boton-confirmar-ubicacion')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('destino-0')));
      await tester.pumpAndSettle();
      expect(cercania.consultas, 2);
      expect(find.text('2 cerca de ti'), findsOneWidget);
    });

    testWidgets('sin red enseña lo último guardado y cuándo fue', (
      tester,
    ) async {
      movil(tester);
      await arrancar(tester, AuthFalso(conSesion: AuthFalso.yunior));
      final guardado = (await SharedPreferences.getInstance()).getString(
        'copia.cerca',
      )!;
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(minutes: 5));

      await arrancar(
        tester,
        AuthFalso(conSesion: AuthFalso.yunior),
        cercania: CercaniaFalsa()..sinRed = true,
        memoria: {'copia.cerca': guardado},
      );
      expect(find.textContaining('Sin conexión desde'), findsOneWidget);
      expect(
        find.text(
          'Hace 5\u00A0min había 2 conductores libres cerca, el más próximo a '
          '400\u00A0m.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('sin red, la distancia es desde donde está ahora', (
      tester,
    ) async {
      movil(tester);
      await arrancar(tester, AuthFalso(conSesion: AuthFalso.yunior));
      final memoria = await guardado();
      await tester.pumpWidget(const SizedBox());
      // Junto al primero de los guardados.
      await arrancar(
        tester,
        AuthFalso(conSesion: AuthFalso.yunior),
        gps: GpsFalso()..lectura = const LecturaGps(LatLng(22.409, -79.961), 9),
        cercania: CercaniaFalsa()..sinRed = true,
        memoria: memoria,
      );
      expect(
        find.textContaining('el más próximo a menos de 100\u00A0m'),
        findsOneWidget,
      );
    });

    testWidgets('al reabrir solo manda la posición si se movió o pasó un día', (
      tester,
    ) async {
      movil(tester);
      final perfil = PerfilFalso();
      final gps = GpsFalso();
      Future<void> abrir([Map<String, Object> memoria = const {}]) => arrancar(
        tester,
        AuthFalso(conSesion: AuthFalso.yunior),
        perfil: perfil,
        gps: gps,
        memoria: memoria,
      );
      await abrir();
      expect(perfil.posiciones, hasLength(1));

      await tester.pumpWidget(const SizedBox());
      await abrir(await guardado());
      expect(perfil.posiciones, hasLength(1));

      gps.lectura = const LecturaGps(LatLng(22.42, -79.9647), 9);
      await tester.pumpWidget(const SizedBox());
      await abrir(await guardado());
      expect(perfil.posiciones, hasLength(2));

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(hours: 25));
      await abrir(await guardado());
      expect(perfil.posiciones, hasLength(3));
    });

    testWidgets('al salir de la cuenta no queda a quién vio, ni lo de antes', (
      tester,
    ) async {
      movil(tester);
      await arrancar(
        tester,
        AuthFalso(conSesion: AuthFalso.yunior),
        memoria: {'inicio_cercania': '{"de":"una versión anterior"}'},
      );
      expect(await guardado(), isNot(contains('inicio_cercania')));
      expect(await guardado(), contains('copia.cerca'));
      await tester.tap(find.byKey(const Key('destino-2')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('boton-salir')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('boton-salir')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('confirmar-si')));
      await tester.pumpAndSettle();
      expect(await guardado(), isNot(contains('copia.cerca')));
      expect(await guardado(), isNot(contains('copia.posicion')));
    });

    test('textos de distancia y antigüedad', () {
      expect(distanciaTexto(0), 'menos de 100 m');
      expect(distanciaTexto(400), '400 m');
      expect(distanciaTexto(1240), '1,2 km');
      expect(haceTexto(const Duration(seconds: 20)), 'ahora mismo');
      expect(haceTexto(const Duration(minutes: 7)), 'hace 7 min');
      expect(haceTexto(const Duration(hours: 3)), 'hace 3 h');
      expect(haceTexto(const Duration(days: 1)), 'hace 1 día');
    });
  });

  testWidgets('Avatar: iniciales, sin bajar la foto si no se pide', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Avatar(iniciales: 'YP', fotoUrl: 'https://prueba.test/f.png'),
      ),
    );
    expect(find.text('YP'), findsOneWidget);
    expect(find.byType(Image), findsNothing);
  });
}
