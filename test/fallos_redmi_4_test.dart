import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/features/cerca/cerca.dart';
import 'package:soliciviajemoto/features/cerca/ficha.dart';
import 'package:soliciviajemoto/features/inicio/cercania.dart';
import 'package:soliciviajemoto/features/pedidos/pedido.dart';
import 'package:soliciviajemoto/features/perfil/transporte.dart';
import 'package:soliciviajemoto/features/rutas/ruta.dart';
import 'package:soliciviajemoto/features/ubicacion/ubicacion.dart';

import 'conductores_mapa_test.dart' show clave, tres, yunior;
import 'falsos.dart';
import 'mapa_inicio_test.dart' show marcador;
import 'pedidos_falso.dart';
import 'pedir_test.dart' show escribirDestino, tocar;

/// Por las calles hay que rodear una bahía: 20 min.
class _Rodeo extends RutasFalsas {
  @override
  Future<Ruta> calcular(
    LatLng desde,
    LatLng hasta,
    TipoTransporte transporte,
  ) async => Ruta(
    puntos: Float64List.fromList([
      desde.latitude,
      desde.longitude,
      hasta.latitude,
      hasta.longitude,
    ]),
    metrosHasta: Float64List.fromList([0, 7000]),
    segundosHasta: Float64List.fromList([0, 1200]),
    hayCamino: true,
  );
}

const _aqui = LatLng(22.4067, -79.9647);

Oferta _oferta({int distancia = 200}) => Oferta(
  id: 'o1',
  precio: 150,
  moneda: 'CUP',
  llegaMin: 3,
  distancia: distancia,
  nombre: 'Yunior Pérez Muñoz',
  tipo: yunior.tipo,
  marca: yunior.marca,
  color: yunior.color,
);

