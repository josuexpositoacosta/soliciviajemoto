import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/features/inicio/compartir_posicion.dart';
import 'package:soliciviajemoto/features/pedidos/pedido.dart';
import 'package:soliciviajemoto/features/pedidos/pedidos_repositorio.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';

@immutable
class ConductorEstado {
  const new({
    this.solicitudes,
    this.consultando = false,
    this.fallo,
    this.viajes,
    this.falloViajes = false,
    this.noticia,
  });

  /// null = aún no se ha consultado (o no está disponible).
  final List<SolicitudCercana>? solicitudes;
  final bool consultando;

  /// La última consulta de solicitudes falló: la lista puede estar vieja.
  final PedidoFallido? fallo;

  /// Los viajes asignados; null = aún no se sabe.
  final List<Viaje>? viajes;
  final bool falloViajes;

  /// Algo que pasó sin tocar nada (p. ej. el cliente canceló).
  final String? noticia;

  SolicitudCercana? solicitud(String id) =>
      solicitudes?.where((s) => s.id == id).firstOrNull;

  Viaje? viaje(String id) => viajes?.where((v) => v.id == id).firstOrNull;
}

/// Reúne lo del conductor: solicitudes cerca, sus ofertas y sus viajes.
///
/// Solo gasta datos con la app delante: el canal en vivo avisa de los viajes, y las solicitudes se piden cada 60 s
/// únicamente con la lista a la vista y el conductor disponible.
class ConductorControl extends Notifier<ConductorEstado> {
  static const cadaCuanto = Duration(seconds: 60);

  /// Si el canal no conecta en este rato, los viajes se consultan sin esperarlo.
  static const _esperaCanal = Duration(seconds: 3);

  StreamSubscription<Aviso>? _canal;
  Timer? _espera;
  Timer? _ritmo;
  bool _delante = false;
  bool _lista = false;
  bool _enVivo = false;
  bool _pidiendoSolicitudes = false;
  bool _pidiendoViajes = false;
  bool _otraVezViajes = false;

  /// Hace menos de un minuto que se pidieron las solicitudes.
  bool _reciente = false;

  /// Ofertas sin respuesta, por solicitud: reintentar la misma usa el mismo id.
  final _sinRespuesta = <String, NuevaOferta>{};

  /// Viajes que ha cerrado él: que desaparezcan no es noticia.
  final _cerrados = <String>{};
  String? _elegido;

  PedidosRepositorio get _repo => ref.read(pedidosRepositorioProvider);

  @override
  ConductorEstado build() {
    ref
      ..watch(usuarioConPerfilProvider)
      ..onDispose(_parar);
    return const ConductorEstado();
  }

  void _poner({
    List<SolicitudCercana>? solicitudes,
    bool sinSolicitudes = false,
    bool? consultando,
    PedidoFallido? Function()? fallo,
    List<Viaje>? viajes,
    bool? falloViajes,
    String? Function()? noticia,
  }) {
    if (!ref.mounted) return;
    if (viajes != null) {
      // Yendo a recoger, la posición se manda más a menudo.
      ref.read(recogidasProvider.notifier).poner([
        for (final v in viajes) v.recogidaEn,
      ]);
    }
    state = ConductorEstado(
      solicitudes: sinSolicitudes ? null : solicitudes ?? state.solicitudes,
      consultando: consultando ?? state.consultando,
      fallo: fallo == null ? state.fallo : fallo(),
      viajes: viajes ?? state.viajes,
      falloViajes: falloViajes ?? state.falloViajes,
      noticia: noticia == null ? state.noticia : noticia(),
    );
  }

  /// La app está (o deja de estar) en primer plano.
  void app({required bool delante}) {
    if (delante == _delante) return;
    if (!delante) return _parar();
    _delante = true;
    _enVivo = false;
    _espera = Timer(_esperaCanal, consultarViajes);
    _canal = ref
        .read(avisosPedidosProvider)
        .deConductor()
        .listen(_alAvisar, onError: (_) => _enVivo = false);
    _marcarRitmo();
    if (_lista) unawaited(consultarSolicitudes());
  }

