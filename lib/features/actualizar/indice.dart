import 'dart:convert';

import 'package:soliciviajemoto/features/actualizar/parche.dart';

/// Algo que se puede bajar: su nombre, junto al índice, y cómo es exactamente.
class Bajable {
  const new(this.nombre, this.huella);

  final String nombre;
  final Huella huella;
}

/// Un parche desde una APK concreta.
class ParcheDesde {
  const new(this.base, this.archivo);

  final Huella base;
  final Bajable archivo;
}

/// Lo que publica `tool/publicar/parches.dart` de una versión (docs/16). Viene de internet: lo que no cuadre se rechaza
/// entero.
class Indice {
  const new({
    required this.version,
    required this.minSdk,
    required this.apk,
    required this.completa,
    required this.parches,
    this.conMapa,
  });

  /// Lanza [FormatException] si no vale.
  factory desde(List<int> bytes) {
    try {
      final m = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
      if (m['formato'] != 1) throw const FormatException('formato');
      final version = m['version'] as String;
      // Da nombre a un archivo.
      if (!RegExp(r'^[0-9][0-9A-Za-z.+-]{0,39}$').hasMatch(version)) {
        throw const FormatException('versión');
      }
      final minSdk = m['min_sdk'] as int;
      if (minSdk < 1) throw const FormatException('min_sdk');
      final conMapa = m['con_mapa'] as Map<String, dynamic>?;
      return Indice(
        version: version,
        minSdk: minSdk,
        apk: _huella(m['apk'], maximoApk),
        completa: _bajable(m['completa']),
        parches: [
          for (final p in (m['parches'] as List<dynamic>).take(_maximoParches))
            ParcheDesde(
              _huella((p as Map<String, dynamic>)['base'], maximoApk),
              _bajable(p),
            ),
        ],
        conMapa: conMapa == null ? null : _bajable(conMapa),
      );
      // Un tipo que no toca también es un índice que no vale.
      // ignore: avoid_catching_errors
    } on TypeError {
      throw const FormatException('índice');
    }
  }

  final String version;

  /// El Android más viejo donde se puede instalar.
  final int minSdk;

  /// La APK sin mapa que sale al final, venga de un parche o entera.
  final Huella apk;

  /// La misma, sin partir de ninguna.
  final Bajable completa;
  final List<ParcheDesde> parches;

  /// Lo poco que falta para armar la APK con mapa desde la nueva y el mapa del teléfono, y así pasarla a otro.
  final Bajable? conMapa;

  static const int maximoBytes = 64 * 1024;
  static const int maximoApk = 400 * 1024 * 1024;
  static const _maximoParches = 50;

  static Huella _huella(Object? dato, int maximo) {
    final m = dato! as Map<String, dynamic>;
    final tamano = m['tamano'] as int;
    final suma = m['sha256'] as String;
    if (tamano <= 0 ||
        tamano > maximo ||
        !RegExp(r'^[0-9a-f]{64}$').hasMatch(suma)) {
      throw const FormatException('huella');
    }
    return Huella(tamano, suma);
  }

  static Bajable _bajable(Object? dato) {
    final nombre = (dato! as Map<String, dynamic>)['archivo'] as String;
    // Un nombre suelto: nunca una ruta ni otra dirección.
    if (!RegExp(r'^[A-Za-z0-9][A-Za-z0-9._-]{0,99}$').hasMatch(nombre)) {
      throw const FormatException('nombre');
    }
    return Bajable(nombre, _huella(dato, maximoApk));
  }
}
