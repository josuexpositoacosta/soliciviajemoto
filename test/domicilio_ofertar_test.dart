import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/features/pedidos/domicilio.dart';
import 'package:soliciviajemoto/features/pedidos/pedido.dart';
import 'package:soliciviajemoto/features/pedidos/pedidos_supabase.dart';
import 'package:soliciviajemoto/features/pedidos/solicitudes_conductor.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'conductor_test.dart' show conductor, darPrecio, deslizar;
import 'falsos.dart';
import 'pedidos_falso.dart';
import 'pedir_test.dart' show tocar;

const paquete = Domicilio(
  tipo: 'Paquete',
  icono: 'paquete',
  tamano: 'Cabe en una mochila',
  cobro: 1500,
  cerca: 'Calle Colón',
);

SolicitudCercana solicitud(String id, {Domicilio? domicilio}) =>
    SolicitudCercana(
      id: id,
      distancia: 600,
      caducaEn: DateTime(2100),
      referencia: 'Portal de $id',
      destino: domicilio == null ? 'Hospital' : null,
      nota: 'Dos pares de zapatos',
      recogida: const LatLng(22.4100, -79.9605),
      destinoPunto: const LatLng(22.3700, -79.9605),
      domicilio: domicilio,
    );

List<SolicitudCercana> muchas(int n) => [
  for (var i = 0; i < n; i++) solicitud('s$i'),
];

Finder clave(String k) => find.byKey(Key(k));

/// Como lo deja `CopiaLocal`: la función encendida.
final encendida = <String, Object>{
  'copia.funciones': jsonEncode({
    'usuario': 'u1',
    'datos': {'v': 'a', 'domicilio': <String, dynamic>{}},
  }),
};

/// Lo que hay que saber antes de ofertar. Con [subiendo], también lo que se ve al subir la hoja.
void seSabeTodo({bool subiendo = false}) {
  for (final t in [
    'Entregar en',
    'Cerca de Calle Colón',
    'Ganas por llevarlo. Lo paga quien manda',
    'Le cobras a quien recibe',
    'Se los llevas a quien manda',
  ]) {
    expect(find.text(t, skipOffstage: !subiendo), findsOneWidget, reason: t);
  }
  // Lo escrito por el cliente, solo si lo elige.
  for (final t in ['Dos pares de zapatos', 'Portal de']) {
    expect(find.textContaining(t, skipOffstage: false), findsNothing);
  }
  expect(
    find.textContaining(
      'Paquete · cabe en una mochila',
      skipOffstage: !subiendo,
    ),
    findsOneWidget,
  );
  expect(
    find.text('1\u00A0500 CUP', skipOffstage: !subiendo),
    findsNWidgets(2),
  );
}

Future<void> refrescar(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 61));
  await tester.pumpAndSettle();
}

