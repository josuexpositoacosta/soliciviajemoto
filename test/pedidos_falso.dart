import 'dart:async';

import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/features/pedidos/domicilio.dart';
import 'package:soliciviajemoto/features/pedidos/pedido.dart';
import 'package:soliciviajemoto/features/pedidos/pedidos_repositorio.dart';
import 'package:soliciviajemoto/features/pedidos/telefono.dart';

const sinRed = PedidoFallido(MotivoFallo.sinRed, 'Sin conexión.');

/// Pedidos en memoria, con las reglas del servidor que importan a las pantallas: repetir un id no duplica, un solo
/// pedido abierto y una sola oferta aceptada.
class PedidosFalso implements PedidosRepositorio {
  new({DateTime Function()? reloj}) : reloj = reloj ?? DateTime.now;

  DateTime Function() reloj;

  /// Cada llamada, en orden: «pedir a1», «ofertas a1»…
  final llamadas = <String>[];

  /// Fallos que salen, uno por llamada, en la función de ese nombre. Con [guardarAntesDeFallar] el servidor lo hace
  /// igualmente: es la respuesta la que se pierde.
  final fallos = <String, List<PedidoFallido>>{};
  bool guardarAntesDeFallar = false;

  /// Las ofertas de conductores que no se ven hace rato, y lo que contesta el servidor.
  final sinSenal = <String, PedidoFallido>{};

  /// Como el servidor de antes: al abrir la app solo cuenta una.
  bool soloUna = false;

  /// Sin internet: todo falla, sin contar las llamadas.
  bool caido = false;

  /// Si no es null, las operaciones esperan a que se complete (para probar el doble toque).
  Completer<void>? freno;

  final pedidos = <String, NuevoPedido>{};
  final solicitudes = <String, Solicitud>{};
  final ofertas = <String, List<Oferta>>{};
  final viajes = <String, Viaje>{};
  final aceptadas = <String, String>{};

  /// Dónde está el conductor de cada solicitud, si el cliente puede verlo.
  final posiciones = <String, PosicionLeida>{};
  int conductoresCerca = 4;

  /// Las fichas de quienes pueden recibir un pedido ahora, y hasta cuándo tiene ventaja cada pedido.
  Set<String> puedenRecibir = {};
  final preferentes = <String, DateTime>{};

  // Conductor.
  List<SolicitudCercana> cercanas = const [];

  /// Cuántas manda de una vez: 20, o 30 a una app que no conoce.
  int porPagina = SolicitudCercana.porPagina;

  /// Lo que trajo la apertura; se da una vez, como la de verdad.
  SolicitudesAlAbrir? alAbrir;
  final ofertasEnviadas = <String, NuevaOferta>{};
  final ofertasRetiradas = <String>[];
  final viajesCancelados = <String>[];
  final viajesTerminados = <String>[];
  List<Ganado> ganado = const [];

  /// Lo que trajo la apertura sobre lo que puede hacer el conductor.
  OpcionesConductor? opciones;
  final cobrados = <String, (double, String)>{};

  /// Lo que llegó de cada domicilio, en orden: «recogido 0», «entregar 4827 ahora», «dinero si 5».
  final toques = <String>[];

  /// El código de todos los domicilios, y los que ya probó mal.
  static const codigo = '4827';
  final malos = <String>{};

  /// Los domicilios que quien los mandó canceló, y los motivos de los que dejó el conductor.
  final cancelados = <String>{};
  final motivos = <String, MotivoNoLlevar?>{};

  int veces(String funcion) =>
      llamadas.where((l) => l.split(' ').first == funcion).length;

  Future<T> _hacer<T>(
    String funcion,
    String id,
    FutureOr<T> Function() hecho,
  ) async {
    if (caido) throw sinRed;
    llamadas.add('$funcion $id'.trim());
    await freno?.future;
    final cola = fallos[funcion];
    if (cola != null && cola.isNotEmpty) {
      final fallo = cola.removeAt(0);
      if (guardarAntesDeFallar) await hecho();
      throw fallo;
    }
    return await hecho();
  }

