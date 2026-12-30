import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/core/fallos.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/viaje.dart';
import 'package:soliciviajemoto/features/inicio/cercania.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';
import 'package:soliciviajemoto/features/ubicacion/ubicacion.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

import 'falsos.dart';
import 'pedidos_falso.dart';
import 'pedir_test.dart' show escribirDestino;

/// Fallos vistos en el Redmi (docs/08-tareas.md, F4–F14).
PerfilFalso conductor() => PerfilFalso()
  ..rol = Rol.conductor
  ..telefono = '+53 5 123 4567'
  ..telefonoVisible = true
  ..vehiculo = const Vehiculo(
    tipo: TipoTransporte.auto,
    marca: 'Lada 2107',
    chapa: 'P123456',
    color: 'Rojo',
    plazas: 4,
  );

AuthFalso sesion() => AuthFalso(conSesion: AuthFalso.yunior);

const apagada = GpsNoDisponible(
  'La ubicación del teléfono está apagada.',
  ajustes: AjustesGps.ubicacion,
);

Future<void> tocar(WidgetTester tester, String clave) async {
  final f = find.byKey(Key(clave));
  // Las listas solo construyen lo que está cerca de verse: se baja como lo haría el usuario.
  if (f.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      f,
      60,
      scrollable: find.byType(Scrollable).first,
    );
  }
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

/// Abre P04 desde el perfil, arrastra el mapa y confirma. Devuelve el punto guardado.
Future<LatLng> corregir(WidgetTester tester, PerfilFalso perfil) async {
  await tocar(tester, 'destino-2');
  await tocar(tester, 'boton-cambiar-ubicacion');
  await tester.drag(find.byType(FlutterMap), const Offset(80, 60));
  await tester.pump(const Duration(seconds: 1));
  await tester.pumpAndSettle();
  await tocar(tester, 'boton-confirmar-ubicacion');
  await tocar(tester, 'destino-0');
  return perfil.punto!;
}

