import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/features/perfil/transporte.dart';

/// Datos de pedidos y ofertas: lo que mandan y devuelven las funciones de `docs/03-datos.md`, «Pedidos y ofertas».

/// Estado de una solicitud (el enum `estado_solicitud` de la base).
enum EstadoSolicitud { abierta, asignada, caducada, cancelada, completada }

/// Estado de una oferta (el enum `estado_oferta` de la base).
enum EstadoOferta { enviada, aceptada, rechazada, retirada }

/// Quién canceló (el enum `parte_viaje` de la base).
enum ParteViaje { cliente, conductor }

double? _decimal(Object? v) => (v as num?)?.toDouble();
int? _entero(Object? v) => (v as num?)?.toInt();
DateTime? _hora(Object? v) =>
    v == null ? null : DateTime.parse(v as String).toLocal();
DateTime _horaFija(Object? v) => DateTime.parse(v! as String).toLocal();
TipoTransporte? _tipo(Object? v) =>
    v == null ? null : TipoTransporte.desde(v as String);
LatLng? _punto(Object? lat, Object? lon) =>
    lat == null || lon == null ? null : LatLng(_decimal(lat)!, _decimal(lon)!);

/// Lo que se manda a `pedir_viaje`. El [id] lo crea el teléfono: repetir el envío con el mismo no duplica el pedido.
class NuevoPedido {
  const new({
    required this.id,
    required this.recogida,
    required this.ciudad,
    this.referencia,
    this.destino,
    this.destinoPunto,
    this.hora,
    this.tipo,
    this.nota,
  });

  final String id;
  final LatLng recogida;
  final String ciudad;
  final String? referencia;
  final String? destino;
  final LatLng? destinoPunto;

  /// null = ahora.
  final DateTime? hora;

  /// null = cualquiera.
  final TipoTransporte? tipo;
  final String? nota;
}

/// Lo que devuelve `pedir_viaje`.
class PedidoCreado {
  const new({
    required this.id,
    required this.caducaEn,
    required this.conductoresCerca,
  });

  factory desde(Map<String, dynamic> f) => PedidoCreado(
    id: f['id'] as String,
    caducaEn: _horaFija(f['caduca_en']),
    conductoresCerca: _entero(f['conductores_cerca']) ?? 0,
  );

  final String id;
  final DateTime caducaEn;
  final int conductoresCerca;
}

/// Una solicitud propia del cliente (fila de `solicitudes`).
class Solicitud {
  const new({
    required this.id,
    required this.estado,
    required this.caducaEn,
    this.referencia,
    this.destino,
    this.hora,
    this.tipo,
    this.nota,
    this.canceladaPor,
  });

  factory desde(Map<String, dynamic> f) => Solicitud(
    id: f['id'] as String,
    estado: EstadoSolicitud.values.byName(f['estado'] as String),
    caducaEn: _horaFija(f['caduca_en']),
    referencia: f['punto_referencia'] as String?,
    destino: f['destino_texto'] as String?,
    hora: _hora(f['hora_recogida']),
    tipo: _tipo(f['tipo']),
    nota: f['nota'] as String?,
    canceladaPor: ParteViaje.values.asNameMap()[f['cancelada_por']],
  );

  /// Columnas que necesita [Solicitud.desde].
  static const columnas =
      'id, estado, caduca_en, punto_referencia, destino_texto, hora_recogida, tipo, nota, cancelada_por';

  final String id;
  final EstadoSolicitud estado;
  final DateTime caducaEn;
  final String? referencia;
  final String? destino;

  /// null = ahora.
  final DateTime? hora;

  /// null = cualquiera.
  final TipoTransporte? tipo;
  final String? nota;

  /// Solo si está cancelada.
  final ParteViaje? canceladaPor;

  /// Con los nombres de la base: sirve para [Solicitud.desde].
  Map<String, dynamic> aMapa() => {
    'id': id,
    'estado': estado.name,
    'caduca_en': caducaEn.toUtc().toIso8601String(),
    'punto_referencia': referencia,
    'destino_texto': destino,
    'hora_recogida': hora?.toUtc().toIso8601String(),
    'tipo': tipo?.name,
    'nota': nota,
    'cancelada_por': canceladaPor?.name,
  };

  Solicitud conEstado(EstadoSolicitud estado) => Solicitud(
    id: id,
    estado: estado,
    caducaEn: caducaEn,
    referencia: referencia,
    destino: destino,
    hora: hora,
    tipo: tipo,
    nota: nota,
    canceladaPor: canceladaPor,
  );
}

/// Conductor: una solicitud abierta cerca (`solicitudes_cercanas`), con su oferta si ya la hizo.
class SolicitudCercana {
  const new({
    required this.id,
    required this.distancia,
    required this.caducaEn,
    this.referencia,
    this.destino,
    this.hora,
    this.nota,
    this.oferta,
  });

