import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/features/pedidos/domicilio.dart';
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

/// «A acordar» llega sin precio ni moneda. A una app anterior el servidor le manda 0 «A ACORDAR», y así pudo quedar
/// guardado en el teléfono.
double? precioLeido(Object? v) => switch (_decimal(v)) {
  final d? when d > 0 => d,
  _ => null,
};
String? monedaLeida(Object? v) => v == 'A ACORDAR' ? null : v as String?;

TipoTransporte? _tipo(Object? v) =>
    v == null ? null : TipoTransporte.desde(v as String);
LatLng? _punto(Object? lat, Object? lon) =>
    lat == null || lon == null ? null : LatLng(_decimal(lat)!, _decimal(lon)!);

/// Lo que se manda a `pedir_viaje` o, con [domicilio], a `pedir_domicilio`. El [id] lo crea el teléfono:
/// repetir el envío con el mismo no duplica el pedido.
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
    this.ficha,
    this.domicilio,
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

  /// La ficha del conductor que debe verlo primero; null = todos a la vez.
  final String? ficha;

  /// Lo que se lleva; null = un viaje.
  final Domicilio? domicilio;

  NuevoPedido conId(String id) => NuevoPedido(
    id: id,
    recogida: recogida,
    ciudad: ciudad,
    referencia: referencia,
    destino: destino,
    destinoPunto: destinoPunto,
    hora: hora,
    tipo: tipo,
    nota: nota,
    ficha: ficha,
    domicilio: domicilio,
  );
}

/// Lo que devuelve `pedir_viaje`.
class PedidoCreado {
  const new({
    required this.id,
    required this.caducaEn,
    required this.conductoresCerca,
    this.preferenteHasta,
  });

  factory desde(Map<String, dynamic> f) => PedidoCreado(
    id: f['id'] as String,
    caducaEn: _horaFija(f['caduca_en']),
    conductoresCerca: _entero(f['conductores_cerca']) ?? 0,
    preferenteHasta: _hora(f['preferente_hasta']),
  );

  final String id;
  final DateTime caducaEn;
  final int conductoresCerca;

  /// Hasta cuándo lo ve solo el conductor elegido. null = salió para todos: no se eligió a nadie o no podía recibirlo.
  final DateTime? preferenteHasta;
}

/// El conductor al que se le pidió primero.
class Preferente {
  const new({required this.nombre, this.hasta});

  factory desde(Map<String, dynamic> f) =>
      Preferente(nombre: f['nombre'] as String, hasta: _hora(f['hasta']));

  /// Lo que dura su ventaja (lo fija el servidor).
  static const ventaja = Duration(minutes: 1);

  final String nombre;

  /// Hasta cuándo es el único que lo ve, según el reloj del teléfono. null = no podía recibirlo y salió para todos.
  final DateTime? hasta;

  /// Lo que le queda. Con el reloj mal puesto, nunca más de [ventaja].
  Duration falta(DateTime ahora) {
    final f = hasta?.difference(ahora) ?? Duration.zero;
    return f.isNegative
        ? Duration.zero
        : f > ventaja
        ? ventaja
        : f;
  }

  Map<String, dynamic> aMapa() => {
    'nombre': nombre,
    'hasta': ?hasta?.toUtc().toIso8601String(),
  };
}

/// Una posición y cuánto hacía de ella al preguntar. No es una hora: el reloj del teléfono puede ir mal.
class PosicionLeida {
  const new(this.punto, this.hace, {this.aMano = false});

  factory desde(Map<String, dynamic> f) => PosicionLeida(
    _punto(f['lat'], f['lon'])!,
    Duration(seconds: _entero(f['hace_s']) ?? 0),
    aMano: f['mano'] == true,
  );

  final LatLng punto;
  final Duration hace;

  /// La puso él en el mapa y el GPS aún no la confirma.
  final bool aMano;
}

/// La última vez que se supo dónde estaba el conductor, con la hora de este teléfono.
class ConductorVisto {
  const new(this.punto, this.hora, {this.aMano = false});

  factory desde(Map<String, dynamic> f) => ConductorVisto(
    _punto(f['lat'], f['lon'])!,
    _horaFija(f['hora']),
    aMano: f['mano'] == true,
  );

  final LatLng punto;
  final DateTime hora;

  /// Como en [PosicionLeida].
  final bool aMano;

  /// Un reloj atrasado después no da edades negativas.
  Duration edad(DateTime ahora) {
    final e = ahora.difference(hora);
    return e.isNegative ? Duration.zero : e;
  }

