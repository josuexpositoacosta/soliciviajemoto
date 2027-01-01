/// La ayuda entre conductores (docs/17-ola-8.md, 4): la ficha, lo que se pide y las llamadas. De cara a la persona se llama
/// así, nunca «auxilio».
library;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/features/perfil/transporte.dart';

/// Quien mira la ficha: la pidió, va a ayudar o está cerca y puede ir.
enum SoyAuxilio { pide, ayuda, cerca }

enum EstadoAuxilio {
  buscando('buscando'),
  enCamino('en_camino'),
  terminado('terminado'),
  cancelado('cancelado'),
  caducado('caducado');

  new(this.clave);

  final String clave;
}

/// La otra persona, según quién mire. Sin [telefono]: no lo enseña.
@immutable
class OtroAuxilio {
  const new({
    required this.nombre,
    this.telefono,
    this.transporte,
    this.marca,
    this.color,
    this.chapa,
    this.punto,
    this.visto,
  });

  factory desde(Map<String, dynamic> f, DateTime ahora) => OtroAuxilio(
    nombre: f['nombre'] as String? ?? 'Un conductor',
    telefono: f['telefono'] as String?,
    transporte: switch (f['transporte']) {
      final String t => TipoTransporte.desde(t),
      _ => null,
    },
    marca: f['marca'] as String?,
    color: f['color'] as String?,
    chapa: f['chapa'] as String?,
    punto: puntoDeFicha(f),
    visto: switch (f) {
      {'hace_s': final num s} => ahora.subtract(Duration(seconds: s.toInt())),
      {'visto_en': final String hora} => DateTime.tryParse(hora)?.toLocal(),
      _ => null,
    },
  );

  final String nombre;
  final String? telefono;
  final TipoTransporte? transporte;
  final String? marca;
  final String? color;
  final String? chapa;

  /// Por dónde viene y cuándo se supo. Solo para quien pidió, hasta que llegue.
  final LatLng? punto;
  final DateTime? visto;

  Map<String, dynamic> aMapa() => {
    'nombre': nombre,
    'telefono': ?telefono,
    'transporte': ?transporte?.name,
    'marca': ?marca,
    'color': ?color,
    'chapa': ?chapa,
    'lat': ?punto?.latitude,
    'lon': ?punto?.longitude,
    'visto_en': ?visto?.toUtc().toIso8601String(),
  };
}

LatLng? puntoDeFicha(Map<String, dynamic> f) => switch (f) {
  {'lat': final num lat, 'lon': final num lon} => LatLng(
    lat.toDouble(),
    lon.toDouble(),
  ),
  _ => null,
};

/// Una ayuda, como la da el servidor: lo que no toca ver no viene.
@immutable
class Auxilio {
  const new({
    required this.id,
    required this.soy,
    required this.estado,
    required this.tipo,
    this.icono,
    this.pago = false,
    this.nota,
    this.creadoEn,
    this.caducaEn,
    this.llegadaEn,
    this.avisados,
    this.metros,
    this.punto,
    this.gracias,
    this.con,
  });

  /// [ahora]: cuándo se recibió, para saber de qué hora es la posición.
  factory desde(Map<String, dynamic> f, {required DateTime ahora}) => Auxilio(
    id: f['id'] as String,
    soy: SoyAuxilio.values.byName(f['soy'] as String),
    // Uno que esta app no conozca está cerrado igual.
    estado: EstadoAuxilio.values.firstWhere(
      (e) => e.clave == f['estado'],
      orElse: () => EstadoAuxilio.caducado,
    ),
    tipo: f['tipo'] as String,
    icono: f['icono'] as String?,
    pago: f['pago'] as bool? ?? false,
    nota: f['nota'] as String?,
    creadoEn: _hora(f['creado_en']),
    caducaEn: _hora(f['caduca_en']),
    llegadaEn: _hora(f['llegada_en']),
    avisados: (f['avisados'] as num?)?.toInt(),
    metros: (f['m'] as num?)?.toInt(),
    punto: puntoDeFicha(f),
    gracias: f['gracias'] as String?,
    con: switch (f['con']) {
      final Map<String, dynamic> otro => OtroAuxilio.desde(otro, ahora),
      _ => null,
    },
  );

  static DateTime? _hora(Object? f) => switch (f) {
    final String hora => DateTime.tryParse(hora)?.toLocal(),
    _ => null,
  };

  final String id;
  final SoyAuxilio soy;
  final EstadoAuxilio estado;
  final String tipo;
  final String? icono;
  final bool pago;
  final String? nota;
  final DateTime? creadoEn;

  /// Cuándo se cierra solo, si sigue abierto.
  final DateTime? caducaEn;
  final DateTime? llegadaEn;

  /// A cuántos se avisó.
  final int? avisados;

  /// A cuánto estaba, en línea recta.
  final int? metros;

