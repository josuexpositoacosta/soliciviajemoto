import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show Key;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/core/red/apertura.dart';
import 'package:soliciviajemoto/features/pedidos/pedidos_repositorio.dart';
import 'package:soliciviajemoto/features/pedidos/pedidos_supabase.dart';
import 'package:soliciviajemoto/features/ubicacion/ubicacion.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'conductor_test.dart' show cercana, conductor;
import 'falsos.dart';
import 'pedidos_falso.dart';
import 'pedir_test.dart' show tocar;

void main() {
  group('peticiones al abrir como conductor', () {
    late List<String> peticiones;
    late Map<String, dynamic>? junto;
    late bool hayRed;
    late SupabaseClient supabase;
    late SupabasePedidos pedidos;

    setUp(() async {
      peticiones = [];
      hayRed = true;
      junto = {
        'perfil': {'id': 'u1'},
        'viajes': <dynamic>[],
        'dia': [
          {
            'moneda': 'CUP',
            'viajes_hoy': 2,
            'ganado_hoy': 300,
            'viajes_semana': 5,
            'ganado_semana': 900,
          },
        ],
        'solicitudes': {
          'desde': [22.4, -79.96],
          'filas': [
            {
              'id': 's1',
              'distancia_m': 400,
              'caduca_en': '2100-01-01T00:00:00+00:00',
              'para_ti': true,
              'ventaja_s': 40,
            },
          ],
        },
      };
      supabase = SupabaseClient(
        'http://prueba.test',
        'clave',
        authOptions: const AuthClientOptions(autoRefreshToken: false),
        httpClient: MockClient((r) async {
          peticiones.add(r.url.pathSegments.last);
          if (!hayRed) throw http.ClientException('sin red');
          return http.Response(
            '[]',
            200,
            request: r,
            headers: {'content-type': 'application/json'},
          );
        }),
      );
      await supabase.auth.recoverSession(
        jsonEncode({
          'access_token': 'prueba',
          'token_type': 'bearer',
          'user': {'id': 'u1'},
        }),
      );
      pedidos = SupabasePedidos(
        supabase,
        Apertura(
          pedir: () async {
            peticiones.add('abrir_app');
            if (!hayRed) throw http.ClientException('sin red');
            return junto;
          },
        ),
      );
    });
    tearDown(() => supabase.dispose());

    /// Lo que piden el control y «Mi día».
    Future<void> abrir() => Future.wait([
      pedidos.viajesActuales(),
      pedidos.miDia(),
      pedidos.solicitudesAlAbrir().then(
        (r) async => r ?? await pedidos.solicitudesCercanas(),
      ),
    ]);

    test('todo sale de una; lo siguiente ya se pide aparte', () async {
      final antes = DateTime.now();
      final (viajes, dia, cerca) = await (
        pedidos.viajesActuales(),
        pedidos.miDia(),
        pedidos.solicitudesAlAbrir(),
      ).wait;
      expect(peticiones, ['abrir_app']);
      expect(viajes, isEmpty);
      expect(dia.single.hoy, 300);
      expect(cerca!.desde, const LatLng(22.4, -79.96));
      final s = cerca.lista!.single;
      expect(s.paraTi, isTrue);
      // La ventaja cuenta desde que se pidió, no desde que se leyó.
      expect(
        s.soloTuyaHasta!.difference(antes).inSeconds,
        inInclusiveRange(39, 41),
      );

      peticiones.clear();
      await abrir();
      expect(peticiones, unorderedEquals(_sueltas));
    });

    test('con algo en juego, los viajes se preguntan', () async {
      junto!.remove('viajes');
      await abrir();
      expect(peticiones, ['abrir_app', 'viaje_actual']);
    });

    test('disponible sin posición reciente: no se sabe', () async {
      junto!['solicitudes'] = <String, dynamic>{};
      final r = await pedidos.solicitudesAlAbrir();
      expect(r!.lista, isNull);
      expect(peticiones, ['abrir_app']);
    });

    test('con un servidor sin lo nuevo, o sin abrir_app, como antes', () async {
      junto = {
        'perfil': {'id': 'u1'},
      };
      await abrir();
      expect(peticiones, unorderedEquals(['abrir_app', ..._sueltas]));
    });

    test('si la apertura falla, se pide todo; sin red, sin conexión', () async {
      junto = null;
      await abrir();
      expect(peticiones, unorderedEquals(['abrir_app', ..._sueltas]));

      hayRed = false;
      await expectLater(
        pedidos.miDia(),
        throwsA(
          isA<PedidoFallido>().having(
            (e) => e.motivo,
            'motivo',
            MotivoFallo.sinRed,
          ),
        ),
      );
    });

    test('un corte en la apertura no deja sin lo demás', () async {
      hayRed = false;
      final viajes = pedidos.viajesActuales();
      hayRed = true;
      // La apertura ya había salido, sin red; lo suelto, no.
      expect(await viajes, isEmpty);
      expect(peticiones, ['abrir_app', 'viaje_actual']);
    });

    test('tras ofertar no vale lo de la apertura', () async {
      await pedidos.miDia();
      await pedidos.retirarOferta('o1');
      expect(await pedidos.solicitudesAlAbrir(), isNull);
    });
  });

  group('solicitudes de la apertura', () {
    // El GPS falso está en 22.4067, -79.9647.
    testWidgets('cerca de donde se buscaron, valen: no se piden', (
      tester,
    ) async {
      movil(tester, alto: 1600);
      final pedidos = PedidosFalso()
        ..alAbrir = (
          lista: [cercana('s1')],
          desde: const LatLng(22.411, -79.9647),
        );
      await conductor(tester, pedidos, lista: true);
      expect(find.byKey(const Key('solicitud-s1')), findsOneWidget);
      expect(pedidos.veces('cercanas'), 0);

      // Después, cada minuto, como siempre.
      await tester.pump(const Duration(seconds: 61));
      await tester.pumpAndSettle();
      expect(pedidos.veces('cercanas'), 1);
    });

    testWidgets('si está a más de 1 km, se piden otra vez, una', (
      tester,
    ) async {
      movil(tester, alto: 1600);
      final pedidos = PedidosFalso()
        ..alAbrir = (
          lista: [cercana('s1')],
          desde: const LatLng(22.42, -79.9647),
        )
        ..cercanas = [cercana('s2')];
      await conductor(tester, pedidos);
      expect(find.byKey(const Key('ficha-s1')), findsNothing);
      await tocar(tester, 'ver-otra');
      expect(find.byKey(const Key('ficha-s2')), findsOneWidget);
      expect(pedidos.veces('cercanas'), 1);
    });

    testWidgets('sin posición no dice que no hay; al mandarla, se piden', (
      tester,
    ) async {
      movil(tester, alto: 1600);
      final gps = GpsFalso()..flujo = StreamController<LecturaGps>.broadcast();
      final pedidos = PedidosFalso()..alAbrir = (lista: null, desde: null);
      await conductor(tester, pedidos, gps: gps);
      expect(pedidos.veces('cercanas'), 0);
      expect(find.textContaining('Buscando tu ubicación'), findsOneWidget);

      // Aunque pase el minuto y el servidor no encuentre nada.
      await tester.pump(const Duration(seconds: 61));
      await tester.pumpAndSettle();
      expect(pedidos.veces('cercanas'), 1);
      expect(find.textContaining('Buscando tu ubicación'), findsOneWidget);

      gps.flujo!.add(gps.lectura);
      await tester.pumpAndSettle();
      expect(pedidos.veces('cercanas'), 2);
      expect(find.text('Esperando viajes'), findsOneWidget);
    });
  });
}

const _sueltas = ['viaje_actual', 'mi_dia', 'solicitudes_cercanas'];
