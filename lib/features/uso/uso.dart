import 'dart:math';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soliciviajemoto/features/auth/auth_repositorio.dart';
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
    await _supabase.rpc<dynamic>(
      'registrar_inicio',
      params: {
        'p_instalacion_id': await instalacionId(),
        'p_modelo': modelo,
        'p_version_app': version,
      },
    );
  }
}

final usoProvider = Provider<Uso>(
  (ref) => throw UnimplementedError('usoProvider sin configurar'),
);

/// Se registra una vez por arranque y usuario (lo vigila el inicio). Un fallo no molesta al usuario.
final inicioRegistradoProvider = FutureProvider<void>((ref) async {
  final id = ref.watch(usuarioProvider.select((u) => u.value?.id));
  if (id == null) return;
  try {
    await ref.read(usoProvider).registrarInicio();
  } on Exception catch (e) {
    debugPrint('No se pudo registrar el inicio: $e');
  }
}, retry: (_, _) => null);