  Map<String, dynamic> aMapa() => {
    'lat': punto.latitude,
    'lon': punto.longitude,
    'hora': hora.toUtc().toIso8601String(),
    if (aMano) 'mano': true,
  };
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
    this.llegadaEn,
    this.conductor,
    this.domicilio,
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
    llegadaEn: _hora(f['llegada_en']),
    conductor: switch (f['conductor_en']) {
      final Map<String, dynamic> c => PosicionLeida.desde(c),
      _ => null,
    },
    domicilio: Domicilio.leer(f['domicilio']),
  );

  /// Columnas que necesita [Solicitud.desde].
  static const columnas =
      'id, estado, caduca_en, punto_referencia, destino_texto, hora_recogida, tipo, nota, cancelada_por, llegada_en, domicilio';

  /// Con dónde está el conductor, si va a recogerle.
  static const columnasConConductor = '$columnas, conductor_en';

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

  /// Cuándo dijo el conductor que llegó a la recogida.
  final DateTime? llegadaEn;

  /// Dónde está el conductor. Solo sale si se pidió y toca verlo; no se guarda con la solicitud.
  final PosicionLeida? conductor;

  /// Lo que se lleva; null en un viaje.
  final Domicilio? domicilio;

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
    'llegada_en': llegadaEn?.toUtc().toIso8601String(),
    'domicilio': ?domicilio?.aMapa(),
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
    llegadaEn: llegadaEn,
    domicilio: domicilio,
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
    this.recogida,
    this.destinoPunto,
    this.paraTi = false,
    this.soloTuyaHasta,
    this.domicilio,
  });

  /// Las que manda el servidor de una vez. Con menos, o con más (así contesta a una app que no conoce), no hay otras.
  static const porPagina = 20;

  /// [pedida]: cuándo se mandó la consulta. La ventaja se cuenta desde ahí, para no enseñar nunca más de la que queda.
  factory desde(Map<String, dynamic> f, {DateTime? pedida}) => SolicitudCercana(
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
            precio: precioLeido(f['precio']),
            moneda: monedaLeida(f['moneda']),
            llegaMin: _entero(f['llega_min']),
          ),
    recogida: _punto(f['lat'], f['lon']),
    destinoPunto: _punto(f['destino_lat'], f['destino_lon']),
    paraTi: (f['para_ti'] as bool?) ?? false,
    soloTuyaHasta: switch (_entero(f['ventaja_s'])) {
      final s? => pedida?.add(Duration(seconds: s)),
      null => null,
    },
    domicilio: Domicilio.leer(f['domicilio']),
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

  /// Los dos aproximados: el servidor los redondea a unos 150 m.
  final LatLng? recogida;

  /// null si el cliente no marcó el destino en el mapa.
  final LatLng? destinoPunto;

  /// El cliente le eligió a él.
  final bool paraTi;

  /// Hasta cuándo la ve solo él, con la hora de este teléfono; null si el servidor no lo dijo.
  final DateTime? soloTuyaHasta;

  /// Lo que se lleva, sin quién recibe; null en un viaje.
  final Domicilio? domicilio;

  /// A dónde va, como se enseña antes de que lo elijan si el teléfono no sabe la zona ([zonaProvider]). De un domicilio, solo
  /// la calle.
  String? get aDonde => switch (domicilio) {
    // Escrito a mano y sin punto: puede decir de más, y el teléfono no sabe por dónde cae.
    null => destino == null ? null : 'Lo sabrás si te elige',
    Domicilio(:final cerca?) => 'Cerca de $cerca',
    _ => 'Sin la calle: míralo en el mapa',
  };

  /// Metros de la recogida al destino en línea recta, no por las calles; null si falta un punto.
  double? get largo => switch ((recogida, destinoPunto)) {
    (final LatLng a, final LatLng b) => const Distance()(a, b),
    _ => null,
  };

  SolicitudCercana conOferta(MiOferta? oferta) => SolicitudCercana(
    id: id,
    distancia: distancia,
    caducaEn: caducaEn,
    referencia: referencia,
    destino: destino,
    hora: hora,
    nota: nota,
    oferta: oferta,
    recogida: recogida,
    destinoPunto: destinoPunto,
    paraTi: paraTi,
    soloTuyaHasta: soloTuyaHasta,
    domicilio: domicilio,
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

  /// null, con [moneda]: a acordar.
  final double? precio;
  final String? moneda;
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

  /// null, con [moneda]: a acordar.
  final double? precio;

  /// Tres letras, p. ej. CUP.
  final String? moneda;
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
    this.nivel,
    this.aMano = false,
  });

  factory desde(Map<String, dynamic> f) => Oferta(
    id: f['id'] as String,
    precio: precioLeido(f['precio']),
    moneda: monedaLeida(f['moneda']),
    llegaMin: _entero(f['llega_min']),
    distancia: _entero(f['distancia_m']) ?? 0,
    nombre: (f['nombre'] as String?) ?? '',
    tipo: _tipo(f['tipo']),
    marca: f['marca'] as String?,
    color: f['color'] as String?,
    nivel: f['nivel'] as String?,
    aMano: f['a_mano'] == true,
  );

  final String id;

  /// null, con [moneda]: a acordar.
  final double? precio;
  final String? moneda;
  final int? llegaMin;

  /// Metros, redondeados a 100 por privacidad.
  final int distancia;
  final String nombre;
  final TipoTransporte? tipo;
  final String? marca;
  final String? color;

  /// El nombre del nivel del conductor, si lo enseña y no es el primero.
  final String? nivel;

  /// Su posición la puso él en el mapa y el GPS aún no la confirma.
  final bool aMano;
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
    this.llegadaEn,
    this.domicilio,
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
    precio: precioLeido(f['precio']),
    moneda: monedaLeida(f['moneda']),
    llegaMin: _entero(f['llega_min']),
    recogidaEn: _horaFija(f['recogida_en']),
    recogida: _punto(f['lat'], f['lon'])!,
    referencia: f['referencia'] as String?,
    destino: f['destino'] as String?,
    destinoPunto: _punto(f['destino_lat'], f['destino_lon']),
    nota: f['nota'] as String?,
    llegadaEn: _hora(f['llegada_en']),
    domicilio: Domicilio.leer(f['domicilio']),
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

  /// null, con [moneda]: a acordar.
  final double? precio;
  final String? moneda;
  final int? llegaMin;
  final DateTime recogidaEn;
  final LatLng recogida;
  final String? referencia;
  final String? destino;
  final LatLng? destinoPunto;
  final String? nota;

  /// Cuándo dijo el conductor que llegó a la recogida.
  final DateTime? llegadaEn;

  /// Lo que se lleva, con quién recibe; null en un viaje.
  final Domicilio? domicilio;

  /// Nadie lo cerró y su recogida fue hace mucho. El servidor no caduca los viajes acordados.
  bool olvidado(DateTime ahora) => viajeOlvidado(recogidaEn, ahora);

  /// Con los nombres de la base: sirve para [Viaje.desde].
  Map<String, dynamic> aMapa() => {
    'id': id,
    'estado': estado.name,
    'soy_conductor': soyConductor,
    'nombre': nombre,
    'telefono': telefono,
    'tipo': tipo?.name,
    'marca': marca,
    'color': color,
    'chapa': chapa,
    'precio': precio,
    'moneda': moneda,
    'llega_min': llegaMin,
    'recogida_en': recogidaEn.toUtc().toIso8601String(),
    'lat': recogida.latitude,
    'lon': recogida.longitude,
    'referencia': referencia,
    'destino': destino,
    'destino_lat': destinoPunto?.latitude,
    'destino_lon': destinoPunto?.longitude,
    'nota': nota,
    'llegada_en': llegadaEn?.toUtc().toIso8601String(),
    'domicilio': ?domicilio?.aMapa(),
  };

  Viaje conDomicilio(Domicilio d) =>
      Viaje.desde({...aMapa(), 'domicilio': d.aMapa()});

  Viaje conLlegada(DateTime hora) =>
      Viaje.desde({...aMapa(), 'llegada_en': hora.toUtc().toIso8601String()});
}

