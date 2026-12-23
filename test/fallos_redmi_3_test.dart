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
}
