import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/features/pedidos/domicilio.dart';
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
  const new(
    this.motivo,
    this.mensaje, {
    this.faltaPrecio = false,
    this.campo,
    this.minutos,
  });

  /// La oferta «a acordar» no vale para esta solicitud: hay que ponerle un precio.
  final bool faltaPrecio;

  /// Del domicilio, qué dato no vale («telefono», «cobro»…) o qué lo impide («cancelado», «pronto»…). null si no lo dice.
  final String? campo;

  /// Con [sinSenal], cuánto hace que no se sabe del conductor; null si no se sabe.
  final int? minutos;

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

/// El [PedidoFallido.campo] de quien ya tiene todos los viajes acordados que se pueden tener a la vez.
const topeAcordados = 'tope_acordados';

/// El [PedidoFallido.campo] al elegir a un conductor del que no se sabe hace rato, o que dejó de estar disponible: se
/// pregunta, y si lo quiere igual se acepta con `sinSenal`.
const sinSenal = 'sin_senal';
const noDisponible = 'no_disponible';

/// Las solicitudes que el servidor buscó al abrir la app, y desde dónde.
///
/// [lista] null = no tenía una posición reciente del conductor: no se sabe, que no es lo mismo que ninguna.
typedef SolicitudesAlAbrir = ({List<SolicitudCercana>? lista, LatLng? desde});

/// Lo que contesta `entregar`. Con [entrega] null el código no era ese, y [quedan] intentos.
typedef RespuestaEntrega = ({Entrega? entrega, DateTime? en, int quedan});

/// Pedidos y ofertas. Todo lanza [PedidoFallido]. En las pruebas se sustituye por `PedidosFalso`.
abstract class PedidosRepositorio {
  // ── Cliente ──

  /// Un viaje o, con [NuevoPedido.domicilio], un domicilio. Repetir con el mismo id devuelve el mismo pedido.
  Future<PedidoCreado> pedirViaje(NuevoPedido pedido);

  /// La solicitud abierta, si la hay, y los viajes acordados, en cualquier orden. Un servidor de antes puede contar solo uno.
  Future<List<Solicitud>> solicitudesEnCurso();

  /// Una solicitud propia (para saber si sigue abierta o quién la canceló).
  Future<Solicitud?> solicitud(String id);

  Future<List<Oferta>> ofertasRecibidas(String solicitudId);

  /// Repetir con el mismo id devuelve el mismo viaje. Con [aunqueNoSeVea], también si no hay señal del conductor.
  Future<Viaje> aceptarOferta(String ofertaId, {bool aunqueNoSeVea = false});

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

  /// El conductor asignado cancela el viaje. No reabre el pedido. Un domicilio, solo antes de recogerlo y con [motivo].
  Future<void> cancelarViaje(String solicitudId, {MotivoNoLlevar? motivo});

  // Los tres de un domicilio, en este orden. [hace]: cuánto hace que se tocó. Repetirlos no hace daño.

  /// Ya lo tiene. null si para el servidor ya estaba entregado.
  Future<DateTime?> recogido(String solicitudId, {required Duration hace});

  /// Con el código o con el motivo de no tenerlo. Con [hace] null, delante de quien recibe: si el código no es, se puede
  /// probar otro. Con valor ya se entregó y se cuenta después: se cierra siempre.
  Future<RespuestaEntrega> entregar(
    String solicitudId, {
    String? codigo,
    MotivoSinCodigo? motivo,
    Duration? hace,
  });

  /// Apunta, solo para el conductor, que dio el dinero; con [devuelto] false lo deshace.
  Future<void> dineroDevuelto(
    String solicitudId, {
    required bool devuelto,
    required Duration hace,
  });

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

  /// Conductor: cambió una ayuda suya, o hay una cerca a la que puede ir.
  auxilio,

  /// Conductor: por dónde viene quien va a ayudarle.
  auxilioPosicion('auxilio_posicion');

  new([this._evento]);

  final String? _evento;

  /// Su nombre en el canal.
  String get evento => _evento ?? name;
}

class Aviso {
  const new(this.tipo, [this.solicitudId, this.punto, this.aMano = false]);

  final TipoAviso tipo;

  /// El de la solicitud o, en los dos de una ayuda, el de la ayuda. null en los del propio canal.
  final String? solicitudId;

  /// Solo en [TipoAviso.posicion] y [TipoAviso.auxilioPosicion].
  final LatLng? punto;

  /// Solo en [TipoAviso.posicion]: [punto] lo puso él en el mapa y el GPS aún no lo confirma.
  final bool aMano;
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
