import 'dart:async';
import 'dart:math';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soliciviajemoto/core/red/apertura.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Registro de uso para la app Admin (quién usa la app y desde qué teléfono).
abstract class Uso {
  /// Arranque: alta o actualización del teléfono y evento «inicio».
  Future<void> registrarInicio();
}

class SupabaseUso implements Uso {
  new(this._supabase, [this._apertura]);

  final SupabaseClient _supabase;
  final Apertura? _apertura;
  static const _clave = 'instalacion_id';
  static const _canal = MethodChannel('soliciviajemoto/telefono');

  /// Con mala conexión la llamada puede quedarse colgada: pasado esto cuenta como fallo.
  static const espera = Duration(seconds: 30);

  /// Identificador de este teléfono para la licencia. Es el mismo al reinstalar (lo resume `CanalTelefono`); si Android no lo
  /// da, uno al azar. El que ya estuviera guardado se conserva: cambiarlo soltaría la licencia.
  static Future<String> instalacionId() async {
    final prefs = await SharedPreferences.getInstance();
    final guardado = prefs.getString(_clave);
    if (guardado != null) return guardado;
    final nuevo = await _resumenTelefono() ?? _alAzar();
    // Dos a la vez en el primer arranque: vale el primero que se guardó.
    final mientras = prefs.getString(_clave);
    if (mientras != null) return mientras;
    await prefs.setString(_clave, nuevo);
    return nuevo;
  }

  static Future<String?> _resumenTelefono() async {
    try {
      return await _canal.invokeMethod<String>('resumen');
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  static String _alAzar() {
    final azar = Random.secure();
    return List.generate(
      16,
      (_) => azar.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
  }

  /// Los parámetros de `registrar_inicio` y `abrir_app`.
  static Future<Map<String, dynamic>> telefono() async {
    String? modelo;
    try {
      final a = await DeviceInfoPlugin().androidInfo;
      modelo = '${a.manufacturer} ${a.model}';
    } on Exception {
      modelo = null;
    }
    return {
      'p_instalacion_id': await instalacionId(),
      'p_modelo': modelo,
      'p_version_app': (await PackageInfo.fromPlatform()).version,
    };
  }

  @override
  Future<void> registrarInicio() async {
    final id = _supabase.auth.currentUser?.id;
    if (id != null) {
      final hecho = await _apertura?.tomar(ParteApertura.registro, id);
      if (hecho != null) return;
    }
    await _supabase
        .rpc<dynamic>('registrar_inicio', params: await telefono())
        .timeout(espera);
  }
}

final usoProvider = Provider<Uso>(
  (ref) => throw UnimplementedError('usoProvider sin configurar'),
);

/// Espera antes de repetir un registro que falló.
const esperaReintentoInicio = Duration(minutes: 1);

/// Se registra una vez por arranque y usuario, cuando su perfil ya existe. Un fallo no molesta al usuario,
/// pero se repite hasta que sale: la primera vez es lo que da la prueba de 30 días.
final inicioRegistradoProvider = FutureProvider<void>((ref) async {
  final id = ref.watch(usuarioConPerfilProvider);
  if (id == null) return;
  try {
    await ref.read(usoProvider).registrarInicio();
  } on Exception catch (e) {
    debugPrint('No se pudo registrar el inicio: $e');
    // Demasiados teléfonos hoy: insistir no lo cambia. Se vuelve a probar al abrir la app.
    if (!ref.mounted || e is PostgrestException && e.code == 'PT429') return;
    final repetir = Timer(esperaReintentoInicio, ref.invalidateSelf);
    ref.onDispose(repetir.cancel);
  }
}, retry: (_, _) => null);
