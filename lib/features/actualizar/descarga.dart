import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:soliciviajemoto/features/actualizar/indice.dart';
import 'package:soliciviajemoto/features/actualizar/parche.dart';

enum FalloDescarga {
  /// La conexión del teléfono. Lo bajado se queda para seguir.
  red,

  /// Hay red, pero ningún enlace tiene lo que se busca.
  enlaces,
  sinEspacio,

  /// Se paró a propósito. Lo bajado se queda.
  parada,
}

class DescargaFallida implements Exception {
  const new(this.fallo);

  final FalloDescarga fallo;

  @override
  String toString() => 'DescargaFallida(${fallo.name})';
}

/// Este enlace no sirve: se prueba el siguiente.
class _NoVale implements Exception {
  const new();
}

/// Baja de varios enlaces, por orden: si uno falla, el siguiente. Solo https, también al redirigir, y nunca más bytes de
/// los anunciados. Lo que baja no se da por bueno hasta comprobar su SHA-256.
class Descargador {
  new(this._cliente, {this.quieta = const Duration(seconds: 30)});

  final http.Client _cliente;

  /// Sin recibir nada en este tiempo, la conexión se da por perdida.
  final Duration quieta;

  static const _maximoSaltos = 5;

  Future<http.StreamedResponse> _pedir(
    Uri origen, {
    int desde = 0,
    Future<void>? parar,
  }) async {
    var uri = origen;
    for (var i = 0; i <= _maximoSaltos; i++) {
      if (!uri.isScheme('https')) throw const _NoVale();
      final p = http.AbortableRequest('GET', uri, abortTrigger: parar)
        ..followRedirects = false
        // Si no, el tamaño no sería el del archivo.
        ..headers['accept-encoding'] = 'identity';
      if (desde > 0) p.headers['range'] = 'bytes=$desde-';
      final r = await _cliente.send(p).timeout(quieta);
      if (const [301, 302, 303, 307, 308].contains(r.statusCode)) {
        _soltar(r);
        final a = Uri.tryParse(r.headers['location'] ?? '');
        if (a == null) throw const _NoVale();
        uri = uri.resolveUri(a);
        continue;
      }
      return r;
    }
    throw const _NoVale();
  }

  static void _soltar(http.StreamedResponse r) =>
      unawaited(r.stream.listen(null, onError: (_) {}).cancel());

  /// Prueba cada enlace hasta que uno sirva. Si ninguno, dice si fue la conexión o ellos.
  Future<T> _probar<T>(
    Iterable<Uri> enlaces,
    Future<T> Function(Uri enlace) hacer,
  ) async {
    var sinRed = false;
    for (final e in enlaces) {
      try {
        return await hacer(e);
      } on http.RequestAbortedException {
        throw const DescargaFallida(FalloDescarga.parada);
      } on _NoVale {
        continue;
      } on FormatException {
        continue;
      } on TimeoutException {
        sinRed = true;
      } on SocketException {
        sinRed = true;
      } on http.ClientException {
        sinRed = true;
      } on HandshakeException {
        continue;
      }
    }
    throw DescargaFallida(sinRed ? FalloDescarga.red : FalloDescarga.enlaces);
  }

  /// El primer índice que entienda y que [vale] acepte.
  Future<Indice> indice(Iterable<Uri> enlaces, bool Function(Indice) vale) =>
      _probar(enlaces, (e) async {
        final r = await _pedir(e);
        if (r.statusCode != 200 ||
            (r.contentLength ?? 0) > Indice.maximoBytes) {
          _soltar(r);
          throw const _NoVale();
        }
        final bytes = <int>[];
        await for (final t in r.stream.timeout(quieta)) {
          bytes.addAll(t);
          if (bytes.length > Indice.maximoBytes) throw const _NoVale();
        }
        final i = Indice.desde(bytes);
        if (!vale(i)) throw const _NoVale();
        return i;
      });

  /// Baja [que], que está junto a cada índice de [indices], a [destino]. Sigue lo que hubiera a medias, sea de este enlace
  /// o de otro: es el mismo archivo. Al completarse [parar] se corta al momento.
  Future<void> archivo({
    required Iterable<Uri> indices,
    required Bajable que,
    required File destino,
    void Function(int bajado)? avance,
    Future<void>? parar,
  }) async {
    if (destino.existsSync() && await _bueno(destino, que.huella)) return;
    final parcial = File('${destino.path}.bajando');
    destino.parent.createSync(recursive: true);
    try {
      await _probar(indices, (indice) async {
        var hay = parcial.existsSync() ? parcial.lengthSync() : 0;
        if (hay > que.huella.tamano) hay = 0;
        if (hay < que.huella.tamano) {
          await _bajar(
            indice.resolve(que.nombre),
            que,
            parcial,
            hay,
            avance,
            parar,
          );
        }
        if (!await _bueno(parcial, que.huella)) {
          // Puede venir mal de lo que ya había: el siguiente empieza de cero.
          parcial.deleteSync();
          throw const _NoVale();
        }
        parcial.renameSync(destino.path);
      });
    } on FileSystemException catch (e) {
      if (e.osError?.errorCode case 28 || 122) {
        throw const DescargaFallida(FalloDescarga.sinEspacio);
      }
      rethrow;
    }
  }

  Future<void> _bajar(
    Uri uri,
    Bajable que,
    File parcial,
    int hay,
    void Function(int)? avance,
    Future<void>? parar,
  ) async {
    final total = que.huella.tamano;
    final r = await _pedir(uri, desde: hay, parar: parar);
    var desde = hay;
    if (r.statusCode == 200) {
      // No sabe seguir: manda todo.
      desde = 0;
    } else if (r.statusCode != 206 ||
        !_sigue(r.headers['content-range'], hay, total)) {
      _soltar(r);
      // Que lo que hay a medias no estropee también el siguiente intento.
      if (r.statusCode == 416 && parcial.existsSync()) parcial.deleteSync();
      throw const _NoVale();
    }
    final largo = r.contentLength;
    if (largo != null && largo != total - desde) {
      _soltar(r);
      throw const _NoVale();
    }
    final salida = parcial.openSync(
      mode: desde == 0 ? FileMode.write : FileMode.append,
    );
    var bajado = desde;
    try {
      avance?.call(bajado);
      await for (final t in r.stream.timeout(quieta)) {
        if (bajado + t.length > total) throw const _NoVale();
        salida.writeFromSync(t);
        bajado += t.length;
        avance?.call(bajado);
      }
    } finally {
      salida.closeSync();
    }
    // Se cortó sin avisar: es la red.
    if (bajado < total) throw http.ClientException('cortado', uri);
  }

  static bool _sigue(String? rango, int desde, int total) {
    final m = RegExp(r'^bytes (\d+)-(\d+)/(\d+|\*)$').firstMatch(rango ?? '');
    return m != null &&
        m[1] == '$desde' &&
        m[2] == '${total - 1}' &&
        (m[3] == '*' || m[3] == '$total');
  }

  static Future<bool> _bueno(File f, Huella h) async =>
      f.lengthSync() == h.tamano && await _resumir(f.path) == h.sha256;
}

/// Suelta, para que no se lleve nada más al otro hilo.
Future<String> _resumir(String ruta) =>
    Isolate.run(() => resumirArchivo(ruta), debugName: 'resumen');

/// Con sus propias conexiones: bajar una APK no debe parar las consultas de la app.
final descargadorProvider = Provider<Descargador>((ref) {
  final cliente = IOClient(
    HttpClient()..connectionTimeout = const Duration(seconds: 15),
  );
  ref.onDispose(cliente.close);
  return Descargador(cliente);
});
