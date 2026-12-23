import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Qué recorridos ya salieron solos en este teléfono. Salir de la cuenta no lo borra.
class MemoriaAyuda {
  const new();

  static String clave(String guia) => 'ayuda.vista.$guia';

  Future<bool> vista(String guia) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getBool(clave(guia)) ?? false;
    } on Object {
      // Sin poder leerlo, mejor no molestar.
      return true;
    }
  }

  Future<void> marcarVista(String guia) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(clave(guia), true);
    } on Exception {
      // Solo saldrá otra vez.
    }
  }
}

final memoriaAyudaProvider = Provider<MemoriaAyuda>(
  (ref) => const MemoriaAyuda(),
);
