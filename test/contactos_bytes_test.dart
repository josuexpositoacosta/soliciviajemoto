// Lo que cuesta abrir la app con y sin toques pendientes. Las cifras salen en el registro de las pruebas.
// ignore_for_file: avoid_print

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soliciviajemoto/core/red/cliente_http.dart';
import 'package:soliciviajemoto/features/uso/contactos.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  for (final toques in [0, 1, 10, 50]) {
    test('abrir con $toques toques pendientes', () async {
      SharedPreferences.setMockInitialValues({});
      final peticiones = <(String, int, int)>[];
      final conexiones = <int>{};
      final servidor = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      servidor.listen((p) async {
        final cuerpo = await p.fold<int>(0, (n, parte) => n + parte.length);
        var cabeceras = '${p.method} ${p.uri} HTTP/1.1\r\n\r\n'.length;
        p.headers.forEach((nombre, valores) {
          for (final v in valores) {
            cabeceras += '$nombre: $v\r\n'.length;
          }
        });
        peticiones.add((p.uri.path, cabeceras, cuerpo));
        conexiones.add(p.connectionInfo!.remotePort);
        if (p.uri.path.endsWith('registrar_contactos')) {
          p.response.statusCode = 204;
        } else {
          p.response.headers.contentType = ContentType.json;
          p.response.write(jsonEncode({'perfil': null}));
        }
        await p.response.close();
      });
      addTearDown(() => servidor.close(force: true));

      final red = ClientePocosDatos(calma: const Duration(milliseconds: 50));
      final supabase = SupabaseClient(
        'http://127.0.0.1:${servidor.port}',
        'k' * 208,
        httpClient: red,
        // Como el de una sesión de verdad.
        accessToken: () async => 't' * 1400,
      );
      final contactos = Contactos(
        usuario: () => 'u1',
        arranque: () async => null,
        enviar: (grupo) => supabase.rpc<void>(
          'registrar_contactos',
          params: {'p_contactos': grupo},
        ),
      );
      var envios = 0;
      red.alQuedarLibre = () {
        envios++;
        contactos.enviar().ignore();
      };
      for (var i = 0; i < toques; i++) {
        await contactos.apuntar(
          Medio.llamada,
          const Origen.ficha('abcdefghijkl'),
        );
      }
      expect(peticiones, isEmpty, reason: 'apuntar no usa la red');

      await supabase.rpc<dynamic>(
        'abrir_app',
        params: {'p_instalacion_id': 'x'},
      );
      await Future<void>.delayed(const Duration(milliseconds: 500));

      for (final (ruta, cabeceras, cuerpo) in peticiones) {
        print(
          'BYTES toques=$toques $ruta: cabeceras $cabeceras + cuerpo $cuerpo',
        );
      }
      print('BYTES toques=$toques conexiones=${conexiones.length}');
      expect(peticiones, hasLength(toques == 0 ? 1 : 2));
      expect(conexiones, hasLength(1), reason: 'no se abre otra');
      // Lo que se manda no vuelve a avisar.
      expect(envios, 1);
      red.close();
    });
  }
}
