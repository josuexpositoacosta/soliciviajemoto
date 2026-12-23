import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/core/ui/viaje.dart';
import 'package:soliciviajemoto/features/cerca/conductor_elegido.dart';
import 'package:soliciviajemoto/features/cerca/ficha.dart';
import 'package:soliciviajemoto/features/inicio/cercania.dart';
import 'package:soliciviajemoto/features/inicio/cliente_inicio.dart';
import 'package:soliciviajemoto/features/perfil/transporte.dart';

import 'conductores_mapa_test.dart' show abrir, clave, mapa, tres;
import 'falsos.dart';
import 'mapa_vivo_test.dart' show centro, marcador, pasan, plano;

/// Fallos del mapa vistos en el Redmi con 5d00926 (docs/08-tareas.md).
void main() {
  testWidgets(
    'F21 · junto al elegido se lee la hora del otro, y se ven los dos',
    (tester) async {
      movil(tester);
      await abrir(
        tester,
        enMapa: true,
        cercania: tres()
          // El segundo, 90 m al norte del primero.
          ..transportes = const [
            TransporteEnMapa(LatLng(22.4067, -79.9670), 200, haceMin: 2),
            TransporteEnMapa(
              LatLng(22.4075, -79.9670),
              300,
              tipo: TipoTransporte.bicitaxi,
              haceMin: 7,
            ),
          ],
      );
      final moto = marcador(TipoTransporte.moto);
      final bici = marcador(TipoTransporte.bicitaxi);
      final anillo = clave('transporte-elegido');
      Rect letrero(String t) =>
          tester.getRect(find.descendant(of: mapa, matching: find.text(t)));
      // Cada icono sigue justo en su punto del mapa, con el zoom que haya.
      void enSuSitio() {
        final camara = tester.widget<FlutterMap>(mapa).mapController!.camera;
        for (final (icono, punto) in const [
          (TipoTransporte.moto, LatLng(22.4067, -79.9670)),
          (TipoTransporte.bicitaxi, LatLng(22.4075, -79.9670)),
        ]) {
          final sitio =
              tester.getTopLeft(mapa) + camara.latLngToScreenOffset(punto);
          final falta = tester.getCenter(marcador(icono)) - sitio;
          expect(falta.distance, lessThan(1));
        }
      }

      await tester.tap(moto);
      await tester.pumpAndSettle();
      expect(letrero('hace 7 min').overlaps(tester.getRect(anillo)), isFalse);
      expect(letrero('hace 7 min').overlaps(letrero('hace 2 min')), isFalse);
      enSuSitio();

      // Al revés: el letrero del elegido tampoco tapa al otro.
      await tester.tap(bici);
      await tester.pumpAndSettle();
      expect(letrero('hace 2 min').overlaps(tester.getRect(anillo)), isFalse);
      expect(letrero('hace 7 min').overlaps(tester.getRect(moto)), isFalse);
      enSuSitio();
    },
  );

  group('F22 · al abrir', () {
    /// A unos 400 m: con el zoom de siempre queda cortado en el borde.
    CercaniaFalsa a400m() => CercaniaFalsa()
      ..transportes = const [TransporteEnMapa(LatLng(22.4067, -79.9608), 400)];
    MapCamera camara(WidgetTester tester) =>
        tester.widget<FlutterMap>(mapa).mapController!.camera;
    final yo = GpsFalso().lectura.punto;

    void seVenLosDos(WidgetTester tester) {
      for (final cual in [
        find.byType(MarcadorTransporte),
        find.byType(MarcadorYo),
        find.descendant(of: mapa, matching: find.text('ahora mismo')),
      ]) {
        final sitio = tester.getRect(cual);
        expect(sitio.left, greaterThanOrEqualTo(0));
        expect(sitio.right, lessThanOrEqualTo(360));
      }
      expect(centro(tester).latitude, closeTo(yo.latitude, 1e-6));
      expect(centro(tester).longitude, closeTo(yo.longitude, 1e-6));
      expect(camara(tester).zoom, inExclusiveRange(15, 16));
    }

    testWidgets('se ven «Tú» y el más próximo; después no se mueve solo', (
      tester,
    ) async {
      movil(tester);
      final cercania = a400m();
      await abrir(tester, enMapa: true, cercania: cercania);
      seVenLosDos(tester);
      final zoom = camara(tester).zoom;
      cercania.transportes = const [
        TransporteEnMapa(LatLng(22.4067, -79.9550), 1000),
      ];
      await pasan(tester, 1);
      expect(cercania.consultas, 2);
      expect(camara(tester).zoom, zoom);
    });

    testWidgets('con lo guardado, sin esperar a la red', (tester) async {
      movil(tester);
      await abrir(tester, enMapa: true, cercania: a400m());
      final memoria = await guardado();
      await tester.pumpWidget(const SizedBox());
      await abrir(
        tester,
        enMapa: true,
        cercania: a400m()..sinRed = true,
        memoria: memoria,
      );
      seVenLosDos(tester);
    });

    testWidgets('si está muy lejos, solo «Tú»', (tester) async {
      movil(tester);
      await abrir(
        tester,
        enMapa: true,
        cercania: CercaniaFalsa()
          ..transportes = const [
            TransporteEnMapa(LatLng(22.47, -79.9647), 7000),
          ],
      );
      expect(camara(tester).zoom, 16);
      expect(centro(tester).latitude, closeTo(yo.latitude, 1e-6));
    });

    testWidgets('si llega del buscador, no mueve el mapa', (tester) async {
      movil(tester);
      final cercania = a400m()..sinRed = true;
      final red = AvisoRedFalso();
      await abrir(tester, enMapa: true, cercania: cercania, red: red);
      // No se sabe dónde está: su tarjeta sale sin mover el mapa.
      ProviderScope.containerOf(
            tester.element(find.byType(ClienteInicio, skipOffstage: false)),
          )
          .read(conductorElegidoProvider.notifier)
          .abrir(
            const Ficha(
              id: 'f9',
              nombre: 'Ana Díaz',
              tipo: TipoTransporte.auto,
            ),
          );
      await tester.pumpAndSettle();
      expect(clave('tarjeta-transporte'), findsOneWidget);
      cercania.sinRed = false;
      red.avisar();
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(cercania.consultas, greaterThan(1));
      expect(camara(tester).zoom, 16);
    });

    for (final toca in [false, true]) {
      testWidgets(
        toca
            ? 'si ya tocó el mapa, la respuesta no se lo mueve'
            : 'si la primera respuesta tarda, encuadra al llegar',
        (tester) async {
          movil(tester);
          final cercania = a400m()..sinRed = true;
          final red = AvisoRedFalso();
          await abrir(tester, enMapa: true, cercania: cercania, red: red);
          expect(camara(tester).zoom, 16);
          if (toca) {
            await tester.dragFrom(const Offset(60, 330), const Offset(40, 30));
            await tester.pumpAndSettle();
          }
          final antes = centro(tester);
          cercania.sinRed = false;
          red.avisar();
          await tester.pump();
          await tester.pump(const Duration(seconds: 1));
          await tester.pumpAndSettle();
          expect(cercania.consultas, greaterThan(1));
          if (toca) {
            expect(centro(tester), antes);
            expect(camara(tester).zoom, 16);
          } else {
            seVenLosDos(tester);
          }
        },
      );
    }
  });

  group('F23 · en pausa', () {
    void foco(WidgetTester tester) => [
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ].forEach(tester.binding.handleAppLifecycleStateChanged);

    testWidgets('bajar los avisos no consulta; volver a la app, sí', (
      tester,
    ) async {
      movil(tester);
      final cercania = tres();
      final red = AvisoRedFalso();
      await abrir(tester, enMapa: true, cercania: cercania, red: red);
      await pasan(tester, 6);
      expect(clave('mapa-en-pausa'), findsOneWidget);
      final antes = cercania.consultas;

      foco(tester);
      red.avisar();
      await tester.pumpAndSettle();
      expect(cercania.consultas, antes);
      expect(clave('mapa-en-pausa'), findsOneWidget);

      plano(tester, delante: false);
      await tester.pump();
      plano(tester, delante: true);
      await tester.pumpAndSettle();
      expect(cercania.consultas, antes + 1);
      expect(clave('mapa-en-pausa'), findsNothing);
      // Y la siguiente vez que baja los avisos ya no cuenta como volver.
      await pasan(tester, 6);
      final otra = cercania.consultas;
      foco(tester);
      await tester.pumpAndSettle();
      expect(cercania.consultas, otra);
    });

    testWidgets('sin red, encender los datos desde los avisos sí consulta', (
      tester,
    ) async {
      movil(tester);
      final cercania = tres()..sinRed = true;
      await abrir(tester, enMapa: true, cercania: cercania);
      final antes = cercania.consultas;
      cercania.sinRed = false;
      foco(tester);
      await tester.pumpAndSettle();
      expect(cercania.consultas, antes + 1);
    });
  });
}