  @override
  Future<PedidoCreado> pedirViaje(NuevoPedido p) => _hacer('pedir', p.id, () {
    final ya = solicitudes[p.id];
    if (ya == null) {
      if (solicitudes.values.any((s) => s.estado == EstadoSolicitud.abierta)) {
        throw const PedidoFallido(
          MotivoFallo.yaNoSePuede,
          'Ya tienes un viaje pedido: cancélalo antes de pedir otro',
        );
      }
      pedidos[p.id] = p;
      solicitudes[p.id] = Solicitud(
        id: p.id,
        estado: EstadoSolicitud.abierta,
        caducaEn: reloj().add(const Duration(minutes: 30)),
        referencia: p.referencia,
        destino: p.destino,
        hora: p.hora,
        tipo: p.tipo,
        nota: p.nota,
        domicilio: p.domicilio,
      );
      if (puedenRecibir.contains(p.ficha)) {
        preferentes[p.id] = reloj().add(const Duration(minutes: 1));
      }
    }
    return PedidoCreado(
      id: p.id,
      caducaEn: solicitudes[p.id]!.caducaEn,
      conductoresCerca: conductoresCerca,
      preferenteHasta: preferentes[p.id],
    );
  });

  @override
  Future<List<Solicitud>> solicitudesEnCurso() => _hacer('enCurso', '', () {
    final todas = [
      for (final e in [EstadoSolicitud.abierta, EstadoSolicitud.asignada])
        for (final s in solicitudes.values)
          if (s.estado == e) s,
    ];
    return soloUna ? todas.take(1).toList() : todas;
  });

  @override
  Future<Solicitud?> solicitud(String id) => _hacer('solicitud', id, () {
    final s = solicitudes[id];
    final p = posiciones[id];
    if (s == null || p == null || s.llegadaEn != null) return s;
    return Solicitud.desde({
      ...s.aMapa(),
      'conductor_en': {
        'lat': p.punto.latitude,
        'lon': p.punto.longitude,
        'hace_s': p.hace.inSeconds,
        if (p.aMano) 'mano': true,
      },
    });
  });

  @override
  Future<List<Oferta>> ofertasRecibidas(String id) => _hacer(
    'ofertas',
    id,
    () => solicitudes[id]?.estado == EstadoSolicitud.abierta
        ? [...?ofertas[id]]
        : const [],
  );

  @override
  Future<Viaje> aceptarOferta(String ofertaId, {bool aunqueNoSeVea = false}) =>
      _hacer('aceptar', ofertaId, () {
        if (sinSenal[ofertaId] case final fallo? when !aunqueNoSeVea) {
          throw fallo;
        }
        for (final MapEntry(key: id, value: lista) in ofertas.entries) {
          for (final o in lista.where((o) => o.id == ofertaId)) {
            if (aceptadas[id] == ofertaId) return viajes[id]!;
            if (solicitudes[id]!.estado != EstadoSolicitud.abierta) {
              throw const PedidoFallido(
                MotivoFallo.yaNoSePuede,
                'Ya aceptaste otro precio para este viaje',
              );
            }
            aceptadas[id] = ofertaId;
            solicitudes[id] = solicitudes[id]!.conEstado(
              EstadoSolicitud.asignada,
            );
            return viajes[id] = viajeCon(o, solicitudes[id]!);
          }
        }
        throw const PedidoFallido(MotivoFallo.noExiste, 'No existe ese precio');
      });

  Viaje viajeCon(Oferta o, Solicitud s) => Viaje(
    id: s.id,
    estado: EstadoSolicitud.asignada,
    soyConductor: false,
    nombre: o.nombre,
    telefono: '+53 5 123 4567',
    tipo: o.tipo,
    marca: o.marca,
    color: o.color,
    chapa: 'P123456',
    precio: o.precio,
    moneda: o.moneda,
    llegaMin: o.llegaMin,
    recogidaEn: s.hora ?? reloj(),
    recogida: const LatLng(22.4067, -79.9647),
    referencia: s.referencia,
    destino: s.destino,
    nota: s.nota,
    domicilio: s.domicilio,
  );

  @override
  Future<void> rechazarOfertas(String id, Iterable<String> ofertas) =>
      _hacer('rechazar', id, () {
        this.ofertas[id] = [
          for (final o in this.ofertas[id] ?? const <Oferta>[])
            if (!ofertas.contains(o.id)) o,
        ];
      });

  @override
  Future<void> cancelarSolicitud(String id) => _hacer('cancelar', id, () {
    final s = solicitudes[id];
    if (s == null) {
      throw const PedidoFallido(
        MotivoFallo.noExiste,
        'No existe esa solicitud',
      );
    }
    solicitudes[id] = s.conEstado(EstadoSolicitud.cancelada);
  });

