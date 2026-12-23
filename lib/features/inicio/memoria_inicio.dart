import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Lo que el inicio del cliente recuerda en el teléfono. Si no se puede leer o guardar, se sigue sin ello.
class MemoriaInicio {
  const new();

  static const _claveMapa = 'inicio_mapa_abierto';
  static const _clavePista = 'inicio_pista_mapa';

  /// Abierto mientras no se cierre: el mapa va en la app y no gasta datos. Quien lo cerró lo sigue viendo cerrado.
  Future<bool> mapaAbierto() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getBool(_claveMapa) ?? true;
    } on Exception {
      return true;
    }
  }

  Future<void> guardarMapaAbierto({required bool abierto}) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_claveMapa, abierto);
    } on Exception {
      // Solo se pierde la preferencia.
    }
  }

  /// Ya sabe que el mapa se puede tocar.
  Future<bool> pistaVista() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getBool(_clavePista) ?? false;
    } on Exception {
      return true;
    }
  }

  Future<void> guardarPistaVista() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_clavePista, true);
    } on Exception {
      // Solo saldrá otra vez.
    }
  }
}

final memoriaInicioProvider = Provider<MemoriaInicio>(
  (ref) => const MemoriaInicio(),
);
