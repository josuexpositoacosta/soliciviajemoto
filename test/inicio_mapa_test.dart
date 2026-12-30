import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/core/ayuda/boton_ayuda.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/features/conductores/conductores_repositorio.dart';
import 'package:soliciviajemoto/features/inicio/cercania.dart';
import 'package:soliciviajemoto/features/lugares/buscar_lugar_pantalla.dart';
import 'package:soliciviajemoto/features/perfil/transporte.dart';
import 'package:soliciviajemoto/features/ubicacion/ubicacion.dart';

import 'conductores_falso.dart' as guardados;
import 'conductores_mapa_test.dart' show clave, mapa, tres;
import 'falsos.dart';
import 'inicio_test.dart' as inicio;
import 'mapa_vivo_test.dart' show marcador, pasan, plano;
import 'ofertas_test.dart' show conOfertas, conPedido;
import 'pedidos_falso.dart';
import 'pedir_test.dart' show escribirDestino, tocar;

/// El inicio del cliente rediseñado (U2b): qué enseña la hoja en cada caso.
void main() {
  setUpAll(letraReal);

  Future<void> abrir(
    WidgetTester tester, {
    CercaniaFalsa? cercania,
    bool? enMapa = true,
    double escala = 1,
    PedidosFalso? pedidos,
    guardados.ConductoresFalso? conductores,
    GpsFalso? gps,
    TelefonoFalso? telefono,
    Map<String, Object> memoria = const {},
  }) => arrancar(
    tester,
    AuthFalso(conSesion: AuthFalso.yunior),
    cercania: cercania ?? tres(),
    mapaInicio: enMapa,
    escalaTexto: escala,
    pedidos: pedidos,
    conductores: conductores,
    gps: gps,
    telefono: telefono,
    memoria: {'inicio_pista_mapa': true, ...memoria},
  );

  String principal(WidgetTester tester) =>
      tester.widget<Boton>(clave('boton-pedir')).texto;

  /// Entero por encima de la barra, sin desplazar nada.
  void aLaVista(WidgetTester tester, Finder f, [String? paso]) {
    expect(f.hitTestable(), findsOneWidget, reason: paso);
    expect(
      tester.getBottomLeft(f).dy,
      lessThanOrEqualTo(tester.getTopLeft(clave('destino-0')).dy),
      reason: paso,
    );
  }

  group('la hoja', () {
    testWidgets(
      'la primera vez: añadir casa, y «¿A dónde vas?» abre el buscador',
      (tester) async {
        movil(tester);
        await abrir(tester);
        expect(clave('acceso-anadir-casa').hitTestable(), findsOneWidget);
        expect(clave('pedir-otra-vez'), findsNothing);
        expect(principal(tester), '¿A dónde vas?');
        await tocar(tester, 'boton-pedir');
        expect(find.byType(BuscarLugarPantalla), findsOneWidget);
      },
    );

    testWidgets('sin nadie lo dice delante y deja ampliar o pedir igual', (
      tester,
    ) async {
      movil(tester);
      await abrir(
        tester,
        cercania: tres()..transportes = [tres().transportes.last],
        memoria: {'cerca_metros': 2000},
      );
      expect(clave('bandeja-0'), findsNothing);
      aLaVista(tester, find.text('Nadie a menos de 2 km'));
      aLaVista(tester, clave('ampliar-filtro'));
      aLaVista(tester, clave('boton-pedir'));
      expect(find.text('Hasta 5 km'), findsOneWidget);
      await tocar(tester, 'ampliar-filtro');
      expect(clave('bandeja-0'), findsOneWidget);
    });

    testWidgets('sin GPS y con su punto, el botón se ve sin subir la hoja', (
      tester,
    ) async {
      for (final (alto, escala) in [
        (640.0, 1.0),
        (780.0, 1.0),
        (720.0, 1.4),
        (780.0, 1.4),
        (780.0, 2.0),
      ]) {
        for (final (hace, fallo) in const [
          (Duration.zero, gpsApagado),
          (Duration.zero, sinPosicion),
          (Duration(hours: 5), gpsApagado),
        ]) {
          movil(tester, alto: alto);
          final en = ahoraPrueba.subtract(hace).millisecondsSinceEpoch;
          await abrir(
            tester,
            escala: escala,
            cercania: CercaniaFalsa()..transportes = const [],
            gps: GpsFalso(fallo: fallo),
            memoria: {
              'copia.punto':
                  '{"usuario":"u1","datos":{"punto":[22.4063,-79.9649],"en":$en,"nombre":"Calle Independencia, Reparto Centro","ciudad":"Santa Clara"}}',
            },
          );
          final caso = '$alto, $escala, $hace, $fallo';
          expect(
            principal(tester),
            escala > 1.5 ? '¿A dónde?' : '¿A dónde vas?',
            reason: caso,
          );
          aLaVista(tester, clave('boton-pedir'), caso);
          // Lo demás no se pierde: está al subirla.
          for (final c in ['aviso-gps', 'cambiar-punto']) {
            expect(clave(c), findsOneWidget, reason: '$caso: $c');
          }
          expect(tester.takeException(), isNull, reason: caso);
          await tester.pumpWidget(const SizedBox());
        }
      }
    });

    testWidgets('«Pedido sin enviar»: seguir, o borrarlo', (tester) async {
      movil(tester);
      await abrir(tester);
      await irAPedir(tester);
      await escribirDestino(tester, 'Hospital');
      await tocar(tester, 'boton-volver');
      expect(find.text('A Hospital'), findsOneWidget);
      expect(principal(tester), 'Seguir con el pedido');
      expect(clave('pedir-otro'), findsOneWidget);
      await tocar(tester, 'boton-pedir');
      expect(find.text('Hospital'), findsOneWidget);
      await tocar(tester, 'boton-volver');
      await tocar(tester, 'borrar-borrador');
      expect(clave('pedido-sin-enviar'), findsNothing);
      expect(principal(tester), '¿A dónde vas?');
    });

    testWidgets('si no se sabe si llegó lo dice, y reintentar no lo repite', (
      tester,
    ) async {
      movil(tester);
      final pedidos = PedidosFalso()..fallos['pedir'] = [sinRed];
      await abrir(tester, pedidos: pedidos);
      await irAPedir(tester);
      await escribirDestino(tester, 'Hospital');
      await tocar(tester, 'boton-pedir-ofertas');
      await tocar(tester, 'boton-volver');
      expect(clave('pedido-sin-enviar'), findsOneWidget);
      expect(find.textContaining('No sabemos si llegó'), findsOneWidget);
      await tocar(tester, 'boton-pedir');
      await tocar(tester, 'boton-pedir-ofertas');
      expect(pedidos.pedidos, hasLength(1));
    });

    testWidgets('con un pedido abierto, su tarjeta, y nada de pedir otro', (
      tester,
    ) async {
      movil(tester);
      await abrir(tester);
      await irAPedir(tester);
      await escribirDestino(tester, 'Hospital');
      await tocar(tester, 'boton-pedir-ofertas');
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      aLaVista(tester, clave('pedido-en-curso'));
      expect(clave('pedido-sin-enviar'), findsNothing);
      expect(clave('pedir-otro'), findsNothing);
      expect(clave('acceso-anadir-casa'), findsNothing);
      expect(principal(tester), 'Ir a tu pedido');
      aLaVista(tester, clave('boton-pedir'));
      expect(clave('ver-lista').hitTestable(), findsOneWidget);
    });

    testWidgets('con ofertas, el botón dice cuántas; caducado, ya no', (
      tester,
    ) async {
      for (final escala in [1.0, 1.4]) {
        movil(tester, alto: 640);
        final pedidos = conOfertas();
        await conPedido(tester, pedidos, escala: escala);
        final n = pedidos.ofertas['s1']!.length;
        final consultas = pedidos.llamadas.length;
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(principal(tester), 'Ver los $n precios');
        aLaVista(tester, clave('pedido-en-curso'));
        aLaVista(tester, clave('boton-pedir'));
        expect(pedidos.llamadas.length, consultas, reason: 'nada nuevo');
        await tester.pump(const Duration(minutes: 29));
        await tester.pumpAndSettle();
        expect(principal(tester), 'Ir a tu pedido');
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('sin red: desde cuándo, y llamar a los guardados', (
      tester,
    ) async {
      movil(tester);
      final conductores = guardados.ConductoresFalso()
        ..lista = [guardados.yunior, guardados.dayana];
      await abrir(tester, conductores: conductores);
      await tocar(tester, 'destino-1');
      final memoria = await guardado();
      await tester.pumpWidget(const SizedBox());

      final telefono = TelefonoFalso();
      final despues = guardados.ConductoresFalso()..sinConexion = true;
      await abrir(
        tester,
        cercania: tres()..sinRed = true,
        conductores: despues,
        telefono: telefono,
        memoria: memoria,
      );
      expect(find.textContaining('Sin red desde'), findsOneWidget);
      expect(principal(tester), '¿A dónde vas?');
      aLaVista(tester, clave('boton-pedir'));
      // Solo quien tiene teléfono guardado. Con un toque; el SMS, subiendo la hoja.
      expect(find.text('Llama a los tuyos'), findsOneWidget);
      aLaVista(tester, find.text('Yunior'));
      expect(find.text('Dayana'), findsNothing);
      expect(clave('boton-llamar'), findsOneWidget);
      await tocar(tester, 'boton-llamar');
      await tocar(tester, 'boton-sms');
      expect(telefono.llamadas, [
        'tel +53 5 123 4567',
        'sms +53 5 123 4567 Hola, soy Yunior, vi tu contacto en SoliciViajeMoto. ¿Puedes llevarme?',
      ]);
      expect(despues.llamadas, isEmpty, reason: 'sale de lo guardado');
    });

    testWidgets(
      'el botón de la tarjeta del conductor, con sus números, se ve',
      (tester) async {
        for (final (alto, escala) in [
          (640.0, 1.0),
          (780.0, 1.4),
          (780.0, 1.0),
        ]) {
          movil(tester, alto: alto);
          await abrir(
            tester,
            escala: escala,
            conductores: guardados.ConductoresFalso()
              ..numerosDe['f1'] = const NumerosFicha(
                telefono: '+53 5 123 4567',
                chapa: 'P123456',
              ),
          );
          await tester.tap(marcador(TipoTransporte.moto));
          await tester.pumpAndSettle();
          aLaVista(tester, clave('pedir-a'));
          expect(clave('minutos-tarjeta').hitTestable(), findsOneWidget);
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox());
        }
      },
    );
  });

  group('la lista es la hoja abierta', () {
    testWidgets('«Todos» la abre, bajarla vuelve al mapa, y se recuerda', (
      tester,
    ) async {
      movil(tester);
      await abrir(tester);
      await tocar(tester, 'ver-lista');
      expect(clave('cerca-0').hitTestable(), findsOneWidget);
      expect(principal(tester), '¿A dónde vas?');
      aLaVista(tester, clave('boton-pedir'));
      expect((await guardado())['inicio_mapa_abierto'], isFalse);

      await tester.drag(clave('asa-hoja'), const Offset(0, 400));
      await tester.pumpAndSettle();
      expect(clave('cerca-0'), findsNothing);
      expect(principal(tester), '¿A dónde vas?');
      expect((await guardado())['inicio_mapa_abierto'], isTrue);
    });

    testWidgets('«Atrás» la cierra sin cambiar cómo se abre la app', (
      tester,
    ) async {
      movil(tester);
      await abrir(tester, enMapa: false);
      expect(clave('cerca-0').hitTestable(), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(clave('cerca-0'), findsNothing);
      expect((await guardado())['inicio_mapa_abierto'], isFalse);
    });

    testWidgets('las fichas filtran al tocarlas, sin pedir nada', (
      tester,
    ) async {
      movil(tester);
      final cercania = tres();
      await abrir(tester, cercania: cercania);
      await tocar(tester, 'ver-lista');
      aLaVista(tester, clave('boton-pedir'));
      expect(find.text('3 cerca de ti'), findsOneWidget);
      await tocar(tester, 'filtro-bicitaxi');
      expect(find.text('1 cerca de ti'), findsOneWidget);
      expect(marcador(TipoTransporte.moto), findsNothing);
      expect(clave('cerca-0').hitTestable(), findsOneWidget);
      expect(clave('cerca-1'), findsNothing);
      expect(cercania.consultas, 1);
    });
  });

  testWidgets('solo se consulta con el mapa a la vista', (tester) async {
    movil(tester);
    final cercania = tres();
    await abrir(tester, cercania: cercania);
    await tocar(tester, 'ver-lista');
    await pasan(tester, 10);
    expect(cercania.consultas, 1, reason: 'con la lista');
    // Con la lista abierta, en otra pestaña y con la app detrás, tampoco.
    await tocar(tester, 'destino-1');
    await pasan(tester, 3);
    plano(tester, delante: false);
    await tester.pump(const Duration(minutes: 3));
    expect(cercania.consultas, 1);
    plano(tester, delante: true);
    await tester.pumpAndSettle();
    expect(cercania.consultas, 1, reason: 'sigue en otra pestaña');
    await tocar(tester, 'destino-0');
    await tester.pumpAndSettle();
    expect(cercania.consultas, 2, reason: 'volvió a la app: una vez');
    await pasan(tester, 5);
    expect(cercania.consultas, 2, reason: 'sigue la lista');
    await tocar(tester, 'cerrar-lista');
    await pasan(tester, 1);
    expect(cercania.consultas, greaterThan(2), reason: 'ya es el mapa');
  });

  testWidgets('con uno elegido, nada tapa el letrero del de al lado', (
    tester,
  ) async {
    movil(tester);
    await abrir(
      tester,
      cercania: tres()
        ..transportes = const [
          TransporteEnMapa(LatLng(22.4075, -79.964), 100, ficha: 'f1'),
          TransporteEnMapa(
            LatLng(22.4055, -79.9665),
            300,
            tipo: TipoTransporte.bicitaxi,
            haceMin: 7,
          ),
        ],
    );
    await tester.tap(marcador(TipoTransporte.moto));
    await tester.pumpAndSettle();
    final letrero = find.descendant(
      of: mapa,
      matching: find.text('hace 7 min'),
    );
    expect(letrero, findsOneWidget);
    for (final encima in [
      'selector-servicio',
      'pildora-problema',
      'cerrar-pista',
    ]) {
      expect(clave(encima), findsNothing);
    }
  });

  for (final tema in Brightness.values) {
    for (final conductor in [false, true]) {
      for (final (ancho, alto) in [(360.0, 780.0), (780.0, 360.0)]) {
        testWidgets(
          'S-F4 · nada del mapa detrás de la hora: ${conductor ? 'conductor' : 'cliente'}, '
          '${ancho.round()} × ${alto.round()}, tema ${tema.name}',
          (tester) async {
            movil(tester, ancho: ancho, alto: alto);
            tester.view
              ..padding = const FakeViewPadding(top: 24)
              ..viewPadding = const FakeViewPadding(top: 24);
            tester.platformDispatcher.platformBrightnessTestValue = tema;
            addTearDown(
              tester.platformDispatcher.clearPlatformBrightnessTestValue,
            );
            await arrancar(
              tester,
              AuthFalso(conSesion: AuthFalso.yunior),
              perfil: conductor ? inicio.conductor() : null,
              escalaTexto: 1.4,
            );
            final barra = clave('barra-telefono');
            expect(
              tester.getRect(barra),
              Rect.fromLTWH(0, 0, ancho, 24),
              reason: 'solo la del teléfono',
            );
            final paleta = tema == Brightness.dark
                ? Paleta.oscura
                : Paleta.clara;
            final color = tester.widget<ColoredBox>(barra).color;
            expect(color, paleta.fondo);
            expect(color.a, 1);
            final iconos =
                SystemChrome.latestStyle!.statusBarIconBrightness ==
                    Brightness.light
                ? Colores.blanco
                : Colors.black;
            expect(contraste(iconos, color), greaterThan(7));
            if (!conductor) {
              expect(
                tester.getTopLeft(find.byType(BotonAyuda)).dy,
                greaterThanOrEqualTo(24),
              );
            }
            expect(tester.takeException(), isNull);
          },
        );
      }
    }
  }

  for (final escala in [1.0, 1.4, 2.0]) {
    testWidgets('S-F10 · Casa y Trabajo se leen enteros, letra '
        '${(escala * 100).round()} %', (tester) async {
      movil(tester);
      await abrir(tester, escala: escala);
      final casa = tester.getRect(clave('acceso-anadir-casa'));
      final trabajo = tester.getRect(clave('acceso-anadir-trabajo'));
      // Con la letra muy grande, uno debajo de otro.
      if (escala > 1.5) {
        expect(casa.bottom, lessThan(trabajo.top));
      } else {
        expect(casa.right, lessThan(trabajo.left));
      }
      for (final (caja, texto) in [(casa, 'Casa'), (trabajo, 'Trabajo')]) {
        expect(caja.height, greaterThanOrEqualTo(48));
        expect(caja.right, lessThanOrEqualTo(344));
        final letra = tester.getRect(find.text(texto));
        expect(letra.height, lessThan(13 * escala * 2), reason: 'una línea');
        expect(caja.contains(letra.topLeft), isTrue);
        expect(caja.contains(letra.bottomRight), isTrue);
      }
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('sin animaciones, la lista aparece de golpe', (tester) async {
    movil(tester);
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await abrir(tester);
    await tester.tap(clave('ver-lista'));
    for (var i = 0; i < 4; i++) {
      await tester.pump();
    }
    final ya = tester.getTopLeft(clave('titulo-cerca'));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(clave('titulo-cerca')), ya);
  });

  testWidgets('el lector de pantalla: cada cosa con su nombre', (tester) async {
    movil(tester);
    final semantica = tester.ensureSemantics();
    await abrir(tester);
    for (final nombre in <Pattern>[
      '¿A dónde vas?',
      'Casa',
      'Trabajo',
      'Todos',
      // Sin su ficha en el teléfono, solo el transporte.
      RegExp(r'^Alrededor de 1 minuto\nMoto$'),
      'Centrar en mi ubicación',
    ]) {
      expect(find.bySemanticsLabel(nombre), findsOneWidget, reason: '$nombre');
    }
    semantica.dispose();
  });

  for (final (ancho, alto, escala, oscuro) in [
    (360.0, 640.0, 1.0, false),
    (360.0, 640.0, 1.4, true),
    (360.0, 780.0, 2.0, false),
    (780.0, 360.0, 1.4, true),
  ]) {
    testWidgets(
      'todo cabe en ${ancho.round()} × ${alto.round()}, letra ${(escala * 100).round()} %, ${oscuro ? 'oscuro' : 'claro'}',
      (tester) async {
        movil(tester, ancho: ancho, alto: alto);
        tester.platformDispatcher.platformBrightnessTestValue = oscuro
            ? Brightness.dark
            : Brightness.light;
        addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
        final vertical = alto > ancho;
        Future<void> bien(String paso, [String boton = 'boton-pedir']) async {
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: paso);
          if (vertical) aLaVista(tester, clave(boton), paso);
        }

        await abrir(tester, escala: escala);
        for (final c in ['ver-lista', 'bandeja-0', 'acceso-anadir-casa']) {
          final caja = tester.getSize(clave(c));
          expect(caja.height, greaterThanOrEqualTo(48), reason: c);
          expect(caja.width, greaterThanOrEqualTo(48), reason: c);
        }
        await bien('normal');
        await tocar(tester, 'ver-lista');
        await bien('lista');
        await tocar(tester, 'hasta-5000');
        await bien('filtrada');
        await tocar(tester, 'cerca-1');
        await bien('sin ficha');
        await tocar(tester, 'cerrar-tarjeta');
        await tocar(tester, 'cerrar-lista');
        await tocar(tester, 'boton-pedir');
        expect(tester.takeException(), isNull);
        await tocar(tester, 'sitios-cerca');
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());

        await abrir(
          tester,
          escala: escala,
          gps: GpsFalso()..lectura = LecturaGps(GpsFalso().lectura.punto, 500),
        );
        await bien('Punto impreciso');
        expect(clave('pildora-gps').hitTestable(), findsOneWidget);
        await tester.pumpWidget(const SizedBox());

        await abrir(
          tester,
          escala: escala,
          cercania: CercaniaFalsa()..transportes = const [],
        );
        await bien('nadie');
        await tester.pumpWidget(const SizedBox());

        await abrir(
          tester,
          escala: escala,
          cercania: CercaniaFalsa()..sinRed = true,
        );
        await bien('sin red');
      },
    );
  }
}
