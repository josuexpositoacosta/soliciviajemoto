/// Lo que ve de un viaje quien aún no fue elegido, y lo que se le pide al cliente para que se sepa por dónde va.
library;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/features/lugares/donde.dart';
import 'package:soliciviajemoto/features/lugares/lugar.dart';
import 'package:soliciviajemoto/features/pedidos/borrador.dart';
import 'package:soliciviajemoto/features/pedidos/pedido.dart';
import 'package:soliciviajemoto/features/ubicacion/ubicacion.dart';

import 'falsos.dart';
import 'inicio_test.dart' as inicio;
import 'pedidos_falso.dart';
import 'pedir_test.dart';

const _sale = LatLng(20.02, -75.82);
const _va = LatLng(20.04, -75.80);

SolicitudCercana _pedido({LatLng? destinoPunto = _va}) => SolicitudCercana(
  id: 's1',
  distancia: 400,
  caducaEn: DateTime(2100),
  recogida: _sale,
  referencia: 'Portal azul, pregunta por Ana',
  destino: 'Casa de mi hermana',
  destinoPunto: destinoPunto,
  nota: 'Mi número es otro',
);

Future<void> _conductor(
  WidgetTester tester,
  SolicitudCercana s, {
  required bool lista,
  LugaresFalsos? lugares,
}) async {
  await arrancar(
    tester,
    AuthFalso(conSesion: AuthFalso.yunior),
    perfil: inicio.conductor()..disponible = true,
    pedidos: PedidosFalso()..cercanas = [s],
    lugares:
        lugares ??
        (LugaresFalsos()
          ..sitios = {
            _sale: const Donde(barrio: 'Vista Alegre', ciudad: 'Santiago'),
            _va: const Donde(barrio: 'Sueño', ciudad: 'Santiago'),
          }),
  );
  if (lista) await tocar(tester, 'ver-lista');
}

void _sinLoEscrito() {
  for (final t in ['Portal azul', 'hermana', 'Mi número']) {
    expect(find.textContaining(t), findsNothing, reason: t);
  }
}

void main() {
  for (final lista in [false, true]) {
    testWidgets(
      '${lista ? 'en la lista' : 'en el mapa'} ve los barrios y nada de lo escrito',
      (tester) async {
        movil(tester, alto: 1600);
        await _conductor(tester, _pedido(), lista: lista);
        expect(find.textContaining('Vista Alegre'), findsWidgets);
        expect(find.textContaining('Sueño'), findsWidgets);
        _sinLoEscrito();
        if (lista) {
          await tocar(tester, 'solicitud-s1');
        }
        await tocar(tester, 'ofrecer-en-mapa');
        expect(find.textContaining('Sueño'), findsWidgets);
        _sinLoEscrito();
      },
    );
  }

  testWidgets(
    'sin barrio, lo más conocido de cerca; sin punto, lo sabrá luego',
    (tester) async {
      movil(tester, alto: 1600);
      await _conductor(
        tester,
        _pedido(destinoPunto: null),
        lista: false,
        lugares: LugaresFalsos(),
      );
      expect(find.text('Cerca de Calle Maceo'), findsOneWidget);
      expect(find.text('Lo sabrás si te elige'), findsOneWidget);
      _sinLoEscrito();
    },
  );

  testWidgets(
    'al cliente, tras escribir el destino, se le abre el mapa; si vuelve, lo señala con el botón',
    (tester) async {
      movil(tester);
      final pedidos = PedidosFalso();
      await abrirPedir(tester, pedidos: pedidos);
      await tocar(tester, 'buscar-destino');
      await escribir(tester, 'campo-buscar-lugar', 'Casa de mi hermana');
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pumpAndSettle();
      await tocar(tester, 'boton-usar-escrito');
      expect(find.byKey(const Key('boton-usar-punto')), findsOneWidget);
      Navigator.of(tester.element(find.byKey(const Key('boton-usar-punto'))))
          .pop();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('boton-pedir-ofertas')), findsNothing);
      await tocar(tester, 'senalar-destino');
      // Se abre en la recogida: ahí no vale.
      await tocar(tester, 'boton-usar-punto');
      expect(find.textContaining('Ahora marca la recogida'), findsOneWidget);
      await senalarEnMapa(tester);
      await escribirReferencia(tester, 'Portal azul');
      await tocar(tester, 'boton-pedir-ofertas');
      expect(pedidos.pedidos.values.single.destino, 'Casa de mi hermana');
      expect(pedidos.pedidos.values.single.destinoPunto, isNotNull);
    },
  );

  testWidgets('sin internet, el destino se señala igual', (tester) async {
    movil(tester);
    final pedidos = PedidosFalso();
    await abrirPedir(tester, pedidos: pedidos, geo: GeoFalso()..sinRed = true);
    await escribirDestino(tester, 'Hospital');
    await tocar(tester, 'boton-pedir-ofertas');
    expect(pedidos.pedidos.values.single.destinoPunto, isNotNull);
  });

  testWidgets(
    'sin mapa en el teléfono se pide con lo escrito, y nunca con la recogida por destino',
    (tester) async {
      movil(tester);
      final pedidos = PedidosFalso();
      await abrirPedir(
        tester,
        pedidos: pedidos,
        mapa: ArchivoMapaFalso(url: null),
      );
      await escribirDestino(tester, 'Hospital', senalar: false);
      await tocar(tester, 'boton-pedir-ofertas');
      final p = pedidos.pedidos.values.single;
      expect(p.destino, 'Hospital');
      expect(p.destinoPunto, isNull);
    },
  );

  testWidgets('un punto fuera de Cuba no se puede usar', (tester) async {
    movil(tester);
    await arrancar(
      tester,
      AuthFalso(conSesion: AuthFalso.yunior),
      gps: GpsFalso()..lectura = const LecturaGps(LatLng(23.39, -81.5), 12),
    );
    await irAPedir(tester);
    await escribirDestino(tester, 'Hospital', senalar: false);
    for (var i = 0; i < 6; i++) {
      await tester.drag(find.byType(FlutterMap), const Offset(0, 300));
    }
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(find.text('Ese punto está fuera de Cuba.'), findsOneWidget);
    await tocar(tester, 'boton-usar-punto');
    expect(find.byKey(const Key('boton-usar-punto')), findsOneWidget);
  });

  test('el destino no puede ser el mismo punto que la recogida', () {
    final b =
        Borrador(
            repositorio: PedidosFalso(),
            nuevoId: () => 'n1',
            ahora: DateTime.now,
          )
          ..recogida = _sale
          ..irA('Casa', punto: _sale);
    expect(b.falta, contains('mismo punto'));
    b.irA('Casa', punto: _va);
    expect(b.falta, isNull);
  });

  testWidgets('junto a la referencia se dice quién la ve', (tester) async {
    movil(tester);
    await abrirPedir(tester);
    await escribirDestino(tester, 'Hospital');
    await tocar(tester, 'opcion-referencia');
    expect(find.text('Solo lo ve el conductor que elijas.'), findsOneWidget);
  });
}
