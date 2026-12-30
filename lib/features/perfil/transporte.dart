import 'package:flutter/material.dart';

/// Tipo de transporte (el enum `tipo_transporte` de la base). Único sitio con su nombre visible y su icono.
enum TipoTransporte {
  moto('Moto', Icons.two_wheeler, plazas: 1),
  motocarro('Motocarro', Icons.electric_rickshaw, plazas: 2),
  bicitaxi('Bicitaxi', Icons.pedal_bike, plazas: 2, chapaObligatoria: false),
  auto('Auto', Icons.directions_car, plazas: 4),
  furgoneta('Furgoneta', Icons.airport_shuttle, plazas: 8),
  otro('Otro', Icons.commute, plazas: 1, chapaObligatoria: false);

  new(
    this.nombre,
    this.icono, {
    required this.plazas,
    this.chapaObligatoria = true,
  });

  /// Un tipo que esta versión de la app no conoce se trata como [otro].
  factory desde(String? valor) => values.asNameMap()[valor] ?? otro;

  final String nombre;
  final IconData icono;

  /// «Mi moto».
  String get mio =>
      this == otro ? 'Mi transporte' : 'Mi ${nombre.toLowerCase()}';

  /// Pasajeros que suele llevar: se propone en el alta.
  final int plazas;
  final bool chapaObligatoria;
}

/// El transporte de un conductor: lo que el cliente busca en la calle.
class Vehiculo {
  const new({
    required this.tipo,
    required this.marca,
    required this.color,
    this.chapa,
    this.plazas = 1,
  });

  factory desde(Map<String, dynamic> fila) => Vehiculo(
    tipo: TipoTransporte.desde(fila['tipo'] as String?),
    marca: fila['marca'] as String,
    chapa: fila['chapa'] as String?,
    color: fila['color'] as String,
    plazas: (fila['plazas'] as num?)?.toInt() ?? 1,
  );

  final TipoTransporte tipo;

  /// Marca y modelo o, si no tiene (bicitaxi, otro), cómo reconocerlo.
  final String marca;

  /// null solo si el tipo no la exige.
  final String? chapa;
  final String color;

  /// Pasajeros que puede llevar, sin contar al conductor.
  final int plazas;

  Map<String, dynamic> aMapa() => {
    'tipo': tipo.name,
    'marca': marca,
    'chapa': chapa,
    'color': color,
    'plazas': plazas,
  };
}
