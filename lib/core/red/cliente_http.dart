import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

/// Cliente HTTP para mala conexión: pocas conexiones y reutilizadas (abrir cada una cuesta varios KB de cifrado), y
/// ninguna llamada colgada sin fin.
class ClientePocosDatos extends http.BaseClient {
  new({
    this.plazo = const Duration(seconds: 30),
    this.paciencia = const Duration(milliseconds: 1500),
  });

  /// Sin respuesta en este tiempo, la conexión se da por muerta.
  final Duration plazo;

  /// Lo que se espera a que termine otra llamada antes de abrir la segunda conexión. Abrirla cuesta unos 5 KB y varios
  /// viajes de ida y vuelta: al arrancar, esperar suele ser además más rápido.
  final Duration paciencia;

  /// Dos: una llamada lenta no para a las demás.
  static const conexiones = 2;

  IOClient _cliente = _nuevo();

  static IOClient _nuevo() => IOClient(
    HttpClient()
      ..maxConnectionsPerHost = conexiones
      // Más que lo que pasa entre dos consultas del mapa (una por minuto): con 60 s justos se abriría otra cada vez, unos 5 KB.
      ..idleTimeout = const Duration(seconds: 90)
      ..connectionTimeout = const Duration(seconds: 15),
  );

  int _enVuelo = 0;
  Completer<void>? _alguna;

  /// Espera a que no haya ninguna en vuelo, o a que se acabe la [paciencia], y ocupa el sitio en el mismo paso: si no, las
  /// que esperan saldrían todas a la vez. Devuelve cómo soltarlo.
  Future<void Function()> _turno() async {
    final reloj = Stopwatch()..start();
    while (_enVuelo > 0) {
      final queda = paciencia - reloj.elapsed;
      if (queda <= Duration.zero) break;
      await (_alguna ??= Completer()).future.timeout(queda, onTimeout: () {});
    }
    return _ocupar();
  }

  /// Cuenta una llamada en vuelo; lo que devuelve la da por terminada, y repetirlo no hace nada.
  void Function() _ocupar() {
    _enVuelo++;
    Timer? limite;
    var suelta = false;
    void soltar() {
      if (suelta) return;
      suelta = true;
      limite?.cancel();
      _enVuelo--;
      final esperan = _alguna;
      _alguna = null;
      esperan?.complete();
    }

    // Por si nadie llega a leer la respuesta.
    limite = Timer(plazo * 2, soltar);
    return soltar;
  }

  static Stream<List<int>> _hastaElFinal(
    Stream<List<int>> cuerpo,
    void Function() soltar,
  ) async* {
    try {
      yield* cuerpo;
    } finally {
      soltar();
    }
  }

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final soltar = await _turno();
    final cliente = _cliente;
    try {
      final r = await cliente.send(request).timeout(plazo);
      // La conexión no queda libre hasta leer la respuesta entera.
      return http.StreamedResponse(
        _hastaElFinal(r.stream, soltar),
        r.statusCode,
        contentLength: r.contentLength,
        request: r.request,
        headers: r.headers,
        isRedirect: r.isRedirect,
        persistentConnection: r.persistentConnection,
        reasonPhrase: r.reasonPhrase,
      );
    } on TimeoutException {
      soltar();
      // Cerrar es la única forma de soltar la conexión colgada, que ocuparía uno de los dos sitios.
      if (identical(cliente, _cliente)) _cliente = _nuevo();
      cliente.close();
      throw http.ClientException('Sin respuesta del servidor', request.url);
    } on Object {
      soltar();
      rethrow;
    }
  }

  @override
  void close() => _cliente.close();
}
