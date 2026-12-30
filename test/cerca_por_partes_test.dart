import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/features/inicio/cercania.dart';
import 'package:soliciviajemoto/features/inicio/lista_cerca.dart';

import 'falsos.dart';
import 'mapa_inicio_test.dart' show abrir, clave, tocar;

CercaniaFalsa _muchos(int cuantos) => CercaniaFalsa()
  ..transportes = [
    for (var i = 0; i < cuantos; i++)
      TransporteEnMapa(LatLng(22.4075 + i * 0.0001, -79.964), 100.0 + i * 10),
  ];

/// Las filas construidas, se vean o no.
int _filas() => find
    .descendant(
      of: find.byType(ListaCerca, skipOffstage: false),
      matching: find.byType(IconoCirculo, skipOffstage: false),
      skipOffstage: false,
    )
    .evaluate()
    .length;

void main() {
  for (final escala in const [1.0, 1.4, 2.0]) {
    testWidgets('60 cerca: diez, «Ver más» y nunca todas construidas, con letra '
        'al ${(escala * 100).round()} %', (tester) async {
      await tester.runAsync(letraReal);
      movil(tester, alto: 640);
      await abrir(tester, enMapa: false, cercania: _muchos(60), escala: escala);
      expect(clave('cerca-0').hitTestable(), findsOneWidget);
      final desplaza = find
          .ancestor(
            of: find.byType(ListaCerca),
            matching: find.byType(Scrollable),
          )
          .first;
      final posicion = tester.state<ScrollableState>(desplaza).position;
      await tester.tap(clave('asa-hoja'));
      await tester.pumpAndSettle();
      for (var quedan = 50; quedan > 0; quedan -= 10) {
        await tester.scrollUntilVisible(
          find.text('Ver $quedan más'),
          300,
          scrollable: desplaza,
        );
        await tocar(tester, 'ver-mas');
        expect(_filas(), lessThan(40));
        expect(tester.takeException(), isNull);
      }
      await tester.scrollUntilVisible(
        clave('cerca-59'),
        300,
        scrollable: desplaza,
      );
      expect(posicion.pixels, greaterThan(1000));
      expect(clave('ver-mas'), findsNothing);
      expect(_filas(), lessThan(40));

      // Al volver de su tarjeta, la lista sigue donde estaba.
      await tocar(tester, 'cerca-59');
      expect(clave('tarjeta-transporte'), findsOneWidget);
      await tocar(tester, 'cerrar-tarjeta');
      expect(clave('fila-marcada').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