  /// Dónde está quien la pidió. Con [SoyAuxilio.cerca], redondeado.
  final LatLng? punto;
  final String? gracias;

  /// null buscando, o si quien iba borró su cuenta.
  final OtroAuxilio? con;

  bool get vivo =>
      estado == EstadoAuxilio.buscando || estado == EstadoAuxilio.enCamino;

  Map<String, dynamic> aMapa() => {
    'id': id,
    'soy': soy.name,
    'estado': estado.clave,
    'tipo': tipo,
    'icono': ?icono,
    'pago': pago,
    'nota': ?nota,
    'creado_en': ?creadoEn?.toUtc().toIso8601String(),
    'caduca_en': ?caducaEn?.toUtc().toIso8601String(),
    'llegada_en': ?llegadaEn?.toUtc().toIso8601String(),
    'avisados': ?avisados,
    'm': ?metros,
    'lat': ?punto?.latitude,
    'lon': ?punto?.longitude,
    'gracias': ?gracias,
    'con': ?con?.aMapa(),
  };

  /// La misma con [cambios], con los nombres del servidor. Una hora que ya estuviera no cambia.
  Auxilio cambiada(Map<String, Object?> cambios) =>
      Auxilio.desde({...aMapa(), ...cambios}, ahora: DateTime(0));
}

/// Lo que se manda al pedir. El [id] lo crea el teléfono: repetirlo no crea otro.
@immutable
class PedidoAuxilio {
  const new({
    required this.id,
    required this.tipo,
    required this.pago,
    required this.punto,
    required this.en,
    this.icono,
    this.nota,
  });

  factory desde(Map<String, dynamic> f) => PedidoAuxilio(
    id: f['id'] as String,
    tipo: f['tipo'] as String,
    icono: f['icono'] as String?,
    pago: f['pago'] as bool,
    nota: f['nota'] as String?,
    punto: puntoDeFicha(f)!,
    en: DateTime.parse(f['en'] as String).toLocal(),
  );

  final String id;
  final String tipo;
  final String? icono;
  final bool pago;
  final String? nota;
  final LatLng punto;

  /// Cuándo se tocó «Pedir ayuda».
  final DateTime en;

  Map<String, dynamic> aMapa() => {
    'id': id,
    'tipo': tipo,
    'icono': ?icono,
    'pago': pago,
    'nota': ?nota,
    'lat': punto.latitude,
    'lon': punto.longitude,
    'en': en.toUtc().toIso8601String(),
  };
}

/// Lo que contesta el servidor al mandar la posición: la mía en marcha o, si no hay, la más cercana a la que puedo ir.
typedef AuxilioDicho = ({String id, String estado});

AuxilioDicho? leerDicho(Object? respuesta) => switch (respuesta) {
  {'auxilio': {'id': final String id, 'estado': final String estado}} => (
    id: id,
    estado: estado,
  ),
  _ => null,
};

/// Lo que contesta el servidor a una posición: si hay una ayuda y qué viajes de los que lleva ya no siguen.
typedef RespuestaPosicion = ({AuxilioDicho? auxilio, List<String> cerrados});

RespuestaPosicion leerPosicion(Object? f) => (
  auxilio: leerDicho(f),
  cerrados: switch (f) {
    {'cerrados': final List<dynamic> c} => c.cast<String>(),
    _ => const [],
  },
);

/// Las llamadas. Todas lanzan `PedidoFallido`, menos [enviarPosicion], y repetirlas no hace daño.
abstract class AuxilioRepositorio {
  /// Repetir con el mismo id devuelve la misma ayuda.
  Future<Auxilio> pedir(PedidoAuxilio pedido);

  /// La mía en marcha y, si no hay, la más cercana a la que puedo ir. Con [id], esa: si es mía, también cerrada.
  Future<Auxilio?> actual([String? id]);

  /// «Voy a ayudar» y, con [llegue], «Ya llegué».
  Future<Auxilio> voy(String id, {bool llegue = false});

  /// «Ahora no» y «No puedo ir».
  Future<void> dejar(String id);

  /// La terminan los dos. [cancelar] y [gracias], solo quien la pidió; las gracias, también después de cerrada.
  Future<void> cerrar(String id, {String? gracias, bool cancelar = false});

  /// El interruptor «Quiero ayudar a otros».
  Future<void> quieroAyudar({required bool si});

  /// Como `actualizarPosicion` del perfil y, en la misma llamada, dice si hay una [ayuda] (si voy a una, se la manda a quien
  /// me espera) y cuáles de [viajes] ya no siguen. Lanza el error tal cual, como la otra.
  Future<RespuestaPosicion> enviarPosicion(
    LatLng punto, {
    required bool ayuda,
    List<String> viajes = const [],
  });
}

final auxilioRepositorioProvider = Provider<AuxilioRepositorio>(
  (ref) =>
      throw UnimplementedError('auxilioRepositorioProvider sin configurar'),
);
