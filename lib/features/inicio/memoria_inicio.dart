import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soliciviajemoto/features/inicio/cercania.dart';

/// El último resultado de transportes cerca y cuándo se pidió.
class CercaniaVista {
  const new({required this.motos, required this.hora, required this.ciudad});

  factory desde(Map<String, dynamic> datos) => CercaniaVista(
    motos: [
      for (final m in datos['motos'] as List)
        MotoEnMapa.desde(m as Map<String, dynamic>),
    ],
    hora: DateTime.fromMillisecondsSinceEpoch(datos['hora'] as int),
    ciudad: datos['ciudad'] as String,
  );

  final List<MotoEnMapa> motos;
  final DateTime hora;
  final String ciudad;

  Map<String, dynamic> aMapa() => {
    'motos': [for (final m in motos) m.aMapa()],
    'hora': hora.millisecondsSinceEpoch,
    'ciudad': ciudad,
  };
}

/// Lo que el inicio del cliente recuerda en el teléfono. Si no se puede leer o guardar, se sigue sin ello.
class MemoriaInicio {
  const new();

  static const _claveMapa = 'inicio_mapa_abierto';
  static const _claveCercania = 'inicio_cercania';

  Future<bool> mapaAbierto() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getBool(_claveMapa) ?? false;
    } on Exception {
      return false;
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
