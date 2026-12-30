import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/core/mapa/motor_mapa.dart';
import 'package:soliciviajemoto/core/ui/viaje.dart';
import 'package:soliciviajemoto/features/inicio/cercania.dart';
import 'package:soliciviajemoto/features/inicio/mapa_cerca.dart';
import 'package:soliciviajemoto/features/inicio/resumen_cerca.dart';
import 'package:soliciviajemoto/features/perfil/transporte.dart';
import 'package:soliciviajemoto/features/ubicacion/ubicacion.dart';

import 'falsos.dart';
import 'pedidos_falso.dart';
import 'pedir_test.dart' show escribirDestino;

final mapa = find.byType(FlutterMap);
Finder clave(String c) => find.byKey(Key(c));

Future<void> tocar(WidgetTester tester, String c) async {
  await tester.ensureVisible(clave(c));
  await tester.pumpAndSettle();
  await tester.tap(clave(c));
  await tester.pumpAndSettle();
}

/// Un sitio donde el toque llega al mapa: ni bajo los controles ni bajo la hoja.
Offset huecoDelMapa(WidgetTester tester) {
  final suyo = tester.renderObject(mapa);
  for (var y = 60.0; y < 600; y += 6) {
    for (final x in [60.0, 180.0, 300.0]) {
      final toca = tester.hitTestOnBinding(Offset(x, y)).path;
      if (toca.any((e) => e.target == suyo)) return Offset(x, y);
    }
  }
  fail('No queda mapa que tocar');
}

/// Toca el mapa y devuelve qué punto era.
Future<LatLng> tocarMapa(
  WidgetTester tester, [
  Offset donde = const Offset(60, 330),
]) async {
  final punto = tester
      .widget<FlutterMap>(mapa)
      .mapController!
      .camera
      .screenOffsetToLatLng(donde - tester.getTopLeft(mapa));
  await tester.tapAt(donde);
  // El mapa espera por si es un doble toque.
  await tester.pump(const Duration(milliseconds: 500));
  await tester.pumpAndSettle();
  return punto;
}

void mismoPunto(LatLng? a, LatLng b) {
  expect(a!.latitude, closeTo(b.latitude, 1e-6));
  expect(a.longitude, closeTo(b.longitude, 1e-6));
}

/// Los dos caben en lo que enseña el mapa al abrirse.
CercaniaFalsa alLado() => CercaniaFalsa()
  ..transportes = const [
    TransporteEnMapa(LatLng(22.4075, -79.964), 100),
    TransporteEnMapa(
      LatLng(22.406, -79.9655),
      300,
      tipo: TipoTransporte.bicitaxi,
      haceMin: 20,
    ),
  ];

Finder marcador(TipoTransporte t) =>
    find.descendant(of: mapa, matching: find.byIcon(t.icono));

Future<void> abrir(
  WidgetTester tester, {
  bool enMapa = true,
  CercaniaFalsa? cercania,
  LugaresFalsos? lugares,
  PedidosFalso? pedidos,
  GpsFalso? gps,
  double escala = 1,
}) => arrancar(
  tester,
  AuthFalso(conSesion: AuthFalso.yunior),
  mapaInicio: enMapa,
  cercania: cercania ?? alLado(),
  lugares: lugares,
  pedidos: pedidos,
  gps: gps,
  escalaTexto: escala,
);

