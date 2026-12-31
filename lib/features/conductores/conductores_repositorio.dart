import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/core/copia_local.dart';
import 'package:soliciviajemoto/features/cerca/ficha.dart';
import 'package:soliciviajemoto/features/pedidos/formato.dart';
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
    this.guardadoEn,
    this.nivel,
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
    guardadoEn: f['guardado_en'] as String?,
    nivel: f['nivel'] as String?,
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

  /// Cuándo se guardó, tal como lo dice el servidor: es el orden. null si aún no lo ha dicho.
  final String? guardadoEn;

  /// El nombre de su nivel, si lo enseña y no es el primero.
  final String? nivel;

  /// Lo que se sabe sin preguntar otra vez: si está disponible, no.
  ConductorGuardado get sinPreguntar => ConductorGuardado.desde(aMapa());

  /// Para el teléfono. Sin [disponible]: guardado engañaría.
  Map<String, dynamic> aMapa() => {
    'id': id,
    'nombre': nombre,
    'tipo': ?tipo?.name,
    'marca': ?marca,
    'color': ?color,
    'telefono': ?telefono,
    'ficha': ?ficha,
    'guardado_en': ?guardadoEn,
    'nivel': ?nivel,
  };
}

@immutable
class PaginaConductores {
  const new(this.conductores, {this.mas = false});

  final List<ConductorGuardado> conductores;

  /// Quedan otros guardados antes.
  final bool mas;
}

/// Lo que el conductor deja que hagan con él.
enum Permiso {
  /// Enseñar su ficha pública y que lo encuentren.
  ficha(Marca.fichaPorApagar),

  /// Enseñar su teléfono en la ficha, y que lo encuentren por él.
  telefono(Marca.telefonoPorOcultar),

  /// Lo mismo con su chapa.
  chapa(Marca.chapaPorOcultar),

  /// Estar en «Mis conductores» de sus clientes.
  guardarme(Marca.guardarmePorApagar),

  /// Enseñar su tarifa orientativa en la ficha.
  tarifa(Marca.tarifaPorOcultar);

  const new(this.porApagar);

  /// Puesta: hay que decirle al servidor que lo apague.
  final Marca porApagar;
}

/// Tarifa orientativa de un conductor, por viaje o por kilómetro. No obliga: cada viaje se acuerda en la oferta.
@immutable
class Tarifa {
  const new({required this.importe, required this.moneda, required this.porKm});

  /// null si no viene entera. `por`: «viaje» o «km».
  static Tarifa? desde(Object? f) => switch (f) {
    {
      'importe': final num importe,
      'moneda': final String moneda,
      'por': final String por,
    } =>
      Tarifa(importe: importe.toDouble(), moneda: moneda, porKm: por == 'km'),
    _ => null,
  };

  final double importe;
  final String moneda;
  final bool porKm;

  String get por => porKm ? 'km' : 'viaje';

  /// «250 CUP por km».
  String get texto => '${precioTexto(importe)} $moneda por $por';

  Map<String, dynamic> aMapa() => {
    'importe': importe,
    'moneda': moneda,
    'por': por,
  };
}

/// Un permiso está encendido o no. [telefono] y [chapa] se conservan con la ficha apagada, pero solo cuentan con ella activa.
@immutable
class Permisos {
  const new({
    required this.ficha,
    required this.telefono,
    required this.chapa,
    required this.guardarme,
    this.verTarifa = true,
    this.tarifa,
  });

  factory desde(Map<String, dynamic> f) => Permisos(
    ficha: f['ficha'] as bool,
    telefono: f['telefono'] as bool,
    chapa: f['chapa'] as bool,
    guardarme: f['guardarme'] as bool,
    // Las copias de versiones anteriores no la traen.
    verTarifa: f['ver_tarifa'] as bool? ?? true,
    tarifa: Tarifa.desde(f['tarifa']),
  );

  final bool ficha;
  final bool telefono;
  final bool chapa;
  final bool guardarme;

  /// Si la ficha enseña la [tarifa].
  final bool verTarifa;

  /// La que tiene puesta, se enseñe o no.
  final Tarifa? tarifa;

  bool de(Permiso p) => switch (p) {
    Permiso.ficha => ficha,
    Permiso.telefono => telefono,
    Permiso.chapa => chapa,
    Permiso.guardarme => guardarme,
    Permiso.tarifa => verTarifa,
  };

  Permisos con(Permiso p, {required bool si}) => Permisos(
    ficha: p == Permiso.ficha ? si : ficha,
    telefono: p == Permiso.telefono ? si : telefono,
    chapa: p == Permiso.chapa ? si : chapa,
    guardarme: p == Permiso.guardarme ? si : guardarme,
    verTarifa: p == Permiso.tarifa ? si : verTarifa,
    tarifa: tarifa,
  );

  Permisos conTarifa(Tarifa? nueva) => Permisos(
    ficha: ficha,
    telefono: telefono,
    chapa: chapa,
    guardarme: guardarme,
    verTarifa: verTarifa,
    tarifa: nueva,
  );

  Map<String, dynamic> aMapa() => {
    'ficha': ficha,
    'telefono': telefono,
    'chapa': chapa,
    'guardarme': guardarme,
    'ver_tarifa': verTarifa,
    'tarifa': ?tarifa?.aMapa(),
  };
}

/// Los números que un conductor enseña en su ficha; null = lo oculta o no lo tiene. No se guardan en el teléfono.
@immutable
class NumerosFicha {
  const new({this.telefono, this.chapa, this.tarifa});

  factory desde(Map<String, dynamic> f) => NumerosFicha(
    telefono: f['telefono'] as String?,
    chapa: f['chapa'] as String?,
    tarifa: Tarifa.desde(f['tarifa']),
  );

  final String? telefono;
  final String? chapa;
  final Tarifa? tarifa;
}

/// «Mis conductores», buscar conductores y los permisos del conductor. Todo lanza `PedidoFallido`; repetir cualquiera no hace daño.
abstract class ConductoresRepositorio {
  /// Veinte, el último guardado primero. Con [antes] y [antesId], los que siguen a ese.
  Future<PaginaConductores> misConductores({String? antes, String? antesId});

  /// Guarda al del viaje terminado [solicitudId]. Devuelve el id de lo guardado.
  Future<String> guardar(String solicitudId);

  Future<void> quitar(String id);

  /// Fichas activas por nombre parecido, en su ciudad, o por teléfono o chapa enteros, en cualquiera. Diez como mucho.
  /// Cada llamada gasta una de las 30 por hora: solo al pulsar «Buscar». `yaNoSePuede` = no quedan.
  Future<List<Ficha>> buscar(String texto);

  /// Teléfono, chapa y tarifa de una ficha, si los enseña. Solo al abrirla: 30 fichas distintas por hora. `yaNoSePuede` = no quedan.
  Future<NumerosFicha> numeros(String ficha);

  /// Los del conductor con sesión.
  Future<Permisos> permisos();

  /// null la quita.
  Future<void> ponerTarifa(Tarifa? tarifa);

  /// Al activar la ficha, [viendo] es lo que enseñaba la vista previa: el servidor enseña justo eso.
  Future<void> permitir(Permiso permiso, {required bool si, Permisos? viendo});
}

final conductoresRepositorioProvider = Provider<ConductoresRepositorio>(
  (ref) =>
      throw UnimplementedError('conductoresRepositorioProvider sin configurar'),
);