  /// La lista de solicitudes está a la vista y el conductor disponible.
  void lista({required bool activa, required bool disponible}) {
    if (!disponible && (state.solicitudes != null || state.fallo != null)) {
      _poner(sinSolicitudes: true, fallo: () => null);
      _reciente = false;
    }
    if (activa == _lista) return;
    _lista = activa;
    // Al volver de otra pantalla, lo de hace menos de un minuto vale.
    if (activa && _delante && !_reciente) {
      _marcarRitmo();
      unawaited(consultarSolicitudes());
    }
  }

  void _parar() {
    _delante = false;
    _canal?.cancel().ignore();
    _canal = null;
    _espera?.cancel();
    _ritmo?.cancel();
  }

  void _marcarRitmo() {
    _ritmo?.cancel();
    _ritmo = Timer.periodic(cadaCuanto, (_) {
      _reciente = false;
      if (_lista) unawaited(consultarSolicitudes());
      // Sin canal en vivo, los viajes se miran al mismo ritmo si puede haber alguno.
      if ((!_enVivo || state.falloViajes) &&
          (_lista || (state.viajes?.isNotEmpty ?? true))) {
        unawaited(consultarViajes());
      }
    });
  }

  void _alAvisar(Aviso a) {
    switch (a.tipo) {
      case TipoAviso.conectado:
        _enVivo = true;
        unawaited(consultarViajes());
      case TipoAviso.viaje:
        unawaited(consultarViajes());
      case TipoAviso.caido || TipoAviso.sinRed:
        _enVivo = false;
      case TipoAviso.ofertas:
        break;
    }
  }

  /// «Actualizar»: las solicitudes y, si no hay avisos en vivo, los viajes.
  Future<void> actualizar() async {
    _marcarRitmo();
    await Future.wait([
      consultarSolicitudes(),
      if (!_enVivo || state.falloViajes) consultarViajes(),
    ]);
  }

  Future<void> consultarSolicitudes() async {
    if (_pidiendoSolicitudes || !_delante) return;
    _pidiendoSolicitudes = true;
    _poner(consultando: true);
    try {
      final lista = await _repo.solicitudesCercanas();
      if (!ref.mounted) return;
      // Si mientras tanto dejó de estar disponible, ya no se enseñan.
      if (_disponible) {
        _reciente = true;
        for (final s in lista) {
          // Aquella oferta sí había llegado.
          if (s.oferta?.id == _sinRespuesta[s.id]?.id) {
            _sinRespuesta.remove(s.id);
          }
        }
        _poner(solicitudes: lista, fallo: () => null);
      }
    } on PedidoFallido catch (e) {
      _poner(fallo: () => e);
    } finally {
      _pidiendoSolicitudes = false;
      _poner(consultando: false);
    }
  }

  bool get _disponible => ref.read(perfilProvider).value?.disponible ?? false;

  Future<void> consultarViajes() async {
    _espera?.cancel();
    if (!_delante) return;
    if (_pidiendoViajes) {
      _otraVezViajes = true;
      return;
    }
    _pidiendoViajes = true;
    try {
      do {
        _otraVezViajes = false;
        final antes = state.viajes;
        final ahora = [
          for (final v in await _repo.viajesActuales())
            if (v.soyConductor && !_cerrados.contains(v.id)) v,
        ];
        if (!ref.mounted) return;
        final perdido = antes
            ?.where(
              (v) =>
                  !_cerrados.contains(v.id) && !ahora.any((a) => a.id == v.id),
            )
            .firstOrNull;
        if (antes != null) {
          _elegido =
              ahora
                  .where((v) => !antes.any((a) => a.id == v.id))
                  .firstOrNull
                  ?.id ??
              _elegido;
        }
        // Ya es un viaje: deja de ser una solicitud.
        final solicitudes = state.solicitudes
            ?.where((s) => !ahora.any((v) => v.id == s.id))
            .toList();
        _poner(
          viajes: ahora,
          falloViajes: false,
          solicitudes: solicitudes,
          noticia: perdido == null
              ? null
              : () =>
                    'El viaje con ${perdido.nombre} ya no está en curso: el cliente lo canceló o lo dio por terminado.',
        );
      } while (_otraVezViajes && _delante);
    } on PedidoFallido {
      _poner(falloViajes: true);
    } finally {
      _pidiendoViajes = false;
    }
  }