  @override
  Future<SolicitudesAlAbrir?> solicitudesAlAbrir() async {
    final junta = alAbrir;
    alAbrir = null;
    return junta;
  }

  @override
  Future<List<SolicitudCercana>> solicitudesCercanas({String? tras}) => _hacer(
    'cercanas',
    tras ?? '',
    () => [
      ...cercanas
          .skip(tras == null ? 0 : cercanas.indexWhere((s) => s.id == tras) + 1)
          .take(porPagina),
    ],
  );

  @override
  Future<EstadoOferta> enviarOferta(NuevaOferta o) =>
      _hacer('enviarOferta', o.id, () {
        if (!ofertasEnviadas.containsKey(o.id)) {
          ofertasEnviadas[o.id] = o;
          _ponerOferta(
            (s) => s.id == o.solicitudId,
            MiOferta(
              id: o.id,
              estado: EstadoOferta.enviada,
              precio: o.precio,
              moneda: o.moneda,
              llegaMin: o.llegaMin,
            ),
          );
        }
        return EstadoOferta.enviada;
      });

  void _ponerOferta(bool Function(SolicitudCercana) cual, MiOferta? oferta) =>
      cercanas = [
        for (final s in cercanas)
          if (cual(s)) s.conOferta(oferta) else s,
      ];

  /// El cliente eligió a este conductor para [solicitudId]. Quitar el viaje de [viajes] es que canceló.
  Viaje asignarme(
    String solicitudId, {
    String? telefono,
    LatLng recogida = const LatLng(22.4067, -79.9647),
    Domicilio? domicilio,
  }) {
    final s = cercanas.firstWhere((s) => s.id == solicitudId);
    cercanas = [...cercanas]..remove(s);
    solicitudes[s.id] = Solicitud(
      id: s.id,
      estado: EstadoSolicitud.asignada,
      caducaEn: s.caducaEn,
    );
    return viajes[s.id] = Viaje(
      id: s.id,
      estado: EstadoSolicitud.asignada,
      soyConductor: true,
      nombre: 'Ana Torres',
      telefono: telefono,
      // Sin oferta es un viaje de ejemplo; con una «a acordar», sin precio.
      precio: s.oferta == null ? 150 : s.oferta!.precio,
      moneda: s.oferta == null ? 'CUP' : s.oferta!.moneda,
      llegaMin: 5,
      recogidaEn: s.hora ?? reloj(),
      recogida: recogida,
      referencia: s.referencia,
      destino: s.destino,
      destinoPunto: s.destinoPunto,
      nota: s.nota,
      domicilio: domicilio ?? s.domicilio,
    );
  }

  @override
  Future<void> retirarOferta(String id) => _hacer('retirar', id, () {
    ofertasRetiradas.add(id);
    _ponerOferta((s) => s.oferta?.id == id, null);
  });

  @override
  Future<void> cancelarViaje(String id, {MotivoNoLlevar? motivo}) =>
      _hacer('cancelarViaje', id, () {
        viajesCancelados.add(id);
        motivos[id] = motivo;
        viajes.remove(id);
      });

  void _siCancelado(String id) {
    if (cancelados.contains(id)) {
      throw const PedidoFallido(
        MotivoFallo.yaNoSePuede,
        'Ese domicilio se canceló: llama a quien lo mandó',
        campo: 'cancelado',
      );
    }
  }

  @override
  Future<DateTime?> recogido(String id, {required Duration hace}) =>
      _hacer('recogido', id, () {
        _siCancelado(id);
        toques.add('recogido ${hace.inSeconds}');
        final v = viajes[id]!;
        final hora = v.domicilio!.recogidoEn ?? reloj().subtract(hace);
        viajes[id] = v.conDomicilio(
          v.domicilio!.con({'recogido_en': hora.toUtc().toIso8601String()}),
        );
        return hora;
      });

  @override
  Future<RespuestaEntrega> entregar(
    String id, {
    String? codigo,
    MotivoSinCodigo? motivo,
    Duration? hace,
  }) => _hacer('entregar', id, () {
    _siCancelado(id);
    toques.add(
      'entregar ${codigo ?? motivo!.clave} ${hace?.inSeconds ?? 'ahora'}',
    );
    final bueno = codigo == PedidosFalso.codigo;
    if (codigo != null && !bueno && hace == null) {
      malos.add(codigo);
      return (entrega: null, en: null, quedan: 3 - malos.length);
    }
    viajes.remove(id);
    solicitudes[id] = solicitudes[id]!.conEstado(EstadoSolicitud.completada);
    return (
      entrega: bueno ? Entrega.entregado : Entrega.porAclarar,
      en: reloj().subtract(hace ?? Duration.zero),
      quedan: 0,
    );
  });

