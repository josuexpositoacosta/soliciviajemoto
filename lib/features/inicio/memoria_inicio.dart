import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soliciviajemoto/features/inicio/cercania.dart';

/// El último resultado de transportes cerca y cuándo se pidió.
class CercaniaVista {
  const new({
    required this.transportes,
    required this.hora,
    required this.ciudad,
  });

  factory desde(Map<String, dynamic> datos) => CercaniaVista(
    transportes: [
      for (final t in datos['transportes'] as List)
        TransporteEnMapa.desde(t as Map<String, dynamic>),
    ],
    hora: DateTime.fromMillisecondsSinceEpoch(datos['hora'] as int),
    ciudad: datos['ciudad'] as String,
  );

  final List<TransporteEnMapa> transportes;
  final DateTime hora;
  final String ciudad;

  Map<String, dynamic> aMapa() => {
    'transportes': [for (final t in transportes) t.aMapa()],
    'hora': hora.millisecondsSinceEpoch,
    'ciudad': ciudad,
  };
}

/// Lo que el inicio del cliente recuerda en el teléfono. Si no se puede leer o guardar, se sigue sin ello.
class MemoriaInicio {
  const new();

  static const _claveMapa = 'inicio_mapa_abierto';
  static const _clavePista = 'inicio_pista_mapa';
  static const _claveCercania = 'inicio_cercania';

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

  /// Lo último visto en [ciudad]; null si no hay nada o es de otra ciudad.
  Future<CercaniaVista?> cercania(String ciudad) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final texto = prefs.getString(_claveCercania);
      if (texto == null) return null;
      final vista = CercaniaVista.desde(
        jsonDecode(texto) as Map<String, dynamic>,
      );
      return vista.ciudad == ciudad ? vista : null;
    } on Object {
      // Guardado por otra versión de la app o estropeado: como si no hubiera nada.
      return null;
    }
  }

  Future<void> guardarCercania(CercaniaVista vista) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_claveCercania, jsonEncode(vista.aMapa()));
    } on Exception {
      // Solo se pierde el resultado guardado.
    }
  }
}

final memoriaInicioProvider = Provider<MemoriaInicio>(
  (ref) => const MemoriaInicio(),
);
