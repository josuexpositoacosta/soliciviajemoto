import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:soliciviajemoto/features/auth/auth_repositorio.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show SupabaseClient;

const id = '8ccaa7af-909f-44e7-84cb-67cdccb56be6';

/// Un token inventado como los que dejaría `token_corto` (supabase/migrations): sin nombre, foto ni proveedor.
String tokenCorto() {
  String parte(Object o) =>
      base64Url.encode(utf8.encode(jsonEncode(o))).replaceAll('=', '');
  return [
    parte({'alg': 'ES256', 'typ': 'JWT'}),
    parte({
      'sub': id,
      'role': 'authenticated',
      'aud': 'authenticated',
      'exp': 4102444800,
      'iat': 1797996400,
      'email': 'yunior@prueba.test',
      'phone': '',
      'aal': 'aal1',
      'session_id': '4b938a09-5372-4177-a314-cfa292099ea2',
      'is_anonymous': false,
    }),
    'firma',
  ].join('.');
}

void main() {
  test(
    'con el token corto, el nombre y la foto salen del usuario guardado',
    () async {
      final supabase = SupabaseClient('http://127.0.0.1:9', 'clave');
      addTearDown(supabase.dispose);
      // Lo que devuelve el servidor al entrar o renovar, y lo que se guarda en el teléfono: el usuario va aparte del token.
      await supabase.auth.recoverSession(
        jsonEncode({
          'access_token': tokenCorto(),
          'token_type': 'bearer',
          'expires_in': 3600,
          'expires_at': 4102444800,
          'refresh_token': 'otra',
          'user': {
            'id': id,
            'aud': 'authenticated',
            'email': 'yunior@prueba.test',
            'created_at': '2026-12-22T00:00:00Z',
            'app_metadata': {'provider': 'google'},
            'user_metadata': {
              'full_name': 'Yunior Pérez',
              'avatar_url': 'https://prueba.test/foto.png',
            },
          },
        }),
      );
      final usuario = SupabaseAuthRepositorio(
        supabase,
        GoogleSignIn.instance,
      ).actual;
      expect(usuario?.id, id);
      expect(usuario?.nombre, 'Yunior Pérez');
      expect(usuario?.fotoUrl, 'https://prueba.test/foto.png');
      expect(usuario?.email, 'yunior@prueba.test');
    },
  );
}