void main() {
  group('tocar el mapa', () {
    testWidgets('«Ir aquí» abre Pedir con ese destino', (tester) async {
      movil(tester);
      final pedidos = PedidosFalso();
      await abrir(tester, pedidos: pedidos);
      expect(clave('cerrar-pista'), findsOneWidget);
      expect(clave('pildora-cerca'), findsNothing);
      final punto = await tocarMapa(tester);
      expect(clave('cerrar-pista'), findsNothing);
      expect(find.text('Calle Maceo, Centro'), findsOneWidget);
      expect(find.textContaining('en moto'), findsOneWidget);
      // El pin, en el hueco libre y no detrás de la tarjeta.
      expect(
        tester.getBottomLeft(clave('pin-punto')).dy,
        lessThan(tester.getTopLeft(clave('tarjeta-punto')).dy),
      );

      await tocar(tester, 'ir-aqui');
      await tocar(tester, 'boton-pedir-ofertas');
      final p = pedidos.pedidos.values.single;
      expect(p.destino, 'Calle Maceo, Centro');
      mismoPunto(p.destinoPunto, punto);
      expect(p.recogida, GpsFalso().lectura.punto);
    });

    testWidgets('«Recogerme aquí»: el GPS no lo cambia', (tester) async {
      movil(tester);
      final pedidos = PedidosFalso();
      await abrir(tester, pedidos: pedidos);
      final punto = await tocarMapa(tester);
      await tocar(tester, 'recogerme-aqui');
      await escribirDestino(tester, 'Hospital');
      await tocar(tester, 'boton-pedir-ofertas');
      final p = pedidos.pedidos.values.single;
      mismoPunto(p.recogida, punto);
      expect(p.destino, 'Hospital');
      expect(p.destinoPunto, isNull);
      expect(p.ciudad, 'Santa Clara');
    });

    testWidgets('sin nombre cerca es «Punto en el mapa»', (tester) async {
      movil(tester);
      await abrir(tester, lugares: LugaresFalsos()..cerca = null);
      await tocarMapa(tester);
      expect(find.text('Punto en el mapa'), findsOneWidget);
    });

    testWidgets('tocar un sitio del mapa abre la tarjeta con su nombre y va a '
        'donde está', (tester) async {
      movil(tester);
      final pedidos = PedidosFalso();
      await abrir(tester, pedidos: pedidos);
      final motor = tester.widget<MotorFalso>(find.byType(MotorFalso)).d;
      final hospital = LatLng(
        motor.centro.latitude + 0.002,
        motor.centro.longitude,
      );
      motor.alTocar(
        LatLng(hospital.latitude + 0.0001, hospital.longitude),
        sitio: SitioDibujado(nombre: 'Hospital Milián', punto: hospital),
      );
      await tester.pumpAndSettle();
      expect(clave('tarjeta-punto'), findsOneWidget);
      expect(find.textContaining('Hospital Milián'), findsOneWidget);
      await tocar(tester, 'ir-aqui');
      await tocar(tester, 'boton-pedir-ofertas');
      final p = pedidos.pedidos.values.single;
      expect(p.destino, startsWith('Hospital Milián'));
      mismoPunto(p.destinoPunto, hospital);
    });

    testWidgets('cerrar y «Atrás» quitan la tarjeta', (tester) async {
      movil(tester);
      await abrir(tester);
      await tocarMapa(tester);
      await tocar(tester, 'cerrar-tarjeta');
      expect(clave('tarjeta-punto'), findsNothing);
      expect(clave('pin-punto'), findsNothing);
      expect(clave('buscar-inicio'), findsOneWidget);

      await tocarMapa(tester);
      expect(clave('tarjeta-punto'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(clave('tarjeta-punto'), findsNothing);
      expect(mapa, findsOneWidget);
    });

    testWidgets('«Guardar» lo deja en Mis lugares', (tester) async {
      movil(tester);
      await abrir(tester);
      await tocarMapa(tester);
      await tocar(tester, 'guardar-punto');
      await tocar(tester, 'clase-casa');
      await tocar(tester, 'boton-guardar-lugar');
      expect(clave('tarjeta-punto'), findsNothing);
      expect(clave('acceso-Casa'), findsOneWidget);
    });

    testWidgets('con un pedido abierto no se empieza otro', (tester) async {
      movil(tester);
      final pedidos = PedidosFalso();
      await abrir(tester, pedidos: pedidos);
      await tocarMapa(tester);
      await tocar(tester, 'ir-aqui');
      await tocar(tester, 'boton-pedir-ofertas');
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tocarMapa(tester);
      expect(find.text('Ir a tu pedido'), findsOneWidget);
      expect(clave('recogerme-aqui'), findsNothing);
      await tocar(tester, 'ir-aqui');
      expect(find.text('Esperando precios'), findsOneWidget);
      expect(pedidos.pedidos, hasLength(1));
      expect(pedidos.veces('pedir'), 1);
    });

    testWidgets('en horizontal, con el panel escondido, sale para enseñarla', (
      tester,
    ) async {
      horizontal(tester, ancho: 780);
      await abrir(tester);
      await tocar(tester, 'esconder-hoja');
      await tocarMapa(tester, const Offset(300, 170));
      expect(clave('tarjeta-punto').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    for (final escala in [1.4, 2.0]) {
      testWidgets('la tarjeta cabe con letra al ${(escala * 100).round()} %', (
        tester,
      ) async {
        movil(tester, alto: 640);
        await abrir(tester, escala: escala);
        await tocarMapa(tester, huecoDelMapa(tester));
        expect(clave('tarjeta-punto'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tocar(tester, 'ir-aqui');
        expect(clave('buscar-destino'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('transportes cerca', () {
    testWidgets('tocar un marcador enseña su tarjeta, y solo esa', (
      tester,
    ) async {
      movil(tester);
      final cercania = alLado();
      await abrir(tester, cercania: cercania);
      await tester.tap(marcador(TipoTransporte.bicitaxi));
      await tester.pumpAndSettle();
      expect(clave('tarjeta-transporte'), findsOneWidget);
      expect(clave('transporte-elegido'), findsOneWidget);
      expect(find.textContaining('Visto hace 20 min'), findsOneWidget);
      expect(find.text('a unos 300 m en línea recta'), findsOneWidget);
      expect(find.text('3 min'), findsOneWidget);
      expect(
        find.textContaining('Lo verán todos los conductores cercanos'),
        findsOneWidget,
      );

      await tocarMapa(tester);
      expect(clave('tarjeta-transporte'), findsNothing);
      expect(clave('transporte-elegido'), findsNothing);
      expect(clave('tarjeta-punto'), findsOneWidget);
      // Todo sale de lo que ya se había pedido al abrir.
      expect(cercania.consultas, 1);
    });

    testWidgets('al elegirlo se ven él y «Tú»', (tester) async {
      movil(tester);
      await abrir(
        tester,
        cercania: CercaniaFalsa()
          // Casi en el borde: con el mapa centrado en él, «Tú» se saldría.
          ..transportes = const [
            TransporteEnMapa(LatLng(22.4067, -79.9615), 300),
          ],
      );
      await tester.tap(marcador(TipoTransporte.moto));
      await tester.pumpAndSettle();
      final arriba = 0;
      final abajo = tester.getTopLeft(find.byType(PieMapa)).dy;
      for (final cual in [
        clave('transporte-elegido'),
        find.byType(MarcadorYo),
      ]) {
        final sitio = tester.getRect(cual);
        expect(sitio.left, greaterThanOrEqualTo(0));
        expect(sitio.right, lessThanOrEqualTo(360));
        expect(sitio.top, greaterThanOrEqualTo(arriba));
        expect(sitio.bottom, lessThanOrEqualTo(abajo));
      }
    });

    testWidgets('si está muy lejos, solo él y sin alejar el mapa', (
      tester,
    ) async {
      movil(tester);
      const lejos = LatLng(22.47, -79.9647);
      await abrir(
        tester,
        enMapa: false,
        cercania: CercaniaFalsa()
          ..transportes = const [TransporteEnMapa(lejos, 7000)],
      );
      await tocar(tester, 'cerca-0');
      final camara = tester.widget<FlutterMap>(mapa).mapController!.camera;
      mismoPunto(camara.center, lejos);
      expect(camara.zoom, 16);
    });

    testWidgets('en la lista: tipo, distancia y cuándo se vio', (tester) async {
      movil(tester);
      final cercania = alLado();
      await abrir(tester, enMapa: false, cercania: cercania);
      expect(
        find.descendant(of: clave('cerca-0'), matching: find.text('Moto')),
        findsOneWidget,
      );
      await traer(tester, 'cerca-1');
      expect(find.text('A unos 300 m · visto hace 20 min'), findsOneWidget);
      expect(clave('fila-marcada'), findsNothing);

      await tocar(tester, 'cerca-1');
      expect(clave('tarjeta-transporte'), findsOneWidget);
      expect(clave('transporte-elegido'), findsOneWidget);
      expect(cercania.consultas, 1);
    });

    testWidgets('sin nadie cerca no hay filas ni promesas', (tester) async {
      movil(tester);
      await abrir(
        tester,
        enMapa: false,
        cercania: CercaniaFalsa()..transportes = const [],
      );
      expect(clave('cerca-0'), findsNothing);
      expect(clave('para-todos'), findsNothing);
    });

    testWidgets('sin GPS lleva a los ajustes', (tester) async {
      movil(tester);
      final gps = GpsFalso(
        fallo: const GpsNoDisponible(
          'La ubicación está apagada.',
          ajustes: AjustesGps.ubicacion,
        ),
      );
      await abrir(tester, enMapa: false, gps: gps);
      await tocar(tester, 'activar-gps');
      expect(gps.ajustesAbiertos, [AjustesGps.ubicacion]);
    });

    for (final (ancho, alto, escala) in [
      (360.0, 640.0, 2.0),
      (640.0, 360.0, 1.4),
    ]) {
      testWidgets(
        'la lista cabe en ${ancho.round()} × ${alto.round()}, letra ${(escala * 100).round()} %',
        (tester) async {
          movil(tester, ancho: ancho, alto: alto);
          await abrir(tester, enMapa: false, escala: escala);
          await traer(tester, 'cerca-1');
          expect(
            tester.getSize(clave('cerca-1')).height,
            greaterThanOrEqualTo(48),
          );
          await tocar(tester, 'cerca-1');
          expect(tester.takeException(), isNull);
        },
      );
    }
  });

  test('distancias en texto', () {
    expect(aUnos(0), 'a menos de 100 m');
    expect(aUnos(300), 'a unos 300 m');
    expect(lineaRecta(4), 'A menos de 10 m');
    expect(lineaRecta(437), 'A 440 m');
    expect(lineaRecta(1240), 'A 1,2 km');
  });
}
