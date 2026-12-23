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

  /// Hay algo a medias y ningún enlace sabe seguirlo. Se guarda: empezar de nuevo gasta datos y lo decide la persona.
  noSigue,

  /// Lo bajado no era lo anunciado. Se borró; bajarlo otra vez también lo decide la persona.
  danada,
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

/// Este enlace no sabe seguir donde iba.
class _NoSigue extends _NoVale {
  const new();
}

/// Este enlace manda más de lo anunciado.
class _Sobra implements Exception {
  const new();
}

/// Baja de varios enlaces, por orden: si uno falla, el siguiente. Solo https, también al redirigir, y nunca más bytes de
/// los anunciados. Lo que baja no se da por bueno hasta comprobar su SHA-256.
class Descargador {
  new(this._cliente, {this.quieta = const Duration(seconds: 30)});

  final http.Client _cliente;

  /// Sin recibir nada en este tiempo, la conexión se da por perdida.
  final Duration quieta;

  /// Los que ya dieron un archivo que no era: se dejan para el final.
  final _malos = <Uri>{};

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
  ///
  /// Nunca baja dos veces lo mismo por su cuenta: si no se puede seguir, o lo bajado está mal, lanza
  /// [FalloDescarga.noSigue] o [FalloDescarga.danada]. Con [deCero] se tira lo que hubiera a medias.
  Future<void> archivo({
    required Iterable<Uri> indices,
    required Bajable que,
    required File destino,
    void Function(int bajado)? avance,
    Future<void>? parar,
    bool deCero = false,
  }) async {
    final total = que.huella.tamano;
    final parcial = File('${destino.path}.bajando');
    destino.parent.createSync(recursive: true);
    int aMedias() => parcial.existsSync() ? parcial.lengthSync() : 0;
    var noSigue = false;
    var habia = 0;
    try {
      if (destino.existsSync()) {
        if (await _bueno(destino, que.huella)) return;
        // Midiendo lo justo, a la persona se le dijo que ya no faltaba nada.
        final contado = destino.lengthSync() == total;
        destino.deleteSync();
        if (contado) throw const DescargaFallida(FalloDescarga.danada);
      }
      habia = aMedias();
      if (habia > 0 && (deCero || habia > total)) {
        parcial.deleteSync();
        habia = 0;
      }
      final orden = [
        ...indices.where((e) => !_malos.contains(e)),
        ...indices.where(_malos.contains),
      ];
      await _probar(orden, (indice) async {
        final hay = aMedias();
        var bien = true;
        try {
          if (hay < total) {
            await _bajar(
              indice.resolve(que.nombre),
              que,
              parcial,
              hay,
              avance,
              parar,
            );
          }
        } on _NoSigue {
          noSigue = true;
          rethrow;
        } on _Sobra {
          bien = false;
        }
        if (!bien || !await _bueno(parcial, que.huella)) {
          parcial.deleteSync();
          if (hay < total) _malos.add(indice);
          throw const DescargaFallida(FalloDescarga.danada);
        }
        parcial.renameSync(destino.path);
      });
    } on DescargaFallida catch (e) {
      // Si algo se avanzó, alguno sabe seguir: es la red.
      if (noSigue &&
          aMedias() <= habia &&
          (e.fallo == FalloDescarga.red || e.fallo == FalloDescarga.enlaces)) {
        throw const DescargaFallida(FalloDescarga.noSigue);
      }
      rethrow;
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
    final vale = hay == 0
        ? r.statusCode == 200
        : r.statusCode == 206 && _sigue(r.headers['content-range'], hay, total);
    if (!vale) {
      _soltar(r);
      // Tiene el archivo, pero mandaría otra vez lo que ya se bajó.
      if (hay > 0 && const [200, 206, 416].contains(r.statusCode)) {
        throw const _NoSigue();
      }
      throw const _NoVale();
    }
    final largo = r.contentLength;
    if (largo != null && largo != total - hay) {
      _soltar(r);
      throw const _NoVale();
    }
    final salida = parcial.openSync(
      mode: hay == 0 ? FileMode.write : FileMode.append,
    );
    var bajado = hay;
    try {
      avance?.call(bajado);
      await for (final t in r.stream.timeout(quieta)) {
        if (bajado + t.length > total) throw const _Sobra();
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