/// Conductor: lo ganado en una moneda (`mi_dia`). El día y la semana son los de Cuba; la semana empieza el lunes.
class Ganado {
  const new({
    required this.moneda,
    required this.viajesHoy,
    required this.hoy,
    required this.viajesSemana,
    required this.semana,
  });

  factory desde(Map<String, dynamic> f) => Ganado(
    moneda: monedaLeida(f['moneda']),
    viajesHoy: _entero(f['viajes_hoy'])!,
    hoy: _decimal(f['ganado_hoy'])!,
    viajesSemana: _entero(f['viajes_semana'])!,
    semana: _decimal(f['ganado_semana'])!,
  );

  /// null: los viajes a acordar sin importe apuntado. Cuentan, pero no suman.
  final String? moneda;
  final int viajesHoy;
  final double hoy;
  final int viajesSemana;
  final double semana;

  /// Con los nombres de la base: sirve para [Ganado.desde].
  Map<String, dynamic> aMapa() => {
    'moneda': moneda,
    'viajes_hoy': viajesHoy,
    'ganado_hoy': hoy,
    'viajes_semana': viajesSemana,
    'ganado_semana': semana,
  };
}

/// Un viaje con esta hora de recogida ya no se da por en curso. El mismo límite que `abrir_app()` en el servidor.
bool viajeOlvidado(DateTime recogida, DateTime ahora) =>
    !recogida.isAfter(ahora.subtract(const Duration(hours: 12)));

/// Lo que el servidor deja hacer a este conductor. Viene dentro de `abrir_app`, y solo con lo que NO puede.
class OpcionesConductor {
  const new({this.aAcordar = true, this.tarifa = true});

  factory desde(Map<String, dynamic>? f) => OpcionesConductor(
    aAcordar: f?['precio_a_acordar'] != false,
    tarifa: f?['tarifa_en_ficha'] != false,
  );

  /// Puede ofertar «a acordar».
  final bool aAcordar;

  /// Puede poner su tarifa orientativa en la ficha.
  final bool tarifa;

  Map<String, dynamic> aMapa() => {
    'precio_a_acordar': aAcordar,
    'tarifa_en_ficha': tarifa,
  };
}
