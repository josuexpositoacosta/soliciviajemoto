import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/core/fallos.dart';
import 'package:soliciviajemoto/core/mapa/mapa_cuba.dart';
import 'package:soliciviajemoto/core/red/espera_red.dart';
import 'package:soliciviajemoto/core/ui/viaje.dart';
import 'package:soliciviajemoto/features/cerca/cerca.dart';
import 'package:soliciviajemoto/features/inicio/cercania.dart';
import 'package:soliciviajemoto/features/inicio/resumen_cerca.dart';
import 'package:soliciviajemoto/features/ubicacion/ubicacion.dart';

import 'conductores_falso.dart';
import 'conductores_mapa_test.dart' show clave, mapa, titulo, tres;
import 'falsos.dart';
import 'mapa_vivo_test.dart' show centro;
import 'mis_conductores_test.dart' show quitar;
import 'pedir_test.dart' show tocar;

/// Segunda vuelta de fallos vistos en el Redmi (docs/08-tareas.md, F15–F20).
const inicio = LatLng(22.4067, -79.9647);

/// A unos 700 m.
const salto = LatLng(22.4130, -79.9647);

AuthFalso sesion() => AuthFalso(conSesion: AuthFalso.yunior);

void main() {
  group('F15 · posición imprecisa', () {
    void estoyEn(WidgetTester tester, LatLng p) {
      expect(centro(tester).latitude, closeTo(p.latitude, 1e-6));
      expect(centro(tester).longitude, closeTo(p.longitude, 1e-6));
    }

    testWidgets('una lectura mala no quita la buena y reciente', (
      tester,
    ) async {
      movil(tester);
      final gps = GpsFalso();
      final cercania = tres();
      await arrancar(
        tester,
        sesion(),
        gps: gps,
        cercania: cercania,
        mapaInicio: false,
      );
      gps.lectura = const LecturaGps(salto, 500);
      await tocar(tester, 'boton-actualizar');
      expect(cercania.consultas, 2);
      expect(cercania.ultimoPunto, inicio);
      await cambiarInicio(tester, 'Mapa');
      estoyEn(tester, inicio);
      expect(clave('circulo-precision'), findsNothing);

      // Pasado un rato ya no se sabe si sigue allí: vale la mala, y se avisa.
      await cambiarInicio(tester, 'Lista');
      await tester.pump(const Duration(minutes: 12));
      await tocar(tester, 'boton-actualizar');
      expect(cercania.ultimoPunto, salto);
      expect(clave('aviso-gps'), findsOneWidget);
      await cambiarInicio(tester, 'Mapa');
      expect(clave('circulo-precision'), findsOneWidget);
    });

    testWidgets('si es la única se avisa, el círculo mide lo que falla y '
        '«Centrar» busca otra', (tester) async {
      movil(tester);
      final gps = GpsFalso()..lectura = const LecturaGps(salto, 500);
      final perfil = PerfilFalso();
      final cercania = tres();
      await arrancar(
        tester,
        sesion(),
        gps: gps,
        perfil: perfil,
        cercania: cercania,
        mapaInicio: true,
      );
      final circulo = clave('circulo-precision');
      double diametro() => tester.getSize(circulo).width;
      // Al abrir ya cabe entero, con sitio para el conductor más próximo.
      expect(diametro(), lessThanOrEqualTo(282));
      expect(
        find.descendant(
          of: clave('pildora-gps'),
          matching: find.text('Punto impreciso · corregir'),
        ),
        findsOneWidget,
      );
      expect(
        find.text(
          'Tu ubicación puede fallar unos 500 m: explica bien cómo te encuentra.',
          skipOffstage: false,
        ),
        findsOneWidget,
      );
      expect(perfil.posiciones, isEmpty, reason: 'no se manda una mala');

      await tester.tap(clave('centrar-mapa'));
      await tester.pumpAndSettle();
      expect(diametro(), closeTo(280, 2), reason: 'cabe entero');
      final consultas = cercania.consultas;
      gps.lectura = const LecturaGps(inicio, 8);
      await tester.tap(clave('centrar-mapa'));
      await tester.pumpAndSettle();
      estoyEn(tester, inicio);
      expect(circulo, findsNothing);
      expect(clave('pildora-gps'), findsNothing);
      expect(clave('aviso-gps'), findsNothing);
      expect(cercania.consultas, consultas, reason: 'no gasta datos');
    });

    testWidgets('una mala no olvida el punto corregido a mano', (tester) async {
      movil(tester);
      final cercania = tres();
      await arrancar(
        tester,
        sesion(),
        gps: GpsFalso()..lectura = const LecturaGps(salto, 500),
        cercania: cercania,
        memoria: {
          'ubicacion_corregida': '{"usuario":"u1","punto":[22.4060,-79.9640],"gps":[22.4067,-79.9647]}',
        },
      );
      expect(cercania.ultimoPunto, const LatLng(22.4060, -79.9640));
      expect(await guardado(), contains('ubicacion_corregida'));
      expect(clave('aviso-gps'), findsNothing);
    });
  });

  group('F16 · al volver la red se quita «Sin conexión»', () {
    test('cada aviso da tres intentos, separados', () async {
      final aviso = AvisoRedFalso();
      var ahora = DateTime(2026);
      var intentos = 0;
      final espera = EsperaRed(
        vuelve: () => aviso.vuelve,
        ahora: () => ahora,
        intentar: () => intentos++,
      )..falto();
      await Future<void>.delayed(Duration.zero);
      expect(intentos, 0, reason: 'sin aviso no se insiste');
      aviso.avisar();
      for (var i = 0; i < 5; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
        ahora = ahora.add(EsperaRed.entreIntentos);
        espera.falto();
      }
      await Future<void>.delayed(const Duration(milliseconds: 5));
      expect(intentos, EsperaRed.intentos);
      espera.dejar();
      expect(aviso.escuchando, isFalse);
    });

    testWidgets('en el inicio, aunque el primer intento falle', (tester) async {
      movil(tester);
      final red = AvisoRedFalso();
      final cercania = tres()..sinRed = true;
      await arrancar(tester, sesion(), cercania: cercania, red: red);
      expect(titulo(tester), startsWith('Sin conexión desde'));
      // Android avisa antes de que la red sirva, y ya no dirá nada más.
      red.avisar();
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(cercania.consultas, 2);
      expect(titulo(tester), startsWith('Sin conexión desde'));
      cercania.sinRed = false;
      await tester.pump(const Duration(seconds: 20));
      await tester.pumpAndSettle();
      expect(cercania.consultas, 3);
      expect(titulo(tester), '3 conductores libres cerca');
      expect(red.escuchando, isFalse);
    });

    testWidgets('en «Mis conductores», también lo de «No se pudo quitar»', (
      tester,
    ) async {
      movil(tester);
      final red = AvisoRedFalso();
      final conductores = ConductoresFalso()..lista = [yunior, dayana];
      await arrancar(tester, sesion(), conductores: conductores, red: red);
      await tocar(tester, 'destino-1');
      expect(red.escuchando, isFalse);

      conductores.sinConexion = true;
      await quitar(tester, 'g1');
      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();
      expect(clave('fallo-quitar'), findsOneWidget);
      expect(red.escuchando, isTrue);
      red.avisar();
      await tester.pump();
      await tester.pumpAndSettle();
      expect(clave('fallo-mis-conductores'), findsOneWidget);

      conductores.sinConexion = false;
      await tester.pump(const Duration(seconds: 21));
      await tester.pumpAndSettle();
      expect(clave('fallo-mis-conductores'), findsNothing);
      expect(clave('fallo-quitar'), findsNothing);
      expect(clave('conductor-g1'), findsOneWidget);
      expect(red.escuchando, isFalse);
    });

    testWidgets('en otra pestaña no se espera a nada', (tester) async {
      movil(tester);
      final red = AvisoRedFalso();
      await arrancar(
        tester,
        sesion(),
        conductores: ConductoresFalso()..sinConexion = true,
        red: red,
      );
      await tocar(tester, 'destino-1');
      expect(red.escuchando, isTrue);
      await tocar(tester, 'destino-2');
      expect(red.escuchando, isFalse);
    });
  });

  testWidgets('F17 · «Salir» pregunta y dice qué se borra', (tester) async {
    movil(tester);
    await arrancar(tester, sesion());
    await tocar(tester, 'destino-2');
    await tocar(tester, 'boton-salir');
    expect(
      find.textContaining('Tu casa, tu trabajo y tus destinos solo están'),
      findsOneWidget,
    );
    await tocar(tester, 'confirmar-no');
    expect(clave('boton-salir'), findsOneWidget);
    await tocar(tester, 'boton-salir');
    await tocar(tester, 'confirmar-si');
    expect(find.text('Continuar con Google'), findsOneWidget);
  });

  test('F18 · si la consulta falló, nada es de «ahora mismo»', () {
    final ahora = DateTime(2026, 12, 22, 18);
    final vista = CercaniaVista(
      transportes: CercaniaFalsa().transportes,
      hora: ahora.subtract(const Duration(seconds: 20)),
      ciudad: 'Santa Clara',
    );
    final nadie = CercaniaVista(
      transportes: const <TransporteEnMapa>[],
      hora: vista.hora,
      ciudad: vista.ciudad,
    );
    for (final fallo in Fallo.values) {
      final (titulo, detalle) = textosCerca(vista, ahora: ahora, fallo: fallo);
      final (_, ocultos) = textosCerca(
        nadie,
        ahora: ahora,
        fallo: fallo,
        ocultos: 2,
      );
      final linea = lineaCerca(vista, ahora: ahora, fallo: fallo);
      expect(
        '$titulo $detalle $ocultos $linea',
        isNot(contains('ahora mismo')),
      );
      expect(detalle, startsWith('Hace un momento había 2 conductores'));
      expect(ocultos, contains('Visto hace un momento'));
    }
  });

  group('F19 · con la letra de verdad', () {
    // La de relleno es el doble de ancha y parte el título.
    setUpAll(letraReal);

    testWidgets('F19 · al pasar a «Lista» se ve la lista', (tester) async {
      movil(tester, alto: 640);
      await arrancar(tester, sesion(), cercania: tres(), mapaInicio: true);
      await cambiarInicio(tester, 'Lista');
      expect(clave('cerca-0').hitTestable(), findsOneWidget);
      // Y se puede volver al mapa sin buscarlo.
      expect(opcionInicio('Mapa').hitTestable(), findsOneWidget);
    });
  });

  group('F20 · en horizontal nada se pisa', () {
    for (final alto in [360.0, 330.0]) {
      testWidgets('esconder el panel y la píldora, ${alto.round()} de alto', (
        tester,
      ) async {
        tester.view
          ..physicalSize = Size(780, alto)
          ..devicePixelRatio = 1
          ..padding = const FakeViewPadding(top: 24);
        addTearDown(tester.view.reset);
        await arrancar(tester, sesion(), cercania: tres(), mapaInicio: true);
        await tester.tap(clave('cerrar-pista'));
        await tester.pumpAndSettle();
        final boton = tester.getRect(clave('esconder-hoja'));
        for (final c in ['pildora-cerca', 'centrar-mapa']) {
          expect(boton.overlaps(tester.getRect(clave(c))), isFalse, reason: c);
        }
      });
    }

    testWidgets('la atribución se aparta de «Tú» y sigue a la vista', (
      tester,
    ) async {
      horizontal(tester, ancho: 780);
      await arrancar(tester, sesion(), cercania: tres(), mapaInicio: true);
      final tu = find.descendant(of: mapa, matching: find.text('Tú'));
      final atribucion = find.byType(AtribucionOsm);
      final antes = tester.getRect(atribucion);
      // Con un pin puesto, el mapa se mueve hasta que el rótulo cae donde estaba la atribución.
      await tester.tapAt(
        tester.getCenter(find.byType(MarcadorYo)) + const Offset(100, -10),
      );
      // El mapa espera por si es un doble toque.
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();
      expect(clave('pin-punto'), findsOneWidget);
      final falta =
          Offset(antes.left + 40, antes.center.dy) - tester.getCenter(tu);
      final control = tester.widget<FlutterMap>(mapa).mapController!;
      final camara = control.camera;
      control.move(
        camara.screenOffsetToLatLng(
          camara.nonRotatedSize.center(Offset.zero) - falta,
        ),
        camara.zoom,
      );
      await tester.pumpAndSettle();
      expect(tester.getRect(tu).overlaps(antes), isTrue);
      expect(tester.getRect(tu).overlaps(tester.getRect(atribucion)), isFalse);
      expect(atribucion.hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
