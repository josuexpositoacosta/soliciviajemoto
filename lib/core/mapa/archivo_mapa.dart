import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// El mapa que va dentro del APK: un trozo sin comprimir del propio archivo APK.
@immutable
class MapaEnApk {
  const new({
    required this.apk,
    required this.inicio,
    required this.largo,
    required this.suma,
  });

  final String apk;
  final int inicio;
  final int largo;

  /// SHA-256 que dejó `tool/mapa/generar.sh`; también da nombre a la copia.
  final String suma;
}

/// Lo que dice Android: dónde guardar la copia, cuánto cabe y si este APK trae mapa.
@immutable
class SitioMapa {
  const new({required this.carpeta, required this.libre, this.enApk});

  final String carpeta;
  final int libre;
  final MapaEnApk? enApk;
}

enum ResultadoCopia { yaEstaba, copiado, sinMapa, sinEspacio, fallida }

/// Encuentra el mapa de Cuba y guarda una copia fuera del APK.
///
/// El mapa se lee directamente del APK, sin esperar a ninguna copia. La copia solo sirve para que una actualización
/// **sin** mapa (mucho más pequeña) lo siga teniendo: por eso, si falla o no cabe, el mapa se ve igual.
class ArchivoMapa {
  new({Future<SitioMapa?> Function()? sitio}) : _sitio = sitio ?? _preguntar;

  final Future<SitioMapa?> Function() _sitio;
  Future<ResultadoCopia>? _copiando;

  /// Espacio que se deja libre al copiar, para no llenar el teléfono.
  static const int margen = 200 * 1024 * 1024;

  static const _enApk = 'asset://mapa/cuba.pmtiles';

  /// Dirección del mapa para el estilo, o null si este teléfono no lo tiene.
  Future<String?> buscar() async {
    final sitio = await _sitio();
    if (sitio == null) return null;
    final apk = sitio.enApk;
    if (apk != null) return _enApk;
    final copias = _copias(sitio.carpeta);
    return copias.isEmpty ? null : Uri.file(copias.last.path).toString();
  }

  /// Guarda la copia si falta. Se puede llamar siempre: solo trabaja la primera vez y con cada mapa nuevo.
  Future<ResultadoCopia> guardar() =>
      _copiando ??= _guardar().whenComplete(() => _copiando = null);

  Future<ResultadoCopia> _guardar() async {
    final sitio = await _sitio();
    final apk = sitio?.enApk;
    if (sitio == null || apk == null) return ResultadoCopia.sinMapa;
    final destino = '${sitio.carpeta}/cuba-${apk.suma}.pmtiles';
    final viejas = _copias(sitio.carpeta).where((f) => f.path != destino);
    // El nombre definitivo solo se pone con la suma comprobada: si existe y mide lo justo, está entera.
    final hecha = File(destino);
    if (hecha.existsSync() && hecha.lengthSync() == apk.largo) {
      _borrar(viejas);
      return ResultadoCopia.yaEstaba;
    }
    final parcial = File('$destino.parcial');
    final aMedias = parcial.existsSync() ? parcial.lengthSync() : 0;
    if (sitio.libre + aMedias < apk.largo + margen) {
      _borrar([parcial]);
      return ResultadoCopia.sinEspacio;
    }
    try {
      await compute((d) => copiarMapa(d.$1, d.$2), (
        apk,
        destino,
      ), debugLabel: 'copia del mapa');
    } on Exception catch (e) {
      debugPrint('No se pudo guardar el mapa: $e');
      _borrar([parcial]);
      return ResultadoCopia.fallida;
    }
    _borrar(viejas);
    return ResultadoCopia.copiado;
  }

  static List<File> _copias(String carpeta) {
    final d = Directory(carpeta);
    if (!d.existsSync()) return const [];
    final archivos = [
      for (final f in d.listSync())
        if (f is File && RegExp(r'cuba-[0-9a-f]+\.pmtiles$').hasMatch(f.path))
          f,
    ]..sort((a, b) => a.lastModifiedSync().compareTo(b.lastModifiedSync()));
    return archivos;
  }

  static void _borrar(Iterable<File> archivos) {
    for (final f in archivos) {
      try {
        if (f.existsSync()) f.deleteSync();
      } on FileSystemException catch (e) {
        debugPrint('No se pudo borrar ${f.path}: $e');
      }
    }
  }

  static Future<SitioMapa?> _preguntar() async {
    if (kIsWeb || !Platform.isAndroid) return null;
    final d = await const MethodChannel('soliciviajemoto/mapa')
        .invokeMapMethod<String, Object?>('sitio');
    if (d == null) return null;
    final ficha = d['ficha'] as String?;
    return SitioMapa(
      carpeta: d['carpeta']! as String,
      libre: d['libre']! as int,
      enApk: ficha == null
          ? null
          : MapaEnApk(
              apk: d['apk']! as String,
              inicio: d['inicio']! as int,
              largo: d['largo']! as int,
              suma:
                  (jsonDecode(ficha) as Map<String, Object?>)['sha256']!
                      as String,
            ),
    );
  }
}

/// Copia el mapa a `destino.parcial`, comprueba la suma y solo entonces le pone el nombre definitivo. Un corte a medias
/// deja un `.parcial` que nadie usa y que la próxima copia sobrescribe.
@visibleForTesting
void copiarMapa(MapaEnApk mapa, String destino) {
  final parcial = File('$destino.parcial');
  final entrada = File(mapa.apk).openSync();
  final salida = parcial.openSync(mode: FileMode.write);
  Digest? suma;
  final cuenta = sha256.startChunkedConversion(
    ChunkedConversionSink<Digest>.withCallback((d) => suma = d.single),
  );
  try {
    entrada.setPositionSync(mapa.inicio);
    var faltan = mapa.largo;
    while (faltan > 0) {
      final trozo = entrada.readSync(faltan < _trozo ? faltan : _trozo);
      if (trozo.isEmpty) throw const FormatException('El APK acaba antes');
      salida.writeFromSync(trozo);
      cuenta.add(trozo);
      faltan -= trozo.length;
    }
    salida.flushSync();
  } finally {
    entrada.closeSync();
    salida.closeSync();
  }
  cuenta.close();
  if ('$suma' != mapa.suma) {
    throw const FormatException('La copia no coincide con la suma');
  }
  parcial.renameSync(destino);
}

const int _trozo = 1024 * 1024;

final archivoMapaProvider = Provider<ArchivoMapa>((ref) => ArchivoMapa());
