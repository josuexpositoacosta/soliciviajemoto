/// Las llamadas nuevas del viaje, contra un servidor que solo admite las firmas que tiene: el de hoy y el que viene.
library;

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/core/red/apertura.dart';
import 'package:soliciviajemoto/features/auxilio/auxilio_supabase.dart';
import 'package:soliciviajemoto/features/pedidos/pedidos_supabase.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Los nombres de los datos de cada función, separados por espacios: como los busca PostgREST.
const _hoy = {
  'enviar_posicion': {'p_lat p_lon', 'p_auxilio p_lat p_lon'},
  'aceptar_oferta': {'p_id'},
};
const _nuevo = {
  'enviar_posicion': {
    'p_lat p_lon',
    'p_auxilio p_lat p_lon',
    'p_auxilio p_lat p_lon p_viajes',
  },
  'aceptar_oferta': {'p_id', 'p_id p_sin_senal'},
};

const _punto = LatLng(22.4, -79.96);

Map<String, dynamic> _solicitud(String id, String estado) => {
  'id': id,
  'estado': estado,
  'caduca_en': '2100-01-01T00:00:00+00:00',
};

void main() {
  late List<(String, Map<String, dynamic>)> llamadas;

  Future<SupabaseClient> servidor(Map<String, Set<String>> firmas) async {
    llamadas = [];
    final supabase = SupabaseClient(
      'http://prueba.test',
      'clave',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
      httpClient: MockClient((r) async {
        http.Response json(Object? cuerpo, int estado) => http.Response(
          jsonEncode(cuerpo),
          estado,
          request: r,
          headers: {'content-type': 'application/json'},
        );
        final nombre = r.url.pathSegments.last;
        final datos = r.body.isEmpty
            ? <String, dynamic>{}
            : jsonDecode(r.body) as Map<String, dynamic>;
        llamadas.add((nombre, datos));
        if (nombre == 'solicitudes') {
          return json([
            _solicitud('s1', 'abierta'),
            _solicitud('s2', 'asignada'),
          ], 200);
        }
        final firma = (datos.keys.toList()..sort()).join(' ');
        if (!firmas[nombre]!.contains(firma)) {
          return json({
            'code': 'PGRST202',
            'message': 'no está',
            'details': null,
            'hint': null,
          }, 404);
        }
        return nombre == 'aceptar_oferta'
            ? json([
                {
                  'id': 's1',
                  'estado': 'asignada',
                  'soy_conductor': false,
                  'nombre': 'Ana Inventada',
                  'telefono': null,
                  'precio': 150,
                  'moneda': 'CUP',
                  'recogida_en': '2100-01-01T00:00:00+00:00',
                  'lat': 22.4,
                  'lon': -79.9,
                },
              ], 200)
            : json(
                datos['p_viajes'] == null
                    ? null
                    : {
                        'cerrados': ['v2'],
                      },
                200,
              );
      }),
    );
    addTearDown(supabase.dispose);
    await supabase.auth.recoverSession(
      jsonEncode({
        'access_token': 'prueba',
        'token_type': 'bearer',
        'user': {'id': 'u1'},
      }),
    );
    return supabase;
  }

  for (final ayuda in [false, true]) {
    group('la posición ${ayuda ? 'con' : 'sin'} ayuda', () {
      test('con viajes, el servidor nuevo dice cuáles se cerraron', () async {
        final a = SupabaseAuxilio(await servidor(_nuevo));
        for (var i = 0; i < 2; i++) {
          final r = await a.enviarPosicion(
            _punto,
            ayuda: ayuda,
            viajes: ['v1', 'v2'],
          );
          expect(r.cerrados, ['v2']);
        }
        // Una por envío: ni un intento de más.
        expect(llamadas, hasLength(2));
      });

      test('el de hoy guarda la posición igual, y no se le insiste', () async {
        final a = SupabaseAuxilio(await servidor(_hoy));
        for (var i = 0; i < 3; i++) {
          final r = await a.enviarPosicion(
            _punto,
            ayuda: ayuda,
            viajes: ['v1'],
          );
          expect(r.cerrados, isEmpty);
        }
        expect(llamadas, hasLength(4));
        expect(
          llamadas.skip(1).any((l) => l.$2.containsKey('p_viajes')),
          isFalse,
        );
      });
    });
  }

  for (final sinVerse in [false, true]) {
    test(
      'aceptar, aunque no se vea ($sinVerse): con los dos servidores',
      () async {
        final nuevo = SupabasePedidos(await servidor(_nuevo));
        expect(
          (await nuevo.aceptarOferta('o1', aunqueNoSeVea: sinVerse)).id,
          's1',
        );
        expect(llamadas.single.$2, {'p_id': 'o1', 'p_sin_senal': sinVerse});

        final hoy = SupabasePedidos(await servidor(_hoy));
        for (var i = 0; i < 2; i++) {
          expect(
            (await hoy.aceptarOferta('o1', aunqueNoSeVea: sinVerse)).id,
            's1',
          );
        }
        expect(llamadas, hasLength(3));
        expect(llamadas.last.$2, {'p_id': 'o1'});
      },
    );
  }

  group('al abrir la app', () {
    Future<List<String>> enCurso(Map<String, dynamic> junto) async => [
      for (final s in await SupabasePedidos(
        await servidor(_hoy),
        Apertura(pedir: () async => junto),
      ).solicitudesEnCurso())
        s.id,
    ];

    test(
      'el servidor de hoy solo cuenta el pedido: los acordados se preguntan',
      () async {
        final ids = await enCurso({
          'perfil': {'id': 'u1'},
          'solicitud': _solicitud('s1', 'abierta'),
        });
        expect(ids, ['s1', 's2']);
        expect(llamadas.map((l) => l.$1), ['solicitudes']);
      },
    );

    test('el nuevo los trae todos sin otra consulta', () async {
      final ids = await enCurso({
        'perfil': {'id': 'u1'},
        'solicitud': _solicitud('s1', 'abierta'),
        'acordados': [_solicitud('s2', 'asignada')],
      });
      expect(ids, ['s1', 's2']);
      expect(llamadas, isEmpty);
    });
  });
}