/// Lo que quedó tras repetir los fallos en el Redmi el 28-12-2026 (docs/08-tareas.md).
void main() {
  (LatLng, double) camara(WidgetTester tester) {
    final c = tester
        .widget<FlutterMap>(find.byType(FlutterMap))
        .mapController!
        .camera;
    return (c.center, c.zoom);
  }

  testWidgets('S-F2 · la oferta dice la distancia de la lista; al cancelar, el '
      'inicio normal', (tester) async {
    movil(tester);
    final pedidos = PedidosFalso();
    for (final id in ['p1', 'p2', 'p3']) {
      pedidos.ofertas[id] = [_oferta()];
    }
    await arrancar(
      tester,
      AuthFalso(conSesion: AuthFalso.yunior),
      cercania: tres(),
      pedidos: pedidos,
      memoria: {'inicio_pista_mapa': true},
    );
    await tocar(tester, 'pildora-cerca');
    expect(find.textContaining('A unos 100 m'), findsOneWidget);
    await irAPedir(tester);
    await escribirDestino(tester, 'Hospital');
    await tocar(tester, 'boton-pedir-ofertas');
    Finder enOferta(String t) => find.descendant(
      of: clave('oferta-o1'),
      matching: find.text(t),
    );
    expect(enOferta('a 100 m'), findsOneWidget);
    expect(enOferta('a 200 m'), findsNothing);

    await tocar(tester, 'mas-opciones');
    await tocar(tester, 'boton-cancelar-pedido');
    await tocar(tester, 'confirmar-si');
    if (clave('boton-al-inicio').evaluate().isNotEmpty) {
      await tocar(tester, 'boton-al-inicio');
    }
    expect(clave('cerrar-lista'), findsNothing);
    expect(find.text('¿A dónde vas?'), findsOneWidget);
    expect(clave('boton-pedir').hitTestable(), findsOneWidget);
    // Cómo prefiere abrir la app no cambia.
    expect((await guardado())['inicio_mapa_abierto'], isFalse);
  });

  test('S-F2 · sin saber seguro quién es, vale la distancia de la oferta', () {
    const suyo = TransporteEnMapa(LatLng(22.4075, -79.964), 100, ficha: 'f1');
    int? distancia(
      List<TransporteEnMapa> transportes, {
      Oferta? oferta,
      List<Ficha> fichas = const [yunior],
    }) {
      final o = oferta ?? _oferta();
      return Cerca(
        transportes: transportes,
        hora: ahoraPrueba,
        ciudad: 'Santa Clara',
        desdePunto: _aqui,
        fichas: {for (final f in fichas) f.id: FichaGuardada(f, ahoraPrueba)},
      ).distanciaDeOferta(
        nombre: o.nombre,
        tipo: o.tipo,
        marca: o.marca,
        color: o.color,
        recogida: _aqui,
        segunOferta: o.distancia,
      );
    }

    expect(distancia([suyo]), 100);
    // No enseña su ficha, o no está en el teléfono.
    expect(distancia([suyo.sinFicha()]), isNull);
    expect(distancia([suyo], fichas: const []), isNull);
    // Dos iguales.
    final otro = Ficha.desde({...yunior.aMapa(), 'id': 'f2'});
    expect(
      distancia(
        const [suyo, TransporteEnMapa(LatLng(22.41, -79.964), 400, ficha: 'f2')],
        fichas: [yunior, otro],
      ),
      isNull,
    );
    // Se movió desde que se consultó.
    expect(distancia([suyo], oferta: _oferta(distancia: 900)), isNull);
  });

  testWidgets('los minutos del resumen son los de la tarjeta, salvo un gran '
      'rodeo', (tester) async {
    movil(tester);
    for (final (rutas, minutos) in [
      (RutasFalsas(), '2 min'),
      (RutasFalsas()..sinCamino = true, '2 min'),
      (_Rodeo(), '20 min'),
    ]) {
      await arrancar(
        tester,
        AuthFalso(conSesion: AuthFalso.yunior),
        cercania: CercaniaFalsa()
          ..transportes = const [
            TransporteEnMapa(LatLng(22.4094, -79.9647), 300),
          ],
        rutas: rutas,
      );
      expect(
        find.textContaining('a 300\u00A0m, unos 2\u00A0min'),
        findsOneWidget,
      );
      await tester.tap(marcador(TipoTransporte.moto));
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(clave('minutos-tarjeta')).data, minutos);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('con un minuto se dice en singular, también al lector de '
      'pantalla', (tester) async {
    movil(tester);
    await arrancar(
      tester,
      AuthFalso(conSesion: AuthFalso.yunior),
      cercania: CercaniaFalsa()
        ..transportes = const [TransporteEnMapa(LatLng(22.4075, -79.9647), 100)],
    );
    expect(
      find.textContaining('a 100\u00A0m, cerca de 1\u00A0min'),
      findsOneWidget,
    );
    await tester.tap(marcador(TipoTransporte.moto));
    await tester.pumpAndSettle();
    expect(
      tester.widget<Text>(clave('minutos-tarjeta')).semanticsLabel,
      'Alrededor de 1 minuto',
    );
  });

  testWidgets('en el subtítulo, el número no se separa de su unidad', (
    tester,
  ) async {
    movil(tester);
    await arrancar(
      tester,
      AuthFalso(conSesion: AuthFalso.yunior),
      cercania: CercaniaFalsa()
        ..transportes = const [TransporteEnMapa(LatLng(22.4075, -79.9647), 100)],
      escalaTexto: 1.4,
    );
    expect(
      tester.widget<Text>(clave('detalle-cerca')).data,
      contains('a 100\u00A0m, cerca de 1\u00A0min.'),
    );
  });

  testWidgets('«GPS impreciso · corregir» abre donde está, no toda Cuba', (
    tester,
  ) async {
    movil(tester);
    sinAnimaciones(tester);
    final gps = GpsFalso()..lectura = const LecturaGps(_aqui, 90);
    await arrancar(
      tester,
      AuthFalso(conSesion: AuthFalso.yunior),
      gps: gps,
    );
    final espera = gps.espera = Completer<void>();
    await tocar(tester, 'pildora-gps');
    expect(find.text('Buscando dónde estás…'), findsOneWidget);
    final (centro, zoom) = camara(tester);
    expect(centro.latitude, closeTo(_aqui.latitude, 0.001));
    expect(centro.longitude, closeTo(_aqui.longitude, 0.001));
    expect(zoom, greaterThan(15));
    espera.complete();
    await tester.pumpAndSettle();
    expect(find.text('Estás en Santa Clara'), findsOneWidget);
  });

  testWidgets('sin ninguna lectura, «Mi ubicación» abre en su punto', (
    tester,
  ) async {
    movil(tester);
    final gps = GpsFalso()..espera = Completer<void>();
    await arrancar(
      tester,
      AuthFalso(conSesion: AuthFalso.yunior),
      gps: gps,
      memoria: {
        'copia.punto':
            '{"usuario":"u1","datos":{"punto":[22.4063,-79.9649],"en":${ahoraPrueba.millisecondsSinceEpoch},"nombre":"Parque Vidal","ciudad":"Santa Clara"}}',
      },
    );
    await tocar(tester, 'destino-2');
    await tocar(tester, 'boton-cambiar-ubicacion');
    expect(find.text('Buscando dónde estás…'), findsOneWidget);
    final (centro, zoom) = camara(tester);
    expect(centro.latitude, closeTo(22.4063, 0.001));
    expect(zoom, greaterThan(13));
    gps.espera!.complete();
    await tester.pumpAndSettle();
  });
}
