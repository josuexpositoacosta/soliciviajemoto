/// La sesión con la hora del teléfono mal puesta: ni deja de funcionar, ni gasta datos sin parar, ni echa a nadie.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:soliciviajemoto/core/fallos.dart';
import 'package:soliciviajemoto/core/red/cliente_http.dart';
import 'package:soliciviajemoto/core/red/sesion_al_dia.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    show PostgrestException, SupabaseClient;

const _id = '8ccaa7af-909f-44e7-84cb-67cdccb56be6';

/// Lo que dura una sesión.
const _dura = Duration(hours: 1);

// Sin testWidgets: se usa la red de verdad, contra un servidor en esta misma máquina.
void main() {
  late HttpServer servidor;
  late ClientePocosDatos red;
  late SupabaseClient supabase;

  /// Lo que le falta al reloj del teléfono para la hora del servidor.
  late Duration desfase;

  /// Los tokens que el servidor da por buenos. null: todos.
  Set<String>? valen;
  late int dadas;
  late int renovadas;

  /// Cuántas renovaciones corta la red.
  late int cortes;
  final pedidas = <String>[];
  final cuerpos = <String>[];

  DateTime hora() => DateTime.now().add(desfase);

  Map<String, dynamic> sesion(int n) {
    String parte(Object o) =>
        base64Url.encode(utf8.encode(jsonEncode(o))).replaceAll('=', '');
    final vence = hora().add(_dura).millisecondsSinceEpoch ~/ 1000;
    return {
      'access_token': [
        parte({'alg': 'ES256', 'typ': 'JWT'}),
        parte({'sub': _id, 'role': 'authenticated', 'exp': vence, 'n': n}),
        'firma',
      ].join('.'),
      'token_type': 'bearer',
      'expires_in': _dura.inSeconds,
      'expires_at': vence,
      'refresh_token': 'otra-$n',
      'user': {
        'id': _id,
        'aud': 'authenticated',
        'created_at': '2026-12-22T00:00:00Z',
        'app_metadata': <String, dynamic>{},
        'user_metadata': <String, dynamic>{},
      },
    };
  }

  setUp(() async {
    desfase = Duration.zero;
    valen = null;
    dadas = renovadas = cortes = 0;
    pedidas.clear();
    cuerpos.clear();
    servidor = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    servidor.listen((r) async {
      r.response.headers
        ..date = hora()
        ..contentType = ContentType.json;
      final cuerpo = await utf8.decodeStream(r);
      if (r.uri.path == '/auth/v1/token') {
        if (cortes > 0) {
          cortes--;
          (await r.response.detachSocket(writeHeaders: false)).destroy();
          return;
        }
        renovadas++;
        final nueva = sesion(++dadas);
        // Solo sirve la última, salvo que la prueba diga que ninguna.
        if (valen?.isNotEmpty ?? false) {
          valen = {nueva['access_token'] as String};
        }
        r.response.write(jsonEncode(nueva));
      } else {
        final token = r.headers
            .value('authorization')!
            .replaceFirst('Bearer ', '');
        pedidas.add(token);
        cuerpos.add(cuerpo);
        if (valen?.contains(token) ?? true) {
          r.response.write('{"estado":"en_revision"}');
        } else {
          r.response
            ..statusCode = 401
            ..write(
              '{"code":"PGRST303","message":"JWT expired","details":null,"hint":null}',
            );
        }
      }
      await r.response.close();
    });
    red = ClientePocosDatos();
    supabase = SupabaseClient(
      'http://127.0.0.1:${servidor.port}',
      'clave',
      httpClient: red,
    );
    mantenerSesionAlDia(red, supabase.auth);
  });

  tearDown(() async {
    await supabase.dispose();
    red.close();
    await servidor.close(force: true);
    ponerEnHora(DateTime.now());
  });

  Future<void> entrar() => supabase.auth.recoverSession(jsonEncode(sesion(0)));
  Future<dynamic> avisar() =>
      supabase.rpc<dynamic>('avisar_pago', params: {'p_id': 'inventado'});

  test(
    'caducada sin que el teléfono lo sepa: renueva y repite una vez',
    () async {
      await entrar();
      valen = {'la siguiente'};
      expect(await avisar(), {'estado': 'en_revision'});
      expect((renovadas, pedidas.length), (1, 2));
      expect(pedidas.last, isNot(pedidas.first));
      // Lo que se manda es lo mismo.
      expect(cuerpos, everyElement('{"p_id":"inventado"}'));
      await avisar();
      expect((renovadas, pedidas.length), (1, 3));
    },
  );

  test('varias a la vez: se renueva una sola vez', () async {
    await entrar();
    valen = {'la siguiente'};
    await Future.wait([avisar(), avisar(), avisar()]);
    expect(renovadas, 1);
  });

  test('si sigue igual no insiste, dice lo de la fecha y nadie sale', () async {
    await entrar();
    valen = {};
    for (var i = 0; i < 3; i++) {
      final fallo = await avisar().then<Object?>(
        (_) => null,
        onError: (Object e) => e,
      );
      expect(fallo, isA<PostgrestException>());
      expect(Fallo.de(fallo!).mensaje, contains('la fecha y la hora'));
    }
    expect((renovadas, pedidas.length), (1, 4));
    expect(supabase.auth.currentSession, isNotNull);
  });

  test(
    'sin poder renovar no se pierde la sesión ni se dice que se acabó',
    () async {
      await entrar();
      valen = {'la siguiente'};
      final antes = supabase.auth.currentSession?.accessToken;
      red.renovarSesion = (_) async => throw const SocketException('sin red');
      await expectLater(
        avisar(),
        throwsA(predicate((e) => Fallo.de(e!) == Fallo.red)),
      );
      expect(supabase.auth.currentSession?.accessToken, antes);
    },
  );

  test('si se cortó al renovar, la siguiente petición renueva', () async {
    await entrar();
    valen = {'la siguiente'};
    // Más que lo que insiste la librería.
    cortes = 1000;
    await expectLater(
      avisar(),
      throwsA(predicate((e) => Fallo.de(e!) == Fallo.red)),
    );
    cortes = 0;
    expect(await avisar(), {'estado': 'en_revision'});
    expect(renovadas, 1);
    expect(supabase.auth.currentSession, isNotNull);
  }, timeout: const Timeout(Duration(minutes: 2)));

  for (final (nombre, horas) in [('adelantado', -2), ('atrasado', 2)]) {
    test('con el reloj $nombre no se renueva en cada petición', () async {
      desfase = Duration(hours: horas);
      await entrar();
      for (var i = 0; i < 5; i++) {
        await avisar();
      }
      expect(renovadas, lessThanOrEqualTo(1));
      expect(pedidas, hasLength(5));
    });
  }
}
