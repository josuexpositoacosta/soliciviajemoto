import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/features/pedidos/pedido.dart';
import 'package:uuid/uuid.dart';

/// Por qué falló una operación de pedidos.
enum MotivoFallo {
  /// PT404: no existe o no es tuyo.
  noExiste,

  /// PT409: el estado ya no lo permite.
  yaNoSePuede,

  /// 23514: un dato no vale o falta una regla (licencia, disponible…).
  noValido,

  /// 42501: hay que volver a entrar.
  sinSesion,

  /// No hubo respuesta: puede que el servidor SÍ lo guardara. Se reintenta con el mismo id.
  sinRed,

  /// El servidor falló. También se puede reintentar con el mismo id.
  servidor,

  /// PT410: la función se apagó desde control.
  apagada,
}

/// Una operación de pedidos no salió; [mensaje] se enseña tal cual.
class PedidoFallido implements Exception {
  const new(this.motivo, this.mensaje, {this.faltaPrecio = false, this.campo});

  /// La oferta «a acordar» no vale para esta solicitud: hay que ponerle un precio.
  final bool faltaPrecio;

  /// Qué dato del domicilio no vale: «telefono», «cobro»… null si no lo dice.
  final String? campo;

  final MotivoFallo motivo;
  final String mensaje;

  /// No se sabe si el servidor llegó a hacerlo: hay que reintentar con el mismo id o consultar.
  bool get dudoso =>
      motivo == MotivoFallo.sinRed || motivo == MotivoFallo.servidor;

  /// La solicitud o la oferta ya no está como creíamos: hay que volver a leerla.
  bool get cambioDeEstado =>
      motivo == MotivoFallo.noExiste || motivo == MotivoFallo.yaNoSePuede;

  @override
  String toString() => mensaje;
}

/// Las solicitudes que el servidor buscó al abrir la app, y desde dónde.
///
/// [lista] null = no tenía una posición reciente del conductor: no se sabe, que no es lo mismo que ninguna.
typedef SolicitudesAlAbrir = ({List<SolicitudCercana>? lista, LatLng? desde});

/// Pedidos y ofertas. Todo lanza [PedidoFallido]. En las pruebas se sustituye por `PedidosFalso`.
abstract class PedidosRepositorio {
  // ── Cliente ──

  /// Un viaje o, con [NuevoPedido.domicilio], un domicilio. Repetir con el mismo id devuelve el mismo pedido.
  Future<PedidoCreado> pedirViaje(NuevoPedido pedido);

  /// La solicitud abierta o, si no hay, el viaje asignado más reciente. null si no hay nada en curso.
  Future<Solicitud?> solicitudEnCurso();

  /// Una solicitud propia (para saber si sigue abierta o quién la canceló).
  Future<Solicitud?> solicitud(String id);

  Future<List<Oferta>> ofertasRecibidas(String solicitudId);

  /// Repetir con el mismo id devuelve el mismo viaje.
  Future<Viaje> aceptarOferta(String ofertaId);

  /// Rechaza solo las de [ofertas], las que el cliente ha visto. La solicitud sigue abierta.
  Future<void> rechazarOfertas(String solicitudId, Iterable<String> ofertas);

  /// Abierta o ya con conductor.
  Future<void> cancelarSolicitud(String solicitudId);

  // ── Conductor ──

  /// Las primeras o, con [tras], las que siguen a esa: [SolicitudCercana.porPagina] cada vez.
  Future<List<SolicitudCercana>> solicitudesCercanas({String? tras});

  /// Las que ya llegaron con la apertura, sin pedir nada; null si no hay o ya se dieron.
  Future<SolicitudesAlAbrir?> solicitudesAlAbrir();

  /// Con un id nuevo sustituye a la oferta anterior. Devuelve en qué estado quedó.
  Future<EstadoOferta> enviarOferta(NuevaOferta oferta);

  Future<void> retirarOferta(String ofertaId);

  /// El conductor asignado cancela el viaje. No reabre el pedido.
  Future<void> cancelarViaje(String solicitudId);

  /// Avisa al cliente de que está en la recogida. Devuelve la hora que quedó; repetirlo no la cambia ni avisa otra vez.
  Future<DateTime> yaLlegue(String solicitudId);

  /// Lo ganado hoy y esta semana, por moneda. Vacío si no ha terminado viajes.
  Future<List<Ganado>> miDia();

  /// Lo cobrado en un viaje a acordar ya terminado: una vez, en 7 días. Repetirlo igual no hace nada.
  Future<void> apuntarCobrado(
    String solicitudId,
    double importe,
    String moneda,
  );

  /// Lo que trajo la apertura sobre lo que puede hacer; null si no hay o ya se dio. No pide nada aparte.
  Future<OpcionesConductor?> opcionesAlAbrir();

  // ── Los dos ──

  /// Los viajes asignados; el primero es el que toca. Vacío si no hay.
  Future<List<Viaje>> viajesActuales();

  Future<void> terminarViaje(String solicitudId);
}

/// Qué pasa en el canal de avisos en vivo.
enum TipoAviso {
  /// Conectado o reconectado: hay que consultar, porque los avisos perdidos no se repiten.
  conectado,

  /// Sin avisos en vivo: hay que consultar cada cierto tiempo.
  caido,

  /// Como [caido], y se sabe que es porque el teléfono no tiene internet.
  sinRed,

  /// Cliente: llegó, cambió o se retiró una oferta.
  ofertas,

  /// Cliente: el conductor llegó, terminó o canceló. Conductor: aceptaron su oferta, o el cliente terminó o canceló.
  viaje,

  /// Conductor: un cliente le eligió a él; la solicitud la ve antes que nadie.
  pedido,

  /// Cliente: por dónde viene su conductor.
  posicion,
}

class Aviso {
  const new(this.tipo, [this.solicitudId, this.punto]);

  final TipoAviso tipo;

  /// Solo en [TipoAviso.ofertas], [TipoAviso.viaje], [TipoAviso.pedido] y [TipoAviso.posicion].
  final String? solicitudId;

  /// Solo en [TipoAviso.posicion].
  final LatLng? punto;
}

/// Avisos en vivo (Realtime). El canal se abre al escuchar el stream y se cierra al cancelar la suscripción: hay que
/// escucharlo SOLO con la pantalla que lo necesita delante y la app en primer plano.
abstract class AvisosPedidos {
  Stream<Aviso> deCliente();

  Stream<Aviso> deConductor();
}

final pedidosRepositorioProvider = Provider<PedidosRepositorio>(
  (ref) =>
      throw UnimplementedError('pedidosRepositorioProvider sin configurar'),
);

final avisosPedidosProvider = Provider<AvisosPedidos>(
  (ref) => throw UnimplementedError('avisosPedidosProvider sin configurar'),
);

/// Crea los identificadores (uuid) de pedidos y ofertas en el teléfono.
final nuevoIdProvider = Provider<String Function()>(
  (ref) =>
      () => const Uuid().v4(),
);
