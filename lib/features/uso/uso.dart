import 'dart:async';
import 'dart:math';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Registro de uso para la app Admin (quién usa la app y desde qué teléfono).
abstract class Uso {
  /// Arranque: alta o actualización del teléfono y evento «inicio».
  Future<void> registrarInicio();
}

class SupabaseUso implements Uso {
  new(this._supabase);

  final SupabaseClient _supabase;
  static const _clave = 'instalacion_id';

  /// Con mala conexión la llamada puede quedarse colgada: pasado esto cuenta como fallo.
  static const espera = Duration(seconds: 30);

  /// Identificador aleatorio de esta instalación (se crea la primera vez; al reinstalar es otro).
  static Future<String> instalacionId() async {
    final prefs = await SharedPreferences.getInstance();
    final guardado = prefs.getString(_clave);
    if (guardado != null) return guardado;
    final azar = Random.secure();
    final nuevo = List.generate(
      16,
      (_) => azar.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    await prefs.setString(_clave, nuevo);
    return nuevo;
  }

  @override
  Future<void> registrarInicio() async {
    String? modelo;
    try {
      final a = await DeviceInfoPlugin().androidInfo;
      modelo = '${a.manufacturer} ${a.model}';
    } on Exception {
      modelo = null;
    }
    final version = (await PackageInfo.fromPlatform()).version;
    await _supabase
        .rpc<dynamic>(
          'registrar_inicio',
          params: {
            'p_instalacion_id': await instalacionId(),
            'p_modelo': modelo,
            'p_version_app': version,
          },
        )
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
    if (!ref.mounted) return;
    final repetir = Timer(esperaReintentoInicio, ref.invalidateSelf);
    ref.onDispose(repetir.cancel);
  }
}, retry: (_, _) => null);
