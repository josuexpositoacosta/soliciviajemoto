import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart'
    show AuthRetryableFetchException;

/// Por qué falló algo que va por internet: la conexión del teléfono o el servicio de fuera.
enum Fallo {
  red,
  servidor;

  /// Solo es de red lo que no llegó a tener respuesta; cualquier otra cosa no se arregla activando los datos.
  factory de(Object error) =>
      error is TimeoutException ||
          error is SocketException ||
          error is HandshakeException ||
          error is http.ClientException ||
          // No pudo renovar la sesión por falta de red.
          error is AuthRetryableFetchException
      ? red
      : servidor;

  String get mensaje => switch (this) {
    red => 'Sin conexión. Activa los datos o el Wi-Fi e inténtalo de nuevo.',
    servidor => 'El servidor no responde bien. No es tu conexión: inténtalo dentro de un rato.',
  };
}
