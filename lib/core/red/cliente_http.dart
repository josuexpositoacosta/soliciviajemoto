import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:soliciviajemoto/core/reloj.dart';

/// Cliente HTTP para mala conexión: pocas conexiones y reutilizadas (abrir cada una cuesta varios KB de cifrado), y
/// ninguna llamada colgada sin fin.
class ClientePocosDatos extends http.BaseClient {
  new({
    this.plazo = const Duration(seconds: 30),
    this.paciencia = const Duration(milliseconds: 1500),
    this.calma = const Duration(seconds: 1),
  });

  /// Sin respuesta en este tiempo, la conexión se da por muerta.
  final Duration plazo;

  /// Lo que se espera a que termine otra llamada antes de abrir la segunda conexión. Abrirla cuesta unos 5 KB y varios
  /// viajes de ida y vuelta: al arrancar, esperar suele ser además más rápido.
  final Duration paciencia;

  /// Lo que se espera tras la última respuesta antes de dar la red por libre.
  final Duration calma;

  /// El servidor acaba de contestar y no queda nada en vuelo: la conexión está abierta, y lo que no corre prisa puede ir
  /// por ella sin abrir otra.
  void Function()? alQuedarLibre;

  /// El servidor acaba de decir la hora: la del teléfono ya se sabe si va bien.
  void Function()? alMirarHora;

  /// El servidor dice que esa sesión caducó. Devuelve la nueva, o null si no hay otra. Lo que lance es el fallo.
  Future<String?> Function(String usado)? renovarSesion;
  Timer? _libre;

  void _avisarLibre(Uri url) {
    // Lo que se manda al quedar libre no vuelve a avisar.
    if (alQuedarLibre == null ||
        !url.path.contains('/rest/v1/') ||
        url.path.endsWith('/rpc/registrar_contactos')) {
      return;
    }
    _libre?.cancel();
    _libre = Timer(calma, () {
      if (_enVuelo == 0) alQuedarLibre?.call();
    });
  }

  /// Toda respuesta trae la hora del servidor; las de las fotos y el mapa pueden ser guardadas de antes.
  void _mirarHora(http.StreamedResponse r, Uri url) {
    final fecha = r.headers['date'];
    if (fecha == null ||
        !url.path.contains('/rest/v1/') &&
            !url.path.endsWith('/auth/v1/token')) {
      return;
    }
    try {
      ponerEnHora(HttpDate.parse(fecha));
      alMirarHora?.call();
    } on HttpException {
      // Sin entenderla, vale la que había.
    }
  }

  /// Dos: una llamada lenta no para a las demás.
  static const conexiones = 2;

  ({HttpClient red, IOClient cliente}) _actual = _nuevo();

  static ({HttpClient red, IOClient cliente}) _nuevo() {
    final red = HttpClient()
      ..maxConnectionsPerHost = conexiones
      // Más que lo que pasa entre dos consultas del mapa (una por minuto): con 60 s justos se abriría otra cada vez, unos 5 KB.
      ..idleTimeout = const Duration(seconds: 90)
      ..connectionTimeout = const Duration(seconds: 15);
    return (red: red, cliente: IOClient(red));
  }

  /// La red cambió o falló: las conexiones guardadas son de la de antes, y una petición por ellas se quedaría esperando
  /// hasta el [plazo]. Las que están en marcha terminan.
  void renovar() {
    final antes = _actual;
    _actual = _nuevo();
    antes.red.close();
  }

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

  /// Lo que supabase-dart cuenta del teléfono (sistema, núcleo y Dart): solo sirve para sus registros y son unos 190 bytes en
  /// cada petición.
  static const _deMas = 'X-Client-Info';

  static const _bearer = 'Bearer ';

  /// [peticion] otra vez, con la sesión renovada, si es que había caducado. El servidor no llegó a hacerla.
  Future<http.StreamedResponse> _repetir(
    http.Request peticion,
    http.StreamedResponse r,
  ) async {
    final cuerpo = await r.stream.toBytes();
    final usado = peticion.headers['Authorization'];
    final nueva =
        usado != null &&
            usado.startsWith(_bearer) &&
            utf8.decode(cuerpo, allowMalformed: true).contains('PGRST303')
        ? await renovarSesion?.call(usado.substring(_bearer.length))
        : null;
    if (nueva != null) {
      return await _mandar(
        http.Request(peticion.method, peticion.url)
          ..headers.addAll(peticion.headers)
          ..headers['Authorization'] = '$_bearer$nueva'
          ..bodyBytes = peticion.bodyBytes,
      );
    }
    return http.StreamedResponse(
      Stream.value(cuerpo),
      r.statusCode,
      contentLength: cuerpo.length,
      request: r.request,
      headers: r.headers,
      reasonPhrase: r.reasonPhrase,
    );
  }

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    request.headers.remove(_deMas);
    final r = await _mandar(request);
    return r.statusCode == 401 &&
            request is http.Request &&
            request.url.path.contains('/rest/v1/')
        ? await _repetir(request, r)
        : r;
  }

  Future<http.StreamedResponse> _mandar(http.BaseRequest request) async {
    final soltar = await _turno();
    final usado = _actual;
    try {
      final r = await usado.cliente.send(request).timeout(plazo);
      _mirarHora(r, request.url);
      // La conexión no queda libre hasta leer la respuesta entera.
      return http.StreamedResponse(
        _hastaElFinal(r.stream, () {
          soltar();
          if (r.statusCode < 300) _avisarLibre(request.url);
        }),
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
      if (identical(usado.red, _actual.red)) _actual = _nuevo();
      usado.cliente.close();
      throw http.ClientException('Sin respuesta del servidor', request.url);
    } on http.ClientException {
      soltar();
      // La otra guardada estará igual: que el siguiente intento no la pruebe.
      if (identical(usado.red, _actual.red)) renovar();
      rethrow;
    } on Object {
      soltar();
      rethrow;
    }
  }

  @override
  void close() {
    _libre?.cancel();
    _actual.cliente.close();
  }
}
