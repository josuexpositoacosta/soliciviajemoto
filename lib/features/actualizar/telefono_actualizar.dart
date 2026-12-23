import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Lo que se sabe de la app instalada y de este teléfono.
@immutable
class DatosInstalada {
  const new({
    required this.apk,
    required this.tamano,
    required this.carpeta,
    required this.libre,
    required this.propia,
    required this.entera,
    required this.sdk,
  });

  /// La APK instalada, que Android deja leer. De ella salen los parches.
  final String apk;
  final int tamano;

  /// La única carpeta donde se escribe, dentro de lo privado de la app.
  final String carpeta;
  final int libre;

  /// Se actualiza ella misma. false en la versión de Google Play, que no lleva ese permiso.
  final bool propia;

  /// Está en una sola APK. Google Play la reparte en trozos: así no se puede pasar a otro.
  final bool entera;

  /// La versión de Android, por su número interno (24 = Android 7).
  final int sdk;
}

/// Cómo contesta Android al pedirle que instale.
enum Instalacion {
  abierto,

  /// Falta el permiso de instalar aplicaciones.
  permiso,

  /// No es esta app, no lleva la misma firma o no es más nueva: no se abre y se borra.
  rechazada,
  fallo,
}

enum ApkParaPasar { instalada, conMapa }

/// Cómo acabó el pedirle a Android que la comparta.
enum Pase {
  abierto,

  /// La armada con el mapa no es esta misma versión con la misma firma: se borra y no se comparte.
  rechazada,
  fallo,
}

abstract class TelefonoActualizar {
  static const apkNueva = 'nueva.apk';
  static const apkConMapa = 'con-mapa.apk';

  Future<DatosInstalada?> datos();

  /// SHA-256 de la APK instalada.
  Future<String> resumen();

  /// La versión de [apkNueva] si es esta app, con la misma firma y más nueva; si no, null.
  Future<String?> comprobar();

  /// Vuelve a comprobarla y abre el instalador de Android.
  Future<Instalacion> instalar();
  Future<bool> tienePermiso();

  /// Los ajustes de Android donde se da el permiso.
  Future<bool> abrirPermiso();

  /// El menú de compartir, con la app dentro. La armada se comprueba cada vez.
  Future<Pase> pasar(ApkParaPasar cual);
}

/// `CanalActualizar.kt`. Los nombres de archivo son fijos allí: desde aquí no se le dice ninguna ruta.
class TelefonoActualizarAndroid implements TelefonoActualizar {
  const new();

  static const _canal = MethodChannel('soliciviajemoto/actualizar');

  @override
  Future<DatosInstalada?> datos() async {
    if (kIsWeb) return null;
    final d = await _canal.invokeMapMethod<String, Object?>('datos');
    return d == null
        ? null
        : DatosInstalada(
            apk: d['apk']! as String,
            tamano: d['tamano']! as int,
            carpeta: d['carpeta']! as String,
            libre: d['libre']! as int,
            propia: d['propia']! as bool,
            entera: d['entera']! as bool,
            sdk: d['sdk']! as int,
          );
  }

  @override
  Future<String> resumen() async =>
      (await _canal.invokeMethod<String>('resumen'))!;

  @override
  Future<String?> comprobar() => _canal.invokeMethod<String>('comprobar');

  @override
  Future<Instalacion> instalar() async => Instalacion.values.byName(
    (await _canal.invokeMethod<String>('instalar'))!,
  );

  @override
  Future<bool> tienePermiso() => _si('tienePermiso');

  @override
  Future<bool> abrirPermiso() => _si('abrirPermiso');

  @override
  Future<Pase> pasar(ApkParaPasar cual) async => Pase.values.byName(
    (await _canal.invokeMethod<String>('pasar', cual.name))!,
  );

  static Future<bool> _si(String metodo) async =>
      await _canal.invokeMethod<bool>(metodo) ?? false;
}

final telefonoActualizarProvider = Provider<TelefonoActualizar>(
  (ref) => const TelefonoActualizarAndroid(),
);