void main() {
  group('F4 · en horizontal nada se desborda', () {
    for (final (ancho, escala) in [(640.0, 1.0), (780.0, 1.4), (640.0, 2.0)]) {
      final caso = '${ancho.round()} × 360, letra ${(escala * 100).round()} %';
      testWidgets('cliente y perfil, $caso', (tester) async {
        horizontal(tester, ancho: ancho);
        await arrancar(tester, sesion(), escalaTexto: escala);
        expect(tester.takeException(), isNull);
        await cambiarInicio(tester, 'Lista');
        expect(tester.takeException(), isNull);
        await cambiarInicio(tester, 'Mapa');
        expect(find.byType(FlutterMap), findsOneWidget);
        expect(tester.takeException(), isNull);
        await irAPedir(tester);
        expect(tester.takeException(), isNull);
        await tocar(tester, 'boton-volver');
        await tocar(tester, 'destino-2');
        expect(tester.takeException(), isNull);
        await tocar(tester, 'boton-cambiar-ubicacion');
        expect(tester.takeException(), isNull);
        expect(find.byType(FlutterMap), findsOneWidget);
        expect(tester.takeException(), isNull);
      });

      testWidgets('conductor, $caso', (tester) async {
        horizontal(tester, ancho: ancho);
        await arrancar(
          tester,
          sesion(),
          perfil: conductor(),
          escalaTexto: escala,
        );
        expect(tester.takeException(), isNull);
        await tocar(tester, 'destino-2');
        await tocar(tester, 'boton-datos-conductor');
        expect(tester.takeException(), isNull);
        await tocar(tester, 'boton-guardar-transporte');
        expect(tester.takeException(), isNull);
      });

      testWidgets('alta, $caso', (tester) async {
        horizontal(tester, ancho: ancho);
        await arrancar(
          tester,
          sesion(),
          perfil: PerfilFalso(registroCompleto: false),
          escalaTexto: escala,
        );
        expect(tester.takeException(), isNull);
        await tocar(tester, 'opcion-conductor');
        await tocar(tester, 'boton-guardar-transporte');
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('con el mapa al girar, la hoja pasa al lado', (tester) async {
      movil(tester);
      await arrancar(tester, sesion(), memoria: {'inicio_mapa_abierto': true});
      expect(tester.getTopLeft(find.byType(Hoja)).dy, greaterThan(200));
      tester.view.physicalSize = const Size(780, 360);
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(find.byType(Hoja)).dy, lessThan(48));
      expect(tester.getTopLeft(find.byType(Hoja)).dx, greaterThan(300));
      expect(tester.takeException(), isNull);
    });
  });

  for (final alto in [780.0, 1100.0]) {
    testWidgets('la hoja llega hasta la barra, sin franja, en 360 × $alto', (
      tester,
    ) async {
      movil(tester, alto: alto);
      await arrancar(tester, sesion(), memoria: {'inicio_mapa_abierto': true});
      final barra = tester.getTopLeft(find.byKey(const Key('destino-0'))).dy;
      final hueco = find.ancestor(
        of: find.byType(Hoja),
        matching: find.byType(SingleChildScrollView),
      );
      expect(tester.getBottomLeft(hueco).dy, closeTo(barra, 1.5));
    });
  }

  group('F5 · el punto corregido a mano manda sobre el GPS', () {
    testWidgets('al reabrir y hasta alejarse 300 m', (tester) async {
      movil(tester);
      final perfil = PerfilFalso();
      final gps = GpsFalso();
      final cercania = CercaniaFalsa();
      await arrancar(
        tester,
        sesion(),
        perfil: perfil,
        gps: gps,
        cercania: cercania,
      );
      final enviadas = perfil.posiciones.length;
      final punto = await corregir(tester, perfil);
      expect(punto, isNot(gps.lectura.punto));
      expect(cercania.ultimoPunto, punto, reason: 'consulta desde el nuevo');

      // Cerrar y abrir, con el GPS 200 m más allá: sigue el corregido y no se pisa en el servidor.
      final memoria = await guardado();
      final cerca = LatLng(gps.lectura.punto.latitude + 0.0018, -79.9647);
      gps.lectura = LecturaGps(cerca, 10);
      await tester.pumpWidget(const SizedBox());
      await arrancar(
        tester,
        sesion(),
        perfil: perfil,
        gps: gps,
        cercania: cercania,
        memoria: memoria,
      );
      expect(cercania.ultimoPunto, punto);
      expect(perfil.posiciones, hasLength(enviadas));

      // P04 también parte de él, y deja volver al GPS.
      await tocar(tester, 'destino-2');
      await tocar(tester, 'boton-cambiar-ubicacion');
      expect(find.text('Punto elegido en el mapa'), findsOneWidget);
      await tester.tap(find.byKey(const Key('boton-mi-ubicacion')));
      await tester.pumpAndSettle();
      expect(find.text('Ubicación activa · precisión 10 m'), findsOneWidget);

      // A 400 m de donde se corrigió: manda el GPS.
      final lejos = LatLng(cerca.latitude + 0.0018, -79.9647);
      gps.lectura = LecturaGps(lejos, 10);
      await tester.pumpWidget(const SizedBox());
      await arrancar(
        tester,
        sesion(),
        perfil: perfil,
        gps: gps,
        cercania: cercania,
        memoria: memoria,
      );
      expect(cercania.ultimoPunto, lejos);
      expect(perfil.posiciones.last, lejos);
    });

    testWidgets(
      'S-F11 · con el GPS impreciso se ve al confirmar, sin esperarlo, '
      'y es el mismo al pedir y al reabrir',
      (tester) async {
        movil(tester);
        sinAnimaciones(tester);
        final perfil = PerfilFalso();
        const flojo = LecturaGps(LatLng(22.4067, -79.9647), 400);
        final gps = GpsFalso()..lectura = flojo;
        final cercania = CercaniaFalsa();
        final pedidos = PedidosFalso();
        await arrancar(
          tester,
          sesion(),
          perfil: perfil,
          gps: gps,
          cercania: cercania,
        );
        expect(find.byKey(const Key('pildora-gps')), findsOneWidget);
        LatLng centro() => tester
            .widget<FlutterMap>(find.byType(FlutterMap))
            .mapController!
            .camera
            .center;
        void enElPunto(LatLng punto) {
          expect(centro().latitude, closeTo(punto.latitude, 1e-6));
          expect(centro().longitude, closeTo(punto.longitude, 1e-6));
          expect(find.byKey(const Key('pildora-gps')), findsNothing);
          expect(find.byKey(const Key('circulo-precision')), findsNothing);
        }

        await tocar(tester, 'pildora-gps');
        await tester.drag(find.byType(FlutterMap), const Offset(80, 60));
        await tester.pump(const Duration(seconds: 1));
        await tester.pumpAndSettle();
        // Bajo techo, la lectura que viene al confirmar no llega.
        gps.espera = Completer<void>();
        await tocar(tester, 'boton-confirmar-ubicacion');
        final punto = perfil.punto!;
        expect(punto, isNot(flojo.punto));
        enElPunto(punto);
        gps.espera!.complete();
        await tester.pumpAndSettle();
        gps.espera = null;
        enElPunto(punto);
        expect(cercania.ultimoPunto, punto);

        // Al reabrir, también con una lectura buena.
        final memoria = await guardado();
        gps.lectura = LecturaGps(
          LatLng(punto.latitude + 0.0005, punto.longitude),
          10,
        );
        await tester.pumpWidget(const SizedBox());
        await arrancar(
          tester,
          sesion(),
          perfil: perfil,
          gps: gps,
          cercania: cercania,
          pedidos: pedidos,
          memoria: memoria,
        );
        enElPunto(punto);
        expect(cercania.ultimoPunto, punto);
        await irAPedir(tester);
        await escribirDestino(tester, 'Hospital');
        await tocar(tester, 'boton-pedir-ofertas');
        expect(pedidos.pedidos.values.single.recogida, punto);
      },
    );

    testWidgets('S-F11 · corregido con un GPS que fallaba más de 300 m, el '
        'bueno junto al punto no lo olvida; lejos de los dos, sí', (
      tester,
    ) async {
      movil(tester);
      const punto = LatLng(22.4117, -79.9647);
      for (final (gps, vale) in [
        (const LecturaGps(LatLng(22.4115, -79.9647), 10), true),
        (const LecturaGps(LatLng(22.4067, -79.9647), 500), true),
        (const LecturaGps(LatLng(22.4167, -79.9647), 10), false),
      ]) {
        final cercania = CercaniaFalsa();
        await arrancar(
          tester,
          sesion(),
          gps: GpsFalso()..lectura = gps,
          cercania: cercania,
          memoria: {
            'ubicacion_corregida': '{"usuario":"u1","punto":[22.4117,-79.9647],"gps":[22.4067,-79.9647]}',
          },
        );
        expect(cercania.ultimoPunto, vale ? punto : gps.punto);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('confirmar el GPS olvida la corrección', (tester) async {
      movil(tester);
      final perfil = PerfilFalso();
      await arrancar(tester, sesion(), perfil: perfil);
      await corregir(tester, perfil);
      expect(await guardado(), contains('ubicacion_corregida'));
      await tocar(tester, 'destino-2');
      await tocar(tester, 'boton-cambiar-ubicacion');
      await tester.tap(find.byKey(const Key('boton-mi-ubicacion')));
      await tester.pumpAndSettle();
      await tocar(tester, 'boton-confirmar-ubicacion');
      expect(await guardado(), isNot(contains('ubicacion_corregida')));
      expect(perfil.punto, GpsFalso().lectura.punto);
    });

    testWidgets('la de otra cuenta no vale', (tester) async {
      movil(tester);
      final cercania = CercaniaFalsa();
      await arrancar(
        tester,
        sesion(),
        cercania: cercania,
        memoria: {
          'ubicacion_corregida': '{"usuario":"otro","punto":[22.41,-79.96],"gps":[22.4067,-79.9647]}',
        },
      );
      expect(cercania.ultimoPunto, GpsFalso().lectura.punto);
    });
  });

  for (final escala in [1.0, 1.4]) {
    testWidgets(
      'F6 · la ciudad se lee entera, letra ${(escala * 100).round()} %',
      (tester) async {
        movil(tester);
        final perfil = PerfilFalso()..ciudad = 'Santiago de Cuba';
        await arrancar(
          tester,
          sesion(),
          perfil: perfil,
          geo: GeoFalso()
            ..lugar = const Lugar(ciudad: 'Santiago de Cuba', direccion: ''),
          escalaTexto: escala,
        );
        // Está en el perfil: el mapa ya enseña por dónde anda.
        await tocar(tester, 'destino-2');
        final texto = tester.renderObject<RenderParagraph>(
          find.descendant(
            of: find.descendant(
              of: find.byKey(const Key('boton-cambiar-ubicacion')),
              matching: find.text('Santiago de Cuba'),
            ),
            matching: find.byType(RichText),
          ),
        );
        // Ni puntos suspensivos ni palabras partidas.
        expect(texto.didExceedMaxLines, isFalse);
        expect(
          texto.size.width,
          greaterThanOrEqualTo(
            texto.getMinIntrinsicWidth(double.infinity).floorToDouble(),
          ),
        );
      },
    );
  }

  group('F8 · falta de red y fallo del servidor son cosas distintas', () {
    test('clasificación', () {
      expect(Fallo.de(http.ClientException('x')), Fallo.red);
      expect(Fallo.de(TimeoutException('x')), Fallo.red);
      expect(Fallo.de(const FormatException('x')), Fallo.servidor);
      expect(Fallo.de(const ServicioNoResponde('503')), Fallo.servidor);
    });

    test('motivos al guardar el perfil', () {
      String texto(String codigo, String mensaje) =>
          registroFallido(PostgrestException(message: mensaje, code: codigo))
              .mensaje;
      expect(
        texto('23514', 'La chapa es obligatoria para este transporte'),
        'La chapa es obligatoria para este transporte',
      );
      expect(
        texto('23514', 'new row … violates check constraint "x"'),
        startsWith('Revisa los datos'),
      );
      expect(texto('42501', 'permission denied'), contains('vuelve a entrar'));
      expect(texto('500', 'boom'), Fallo.servidor.mensaje);
      expect(
        registroFallido(http.ClientException('x')).mensaje,
        Fallo.red.mensaje,
      );
    });

    testWidgets('en el inicio', (tester) async {
      movil(tester);
      await arrancar(tester, sesion(), cercania: CercaniaFalsa()..caido = true);
      // Sobre el mapa y en los detalles.
      expect(find.text('El servidor no responde'), findsNWidgets(2));
      expect(find.textContaining('Sin red'), findsNothing);
    });

    testWidgets('en la dirección', (tester) async {
      movil(tester);
      final geo = GeoFalso()..caido = true;
      await arrancar(
        tester,
        sesion(),
        perfil: PerfilFalso()..ciudad = null,
        geo: geo,
      );
      expect(find.text('No podemos saber tu ciudad'), findsOneWidget);
      expect(find.text('Sin conexión'), findsNothing);
      geo.caido = false;
      await tocar(tester, 'boton-reintentar-direccion');
      expect(find.text('Estás en Santa Clara'), findsOneWidget);
    });
  });

  testWidgets('F9 · el alta enseña el primer campo con error', (tester) async {
    await tester.runAsync(letraReal);
    movil(tester, alto: 640);
    await arrancar(
      tester,
      sesion(),
      perfil: PerfilFalso(registroCompleto: false),
      escalaTexto: 1.4,
    );
    await tocar(tester, 'opcion-conductor');
    // El usuario está abajo del todo, en los colores.
    await tocar(tester, 'color-Rojo');
    await tester.tap(find.byKey(const Key('boton-guardar-transporte')));
    await tester.pumpAndSettle();
    final error = find.text('Elige tu tipo de transporte.');
    final pie = tester.getTopLeft(find.byKey(const Key('casilla-telefono'))).dy;
    final cabecera = tester
        .getBottomLeft(find.byKey(const Key('boton-volver')))
        .dy;
    expect(tester.getTopLeft(error).dy, greaterThan(cabecera));
    expect(tester.getBottomLeft(error).dy, lessThan(pie));

    // Con lo de arriba puesto, el siguiente es el teléfono.
    await tocar(tester, 'tipo-moto');
    for (final (campo, texto) in [('marca', 'Suzuki'), ('chapa', 'P123456')]) {
      final f = find.byKey(Key('campo-$campo'));
      await tester.ensureVisible(f);
      await tester.enterText(f, texto);
    }
    await tocar(tester, 'color-Rojo');
    await tester.tap(find.byKey(const Key('boton-guardar-transporte')));
    await tester.pumpAndSettle();
    final tel = find.text('Escribe tu teléfono: lo verán tus clientes.');
    expect(tester.getTopLeft(tel).dy, greaterThan(cabecera));
    expect(tester.getBottomLeft(tel).dy, lessThan(pie));
  });

  test(
    'F10 · contraste del interruptor apagado y de los textos que se tocan',
    () {
      for (final (tema, p) in [
        (Tema.claro, Paleta.clara),
        (Tema.oscuro, Paleta.oscura),
      ]) {
        final s = tema.switchTheme;
        final borde = s.trackOutlineColor!.resolve({})!;
        final boton = s.thumbColor!.resolve({})!;
        expect(contraste(borde, p.superficie), greaterThan(3));
        expect(contraste(boton, p.superficieAlta), greaterThan(3));
        final enlace = tema.textButtonTheme.style!.foregroundColor!.resolve(
          {},
        )!;
        expect(contraste(enlace, p.superficie), greaterThan(4.5));
        expect(contraste(enlace, p.fondo), greaterThan(4.5));
        expect(
          contraste(tema.snackBarTheme.actionTextColor!, p.superficieAlta),
          greaterThan(4.5),
        );
      }
    },
  );

  group('F11 · los avisos van dentro de su pantalla', () {
    testWidgets('disponible sin GPS: no tapa ni sigue en otra pestaña', (
      tester,
    ) async {
      movil(tester);
      final gps = GpsFalso(fallo: apagada);
      await arrancar(tester, sesion(), perfil: conductor(), gps: gps);
      await tocar(tester, 'interruptor-disponible');
      expect(find.byType(SnackBar), findsNothing);
      expect(find.text(apagada.mensaje), findsOneWidget);
      await tester.tap(find.text('Abrir ajustes'));
      expect(gps.ajustesAbiertos, [AjustesGps.ubicacion]);

      await tocar(tester, 'destino-2');
      expect(find.text(apagada.mensaje), findsNothing);
      await tocar(tester, 'destino-0');

      // Al volver de los ajustes el aviso ya no vale.
      salirYVolver(tester);
      await tester.pumpAndSettle();
      expect(find.text(apagada.mensaje), findsNothing);
    });

    testWidgets('no se pudo guardar la ubicación', (tester) async {
      movil(tester);
      await arrancar(
        tester,
        sesion(),
        perfil: PerfilFalso(
          falloGuardar: RegistroFallido(Fallo.servidor.mensaje),
        )..ciudad = null,
      );
      await tocar(tester, 'boton-confirmar-ubicacion');
      expect(find.byType(SnackBar), findsNothing);
      expect(find.byKey(const Key('error-guardar-ubicacion')), findsOneWidget);
    });
  });

  testWidgets('F12 · «Atrás» en otra pestaña vuelve al inicio', (tester) async {
    movil(tester);
    await arrancar(tester, sesion());
    await tocar(tester, 'destino-1');
    expect(find.text('Mis conductores'), findsOneWidget);
    expect(await tester.binding.handlePopRoute(), isTrue);
    await tester.pumpAndSettle();
    expect(find.text('¿A dónde vas?'), findsOneWidget);
    // Desde el inicio, el sistema cierra la app.
    expect(await tester.binding.handlePopRoute(), isFalse);
  });

  group('F13 · cambiar de tipo desde el perfil', () {
    testWidgets('de cliente a conductor', (tester) async {
      movil(tester);
      final perfil = PerfilFalso();
      await arrancar(tester, sesion(), perfil: perfil);
      await tocar(tester, 'destino-2');
      await tocar(tester, 'boton-cambiar-tipo');
      expect(find.text('Tu transporte'), findsOneWidget);
      await tocar(tester, 'mas-tipos');
      await tocar(tester, 'tipo-bicitaxi');
      await tester.enterText(
        find.byKey(const Key('campo-telefono')),
        '55123456',
      );
      await tester.enterText(
        find.byKey(const Key('campo-marca')),
        'Techo azul',
      );
      await tocar(tester, 'color-Azul');
      await tocar(tester, 'casilla-telefono');
      await tocar(tester, 'boton-guardar-transporte');
      expect(perfil.rol, Rol.conductor);
      expect(find.text('Conductor · Santa Clara'), findsOneWidget);
      await tocar(tester, 'destino-0');
      expect(find.text('Ahora no te ven'), findsOneWidget);
    });

    testWidgets('de conductor a cliente, preguntando antes', (tester) async {
      movil(tester);
      final perfil = conductor()..disponible = true;
      await arrancar(tester, sesion(), perfil: perfil);
      await tocar(tester, 'destino-2');
      await tocar(tester, 'boton-cambiar-tipo');
      await tocar(tester, 'confirmar-no');
      expect(perfil.rol, Rol.conductor);
      await tocar(tester, 'boton-cambiar-tipo');
      await tocar(tester, 'confirmar-si');
      expect(perfil.rol, Rol.cliente);
      expect(perfil.disponible, isFalse);
      expect(find.text('Cliente · Santa Clara'), findsOneWidget);

      // Al volver a conductor, sus datos siguen ahí.
      await tocar(tester, 'boton-cambiar-tipo');
      expect(find.text('Lada 2107'), findsOneWidget);
    });

    testWidgets('con un pedido abierto no deja', (tester) async {
      movil(tester);
      final pedidos = PedidosFalso();
      await arrancar(tester, sesion(), pedidos: pedidos);
      await irAPedir(tester);
      await escribirDestino(tester, 'Terminal');
      await tocar(tester, 'boton-pedir-ofertas');
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tocar(tester, 'destino-2');
      await tocar(tester, 'boton-cambiar-tipo');
      expect(find.byKey(const Key('error-cambiar-tipo')), findsOneWidget);
      expect(find.text('Tu transporte'), findsNothing);
    });
  });

  group('F14 · ubicación', () {
    testWidgets('el inicio comprueba el GPS al volver de los ajustes', (
      tester,
    ) async {
      movil(tester);
      final gps = GpsFalso(fallo: apagada);
      await arrancar(tester, sesion(), gps: gps);
      final aviso = find.text('La ubicación está apagada');
      expect(aviso, findsOneWidget);
      gps.fallo = null;
      salirYVolver(tester);
      await tester.pumpAndSettle();
      expect(aviso, findsNothing);
      expect(find.text('2 conductores libres cerca'), findsOneWidget);
    });

    testWidgets('P04 también', (tester) async {
      movil(tester);
      final gps = GpsFalso(fallo: apagada);
      await arrancar(
        tester,
        sesion(),
        perfil: PerfilFalso()..ciudad = null,
        gps: gps,
      );
      expect(find.text('La ubicación está apagada'), findsOneWidget);
      gps.fallo = null;
      salirYVolver(tester);
      await tester.pumpAndSettle();
      expect(find.text('Estás en Santa Clara'), findsOneWidget);
    });

    testWidgets('al mover el mapa dice «Buscando», no que no hay ciudad', (
      tester,
    ) async {
      movil(tester);
      final geo = GeoFalso()..lugar = null;
      await arrancar(
        tester,
        sesion(),
        perfil: PerfilFalso()..ciudad = null,
        geo: geo,
      );
      expect(find.text('Aquí no hay una ciudad'), findsOneWidget);
      await tester.drag(find.byType(FlutterMap), const Offset(80, 60));
      await tester.pump();
      expect(find.text('Aquí no hay una ciudad'), findsNothing);
      expect(find.text('Buscando la dirección…'), findsOneWidget);

      geo
        ..lugar = const Lugar(ciudad: 'Placetas', direccion: 'Calle 1')
        ..freno = Completer<void>();
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Buscando la dirección…'), findsOneWidget);
      geo.freno!.complete();
      await tester.pumpAndSettle();
      expect(find.text('Estás en Placetas'), findsOneWidget);
    });
  });

  testWidgets('el lector dice una vez el nombre de un botón redondo', (
    tester,
  ) async {
    final semantica = tester.ensureSemantics();
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: BotonRedondo(
            icono: Icons.call,
            descripcion: 'Llamar',
            alPulsar: () {},
          ),
        ),
      ),
    );
    final datos = tester.getSemantics(find.byType(InkWell)).getSemanticsData();
    expect(datos.label, 'Llamar');
    expect(datos.tooltip, isEmpty);
    semantica.dispose();
  });

  testWidgets('en el mapa, un icono por tipo y los antiguos avisan', (
    tester,
  ) async {
    movil(tester);
    final semantica = tester.ensureSemantics();
    // A menos de 200 m: caben los dos en lo que enseña el mapa al abrirse.
    await arrancar(
      tester,
      sesion(),
      cercania: CercaniaFalsa()
        ..transportes = const [
          TransporteEnMapa(LatLng(22.4075, -79.964), 100),
          TransporteEnMapa(
            LatLng(22.406, -79.9655),
            100,
            tipo: TipoTransporte.bicitaxi,
            haceMin: 20,
          ),
        ],
      memoria: {'inicio_mapa_abierto': true},
    );
    final mapa = find.byType(FlutterMap);
    Finder icono(IconData i) =>
        find.descendant(of: mapa, matching: find.byIcon(i));
    expect(icono(TipoTransporte.moto.icono), findsOneWidget);
    expect(icono(TipoTransporte.bicitaxi.icono), findsOneWidget);
    expect(
      find.bySemanticsLabel('Bicitaxi, a unos 100 m, visto hace 20 min'),
      findsOneWidget,
    );
    semantica.dispose();
  });

  testWidgets('si todos se vieron hace rato, el texto lo dice', (tester) async {
    movil(tester);
    final todos = CercaniaFalsa().transportes;
    await arrancar(
      tester,
      sesion(),
      cercania: CercaniaFalsa()..transportes = [todos.last],
    );
    expect(find.textContaining('(visto hace 20\u00A0min)'), findsOneWidget);
  });
}
