import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/core/mapa/mapa_cuba.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/lista_por_partes.dart';
import 'package:soliciviajemoto/core/ui/viaje.dart';
import 'package:soliciviajemoto/features/inicio/mapa_cerca.dart';
import 'package:soliciviajemoto/features/inicio/resumen_cerca.dart';
import 'package:soliciviajemoto/features/ubicacion/ubicacion.dart';

import 'falsos.dart';
import 'pedidos_falso.dart';

final asa = find.byKey(const Key('asa-hoja'));
final mapa = find.byType(FlutterMap);
final pedir = find.byKey(const Key('boton-pedir'));

/// Dónde empieza la hoja: el asa sobresale 20 dp para poder tocarla.
/// Si no hay más alturas no hay asa: entonces empieza 28 dp por encima de su contenido.
double borde(WidgetTester tester) => asa.evaluate().isEmpty
    ? tester.getTopLeft(find.byType(Hoja)).dy - 28
    : tester.getTopLeft(asa).dy + 20;

String estado(WidgetTester tester) =>
    tester.widget<Semantics>(asa).properties.value!;

Future<void> tocarAsa(WidgetTester tester) async {
  await tester.tap(asa);
  await tester.pumpAndSettle();
}

/// La hoja sola, sin la app: un mapa de mentira que cuenta sus toques.
Future<List<String>> suelta(
  WidgetTester tester, {
  bool conControles = true,
  int? recogidos = 1,
  int filas = 20,
}) async {
  final toques = <String>[];
  await tester.pumpWidget(
    MaterialApp(
      theme: Tema.claro,
      home: Scaffold(
        body: MapaConHoja(
          mapa: GestureDetector(
            key: const Key('mapa-falso'),
            behavior: HitTestBehavior.opaque,
            onTap: () => toques.add('mapa'),
            onPanUpdate: (_) => toques.add('arrastre'),
          ),
          abajo: conControles ? const Text('© mapa') : null,
          hoja: Hoja(
            recogidos: recogidos,
            children: [
              for (var i = 0; i < filas; i++)
                SizedBox(height: 60, child: Text('fila $i')),
            ],
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return toques;
}

/// Una hoja con [filas] de alto distinto, todas de una vez o por partes. Devuelve cuáles se construyeron.
Future<Set<int>> conFilas(
  WidgetTester tester,
  int filas, {
  required bool porPartes,
  ControlHoja? control,
  GlobalKey? marca,
  int? marcada,
}) async {
  final construidas = <int>{};
  Widget fila(int i) {
    construidas.add(i);
    return SizedBox(
      key: i == marcada ? marca : null,
      height: 60.0 + i % 3 * 16,
      child: Text('fila $i'),
    );
  }

  await tester.pumpWidget(const SizedBox());
  await tester.pumpWidget(
    MaterialApp(
      theme: Tema.claro,
      home: Scaffold(
        body: MapaConHoja(
          control: control,
          mapa: const SizedBox.expand(),
          abajo: const Text('© mapa'),
          hoja: Hoja(
            recogidos: 1,
            children: [
              const SizedBox(height: 90, child: Text('cabeza')),
              if (porPartes)
                FilasDeHoja(
                  child: ListaPorPartes<int>(
                    filas: [for (var i = 0; i < filas; i++) i],
                    clave: (i) => i,
                    fila: (_, i, _) => fila(i),
                  ),
                )
              else
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [for (var i = 0; i < filas; i++) fila(i)],
                ),
              const SizedBox(height: 40, child: Text('pie')),
            ],
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return construidas;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(letraReal);

  AuthFalso sesion() => AuthFalso(conSesion: AuthFalso.yunior);

  group('inicio del cliente', () {
    testWidgets(
      'se abre con el mapa, y recogida deja libre el 65 % con letra al 140 %',
      (tester) async {
        movil(tester, alto: 760);
        await arrancar(tester, sesion(), mapaInicio: null, escalaTexto: 1.4);
        expect(tester.takeException(), isNull);
        expect(mapa, findsOneWidget);
        expect(estado(tester), 'recogido');
        expect(borde(tester), greaterThanOrEqualTo(760 * 0.65));
        // Lo imprescindible se ve entero.
        final barra = tester.getTopLeft(find.byKey(const Key('destino-0'))).dy;
        final buscar = find.byKey(const Key('buscar-inicio'));
        expect(buscar.hitTestable(), findsOneWidget);
        expect(tester.getBottomLeft(pedir).dy, lessThanOrEqualTo(barra));
        // La primera vez, la pista ocupa la línea de cercanos.
        await tester.tap(find.byKey(const Key('cerrar-pista')));
        await tester.pumpAndSettle();
        expect(find.text('2 cerca · 400 m'), findsOneWidget);
      },
    );

    testWidgets('con letra al 200 % también queda más de medio mapa libre', (
      tester,
    ) async {
      movil(tester, alto: 640);
      await arrancar(tester, sesion(), mapaInicio: null, escalaTexto: 2);
      expect(estado(tester), 'recogido');
      expect(borde(tester), greaterThanOrEqualTo(640 * 0.55));
      expect(
        tester.getBottomLeft(pedir).dy,
        lessThanOrEqualTo(
          tester.getTopLeft(find.byKey(const Key('destino-0'))).dy,
        ),
      );
    });

    testWidgets('quien dejó la lista la sigue viendo, con el mapa detrás', (
      tester,
    ) async {
      movil(tester);
      await arrancar(tester, sesion(), mapaInicio: false);
      expect(mapa, findsOneWidget);
      expect(find.byKey(const Key('cerca-0')).hitTestable(), findsOneWidget);
      expect(estado(tester), 'a media altura');
    });

    testWidgets('el asa pasa por las tres alturas y dice en cuál está', (
      tester,
    ) async {
      movil(tester, alto: 760);
      await arrancar(tester, sesion(), mapaInicio: null, escalaTexto: 1.4);
      final alturas = [borde(tester)];
      final tamano = tester.getSize(mapa);
      final motor = tester.state(find.byType(MotorFalso));
      for (final cual in ['a media altura', 'completo']) {
        await tocarAsa(tester);
        expect(estado(tester), cual);
        alturas.add(borde(tester));
      }
      expect(alturas[1], lessThan(alturas[0]));
      expect(alturas[2], lessThan(alturas[1]));
      // Ni se vuelve a crear ni cambia de tamaño.
      expect(tester.getSize(mapa), tamano);
      expect(tester.state(find.byType(MotorFalso)), same(motor));
      // La atribución, siempre a la vista.
      final osm = tester.getRect(find.text('© OpenStreetMap'));
      expect(osm.top, greaterThanOrEqualTo(0));
      expect(osm.bottom, lessThanOrEqualTo(borde(tester)));

      await tocarAsa(tester);
      expect(estado(tester), 'recogido');
      expect(borde(tester), closeTo(alturas[0], 1));
    });

    testWidgets('a media altura, la atribución no tapa «Tú» y sigue a la '
        'vista', (tester) async {
      final tu = find.descendant(of: mapa, matching: find.text('Tú'));
      final atribucion = find.byType(AtribucionOsm);
      for (final (letra, x) in [(1.4, 154.0), (1.4, 180.0), (2.0, 180.0)]) {
        movil(tester);
        await arrancar(
          tester,
          sesion(),
          mapaInicio: null,
          escalaTexto: letra,
          memoria: {'inicio_pista_mapa': true},
        );
        await tocarAsa(tester);
        expect(estado(tester), 'a media altura');
        final antes = tester.getRect(atribucion);
        // El mapa se mueve hasta que el rótulo cae donde va la atribución.
        final falta = Offset(x, antes.center.dy) - tester.getCenter(tu);
        final control = tester.widget<FlutterMap>(mapa).mapController!;
        final camara = control.camera;
        control.move(
          camara.screenOffsetToLatLng(
            camara.nonRotatedSize.center(Offset.zero) - falta,
          ),
          camara.zoom,
        );
        await tester.pumpAndSettle();
        final caso = 'letra $letra, «Tú» en $x';
        expect(tester.getRect(tu).overlaps(antes), isTrue, reason: caso);
        expect(
          tester.getRect(tu).overlaps(tester.getRect(atribucion)),
          isFalse,
          reason: caso,
        );
        expect(atribucion.hitTestable(), findsOneWidget, reason: caso);
        await tester.pumpWidget(const SizedBox());
      }
    });

    // La fila de arriba lleva 16 dp de margen por debajo.
    void enElHueco(WidgetTester tester) {
      final hasta = tester.getTopLeft(find.byType(PieMapa)).dy;
      // Con menos de 64 dp libres, lo de arriba deja de contar.
      final desde = math.min(
        tester.getBottomLeft(find.byKey(const Key('fila-accesos'))).dy + 16,
        hasta - 64,
      );
      expect(
        tester.getCenter(find.byType(MarcadorYo)).dy,
        closeTo((desde + hasta) / 2, 2),
      );
    }

    testWidgets(
      '«tú» queda en el centro, entre los controles de arriba y abajo',
      (tester) async {
        movil(tester, alto: 760);
        await arrancar(tester, sesion(), mapaInicio: null, escalaTexto: 1.4);
        for (var i = 0; i < 2; i++) {
          enElHueco(tester);
          await tocarAsa(tester);
        }
      },
    );

    testWidgets('en horizontal también, y el mapa llega a los bordes', (
      tester,
    ) async {
      horizontal(tester, ancho: 780);
      await arrancar(tester, sesion(), mapaInicio: null, escalaTexto: 1.4);
      enElHueco(tester);
      final sitio = tester.getRect(mapa);
      expect(sitio.top, lessThanOrEqualTo(0));
      expect(
        sitio.bottom,
        greaterThanOrEqualTo(tester.getBottomLeft(find.byType(PieMapa)).dy),
      );
    });

    testWidgets('los accesos van en una fila y sin partir su texto', (
      tester,
    ) async {
      movil(tester, alto: 760);
      await arrancar(tester, sesion(), mapaInicio: null, escalaTexto: 1.4);
      await tocarAsa(tester);
      final cajas = [
        for (final (clave, texto) in [
          ('acceso-anadir-casa', 'Añadir casa'),
          ('acceso-anadir-trabajo', 'Trabajo'),
        ])
          () {
            final acceso = find.byKey(Key(clave));
            expect(
              find.descendant(of: acceso, matching: find.text(texto)),
              findsOneWidget,
            );
            return tester.getRect(acceso);
          }(),
      ];
      for (final c in cajas) {
        expect(c.top, cajas.first.top);
        expect(c.height, inInclusiveRange(48, 56), reason: 'una sola línea');
      }
      // Los filtros no se van con la fila: se ven siempre.
      final filtros = find.byKey(const Key('abrir-filtros'));
      expect(tester.getRect(filtros).right, lessThanOrEqualTo(344));
      expect(tester.getRect(filtros).top, cajas.first.top);
      expect(filtros.hitTestable(), findsOneWidget);
    });

    testWidgets('lo que falla lleva a los detalles enteros', (tester) async {
      movil(tester, alto: 760);
      await arrancar(
        tester,
        sesion(),
        mapaInicio: null,
        escalaTexto: 1.4,
        cercania: CercaniaFalsa()..caido = true,
      );
      await tester.tap(find.byKey(const Key('pildora-red')));
      await tester.pumpAndSettle();
      final detalles = tester.getRect(find.byType(ResumenCerca));
      expect(detalles.top, greaterThanOrEqualTo(borde(tester)));
      expect(
        detalles.bottom,
        lessThanOrEqualTo(
          tester.getTopLeft(find.byKey(const Key('destino-0'))).dy + 1,
        ),
      );
    });

    testWidgets('tocar o mover el mapa recoge la hoja', (tester) async {
      movil(tester, alto: 760);
      await arrancar(tester, sesion(), mapaInicio: null, escalaTexto: 1.4);
      await tocarAsa(tester);
      expect(estado(tester), 'a media altura');
      final arriba = borde(tester);
      await tester.tapAt(const Offset(60, 170));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();
      expect(borde(tester), greaterThan(arriba));
      await tester.tap(find.byKey(const Key('cerrar-tarjeta')));
      await tester.pumpAndSettle();
      expect(estado(tester), 'recogido');

      await tocarAsa(tester);
      await tester.dragFrom(const Offset(60, 160), const Offset(40, 20));
      await tester.pumpAndSettle();
      expect(estado(tester), 'recogido');
    });

    testWidgets('la línea de cercanos sube la hoja y «Atrás» la recoge', (
      tester,
    ) async {
      movil(tester, alto: 760);
      await arrancar(tester, sesion(), mapaInicio: null);
      // La primera vez, esa línea es la pista.
      await tester.tap(find.byKey(const Key('cerrar-pista')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('pildora-cerca')));
      await tester.pumpAndSettle();
      expect(estado(tester), isNot('recogido'));
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(estado(tester), 'recogido');
      expect(mapa, findsOneWidget);
    });

    for (final (escala, alto) in [(1.0, 640.0), (1.4, 640.0), (2.0, 760.0)]) {
      testWidgets(
        'cabe a las tres alturas, letra ${(escala * 100).round()} % en 360 × ${alto.round()}',
        (tester) async {
          movil(tester, alto: alto);
          await arrancar(
            tester,
            sesion(),
            mapaInicio: null,
            escalaTexto: escala,
          );
          for (var i = 0; i < 3; i++) {
            expect(tester.takeException(), isNull);
            await tocarAsa(tester);
          }
          expect(
            tester.getBottomLeft(pedir).dy,
            lessThanOrEqualTo(
              tester.getTopLeft(find.byKey(const Key('destino-0'))).dy,
            ),
          );
        },
      );
    }

    testWidgets('en horizontal va al lado y se puede esconder', (tester) async {
      horizontal(tester, ancho: 780);
      await arrancar(tester, sesion(), mapaInicio: null, escalaTexto: 1.4);
      expect(asa, findsNothing);
      final tamano = tester.getSize(mapa);
      final yo = find.byType(MarcadorYo);
      final antes = tester.getCenter(yo).dx;
      await tester.tap(find.byKey(const Key('esconder-hoja')));
      await tester.pumpAndSettle();
      expect(pedir, findsNothing);
      expect(tester.getSize(mapa), tamano);
      expect(tester.getCenter(yo).dx, greaterThan(antes));
      await tester.tap(find.byKey(const Key('esconder-hoja')));
      await tester.pumpAndSettle();
      expect(pedir, findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('al girar, el mapa es el mismo', (tester) async {
      movil(tester);
      await arrancar(tester, sesion(), mapaInicio: null);
      final motor = tester.state(find.byType(MotorFalso));
      tester.view.physicalSize = const Size(780, 360);
      await tester.pumpAndSettle();
      expect(tester.state(find.byType(MotorFalso)), same(motor));
      tester.view.physicalSize = const Size(360, 780);
      await tester.pumpAndSettle();
      expect(tester.state(find.byType(MotorFalso)), same(motor));
      expect(tester.takeException(), isNull);
    });

    testWidgets('sin GPS ni punto, el mapa de lejos y se dice', (tester) async {
      movil(tester);
      await arrancar(
        tester,
        sesion(),
        mapaInicio: null,
        gps: GpsFalso(
          fallo: const GpsNoDisponible(
            'La ubicación del teléfono está apagada.',
            ajustes: AjustesGps.ubicacion,
          ),
        ),
      );
      expect(mapa, findsOneWidget);
      expect(find.text('La ubicación está apagada'), findsWidgets);
      expect(find.text('Tú'), findsNothing);
    });

    testWidgets('con la hoja subida, la píldora de cercanos no tapa a «Tú»; al '
        'recogerla vuelve', (tester) async {
      movil(tester, alto: 760);
      await arrancar(
        tester,
        sesion(),
        gps: GpsFalso()
          ..lectura = const LecturaGps(LatLng(22.4067, -79.9647), 300),
        escalaTexto: 1.4,
        memoria: {'inicio_pista_mapa': true},
      );
      final pildora = find.byKey(const Key('pildora-cerca'));
      final antes = tester.getRect(pildora);
      expect(pildora.hitTestable(), findsOneWidget);

      await tocarAsa(tester);
      expect(estado(tester), 'a media altura');
      expect(pildora.hitTestable(), findsNothing);
      expect(
        find.byKey(const Key('titulo-cerca')).hitTestable(),
        findsOneWidget,
      );

      await tester.drag(asa, const Offset(0, 600));
      await tester.pumpAndSettle();
      expect(estado(tester), 'recogido');
      expect(pildora.hitTestable(), findsOneWidget);
      expect(tester.getRect(pildora), antes);
    });
  });

  testWidgets('el punto elegido es exactamente el que marca el pin', (
    tester,
  ) async {
    movil(tester, alto: 640);
    final pedidos = PedidosFalso();
    await arrancar(tester, sesion(), pedidos: pedidos, escalaTexto: 1.4);
    await irAPedir(tester);
    for (final clave in ['buscar-destino', 'boton-buscar-mapa']) {
      final boton = find.byKey(Key(clave));
      await tester.ensureVisible(boton);
      await tester.pumpAndSettle();
      await tester.tap(boton);
      await tester.pumpAndSettle();
    }
    await tester.drag(mapa, const Offset(70, -45));
    await tester.pumpAndSettle();

    // La punta: el pin acaba en una sombra 3 dp más abajo.
    final punta =
        tester.getRect(find.byType(PinRecogida)).bottomCenter -
        const Offset(0, 3);
    final camara = tester.widget<FlutterMap>(mapa).mapController!.camera;
    final bajoElPin = camara.screenOffsetToLatLng(
      punta - tester.getTopLeft(mapa),
    );
    // Y se ve: por encima del botón de confirmar.
    final usar = find.byKey(const Key('boton-usar-punto'));
    expect(punta.dy, lessThan(tester.getTopLeft(usar).dy));

    await tester.tap(usar);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('boton-pedir-ofertas')));
    await tester.pumpAndSettle();
    final elegido = pedidos.pedidos.values.single.destinoPunto!;
    expect(elegido.latitude, closeTo(bajoElPin.latitude, 1e-6));
    expect(elegido.longitude, closeTo(bajoElPin.longitude, 1e-6));
  });

  group('la hoja con filas por partes', () {
    for (final filas in [1, 3, 6, 9, 14, 60]) {
      testWidgets('con $filas se para en las mismas alturas que entera', (
        tester,
      ) async {
        movil(tester);
        Future<List<(String, double)>> paradas({
          required bool porPartes,
        }) async {
          await conFilas(tester, filas, porPartes: porPartes);
          final vistas = [(estado(tester), borde(tester))];
          for (var i = 0; i < 3; i++) {
            await tocarAsa(tester);
            vistas.add((estado(tester), borde(tester)));
          }
          return vistas;
        }

        final entera = await paradas(porPartes: false);
        final porPartes = await paradas(porPartes: true);
        for (final (i, (estado, borde)) in entera.indexed) {
          expect(porPartes[i].$1, estado);
          expect(porPartes[i].$2, closeTo(borde, 1));
        }
      });
    }

    testWidgets('con 1 000 se construyen menos de 40, y se arrastra y se '
        'recoge igual', (tester) async {
      movil(tester);
      final construidas = await conFilas(tester, 1000, porPartes: true);
      final recogida = borde(tester);
      expect(construidas, isNotEmpty);
      expect(construidas.length, lessThan(40));
      await tester.drag(find.text('cabeza'), const Offset(0, -260));
      await tester.pumpAndSettle();
      expect(borde(tester), lessThan(recogida - 100));
      expect(construidas.length, lessThan(40));
      if (estado(tester) != 'completo') await tocarAsa(tester);
      expect(estado(tester), 'completo');
      final completa = borde(tester);
      await tester.drag(find.text('fila 5'), const Offset(0, -300));
      await tester.pumpAndSettle();
      expect(borde(tester), closeTo(completa, 1));
      expect(tester.getTopLeft(find.text('fila 5')).dy, lessThan(completa + 300));
      await tocarAsa(tester);
      expect(estado(tester), 'recogido');
      expect(borde(tester), closeTo(recogida, 1));
      expect(
        tester.getTopLeft(find.text('cabeza')).dy,
        greaterThan(borde(tester)),
      );
      expect(tester.takeException(), isNull);
    });

    for (final tumbado in [false, true]) {
      testWidgets('lleva hasta una fila que aún no está construida, '
          '${tumbado ? 'en horizontal' : 'en vertical'}', (tester) async {
        tumbado ? horizontal(tester, ancho: 780) : movil(tester);
        final control = ControlHoja();
        final marca = GlobalKey();
        await conFilas(
          tester,
          60,
          porPartes: true,
          control: control,
          marca: marca,
          marcada: 45,
        );
        expect(marca.currentContext, isNull);
        control.ensenar(marca).ignore();
        await tester.pumpAndSettle();
        expect(find.text('fila 45').hitTestable(), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('la hoja sola', () {
    testWidgets('arrastrarla no mueve el mapa, y al revés', (tester) async {
      movil(tester);
      final toques = await suelta(tester);
      final recogida = borde(tester);
      // Desde el contenido y desde el asa.
      await tester.drag(find.text('fila 0'), const Offset(0, -260));
      await tester.pumpAndSettle();
      expect(borde(tester), lessThan(recogida - 100));
      await tester.drag(asa, const Offset(0, 400));
      await tester.pumpAndSettle();
      expect(borde(tester), closeTo(recogida, 1));
      expect(toques, isEmpty);

      await tester.dragFrom(const Offset(100, 100), const Offset(60, 60));
      await tester.pumpAndSettle();
      expect(toques, contains('arrastre'));
      expect(borde(tester), closeTo(recogida, 1));
    });

    testWidgets(
      'completa se desplaza por dentro y al recogerla vuelve arriba',
      (tester) async {
        movil(tester);
        await suelta(tester);
        await tocarAsa(tester);
        await tocarAsa(tester);
        expect(estado(tester), 'completo');
        final completa = borde(tester);
        await tester.drag(find.text('fila 5'), const Offset(0, -300));
        await tester.pumpAndSettle();
        expect(borde(tester), closeTo(completa, 1));
        expect(tester.getTopLeft(find.text('fila 0')).dy, lessThan(completa));
        await tocarAsa(tester);
        expect(estado(tester), 'recogido');
        expect(
          tester.getTopLeft(find.text('fila 0')).dy,
          greaterThan(borde(tester)),
        );
      },
    );

    testWidgets('con poco contenido no hay nada que arrastrar', (tester) async {
      movil(tester);
      await suelta(tester, filas: 1);
      expect(asa, findsNothing);
      expect(find.text('fila 0').hitTestable(), findsOneWidget);
    });

    testWidgets('sin decir controles, el mapa ocupa lo que deja libre', (
      tester,
    ) async {
      movil(tester);
      await suelta(tester, conControles: false, recogidos: null);
      final falso = find.byKey(const Key('mapa-falso'));
      final tamano = tester.getSize(falso);
      expect(tamano.height, closeTo(borde(tester), 1));
      await tocarAsa(tester);
      expect(tester.getSize(falso), tamano);
    });

    testWidgets('con poco hueco, el pin del centro se ve entero', (
      tester,
    ) async {
      movil(tester, alto: 700);
      const centro = Key('centro');
      await tester.pumpWidget(
        MaterialApp(
          theme: Tema.claro,
          home: Scaffold(
            body: MapaConHoja(
              altoPin: PinRecogida.alto,
              mapa: const Center(child: SizedBox(key: centro)),
              arriba: const SizedBox(height: 140),
              abajo: const SizedBox(height: 64),
              hoja: Hoja(
                recogidos: 1,
                children: [
                  for (var i = 0; i < 20; i++) const SizedBox(height: 60),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tocarAsa(tester);
      expect(estado(tester), 'a media altura');
      final punta = tester.getCenter(find.byKey(centro)).dy;
      expect(punta - PinRecogida.alto, greaterThanOrEqualTo(140));
      expect(punta, lessThanOrEqualTo(borde(tester) - 20 - 64));
    });

    testWidgets('el teclado no cambia el tamaño del mapa', (tester) async {
      movil(tester);
      await suelta(tester);
      final falso = find.byKey(const Key('mapa-falso'));
      final tamano = tester.getSize(falso);
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      await tester.pumpAndSettle();
      expect(tester.getSize(falso), tamano);
      expect(tester.takeException(), isNull);
    });
  });
}
