import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Qué se guarda para abrir la app sin red.
enum ParteCopia { perfil, vehiculo, licencia, pedido }

/// Copia en el teléfono de los datos del usuario con sesión. Nunca guarda tokens ni contraseñas.
/// Cada parte lleva de quién es: la de otra cuenta no se devuelve. Si falla, se sigue como si no hubiera copia.
class CopiaLocal {
  const new();

  static String _clave(ParteCopia parte) => 'copia.${parte.name}';

  Future<Map<String, dynamic>?> leer(String usuario, ParteCopia parte) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final texto = prefs.getString(_clave(parte));
      if (texto == null) return null;
      final copia = jsonDecode(texto) as Map<String, dynamic>;
      if (copia['usuario'] != usuario) return null;
      return copia['datos'] as Map<String, dynamic>;
    } on Object {
      return null;
    }
  }

  Future<void> guardar(
    String usuario,
    ParteCopia parte,
    Map<String, dynamic> datos,
  ) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _clave(parte),
        jsonEncode({'usuario': usuario, 'datos': datos}),
      );
    } on Exception {
      // Solo se pierde la copia.
    }
  }

  /// Una parte que ya no vale.
  Future<void> quitar(ParteCopia parte) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_clave(parte));
    } on Exception {
      // Se corrige con la próxima respuesta del servidor.
    }
  }

  /// Al salir de la cuenta.
  Future<void> borrar() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      for (final parte in ParteCopia.values) {
        await prefs.remove(_clave(parte));
      }
    } on Exception {
      // La copia lleva su usuario: otra cuenta no la verá.
    }
  }
}

final copiaLocalProvider = Provider<CopiaLocal>((ref) => const CopiaLocal());
