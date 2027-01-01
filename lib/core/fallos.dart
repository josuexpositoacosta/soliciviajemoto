import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart'
    show AuthRetryableFetchException, PostgrestException;

/// Por qué falló algo que va por internet: la conexión del teléfono o el servicio de fuera.
enum Fallo {
  red,

  /// El teléfono tiene la fecha o la hora mal: ni la conexión segura ni la sesión valen.
  fecha,

  /// Demasiadas peticiones seguidas.
  espera,
  servidor;

  /// Solo es de red lo que no llegó a tener respuesta; cualquier otra cosa no se arregla activando los datos.
  factory de(Object error) => switch (error) {
    PostgrestException(code: 'PGRST303') => fecha,
    PostgrestException(code: 'PT429') => espera,
    HandshakeException() || AuthRetryableFetchException()
        when _certificadoPorFecha.hasMatch('$error') =>
      fecha,
    _ => _deRed(error) ? red : servidor,
  };

  static final _certificadoPorFecha = RegExp(
    'CERTIFICATE_VERIFY_FAILED.*(?:not yet valid|has expired)',
  );

  static bool _deRed(Object error) =>
      error is TimeoutException ||
      error is SocketException ||
      error is HandshakeException ||
      error is http.ClientException ||
      // No pudo renovar la sesión por falta de red.
      error is AuthRetryableFetchException;

  String get mensaje => switch (this) {
    red => 'Sin conexión. Activa los datos o el Wi-Fi e inténtalo de nuevo.',
    fecha => 'Mira la fecha y la hora de tu teléfono. Ponlas en automático en sus ajustes e inténtalo de nuevo.',
    espera => 'Espera un minuto e inténtalo de nuevo.',
    servidor => 'El servidor no responde bien. No es tu conexión: inténtalo dentro de un rato.',
  };

  @override
  String toString() => mensaje;
}