Future<void> bajarHasta(WidgetTester tester, String k) async {
  await tester.scrollUntilVisible(
    clave(k),
    400,
    maxScrolls: 150,
    scrollable: find
        .descendant(
          of: clave('lista-solicitudes'),
          matching: find.byType(Scrollable),
        )
        .first,
  );
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(letraReal);

  test('al servidor se le dice tras cuál, y solo si la hay', () async {
    final cuerpos = <Object?>[];
    final supabase = SupabaseClient(
      'http://prueba.test',
      'clave',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
      httpClient: MockClient((r) async {
        cuerpos.add(r.body.isEmpty ? null : jsonDecode(r.body));
        return http.Response(
          '[{"id":"s1","distancia_m":400,"caduca_en":"2100-01-01T00:00:00Z","destino":"Hospital"}]',
          200,
          request: r,
          headers: {'content-type': 'application/json'},
        );
      }),
    );
    addTearDown(supabase.dispose);
    final pedidos = SupabasePedidos(supabase);
    final primera = await pedidos.solicitudesCercanas();
    await pedidos.solicitudesCercanas(tras: 's1');
    expect(cuerpos.first.toString(), isNot(contains('p_tras')));
    expect(cuerpos.last, {'p_tras': 's1'});
    // Una fila sin «domicilio» es un viaje, como siempre.
    expect(primera.single.domicilio, isNull);
    expect(primera.single.aDonde, 'Lo sabrás si te elige');
  });

  test('sin la calle lo dice, y no enseña un destino que no hay', () {
    const d = Domicilio(tipo: 'Paquete');
    expect(solicitud('s1', domicilio: d).aDonde, contains('en el mapa'));
  });

  group('la lista', () {
    testWidgets('el domicilio dice todo aunque la función esté apagada; el '
        'viaje sigue igual', (tester) async {
      movil(tester, alto: 1600);
      final pedidos = PedidosFalso()
        ..cercanas = [solicitud('d1', domicilio: paquete)];
      await conductor(tester, pedidos, lista: true);
      for (final t in [
        'Domicilio · Paquete · cabe en una mochila',
        'Cerca de Calle Maceo',
        'Entregar en: Cerca de Calle Colón',
        'Cobras 1\u00A0500 CUP y se los llevas a quien manda',
      ]) {
        expect(find.text(t), findsOneWidget, reason: t);
      }
      await tocar(tester, 'solicitud-d1');
      seSabeTodo(subiendo: true);
      await tocar(tester, 'ver-lista');
      pedidos.cercanas = [solicitud('v1')];
      await tocar(tester, 'boton-actualizar-solicitudes');
      expect(find.textContaining('Domicilio'), findsNothing);
      expect(find.textContaining('Cobras'), findsNothing);
      expect(find.text('Cerca de Calle Maceo'), findsOneWidget);
      expect(find.text('Llevar a: Cerca de Calle Maceo'), findsOneWidget);
    });

    testWidgets('sin cobro y pagando quien recibe', (tester) async {
      movil(tester, alto: 1600);
      final pedidos = PedidosFalso()
        ..cercanas = [
          solicitud(
            'd1',
            domicilio: const Domicilio(tipo: 'Comida', paga: PagaEnvio.recibe),
          ),
        ];
      await conductor(tester, pedidos, lista: true);
      expect(find.text('Solo cobras tu envío, a quien recibe'), findsOneWidget);
      expect(find.text('Domicilio · Comida'), findsOneWidget);
      await tocar(tester, 'solicitud-d1');
      expect(
        find.textContaining('Lo paga quien recibe', skipOffstage: false),
        findsOneWidget,
      );
      expect(find.text('nada', skipOffstage: false), findsOneWidget);
      expect(
        find.text('Se los llevas a quien manda', skipOffstage: false),
        findsNothing,
      );
    });

    testWidgets('de 20 en 20, sin repetidas y construyendo solo lo que se ve', (
      tester,
    ) async {
      movil(tester);
      final pedidos = PedidosFalso()..cercanas = muchas(45);
      await conductor(tester, pedidos, lista: true);
      expect(find.text('20+ cerca'), findsOneWidget);
      expect(pedidos.veces('cercanas'), 1);
      // Se alejó de la primera: ahora va detrás de la 19 y vuelve a venir.
      final todas = muchas(45);
      pedidos.cercanas = [...todas.sublist(1, 20), todas[0], ...todas.skip(20)];
      await bajarHasta(tester, 'solicitud-s44');
      expect(pedidos.llamadas.where((l) => l.startsWith('cercanas')), [
        'cercanas',
        'cercanas s19',
        'cercanas s38',
      ]);
      expect(find.text('45 cerca', skipOffstage: false), findsOneWidget);
      expect(
        find.byType(FilaSolicitud, skipOffstage: false).evaluate().length,
        lessThan(20),
      );
      // Al refrescar siguen todas.
      await refrescar(tester);
      expect(clave('solicitud-s44'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('si no llegan las siguientes, «Reintentar»', (tester) async {
      movil(tester);
      final pedidos = PedidosFalso()..cercanas = muchas(25);
      await conductor(tester, pedidos, lista: true);
      pedidos.fallos['cercanas'] = [sinRed];
      await bajarHasta(tester, 'reintentar-mas');
      expect(pedidos.veces('cercanas'), 2);
      await tocar(tester, 'reintentar-mas');
      await bajarHasta(tester, 'solicitud-s24');
      expect(pedidos.veces('cercanas'), 3);
    });

    testWidgets('30 de golpe, como a una app de antes: no se piden más', (
      tester,
    ) async {
      movil(tester);
      final pedidos = PedidosFalso()..porPagina = 30;
      pedidos.cercanas = muchas(30);
      await conductor(tester, pedidos, lista: true);
      expect(find.text('30 cerca'), findsOneWidget);
      await bajarHasta(tester, 'solicitud-s29');
      expect(pedidos.veces('cercanas'), 1);
    });
  });

  group('el mapa', () {
    testWidgets('lo dice todo, y «Paso» enseña a la siguiente', (tester) async {
      movil(tester);
      final pedidos = PedidosFalso()
        ..cercanas = [solicitud('d1', domicilio: paquete), solicitud('v1')];
      await conductor(tester, pedidos);
      seSabeTodo(subiendo: true);
      expect(
        find.bySemanticsLabel(RegExp('Recogida a 600 m de ti')),
        findsWidgets,
      );
      expect(find.text('Siguiente'), findsNothing);
      await tester.tap(find.text('Paso'));
      await tester.pumpAndSettle();
      expect(clave('ficha-v1'), findsOneWidget);
      // De un viaje no se pasa: se mira la siguiente.
      expect(find.text('Paso'), findsNothing);
      expect(find.text('Siguiente'), findsOneWidget);
      expect(find.textContaining('Domicilio'), findsNothing);
      expect(pedidos.veces('cercanas'), 1);
    });

    testWidgets('con una sola no hay a cuál pasar', (tester) async {
      movil(tester);
      await conductor(
        tester,
        PedidosFalso()..cercanas = [solicitud('d1', domicilio: paquete)],
      );
      expect(clave('ficha-d1'), findsOneWidget);
      expect(clave('solicitud-siguiente'), findsNothing);
    });

    testWidgets('al acercarse al final trae las siguientes sin mover la que '
        'mira', (tester) async {
      movil(tester);
      final pedidos = PedidosFalso()..cercanas = muchas(45);
      await conductor(tester, pedidos);
      expect(find.text('1 de 20+'), findsOneWidget);
      for (var i = 0; i < 17; i++) {
        await tocar(tester, 'solicitud-siguiente');
      }
      expect(clave('ficha-s17'), findsOneWidget);
      expect(find.text('18 de 40+'), findsOneWidget);
      expect(clave('ver-nuevas'), findsNothing);
      expect(pedidos.veces('cercanas'), 2);
    });

    testWidgets('una nueva que empuja fuera de la página a la que mira no se '
        'la quita', (tester) async {
      movil(tester);
      final pedidos = PedidosFalso()..cercanas = muchas(25);
      await conductor(tester, pedidos);
      await deslizar(tester, 200);
      expect(clave('ficha-s19'), findsOneWidget);
      pedidos.cercanas = [solicitud('n0'), ...muchas(25)];
      await refrescar(tester);
      expect(clave('ficha-s19'), findsOneWidget);
      expect(clave('ya-no-esta'), findsNothing);
      expect(clave('ver-nuevas'), findsOneWidget);
      // Y el refresco siguiente no pide cada vez más.
      final antes = pedidos.veces('cercanas');
      await refrescar(tester);
      expect(pedidos.veces('cercanas') - antes, 2);
      expect(clave('ficha-s19'), findsOneWidget);
    });
  });

  testWidgets('El precio: lo mismo antes y después de enviarla', (
    tester,
  ) async {
    movil(tester, alto: 1800);
    final pedidos = PedidosFalso()
      ..cercanas = [solicitud('d1', domicilio: paquete)];
    await conductor(
      tester,
      pedidos,
      lista: true,
      memoria: {'oferta_precio': 200.0},
    );
    await darPrecio(tester, 'd1');
    seSabeTodo();
    expect(find.textContaining('Recoges a 600 m · viaje de'), findsOneWidget);
    await tocar(tester, 'a-acordar');
    expect(find.textContaining('antes de recogerlo'), findsOneWidget);
    await tocar(tester, 'boton-enviar-oferta');
    expect(find.text('Precio enviado'), findsOneWidget);
    expect(pedidos.ofertasEnviadas.values.single.precio, isNull);
    seSabeTodo();
  });

  group('«Acepto domicilios»', () {
    bool encendido(WidgetTester tester) =>
        tester.widget<FilaInterruptor>(clave('interruptor-domicilios')).valor;

    testWidgets('con la función apagada no se ve', (tester) async {
      movil(tester);
      await conductor(tester, PedidosFalso());
      await tocar(tester, 'destino-2');
      expect(clave('boton-salir'), findsOneWidget);
      expect(clave('interruptor-domicilios'), findsNothing);
    });

    testWidgets('se guarda, y al volver la lista ya es otra', (tester) async {
      movil(tester);
      final pedidos = PedidosFalso()
        ..cercanas = [solicitud('d1', domicilio: paquete), solicitud('v1')];
      final perfil = await conductor(tester, pedidos, memoria: encendida);
      await tocar(tester, 'destino-2');
      expect(encendido(tester), isTrue);
      await tocar(tester, 'interruptor-domicilios');
      expect(perfil.aceptaDomicilios, isFalse);
      expect(encendido(tester), isFalse);
      expect(find.text('No te salen: solo ves viajes'), findsOneWidget);
      expect(pedidos.veces('cercanas'), 1);
      pedidos.cercanas = [solicitud('v1')];
      await tocar(tester, 'destino-0');
      expect(pedidos.veces('cercanas'), 2);
      // Miraba el domicilio: lo dice antes de poner otra.
      await tocar(tester, 'ver-otra');
      expect(clave('ficha-v1'), findsOneWidget);
    });

    testWidgets('sin internet lo dice y sigue como estaba; después, sí', (
      tester,
    ) async {
      movil(tester);
      final perfil = await conductor(
        tester,
        PedidosFalso(),
        memoria: encendida,
      );
      await tocar(tester, 'destino-2');
      perfil.falloDomicilios = http.ClientException('sin red');
      await tocar(tester, 'interruptor-domicilios');
      expect(encendido(tester), isTrue);
      expect(
        find.textContaining('Sigue encendido. Sin conexión'),
        findsOneWidget,
      );
      perfil.falloDomicilios = null;
      await tocar(tester, 'interruptor-domicilios');
      expect(encendido(tester), isFalse);
      expect(clave('fallo-domicilios'), findsNothing);
    });

    testWidgets('si se apagó mientras tanto, lo dice', (tester) async {
      movil(tester);
      final perfil = await conductor(
        tester,
        PedidosFalso(),
        memoria: encendida,
      );
      await tocar(tester, 'destino-2');
      perfil.falloDomicilios = const PostgrestException(
        message: 'x',
        code: 'PT410',
      );
      await tocar(tester, 'interruptor-domicilios');
      expect(find.text('Esto ya no está disponible'), findsOneWidget);
      expect(encendido(tester), isTrue);
    });
  });

  for (final tema in Brightness.values) {
    for (final (escala, alto) in [(1.4, 640.0), (1.4, 780.0), (2.0, 780.0)]) {
      testWidgets(
        'cabe: letra ${(escala * 100).round()} %, 360 × ${alto.round()}, '
        '${tema.name}',
        (tester) async {
          movil(tester, alto: alto);
          tester.platformDispatcher.platformBrightnessTestValue = tema;
          addTearDown(
            tester.platformDispatcher.clearPlatformBrightnessTestValue,
          );
          final perfil = await conductor(
            tester,
            PedidosFalso()
              ..cercanas = [
                solicitud('d1', domicilio: paquete),
                solicitud('d2', domicilio: paquete),
              ],
            memoria: {...encendida, 'oferta_precio': 200.0},
            escala: escala,
          );
          expect(clave('ofrecer-en-mapa').hitTestable(), findsOneWidget);
          expect(find.text('Paso').hitTestable(), findsOneWidget);
          expect(
            tester.getSize(clave('solicitud-siguiente')).height,
            greaterThanOrEqualTo(48),
          );
          expect(clave('que-se-lleva').hitTestable(), findsOneWidget);
          if (escala < 2) {
            // Cuánto cobra y a quién se lo lleva, sin subir la hoja.
            expect(clave('cobro-domicilio').hitTestable(), findsOneWidget);
          }
          expect(tester.takeException(), isNull);
          await tocar(tester, 'solicitud-siguiente');
          await tocar(tester, 'ver-lista');
          expect(clave('solicitud-d2'), findsOneWidget);
          expect(tester.takeException(), isNull);
          await darPrecio(tester, 'd2');
          expect(clave('boton-enviar-oferta').hitTestable(), findsOneWidget);
          expect(tester.takeException(), isNull);
          await tocar(tester, 'boton-volver');
          perfil.falloDomicilios = http.ClientException('sin red');
          await tocar(tester, 'destino-2');
          await tocar(tester, 'interruptor-domicilios');
          expect(clave('fallo-domicilios'), findsOneWidget);
          expect(tester.takeException(), isNull);
        },
      );
    }
  }
}