  /// El viaje recién conseguido, una sola vez: la pantalla que esté delante lo abre.
  String? tomarElegido() {
    final id = _elegido;
    _elegido = null;
    return id;
  }

  void olvidarNoticia() => _poner(noticia: () => null);

  /// La oferta que se quedó sin respuesta, para enseñar otra vez lo mismo.
  NuevaOferta? sinRespuesta(String solicitudId) => _sinRespuesta[solicitudId];

  /// Envía o cambia la oferta. Lanza [PedidoFallido]; repetir lo mismo tras un corte usa el mismo id.
  Future<void> ofertar(
    String solicitudId, {
    required double precio,
    required String moneda,
    int? llegaMin,
  }) async {
    final previa = _sinRespuesta[solicitudId];
    final igual =
        previa != null &&
        previa.precio == precio &&
        previa.moneda == moneda &&
        previa.llegaMin == llegaMin;
    final oferta = igual
        ? previa
        : NuevaOferta(
            id: ref.read(nuevoIdProvider)(),
            solicitudId: solicitudId,
            precio: precio,
            moneda: moneda,
            llegaMin: llegaMin,
          );
    try {
      final estado = await _repo.enviarOferta(oferta);
      if (!ref.mounted) return;
      _sinRespuesta.remove(solicitudId);
      _ponerOferta(
        solicitudId,
        MiOferta(
          id: oferta.id,
          estado: estado,
          precio: precio,
          moneda: moneda,
          llegaMin: llegaMin,
        ),
      );
      if (estado == EstadoOferta.aceptada) unawaited(consultarViajes());
    } on PedidoFallido catch (e) {
      if (!ref.mounted) rethrow;
      if (e.dudoso) {
        _sinRespuesta[solicitudId] = oferta;
      } else {
        _sinRespuesta.remove(solicitudId);
        if (e.cambioDeEstado) _revisar();
      }
      rethrow;
    }
  }

  /// Retira la oferta. Lanza [PedidoFallido]; repetirlo no hace daño.
  Future<void> retirar(String solicitudId, String ofertaId) async {
    try {
      await _repo.retirarOferta(ofertaId);
      if (!ref.mounted) return;
      _sinRespuesta.remove(solicitudId);
      _ponerOferta(solicitudId, null);
    } on PedidoFallido catch (e) {
      if (ref.mounted && e.cambioDeEstado) _revisar();
      rethrow;
    }
  }

  /// Algo cambió en el servidor: quizá ya le eligieron, o la solicitud se cerró.
  void _revisar() {
    unawaited(consultarViajes());
    unawaited(consultarSolicitudes());
  }

  void _ponerOferta(String solicitudId, MiOferta? oferta) => _poner(
    solicitudes: [
      for (final s in state.solicitudes ?? const <SolicitudCercana>[])
        if (s.id == solicitudId) s.conOferta(oferta) else s,
    ],
  );

  /// Da el viaje por terminado. Lanza [PedidoFallido].
  Future<void> terminar(Viaje v) => _cerrar(v, _repo.terminarViaje);

  /// Cancela el viaje. Lanza [PedidoFallido].
  Future<void> cancelar(Viaje v) => _cerrar(v, _repo.cancelarViaje);

  Future<void> _cerrar(Viaje v, Future<void> Function(String) como) async {
    try {
      await como(v.id);
      if (!ref.mounted) return;
      _cerrados.add(v.id);
      _poner(
        viajes: [
          for (final x in state.viajes ?? const <Viaje>[])
            if (x.id != v.id) x,
        ],
      );
    } on PedidoFallido catch (e) {
      if (ref.mounted && e.cambioDeEstado) unawaited(consultarViajes());
      rethrow;
    }
  }
}

final NotifierProvider<ConductorControl, ConductorEstado> conductorProvider =
    NotifierProvider.autoDispose<ConductorControl, ConductorEstado>(
      ConductorControl.new,
    );
