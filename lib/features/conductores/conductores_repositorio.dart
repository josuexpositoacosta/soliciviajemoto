import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/core/copia_local.dart';
import 'package:soliciviajemoto/features/cerca/ficha.dart';
import 'package:soliciviajemoto/features/perfil/transporte.dart';

/// Un conductor de «Mis conductores».
@immutable
class ConductorGuardado {
  const new({
    required this.id,
    required this.nombre,
    this.tipo,
    this.marca,
    this.color,
    this.telefono,
    this.ficha,
    this.disponible,
  });

  factory desde(Map<String, dynamic> f) => ConductorGuardado(
    id: f['id'] as String,
    nombre: f['nombre'] as String,
    tipo: f['tipo'] == null ? null : TipoTransporte.desde(f['tipo'] as String),
    marca: f['marca'] as String?,
    color: f['color'] as String?,
    telefono: f['telefono'] as String?,
    ficha: f['ficha'] as String?,
    disponible: f['disponible'] as bool?,
  );

  /// El de lo guardado, no el de la cuenta: sirve para quitarlo.
  final String id;
  final String nombre;
  final TipoTransporte? tipo;
  final String? marca;
  final String? color;

  /// null si ya no quiere que se vea.
  final String? telefono;

  /// Su ficha pública, si la tiene activa.
  final String? ficha;

  /// Al consultar; null si no tiene ficha activa.
  final bool? disponible;

  /// Para el teléfono. Sin [disponible]: guardado engañaría.
  Map<String, dynamic> aMapa() => {
    'id': id,
    'nombre': nombre,
    'tipo': ?tipo?.name,
    'marca': ?marca,
    'color': ?color,
    'telefono': ?telefono,
    'ficha': ?ficha,
  };
}

/// Lo que el conductor deja que hagan con él.
enum Permiso {
  /// Enseñar su ficha pública y que lo encuentren.
  ficha(Marca.fichaPorApagar),

  /// Estar en «Mis conductores» de sus clientes.
  guardarme(Marca.guardarmePorApagar);

  const new(this.porApagar);

  /// Puesta: hay que decirle al servidor que lo apague.
  final Marca porApagar;
}

/// Un permiso está encendido o no.
@immutable
class Permisos {
  const new({required this.ficha, required this.guardarme});

  factory desde(Map<String, dynamic> f) =>
      Permisos(ficha: f['ficha'] as bool, guardarme: f['guardarme'] as bool);

  final bool ficha;
  final bool guardarme;

  bool de(Permiso p) => switch (p) {
    Permiso.ficha => ficha,
    Permiso.guardarme => guardarme,
  };

  Permisos con(Permiso p, {required bool si}) => Permisos(
    ficha: p == Permiso.ficha ? si : ficha,
    guardarme: p == Permiso.guardarme ? si : guardarme,
  );

  Map<String, dynamic> aMapa() => {'ficha': ficha, 'guardarme': guardarme};
}

/// «Mis conductores», buscar conductores y los permisos del conductor. Todo lanza `PedidoFallido`; repetir cualquiera no hace daño.
abstract class ConductoresRepositorio {
  /// El último guardado, primero.
  Future<List<ConductorGuardado>> misConductores();

  /// Guarda al del viaje terminado [solicitudId]. Devuelve el id de lo guardado.
  Future<String> guardar(String solicitudId);

  Future<void> quitar(String id);

  /// Fichas activas por nombre parecido, en su ciudad, o por teléfono o chapa enteros, en cualquiera. Diez como mucho.
  /// Cada llamada gasta una de las 30 por hora: solo al pulsar «Buscar». `yaNoSePuede` = no quedan.
  Future<List<Ficha>> buscar(String texto);

  /// Los del conductor con sesión.
  Future<Permisos> permisos();

  Future<void> permitir(Permiso permiso, {required bool si});
}

final conductoresRepositorioProvider = Provider<ConductoresRepositorio>(
  (ref) =>
      throw UnimplementedError('conductoresRepositorioProvider sin configurar'),
);
