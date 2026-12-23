import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/core/ui/viaje.dart';
import 'package:soliciviajemoto/features/inicio/cercania.dart';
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
            TransporteEnMapa(LatLng(22.4080, -79.9655), 200, haceMin: 2),
            TransporteEnMapa(
              LatLng(22.4088, -79.9655),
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
      Offset separados() => tester.getCenter(bici) - tester.getCenter(moto);
      final antes = separados();

      await tester.tap(moto);
      await tester.pumpAndSettle();
      expect(letrero('hace 7 min').overlaps(tester.getRect(anillo)), isFalse);
      expect(letrero('hace 7 min').overlaps(letrero('hace 2 min')), isFalse);
      expect((separados() - antes).distance, lessThan(1));

      // Al revés: el letrero del elegido tampoco tapa al otro.
      await tester.tap(bici);
      await tester.pumpAndSettle();
      expect(letrero('hace 2 min').overlaps(tester.getRect(anillo)), isFalse);
      expect(letrero('hace 7 min').overlaps(tester.getRect(moto)), isFalse);
      expect((separados() - antes).distance, lessThan(1));
    },
  );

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
