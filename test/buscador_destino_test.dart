import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/features/lugares/buscar_lugar_pantalla.dart';
import 'package:soliciviajemoto/features/lugares/lugar.dart';

import 'falsos.dart';
import 'pedir_test.dart' show escribir, tocar;

const _nombre = 'Hospital Oncológico Conrado Benítez';

Finder _k(String clave) => find.byKey(Key(clave));

/// El destino marcado se lee junto al botón, aunque su fila quede fuera de la vista.
void main() {
  setUpAll(letraReal);

  for (final alto in [640.0, 800.0]) {
    for (final escala in [1.0, 1.4, 2.0]) {
      for (final tapa in [0.0, 280.0]) {
        testWidgets(
          'a dónde va se lee con la lista deslizada: alto ${alto.round()}, letra ${(escala * 100).round()} %, teclado ${tapa.round()}',
          (tester) async {
            movil(tester, alto: alto);
            tester.view
              ..padding = const FakeViewPadding(top: 28, bottom: 24)
              ..viewPadding = const FakeViewPadding(top: 28, bottom: 24);
            sinAnimaciones(tester);
            final teclado = ValueNotifier<double>(0);
            addTearDown(teclado.dispose);
            await arrancar(
              tester,
              AuthFalso(conSesion: AuthFalso.yunior),
              lugares: LugaresFalso([
                for (var i = 0; i < 8; i++)
                  LugarMapa(
                    nombre: i == 0 ? _nombre : 'Hospital $i',
                    punto: LatLng(22.41 + i / 1000, -79.95),
                    tipo: TipoLugar.hospital,
                  ),
              ]),
              escalaTexto: escala,
              teclado: teclado,
            );
            await irAPedir(tester);
            await tocar(tester, 'buscar-destino');
            teclado.value = tapa;
            await escribir(tester, 'campo-buscar-lugar', 'hosp');
            await tester.pump(const Duration(milliseconds: 200));
            await tester.pump(const Duration(milliseconds: 300));
            await tester.pumpAndSettle();
            final lista = find.descendant(
              of: find.byType(BuscarLugarPantalla),
              matching: find.byType(CustomScrollView),
            );

            void seLee() {
              expect(tester.takeException(), isNull);
              final fila = _k('destino-al-buscar');
              expect(
                find.descendant(of: fila, matching: find.text(_nombre)),
                findsOneWidget,
              );
              final destino = tester.getRect(fila);
              final boton = tester.getRect(_k('pedir-ya'));
              final hueco = tester.getRect(lista);
              expect(destino.bottom, lessThanOrEqualTo(boton.top));
              expect(destino.top, greaterThanOrEqualTo(hueco.bottom));
              expect(boton.bottom, lessThanOrEqualTo(alto - tapa));
              // Queda sitio para tocar un resultado.
              expect(hueco.height, greaterThanOrEqualTo(48));
              final objeto = tester.renderObject(fila);
              expect(
                tester
                    .hitTestOnBinding(destino.center)
                    .path
                    .any((e) => e.target == objeto),
                isTrue,
              );
            }

            seLee();
            await tester.drag(lista, const Offset(0, -6000));
            await tester.pumpAndSettle();
            seLee();
            // La recogida no se pierde: en la barra o al final de la lista.
            expect(_k('recogida-al-buscar'), findsOneWidget);
          },
        );
      }
    }
  }
}
