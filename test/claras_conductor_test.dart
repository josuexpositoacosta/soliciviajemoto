/// El inicio del conductor: una solicitud servida cada vez, y lo que hay mientras espera.
library;

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/core/hora_cuba.dart';
import 'package:soliciviajemoto/features/pedidos/domicilio.dart';
import 'package:soliciviajemoto/features/pedidos/pedido.dart';
import 'package:soliciviajemoto/features/pedidos/solicitudes_conductor.dart'
    show cobroTexto;

import 'conductor_test.dart' show conductor, deslizar;
import 'domicilio_ofertar_test.dart' show paquete;
import 'falsos.dart';
import 'inicio_test.dart' as inicio;
import 'pedidos_falso.dart';
import 'pedir_test.dart' show tocar;
import 'solicitudes_mapa_test.dart' show cerca, clave, lejos;
import 'te_eligio_test.dart' show paraMi;

SolicitudCercana _s(String id, {Domicilio? domicilio, LatLng en = cerca}) =>
    SolicitudCercana(
      id: id,
      distancia: 600,
      caducaEn: DateTime(2100),
      referencia: 'Portal de $id',
      destino: domicilio == null ? 'Destino de $id' : null,
      recogida: en,
      destinoPunto: const LatLng(22.3700, -79.9605),
      domicilio: domicilio,
    );

/// El reloj de las pruebas empieza el 31-12-2014 a las 7 de la noche, en Cuba.
Map<String, dynamic> _actividad(
  String id,
  String nombre,
  double lat,
  String empieza,
  String acaba,
) => {
  'id': id,
  'nombre': nombre,
  'tipo': 'Deporte',
  'icono': 'deporte',
  'sitio': 'Estadio',
  'lat': lat,
  'lon': -79.9647,
  'empieza': empieza,
  'acaba': acaba,
};

final _filas = [
  _actividad(
    'a0',
    'Ya acabó',
    22.4068,
    '2014-12-31T14:00:00Z',
    '2014-12-31T18:00:00Z',
  ),
  _actividad(
    'a1',
    'Fiesta lejos',
    22.5000,
    '2014-12-31T23:00:00Z',
    '2015-01-01T04:00:00Z',
  ),
  _actividad(
    'a2',
    'Juego de pelota',
    22.4200,
    '2014-12-31T23:30:00Z',
    '2015-01-01T03:00:00Z',
  ),
  _actividad(
    'a3',
    'La de mañana',
    22.4069,
    '2015-01-01T19:00:00Z',
    '2015-01-01T22:00:00Z',
  ),
];

/// Las funciones encendidas y la lista de actividades que ya bajó.
Map<String, Object> _memoria({bool negocios = true, bool actividades = true}) =>
    {
      'copia.funciones': jsonEncode({
        'usuario': 'u1',
        'datos': {
          'v': '1',
          'domicilio': <String, dynamic>{},
          if (negocios) 'negocios': <String, dynamic>{},
          if (actividades) 'actividades': <String, dynamic>{},
        },
      }),
      'copia.actividades': jsonEncode({
        'usuario': 'u1',
        'datos': {
          'datos': {'v': 'v1', 'filas': _filas},
        },
      }),
    };

Future<void> _refrescar(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 61));
  await tester.pumpAndSettle();
}

