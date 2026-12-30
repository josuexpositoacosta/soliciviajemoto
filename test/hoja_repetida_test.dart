import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/viaje.dart';
import 'package:soliciviajemoto/features/inicio/cercania.dart';
import 'package:soliciviajemoto/features/pedidos/pedido.dart';
import 'package:soliciviajemoto/features/perfil/transporte.dart';

import 'conductores_mapa_test.dart' show clave;
import 'falsos.dart';
import 'mapa_con_hoja_test.dart' show asa, borde, estado;
import 'pedidos_falso.dart';
import 'pedir_test.dart' show escribirDestino, tocar;

/// Abrir y cerrar la lista o los filtros varias veces, cuadro a cuadro como en el teléfono: lo que cuenta es dónde está la hoja
/// de verdad, no lo que dice su etiqueta.
void main() {
  setUpAll(letraReal);

  Rect sitio(WidgetTester tester) => tester.getRect(find.byType(MapaConHoja));

  double altura(WidgetTester tester) => sitio(tester).bottom - borde(tester);

  /// Lo que debe medir recogida: hasta el final de lo imprescindible y su margen.
  void recogida(WidgetTester tester, String paso) {
    final hoja = tester.widget<Hoja>(find.byType(Hoja));
    final fin = tester.getRect(find.byWidget(hoja.children.first)).bottom;
    expect(fin + Medidas.sm, closeTo(sitio(tester).bottom, 1), reason: paso);
    expect(estado(tester), 'recogido', reason: paso);
  }

  void media(WidgetTester tester, String paso) {
    expect(
      altura(tester),
      closeTo(sitio(tester).height * 0.55, 1),
      reason: paso,
    );
    expect(estado(tester), 'a media altura', reason: paso);
  }

  /// Con esta letra la lista sube del todo: siempre a la misma altura, y más arriba de la mitad.
  double? deLaLista;
  void lista(WidgetTester tester, String paso) {
    final ahora = altura(tester);
    expect(ahora, greaterThan(sitio(tester).height * 0.55), reason: paso);
    expect(ahora, closeTo(deLaLista ??= ahora, 1), reason: paso);
    expect(estado(tester), 'completo', reason: paso);
  }

  setUp(() => deLaLista = null);

  Future<void> pulsar(WidgetTester tester, Finder f) async {
    await tester.tap(f);
    // A 60 cuadros por segundo: con pasos largos dos animaciones a la vez no se ven.
    await tester.pumpAndSettle(const Duration(milliseconds: 16));
  }

  Future<void> abrir(WidgetTester tester, {PedidosFalso? pedidos}) async {
    movil(tester);
    tester.view
      ..padding = const FakeViewPadding(top: 28, bottom: 43)
      ..viewPadding = const FakeViewPadding(top: 28, bottom: 43);
    await arrancar(
      tester,
      AuthFalso(conSesion: AuthFalso.yunior),
      cercania: CercaniaFalsa()
        ..transportes = const [
          TransporteEnMapa(LatLng(22.4075, -79.964), 100),
          TransporteEnMapa(LatLng(22.41, -79.9647), 600),
        ],
      pedidos: pedidos,
      escalaTexto: 1.4,
      memoria: {'inicio_pista_mapa': true},
    );
  }

  testWidgets('la lista se abre y se cierra igual todas las veces', (
    tester,
  ) async {
    await abrir(tester);
    recogida(tester, 'al abrir la app');
    for (var vez = 1; vez <= 3; vez++) {
      await pulsar(tester, clave('ver-lista'));
      expect(clave('cerca-0').hitTestable(), findsOneWidget, reason: '$vez');
      lista(tester, 'lista, vez $vez');
      await pulsar(tester, clave('cerrar-lista'));
      expect(clave('cerca-0'), findsNothing, reason: '$vez');
      recogida(tester, 'mapa, vez $vez');
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('«Ver la lista» con la hoja subida la abre siempre', (
    tester,
  ) async {
    await abrir(tester);
    for (var vez = 1; vez <= 3; vez++) {
      while (clave('ver-lista').hitTestable().evaluate().isEmpty) {
        await pulsar(tester, asa);
        expect(estado(tester), isNot('recogido'), reason: '$vez');
      }
      await pulsar(tester, clave('ver-lista'));
      expect(clave('cerca-0').hitTestable(), findsOneWidget, reason: '$vez');
      lista(tester, 'lista, vez $vez');
      await pulsar(tester, clave('cerrar-lista'));
      recogida(tester, 'mapa, vez $vez');
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('los filtros, también', (tester) async {
    await abrir(tester);
    for (var vez = 1; vez <= 3; vez++) {
      await pulsar(tester, clave('ver-lista'));
      await pulsar(tester, clave(vez.isOdd ? 'hasta-5000' : 'hasta-10000'));
      expect(clave('cerca-0').hitTestable(), findsOneWidget, reason: '$vez');
      await pulsar(tester, clave('cerrar-lista'));
      recogida(tester, 'mapa, vez $vez');
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'tras cancelar un pedido hecho desde la lista, se abre otra vez',
    (tester) async {
      final pedidos = PedidosFalso();
      pedidos.ofertas['p1'] = const [
        Oferta(
          id: 'o1',
          precio: 150,
          moneda: 'CUP',
          llegaMin: 3,
          distancia: 200,
          nombre: 'Yunior Pérez Muñoz',
          tipo: TipoTransporte.moto,
        ),
      ];
      await abrir(tester, pedidos: pedidos);
      await pulsar(tester, clave('ver-lista'));
      await irAPedir(tester);
      await escribirDestino(tester, 'Hospital');
      await tocar(tester, 'boton-pedir-ofertas');
      await tocar(tester, 'mas-opciones');
      await tocar(tester, 'boton-cancelar-pedido');
      await pulsar(tester, clave('confirmar-si'));
      if (clave('boton-al-inicio').evaluate().isNotEmpty) {
        await pulsar(tester, clave('boton-al-inicio'));
      }
      recogida(tester, 'cancelado');
      for (var vez = 1; vez <= 3; vez++) {
        await pulsar(tester, clave('ver-lista'));
        expect(clave('cerca-0').hitTestable(), findsOneWidget, reason: '$vez');
        lista(tester, 'lista, vez $vez');
        await pulsar(tester, clave('cerrar-lista'));
        recogida(tester, 'mapa, vez $vez');
      }
    },
  );

  testWidgets('la hoja sola: si el sitio y el contenido cambian mientras se '
      'mueve, acaba donde se pidió', (tester) async {
    movil(tester);
    final control = ControlHoja();
    late StateSetter cambiar;
    var pie = false;
    await tester.pumpWidget(
      MaterialApp(
        theme: Tema.claro,
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, poner) {
              cambiar = poner;
              return Column(
                children: [
                  Expanded(
                    child: MapaConHoja(
                      control: control,
                      mapa: const SizedBox.expand(),
                      abajo: const Text('© mapa'),
                      hoja: Hoja(
                        recogidos: 1,
                        children: [
                          SizedBox(height: pie ? 200 : 100),
                          for (var i = 0; i < 20; i++)
                            const SizedBox(height: 60),
                        ],
                      ),
                    ),
                  ),
                  if (pie) const SizedBox(height: 80),
                ],
              );
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    recogida(tester, 'al principio');
    for (var vez = 1; vez <= 3; vez++) {
      control.ir(AlturaHoja.media);
      cambiar(() => pie = true);
      await tester.pumpAndSettle(const Duration(milliseconds: 16));
      media(tester, 'vez $vez');
      control.ir(AlturaHoja.recogida);
      cambiar(() => pie = false);
      await tester.pumpAndSettle(const Duration(milliseconds: 16));
      recogida(tester, 'vez $vez');
      // Sin llegar a parar: manda lo último que se pidió.
      control.ir(AlturaHoja.completa);
      await tester.pump(const Duration(milliseconds: 16));
      cambiar(() => pie = true);
      await tester.pump(const Duration(milliseconds: 48));
      control.ir(AlturaHoja.media);
      await tester.pumpAndSettle(const Duration(milliseconds: 16));
      media(tester, 'interrumpida, vez $vez');
      control.ir(AlturaHoja.recogida);
      cambiar(() => pie = false);
      await tester.pumpAndSettle(const Duration(milliseconds: 16));
    }
  });
}
