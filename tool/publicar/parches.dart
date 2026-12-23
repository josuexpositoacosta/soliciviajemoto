// Prepara lo que se sube al publicar una versión: los parches desde las anteriores, la entera sin mapa y su índice.
//
//   dart run tool/publicar/parches.dart --nueva svm-0.4.0.apk --con-mapa svm-0.4.0-con-mapa.apk --mapa cuba.pmtiles
//       --salida CARPETA svm-0.3.0.apk svm-0.3.0-con-mapa.apk svm-0.2.0.apk …
//
// Se niega si están firmadas con el certificado de depuración, que cambia de un ordenador a otro. Solo para hacer pruebas: --pruebas.
//
// No publica nada. Comprueba firmas y versiones, y arma cada parche como lo hará el teléfono antes de darlo por bueno. Con lo
// mismo de entrada deja siempre lo mismo.
import 'dart:convert';
import 'dart:io';

import 'package:soliciviajemoto/features/actualizar/indice.dart';
import 'package:soliciviajemoto/features/actualizar/parche.dart';

import 'crear_parche.dart';

typedef _Apk = ({
  String ruta,
  String paquete,
  int codigo,
  String version,
  String firma,
  int minSdk,
  bool depuracion,
});

Never _falla(String que) {
  stderr.writeln('parches: $que');
  exit(1);
}

/// [certificados]: lo que dice `apksigner verify --print-certs`. El de depuración lo pone solo el SDK de Android.
bool esDeDepuracion(String certificados) =>
    certificados.contains('CN=Android Debug');

/// El Android más viejo que admite, según `aapt2 dump badging`; null si no lo dice.
int? minSdkDe(String ficha) {
  final m = RegExp(
    "^(?:minSdkVersion|sdkVersion):'([0-9]+)'",
    multiLine: true,
  ).firstMatch(ficha);
  return m == null ? null : int.parse(m[1]!);
}

String _herramienta(String nombre) {
  final sdk =
      Platform.environment['ANDROID_HOME'] ??
      '${Platform.environment['HOME']}/Android/Sdk';
  final carpetas = Directory('$sdk/build-tools').listSync()
    ..sort((a, b) => a.path.compareTo(b.path));
  return '${carpetas.last.path}/$nombre';
}

String _correr(String nombre, List<String> con) {
  final r = Process.runSync(_herramienta(nombre), con);
  if (r.exitCode != 0) _falla('$nombre ${con.last}: ${r.stderr}');
  return r.stdout as String;
}

_Apk _leer(String ruta) {
  final ficha = _correr('aapt2', ['dump', 'badging', ruta]);
  final certificados = _correr('apksigner', ['verify', '--print-certs', ruta]);
  final m = RegExp(
    "^package: name='([^']*)' versionCode='([0-9]+)' versionName='([^']*)'",
    multiLine: true,
  ).firstMatch(ficha);
  final f = RegExp('certificate SHA-256 digest: ([0-9a-f]{64})')
      .allMatches(certificados);
  if (m == null || f.isEmpty) _falla('$ruta no es una APK firmada');
  final minSdk = minSdkDe(ficha);
  if (minSdk == null) _falla('$ruta no dice qué Android necesita');
  return (
    ruta: ruta,
    paquete: m[1]!,
    codigo: int.parse(m[2]!),
    version: m[3]!,
    firma: ({for (final x in f) x[1]!}.toList()..sort()).join(','),
    minSdk: minSdk,
    depuracion: esDeDepuracion(certificados),
  );
}

void main(List<String> argumentos) {
  final opciones = <String, String>{};
  final anteriores = <String>[];
  var pruebas = false;
  for (var i = 0; i < argumentos.length; i++) {
    if (argumentos[i] == '--pruebas') {
      pruebas = true;
    } else if (!argumentos[i].startsWith('--')) {
      anteriores.add(argumentos[i]);
    } else if (i + 1 < argumentos.length) {
      opciones[argumentos[i].substring(2)] = argumentos[++i];
    }
  }
  String pide(String nombre) =>
      opciones[nombre] ??
      _falla('falta --$nombre (mira el principio del guion)');
  final nueva = _leer(pide('nueva'));
  final conMapa = _leer(pide('con-mapa'));
  final mapa = pide('mapa');
  final salida = Directory(pide('salida'))..createSync(recursive: true);
  if (conMapa.codigo != nueva.codigo || conMapa.firma != nueva.firma) {
    _falla('la de mapa no es la misma versión o no lleva la misma firma');
  }
  if (nueva.depuracion && !pruebas) {
    _falla(
      'están firmadas con el certificado de depuración: usa la clave definitiva (o --pruebas, sin publicarlas)',
    );
  }

  final prueba = '${salida.path}/prueba.apk';

  /// Crea el parche, lo arma como en el teléfono y devuelve su ficha.
  Map<String, Object> hacer(String nombre, String para, List<String> bases) {
    final reloj = Stopwatch()..start();
    final ruta = '${salida.path}/$nombre';
    final h = crearParche(nuevo: para, salida: ruta, bases: bases);
    // Lanza si no sale idéntica: así no llega a publicarse.
    aplicarParche(parche: ruta, bases: bases, destino: prueba);
    File(prueba).deleteSync();
    stdout.writeln('$nombre: ${h.tamano} bytes, ${reloj.elapsed.inSeconds} s');
    return {'archivo': nombre, 'tamano': h.tamano, 'sha256': h.sha256};
  }

  Map<String, Object> ficha(String ruta) => {
    'tamano': File(ruta).lengthSync(),
    'sha256': resumirArchivo(ruta),
  };

  final v = nueva.version;
  final completa = hacer('svm-$v.svmp', nueva.ruta, const []);
  final parches = <Map<String, Object>>[];
  for (final ruta in anteriores) {
    final a = _leer(ruta);
    if (a.paquete != nueva.paquete || a.firma != nueva.firma) {
      _falla(
        '$ruta no es esta app o lleva otra firma: Android no actualizaría',
      );
    }
    if (a.codigo >= nueva.codigo) {
      _falla('$ruta no es anterior (código ${a.codigo}): sube el de la nueva');
    }
    final base = ficha(ruta);
    final corta = (base['sha256']! as String).substring(0, 8);
    final nombre = 'svm-$v-desde-${a.version}-$corta.svmp';
    final p = hacer(nombre, nueva.ruta, [ruta]);
    // Uno que casi pese como la entera no ahorra nada.
    if ((p['tamano']! as int) * 10 > (completa['tamano']! as int) * 9) {
      File('${salida.path}/$nombre').deleteSync();
      stdout.writeln('$nombre: no compensa, se usará la entera');
      continue;
    }
    parches.add({'desde': a.version, 'base': base, ...p});
  }
  final bytes = utf8.encode(
    '${jsonEncode({
      'formato': 1,
      'version': v,
      'min_sdk': nueva.minSdk,
      'apk': ficha(nueva.ruta),
      'completa': completa,
      'parches': parches,
      'con_mapa': hacer('svm-$v-mapa.svmp', conMapa.ruta, [nueva.ruta, mapa]),
    })}\n',
  );
  if (bytes.length > Indice.maximoBytes) _falla('demasiados parches');
  // Lo lee igual que la app: si no lo entiende, no se publica.
  Indice.desde(bytes);
  File('${salida.path}/indice.json').writeAsBytesSync(bytes);
  stdout.writeln('indice.json: ${bytes.length} bytes');
}