void main() {
  late List<int> deLaMaquina;

  setUpAll(letraReal);

  setUp(() {
    deLaMaquina = cambiosDeHora;
    cambiosDeHora = const [-300];
  });
  tearDown(() => cambiosDeHora = deLaMaquina);

  test('un domicilio dice cuánto se cobra, a quién se lleva y quién paga', () {
    String de(int? cobro, PagaEnvio paga) =>
        cobroTexto(Domicilio(tipo: 'Paquete', cobro: cobro, paga: paga));
    expect(
      de(1500, PagaEnvio.manda),
      'Cobras 1\u00A0500 CUP y se los llevas a quien manda',
    );
    expect(de(1500, PagaEnvio.recibe), endsWith('lo paga quien recibe'));
    expect(de(null, PagaEnvio.recibe), startsWith('Solo cobras tu envío'));
    expect(de(null, PagaEnvio.manda), startsWith('No cobras al entregar'));
  });

  group('una servida', () {
    testWidgets('el refresco no cambia la que mira ni para la que da precio', (
      tester,
    ) async {
      movil(tester);
      final pedidos = PedidosFalso()
        ..cercanas = [_s('s1'), _s('s2', en: lejos)];
      await conductor(tester, pedidos, memoria: {'oferta_precio': 200.0});
      await tocar(tester, 'solicitud-siguiente');
      expect(clave('ficha-s2'), findsOneWidget);

      // Una que le eligió, otra más cerca, y las de antes al revés.
      pedidos.cercanas = [paraMi(), _s('s0'), _s('s2', en: lejos), _s('s1')];
      await _refrescar(tester);
      expect(clave('ficha-s2'), findsOneWidget);
      expect(find.text('Te eligió a ti, a 900 m · ver'), findsOneWidget);

      await tocar(tester, 'ofrecer-en-mapa');
      expect(find.text('Portal de s2'), findsOneWidget);
      pedidos.cercanas = [paraMi(), _s('s1'), _s('s2', en: lejos)];
      await _refrescar(tester);
      expect(find.text('Portal de s2'), findsOneWidget);
      await tocar(tester, 'boton-enviar-oferta');
      expect(pedidos.ofertasEnviadas.values.single.solicitudId, 's2');
    });

    testWidgets('la que mira se cierra: no se pone otra hasta que la pide', (
      tester,
    ) async {
      movil(tester);
      final pedidos = PedidosFalso()..cercanas = [_s('s1'), _s('s2')];
      await conductor(tester, pedidos);
      pedidos.cercanas = [_s('s2')];
      await _refrescar(tester);
      expect(clave('ya-no-esta'), findsOneWidget);
      expect(clave('ofrecer-en-mapa'), findsNothing);
      // Tampoco al minuto siguiente.
      await _refrescar(tester);
      expect(clave('ya-no-esta'), findsOneWidget);
      await tocar(tester, 'ver-otra');
      expect(clave('ficha-s2'), findsOneWidget);
      expect(clave('ya-no-esta'), findsNothing);
    });

    testWidgets('deslizar pasa, y da la vuelta', (tester) async {
      movil(tester);
      await conductor(
        tester,
        PedidosFalso()..cercanas = [_s('s1'), _s('s2'), _s('s3')],
      );
      await deslizar(tester, -200);
      expect(clave('ficha-s2'), findsOneWidget);
      await deslizar(tester, 200);
      await deslizar(tester, 200);
      expect(clave('ficha-s3'), findsOneWidget);
      expect(find.text('3 de 3'), findsOneWidget);
    });

    testWidgets('«Servicios» y «Necesito ayuda» siguen a un toque', (
      tester,
    ) async {
      movil(tester);
      await conductor(
        tester,
        PedidosFalso()..cercanas = [_s('s1')],
        memoria: _memoria(),
      );
      expect(clave('ir-negocios'), findsNothing);
      expect(clave('gente-hoy'), findsNothing);
      await tocar(tester, 'mas-servicios');
      expect(clave('servicio-negocios'), findsOneWidget);
      expect(clave('servicio-actividades'), findsOneWidget);
    });
  });

  testWidgets('la lista: el filtro esconde, lo dice, y al salir se quita', (
    tester,
  ) async {
    movil(tester);
    await conductor(
      tester,
      PedidosFalso()..cercanas = [_s('v1'), _s('d1', domicilio: paquete)],
      memoria: _memoria(),
      lista: true,
    );
    expect(find.text('2 cerca'), findsOneWidget);
    await tester.tap(find.text('Domicilios'));
    await tester.pumpAndSettle();
    expect(find.text('1 cerca'), findsOneWidget);
    expect(clave('solicitud-v1'), findsNothing);
    expect(clave('solicitud-d1'), findsOneWidget);
    await tocar(tester, 'ver-mapa');
    // Se sirven todas.
    expect(find.text('1 de 2'), findsOneWidget);
    await tocar(tester, 'ver-lista');
    expect(find.text('2 cerca'), findsOneWidget);
    expect(clave('solicitud-v1'), findsOneWidget);
    // Tocar una la sirve.
    await tocar(tester, 'solicitud-d1');
    expect(clave('ficha-d1'), findsOneWidget);
    expect(find.text('Paso'), findsOneWidget);
  });

  testWidgets('la lista: sin ninguna de esas, lo dice', (tester) async {
    movil(tester);
    await conductor(
      tester,
      PedidosFalso()..cercanas = [_s('v1')],
      memoria: _memoria(),
      lista: true,
    );
    await tester.tap(find.text('Domicilios'));
    await tester.pumpAndSettle();
    expect(find.text('Ahora no hay domicilios cerca.'), findsOneWidget);
  });

  group('mientras espera', () {
    Future<List<String>> esperar(
      WidgetTester tester, {
      Map<String, Object>? memoria,
      bool disponible = true,
      double escala = 1,
    }) async {
      final llamadas = <String>[];
      await arrancar(
        tester,
        AuthFalso(conSesion: AuthFalso.yunior),
        perfil: inicio.conductor()..disponible = disponible,
        pedidos: PedidosFalso(),
        memoria: memoria ?? _memoria(),
        actividades: (funcion, _) async {
          llamadas.add(funcion);
          return null;
        },
        escalaTexto: escala,
      );
      return llamadas;
    }

    testWidgets('el sitio con gente más cercano, sin pedir nada, y «Cómo '
        'llegar»', (tester) async {
      movil(tester);
      final llamadas = await esperar(tester);
      expect(find.text('Esperando viajes'), findsOneWidget);
      expect(find.text('Juego de pelota'), findsOneWidget);
      expect(find.text('Hoy, dónde hay gente'), findsOneWidget);
      expect(find.textContaining('Termina'), findsOneWidget);
      for (final t in ['Ya acabó', 'Fiesta lejos', 'La de mañana']) {
        expect(find.text(t), findsNothing, reason: t);
      }
      expect(clave('ir-actividades'), findsOneWidget);
      expect(clave('ir-negocios'), findsOneWidget);
      expect(clave('mas-servicios'), findsNothing);
      expect(llamadas, isEmpty);
      await tocar(tester, 'como-llegar-gente');
      expect(clave('fila-camino'), findsOneWidget);
      expect(llamadas, isEmpty);
    });

    testWidgets('solo sale lo encendido', (tester) async {
      movil(tester);
      await esperar(tester, memoria: _memoria(actividades: false));
      expect(clave('gente-hoy'), findsNothing);
      expect(clave('ir-actividades'), findsNothing);
      expect(clave('ir-negocios'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await esperar(tester, memoria: const {});
      expect(clave('ir-negocios'), findsNothing);
      expect(clave('sin-solicitudes'), findsOneWidget);
    });

    for (final tema in Brightness.values) {
      for (final escala in [1.4, 2.0]) {
        testWidgets(
          'cabe a 360 × 760: letra ${(escala * 100).round()} %, ${tema.name}',
          (tester) async {
            movil(tester, alto: 760);
            tester.platformDispatcher.platformBrightnessTestValue = tema;
            addTearDown(
              tester.platformDispatcher.clearPlatformBrightnessTestValue,
            );
            void mide(List<String> claves) {
              expect(tester.takeException(), isNull);
              for (final k in claves) {
                final t = tester.getSize(
                  find.byKey(Key(k), skipOffstage: false),
                );
                expect(t.height, greaterThanOrEqualTo(48), reason: k);
                expect(t.width, greaterThanOrEqualTo(48), reason: k);
              }
            }

            await esperar(tester, escala: escala, disponible: false);
            expect(find.text('Ahora no te ven').hitTestable(), findsOneWidget);
            expect(
              clave('interruptor-disponible').hitTestable(),
              findsOneWidget,
            );
            mide(['interruptor-disponible', 'ir-actividades', 'ir-negocios']);
            await tester.pumpWidget(const SizedBox());
            await esperar(tester, escala: escala);
            mide([
              'boton-actualizar-solicitudes',
              'gente-hoy',
              'como-llegar-gente',
              'ir-actividades',
              'ir-negocios',
            ]);
          },
        );
      }
    }
  });
}
