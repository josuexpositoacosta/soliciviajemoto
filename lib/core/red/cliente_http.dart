import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

/// Cliente HTTP para mala conexión: pocas conexiones y reutilizadas (abrir cada una cuesta varios KB de cifrado), y
/// ninguna llamada colgada sin fin.
class ClientePocosDatos extends http.BaseClient {
  new({this.plazo = const Duration(seconds: 30)});

  /// Sin respuesta en este tiempo, la conexión se da por muerta.
  final Duration plazo;

  /// Dos: una llamada lenta no para a las demás.
  static const conexiones = 2;

  IOClient _cliente = _nuevo();

  static IOClient _nuevo() => IOClient(
    HttpClient()
      ..maxConnectionsPerHost = conexiones
      ..idleTimeout = const Duration(seconds: 60)
      ..connectionTimeout = const Duration(seconds: 15),
  );

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final cliente = _cliente;
    try {
      return await cliente.send(request).timeout(plazo);
    } on TimeoutException {
      // Cerrar es la única forma de soltar la conexión colgada, que ocuparía uno de los dos sitios.
      if (identical(cliente, _cliente)) _cliente = _nuevo();
      cliente.close();
      throw http.ClientException('Sin respuesta del servidor', request.url);
    }
  }

  @override
  void close() => _cliente.close();
}