  @override
  Future<void> dineroDevuelto(
    String id, {
    required bool devuelto,
    required Duration hace,
  }) => _hacer('dinero', id, () {
    toques.add('dinero ${devuelto ? 'si' : 'no'} ${hace.inSeconds}');
  });

  @override
  Future<List<Viaje>> viajesActuales() => _hacer(
    'viajes',
    '',
    () => [
      for (final v in viajes.values)
        if (solicitudes[v.id]?.estado == EstadoSolicitud.asignada) v,
    ],
  );

  @override
  Future<void> terminarViaje(String id) => _hacer('terminar', id, () {
    viajesTerminados.add(id);
    viajes.remove(id);
    final s = solicitudes[id];
    if (s != null) solicitudes[id] = s.conEstado(EstadoSolicitud.completada);
  });

  /// Como el servidor: la primera vez pone la hora y las demás devuelven la misma.
  @override
  Future<DateTime> yaLlegue(String id) => _hacer('yaLlegue', id, () {
    final v = viajes[id];
    if (v == null) {
      throw const PedidoFallido(MotivoFallo.noExiste, 'No existe ese viaje');
    }
    final hora = v.llegadaEn ?? reloj();
    llegar(id, hora);
    return hora;
  });

  /// El conductor llegó: se ve en el viaje y en la solicitud del cliente.
  void llegar(String id, DateTime hora) {
    viajes[id] = viajes[id]!.conLlegada(hora);
    solicitudes[id] = Solicitud.desde({
      ...solicitudes[id]!.aMapa(),
      'llegada_en': hora.toUtc().toIso8601String(),
    });
  }

  @override
  Future<List<Ganado>> miDia() => _hacer('miDia', '', () => ganado);

  @override
  Future<void> apuntarCobrado(String id, double importe, String moneda) =>
      _hacer('cobrado', id, () {
        cobrados[id] = (importe, moneda);
      });

  @override
  Future<OpcionesConductor?> opcionesAlAbrir() async => opciones;
}

/// Avisos en vivo que se mandan a mano. Por defecto conecta al escuchar.
class AvisosFalsos implements AvisosPedidos {
  bool conecta = true;

  /// Canales abiertos ahora mismo: con la pantalla tapada o la app detrás, tiene que ser 0.
  int abiertos = 0;
  int aperturas = 0;
  final _salidas = <StreamController<Aviso>>{};

  void emitir(Aviso a) {
    for (final s in _salidas.toList()) {
      s.add(a);
    }
  }

  Stream<Aviso> _abrir() {
    late final StreamController<Aviso> salida;
    salida = StreamController<Aviso>(
      onListen: () {
        abiertos++;
        aperturas++;
        _salidas.add(salida);
        if (conecta) salida.add(const Aviso(TipoAviso.conectado));
      },
      onCancel: () {
        abiertos--;
        _salidas.remove(salida);
      },
    );
    return salida.stream;
  }

  @override
  Stream<Aviso> deCliente() => _abrir();

  @override
  Stream<Aviso> deConductor() => _abrir();
}

/// Teléfono falso: apunta a quién se llama.
class TelefonoFalso implements Telefono {
  final llamadas = <String>[];
  bool funciona = true;

  @override
  Future<bool> llamar(String numero) async {
    llamadas.add('tel $numero');
    return funciona;
  }

  @override
  Future<bool> sms(String numero, [String? texto]) async {
    llamadas.add(['sms', numero, ?texto].join(' '));
    return funciona;
  }

  @override
  Future<bool> whatsapp(String numero, String texto) async {
    llamadas.add('whatsapp $numero $texto');
    return funciona;
  }

  @override
  Future<bool> mapa(LatLng punto, String nombre) async {
    llamadas.add('mapa ${punto.latitude},${punto.longitude} $nombre');
    return funciona;
  }

  @override
  Future<bool> compartir(String texto) async {
    llamadas.add('compartir $texto');
    return funciona;
  }
}
