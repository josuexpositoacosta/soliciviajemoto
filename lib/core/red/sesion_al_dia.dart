import 'dart:async';

import 'package:soliciviajemoto/core/red/cliente_http.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    show GoTrueClient, Session;

/// Lo que se deja entre una renovación pedida por el servidor y otra: una nueva vale una hora, así que antes no arregla nada.
const _entreRenovaciones = Duration(minutes: 5);

/// La librería decide con el reloj del teléfono cuándo caduca la sesión. Con la hora mal, o no la renueva nunca o la renueva en
/// cada petición. Aquí se le pone el vencimiento en la hora del teléfono, y si el servidor dice que caducó se renueva una vez.
void mantenerSesionAlDia(ClientePocosDatos red, GoTrueClient auth) {
  Session? vista;
  int? vence;
  void enHora() {
    final s = auth.currentSession;
    if (!identical(s, vista)) {
      vista = s;
      vence = s?.expiresAt;
    }
    final v = vence;
    if (s == null || v == null) return;
    s.expiresAt =
        delTelefono(DateTime.fromMillisecondsSinceEpoch(v * 1000))
            .millisecondsSinceEpoch ~/
        1000;
  }

  auth.onAuthStateChange.listen((_) => enHora(), onError: (Object _) {});

  final pasado = Stopwatch();
  Future<String?>? enMarcha;
  Future<String?> renovar() async {
    final nueva = (await auth.refreshSession()).session?.accessToken;
    // Solo cuenta la que se pudo: sin red no se renovó nada.
    pasado
      ..reset()
      ..start();
    return nueva;
  }

  red
    ..alMirarHora = enHora
    ..renovarSesion = (usado) async {
      final ahora = auth.currentSession?.accessToken;
      // Ya la renovó otra petición.
      if (ahora == null || ahora != usado) return ahora;
      if (enMarcha == null &&
          pasado.isRunning &&
          pasado.elapsed < _entreRenovaciones) {
        return null;
      }
      return await (enMarcha ??= renovar().whenComplete(() => enMarcha = null));
    };
}