  factory desde(Map<String, dynamic> f) => SolicitudCercana(
    id: f['id'] as String,
    referencia: f['referencia'] as String?,
    destino: f['destino'] as String?,
    hora: _hora(f['hora_recogida']),
    nota: f['nota'] as String?,
    distancia: _entero(f['distancia_m']) ?? 0,
    caducaEn: _horaFija(f['caduca_en']),
    oferta: f['oferta_id'] == null
        ? null
        : MiOferta(
            id: f['oferta_id'] as String,
            estado: EstadoOferta.values.byName(f['oferta_estado'] as String),
            precio: _decimal(f['precio'])!,
            moneda: f['moneda'] as String,
            llegaMin: _entero(f['llega_min']),
          ),
  );

  final String id;
  final String? referencia;
  final String? destino;

  /// null = ahora.
  final DateTime? hora;
  final String? nota;

  /// Metros, redondeados a 100 por privacidad.
  final int distancia;
  final DateTime caducaEn;
  final MiOferta? oferta;

  SolicitudCercana conOferta(MiOferta? oferta) => SolicitudCercana(
    id: id,
    distancia: distancia,
    caducaEn: caducaEn,
    referencia: referencia,
    destino: destino,
    hora: hora,
    nota: nota,
    oferta: oferta,
  );
}

/// Conductor: su última oferta para una solicitud.
class MiOferta {
  const new({
    required this.id,
    required this.estado,
    required this.precio,
    required this.moneda,
    this.llegaMin,
  });

  final String id;
  final EstadoOferta estado;
  final double precio;
  final String moneda;
  final int? llegaMin;
}

/// Lo que se manda a `enviar_oferta`. Reintentar va con el mismo [id]; cambiar el precio, con uno nuevo.
class NuevaOferta {
  const new({
    required this.id,
    required this.solicitudId,
    required this.precio,
    required this.moneda,
    this.llegaMin,
  });

  final String id;
  final String solicitudId;
  final double precio;

  /// Tres letras, p. ej. CUP.
  final String moneda;
  final int? llegaMin;
}

/// Cliente: una oferta recibida (`ofertas_recibidas`), sin teléfono ni chapa.
class Oferta {
  const new({
    required this.id,
    required this.precio,
    required this.moneda,
    required this.distancia,
    required this.nombre,
    this.llegaMin,
    this.tipo,
    this.marca,
    this.color,
  });

  factory desde(Map<String, dynamic> f) => Oferta(
    id: f['id'] as String,
    precio: _decimal(f['precio'])!,
    moneda: f['moneda'] as String,
    llegaMin: _entero(f['llega_min']),
    distancia: _entero(f['distancia_m']) ?? 0,
    nombre: (f['nombre'] as String?) ?? '',
    tipo: _tipo(f['tipo']),
    marca: f['marca'] as String?,
    color: f['color'] as String?,
  );

  final String id;
  final double precio;
  final String moneda;
  final int? llegaMin;

  /// Metros, redondeados a 100 por privacidad.
  final int distancia;
  final String nombre;
  final TipoTransporte? tipo;
  final String? marca;
  final String? color;
}

/// Un viaje asignado con los datos cruzados (`viaje_actual`, `aceptar_oferta`).
class Viaje {
  const new({
    required this.id,
    required this.estado,
    required this.soyConductor,
    required this.nombre,
    required this.precio,
    required this.moneda,
    required this.recogidaEn,
    required this.recogida,
    this.telefono,
    this.tipo,
    this.marca,
    this.color,
    this.chapa,
    this.llegaMin,
    this.referencia,
    this.destino,
    this.destinoPunto,
    this.nota,
  });

  factory desde(Map<String, dynamic> f) => Viaje(
    id: f['id'] as String,
    estado: EstadoSolicitud.values.byName(f['estado'] as String),
    soyConductor: f['soy_conductor'] as bool,
    nombre: (f['nombre'] as String?) ?? '',
    telefono: f['telefono'] as String?,
    tipo: _tipo(f['tipo']),
    marca: f['marca'] as String?,
    color: f['color'] as String?,
    chapa: f['chapa'] as String?,
    precio: _decimal(f['precio'])!,
    moneda: f['moneda'] as String,
    llegaMin: _entero(f['llega_min']),
    recogidaEn: _horaFija(f['recogida_en']),
    recogida: _punto(f['lat'], f['lon'])!,
    referencia: f['referencia'] as String?,
    destino: f['destino'] as String?,
    destinoPunto: _punto(f['destino_lat'], f['destino_lon']),
    nota: f['nota'] as String?,
  );

  /// El id de la solicitud.
  final String id;
  final EstadoSolicitud estado;
  final bool soyConductor;

  /// El nombre y el teléfono de la OTRA parte.
  final String nombre;
  final String? telefono;

  /// Transporte del conductor: [tipo], [marca], [color] y [chapa] solo le llegan al cliente.
  final TipoTransporte? tipo;
  final String? marca;
  final String? color;
  final String? chapa;
  final double precio;
  final String moneda;
  final int? llegaMin;
  final DateTime recogidaEn;
  final LatLng recogida;
  final String? referencia;
  final String? destino;
  final LatLng? destinoPunto;
  final String? nota;
}
