import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';

import 'archivo_falso.dart';
import 'archivo_viajes_test.dart' show pasado;
import 'falsos.dart';
import 'pedir_test.dart' show tocar;

void main() {
  setUpAll(letraReal);

  for (final tema in Brightness.values) {
    for (final escala in [1.0, 1.4, 2.0]) {
      testWidgets(
        'el precio queda igual en todos los viajes (${tema.name}, letra $escala)',
        (tester) async {
          tester.platformDispatcher.platformBrightnessTestValue = tema;
          addTearDown(
            tester.platformDispatcher.clearPlatformBrightnessTestValue,
          );
          movil(tester, alto: 2400);
          final ahora = DateTime.now();
          final archivo = ArchivoFalso()
            ..viajes = [
              pasado(1, cuando: ahora),
              // Con año: las fechas más largas.
              pasado(2, cuando: DateTime(ahora.year - 1, 5, 28, 12, 48)),
              pasado(3, cuando: DateTime(ahora.year - 1, 1, 1, 1, 5)),
              pasado(4, cuando: ahora.subtract(const Duration(days: 1))),
            ];
          await arrancar(
            tester,
            AuthFalso(conSesion: AuthFalso.yunior),
            archivo: archivo,
            escalaTexto: escala,
          );
          await tocar(tester, 'destino-1');
          await tester.tap(find.text('Viajes'));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          for (var n = 1; n <= 4; n++) {
            final tarjeta = find.byKey(Key('viaje-pasado-v$n'));
            Rect de(Pattern texto) => tester.getRect(
              find.descendant(
                of: tarjeta,
                matching: find.textContaining(texto),
              ),
            );
            final caja = tester.getRect(tarjeta).deflate(Medidas.m);
            final fecha = de(RegExp(r'[ap]\. m\.'));
            final precio = de('CUP');
            final motivo = 'viaje $n';
            // Entero y en una línea.
            expect(precio.height, lessThan(30 * escala), reason: motivo);
            if (escala == 1) {
              expect(precio.right, closeTo(caja.right, 0.5), reason: motivo);
              expect(precio.top, lessThan(fecha.bottom), reason: motivo);
              expect(fecha.right, lessThan(precio.left), reason: motivo);
            } else {
              expect(precio.left, closeTo(caja.left, 0.5), reason: motivo);
              expect(
                precio.top,
                greaterThanOrEqualTo(fecha.bottom - 0.5),
                reason: motivo,
              );
              expect(precio.right, lessThanOrEqualTo(caja.right + 0.5));
            }
          }
        },
      );
    }
  }
}
