import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/features/cerca/ficha.dart';
import 'package:soliciviajemoto/features/inicio/cercania.dart';
import 'package:soliciviajemoto/features/lugares/lugar.dart';
import 'package:soliciviajemoto/features/pedidos/borrador.dart';
import 'package:soliciviajemoto/features/perfil/transporte.dart';
import 'package:soliciviajemoto/features/rutas/rutas.dart';
import 'package:soliciviajemoto/features/ubicacion/ubicacion.dart';

import 'conductores_mapa_test.dart' show clave;
import 'falsos.dart';
import 'pedidos_falso.dart';
import 'pedir_test.dart' show escribir, escribirNota, tocar;

const _hospital = LugarMapa(
  nombre: 'Hospital Viejo',
  punto: LatLng(22.41, -79.95),
  tipo: TipoLugar.hospital,
);

/// «¿A dónde vas?» → escribir → «Pedir precios», con la app entera.
void main() {
  setUpAll(letraReal);

  Future<PedidosFalso> abrir(
    WidgetTester tester, {
    GpsFalso? gps,
    CercaniaFalsa? cercania,
    PedidosFalso? pedidos,
    RutasFalsas? rutas,
  }) async {
    movil(tester);
    final p = pedidos ?? PedidosFalso();
    await arrancar(
      tester,
      AuthFalso(conSesion: AuthFalso.yunior),
      pedidos: p,
      gps: gps,
      cercania: cercania,
      rutas: rutas,
      lugares: LugaresFalso([_hospital]),
    );
    return p;
  }

  Future<void> buscar(
    WidgetTester tester, {
    String desde = 'boton-pedir',
  }) async {
    await tocar(tester, desde);
    await escribir(tester, 'campo-buscar-lugar', 'hosp');
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
  }

  testWidgets('en tres toques: abrir, escribir y pedir', (tester) async {
    final pedidos = await abrir(tester);
    await buscar(tester);
    expect(clave('lugar-marcado'), findsOneWidget);
    expect(find.text('Pedir precios'), findsOneWidget);
    // Hasta aquí no ha salido nada.
    expect(pedidos.veces('pedir'), 0);
    await tocar(tester, 'pedir-ya');
    final p = pedidos.pedidos.values.single;
    expect((p.destino, p.destinoPunto), ('Hospital Viejo', _hospital.punto));
    expect(p.recogida, GpsFalso().lectura.punto);
    expect(p.ciudad, 'Santa Clara');
    expect(pedidos.veces('pedir'), 1);
  });

  testWidgets('desde un conductor tocado se le pide a él, con sus minutos', (
    tester,
  ) async {
    const bicitaxi = TipoTransporte.bicitaxi;
    final rutas = RutasFalsas()..sinCamino = true;
    final pedidos = await abrir(
      tester,
      rutas: rutas,
      cercania: CercaniaFalsa()
        ..transportes = const [
          TransporteEnMapa(
            LatLng(22.4075, -79.964),
            100,
            tipo: bicitaxi,
            ficha: 'f1',
          ),
        ]
        ..activas = const [
          Ficha(
            id: 'f1',
            nombre: 'Yunior Pérez',
            tipo: bicitaxi,
            disponible: true,
          ),
        ],
      pedidos: PedidosFalso()..puedenRecibir = {'f1'},
    );
    await tocar(tester, 'bandeja-0');
    expect(find.text('¿A dónde te lleva?'), findsOneWidget);
    await buscar(tester, desde: 'pedir-a');
    // Hasta el hospital se cuenta en bicitaxi, no en moto.
    expect(
      {
        for (final (_, hasta, tipo) in rutas.pedidas)
          if (hasta == _hospital.punto) tipo,
      },
      {bicitaxi},
    );
    final metros = const Distance()(GpsFalso().lectura.punto, _hospital.punto);
    final minutos = bicitaxi.minutosEnRecta(metros);
    expect(minutos, isNot(TipoTransporte.moto.minutosEnRecta(metros)));
    expect(
      tester.widget<Text>(clave('tiempo-marcado')).data,
      startsWith('$minutos min'),
    );
    expect(find.text('Pedir a Yunior'), findsOneWidget);
    await tocar(tester, 'pedir-ya');
    final p = pedidos.pedidos.values.single;
    expect((p.ficha, p.destino), ('f1', 'Hospital Viejo'));
  });

  testWidgets('si no sale, queda en «Tu pedido» y se reintenta el mismo', (
    tester,
  ) async {
    final pedidos = await abrir(
      tester,
      pedidos: PedidosFalso()..fallos['pedir'] = [sinRed],
    );
    await buscar(tester);
    await tocar(tester, 'pedir-ya');
    expect(clave('error-pedir'), findsOneWidget);
    await tocar(tester, 'boton-pedir-ofertas');
    expect(pedidos.llamadas.where((l) => l.startsWith('pedir')), [
      'pedir p1',
      'pedir p1',
    ]);
  });

  testWidgets('«Hora, transporte o nota» lo lleva a «Tu pedido» sin mandarlo', (
    tester,
  ) async {
    final pedidos = await abrir(tester);
    await buscar(tester);
    await tocar(tester, 'mas-del-pedido');
    expect(clave('opcion-cuando'), findsOneWidget);
    expect(pedidos.veces('pedir'), 0);
    // Con una nota puesta, cambiar el destino vuelve aquí a que la vea.
    await escribirNota(tester, 'Llevo una maleta');
    await buscar(tester, desde: 'buscar-destino');
    expect(find.text('Seguir'), findsOneWidget);
    await tocar(tester, 'pedir-ya');
    expect(pedidos.veces('pedir'), 0);
    expect(find.text('Llevo una maleta'), findsOneWidget);
  });

  testWidgets('desde «Tu pedido» también se pide en el buscador', (
    tester,
  ) async {
    final pedidos = await abrir(tester);
    await irAPedir(tester);
    await buscar(tester, desde: 'buscar-destino');
    await tocar(tester, 'pedir-ya');
    expect(pedidos.pedidos.values.single.destino, 'Hospital Viejo');
  });

  testWidgets('sin saber dónde se le recoge no se manda: se mira antes', (
    tester,
  ) async {
    final pedidos = await abrir(
      tester,
      gps: GpsFalso(
        fallo: const GpsNoDisponible(
          'La ubicación del teléfono está apagada.',
          ajustes: AjustesGps.ubicacion,
        ),
      ),
    );
    await buscar(tester);
    expect(find.text('Elegir en el mapa'), findsWidgets);
    expect(find.text('Seguir'), findsOneWidget);
    await tocar(tester, 'pedir-ya');
    expect(pedidos.veces('pedir'), 0);
    expect(find.text('Hospital Viejo'), findsOneWidget);
    expect(find.text('Sin ubicación'), findsOneWidget);
  });

  testWidgets('un punto de recogida de hace horas se confirma antes', (
    tester,
  ) async {
    final pedidos = await abrir(tester);
    ProviderScope.containerOf(tester.element(find.byType(Navigator).first))
        .read(borradorProvider)
      ..recogerEn(const LatLng(22.40, -79.96), direccion: 'Calle Colón')
      ..recogidaDe = tester.binding.clock.now().subtract(
        const Duration(hours: 5),
      );
    await buscar(tester);
    expect(find.text('Seguir'), findsOneWidget);
    await tocar(tester, 'pedir-ya');
    expect(pedidos.veces('pedir'), 0);
    expect(clave('recogida-vieja'), findsOneWidget);
    await tocar(tester, 'confirmar-recogida');
    await tocar(tester, 'boton-pedir-ofertas');
    expect(pedidos.pedidos.values.single.recogida, const LatLng(22.40, -79.96));
  });

  testWidgets('con el GPS flojo se ve el aviso antes de mandarlo', (
    tester,
  ) async {
    final pedidos = await abrir(
      tester,
      gps: GpsFalso()
        ..lectura = const LecturaGps(LatLng(22.4067, -79.9647), 400),
    );
    await buscar(tester);
    await tocar(tester, 'pedir-ya');
    expect(pedidos.veces('pedir'), 0);
    expect(find.textContaining('puede fallar'), findsWidgets);
  });

  testWidgets('sin internet no se manda: queda preparado', (tester) async {
    final pedidos = await abrir(
      tester,
      cercania: CercaniaFalsa()..sinRed = true,
    );
    await buscar(tester);
    expect(find.text('Seguir'), findsOneWidget);
    await tocar(tester, 'pedir-ya');
    expect(pedidos.veces('pedir'), 0);
    expect(find.text('Hospital Viejo'), findsOneWidget);
  });
}
