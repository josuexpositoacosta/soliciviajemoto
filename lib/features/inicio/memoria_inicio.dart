import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soliciviajemoto/features/cerca/cerca.dart';
import 'package:soliciviajemoto/features/perfil/transporte.dart';

/// Qué se pide desde el inicio.
enum Servicio {
  viaje('Viaje', Icons.hail),
  domicilio('Domicilio', Icons.inventory_2),
  negocios('Negocios', Icons.storefront);

  const new(this.nombre, this.icono);

  final String nombre;
  final IconData icono;
}

/// Lo que el inicio del cliente recuerda en el teléfono. Si no se puede leer o guardar, se sigue sin ello.
class MemoriaInicio {
  const new();

  static const _claveMapa = 'inicio_mapa_abierto';
  static const _clavePista = 'inicio_pista_mapa';
  static const _claveServicio = 'inicio_servicio';
  static const _claveMetros = 'cerca_metros';
  static const _claveTipos = 'cerca_tipos';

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

  Future<Servicio> servicio() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return Servicio.values.asNameMap()[prefs.getString(_claveServicio)] ??
          Servicio.viaje;
    } on Object {
      return Servicio.viaje;
    }
  }

  Future<void> guardarServicio(Servicio servicio) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_claveServicio, servicio.name);
    } on Exception {
      // Solo se pierde la preferencia.
    }
  }

  /// Hasta dónde y qué tipos de transporte quiso ver la última vez. Si esa distancia ya no se ofrece, hasta [tope].
  Future<FiltroCerca> filtro({int tope = Cerca.radio}) async {
    final todos = FiltroCerca(tope: tope);
    try {
      final prefs = await SharedPreferences.getInstance();
      final metros = prefs.getInt(_claveMetros);
      final tipos = TipoTransporte.values.asNameMap();
      return FiltroCerca(
        tope: tope,
        metros: todos.paradas.contains(metros) ? metros : tope,
        tipos: {
          for (final t in prefs.getStringList(_claveTipos) ?? const <String>[])
            ?tipos[t],
        },
      );
    } on Object {
      return todos;
    }
  }

  Future<void> guardarFiltro(FiltroCerca filtro) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_claveMetros, filtro.metros);
      await prefs.setStringList(_claveTipos, [
        for (final t in filtro.tipos) t.name,
      ]);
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
