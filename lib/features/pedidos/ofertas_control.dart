import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/features/pedidos/pedido.dart';
import 'package:soliciviajemoto/features/pedidos/pedido_en_curso.dart';
import 'package:soliciviajemoto/features/pedidos/pedidos_repositorio.dart';

/// Lo que se está haciendo ahora: mientras dura, ningún otro botón responde.
enum Accion { aceptar, rechazar, cancelar }

@immutable
class OfertasEstado {
  const new({
    this.ofertas,
    this.enVivo = false,
    this.sinRed = false,
    this.accion,
    this.ofertaElegida,
    this.aviso,
    this.caducada = false,
  });

  /// null = aún no se ha podido consultar.
  final List<Oferta>? ofertas;

  /// Los avisos en vivo funcionan; si no, se consulta cada 20 s.
  final bool enVivo;

  /// La última consulta falló: lo que se ve puede estar viejo.
  final bool sinRed;
  final Accion? accion;
  final String? ofertaElegida;

  /// Por qué no salió lo último que se tocó.
  final String? aviso;
  final bool caducada;

  OfertasEstado con({
    List<Oferta>? ofertas,
    bool? enVivo,
    bool? sinRed,
    bool? caducada,
  }) => OfertasEstado(
    ofertas: ofertas ?? this.ofertas,
    enVivo: enVivo ?? this.enVivo,
    sinRed: sinRed ?? this.sinRed,
    accion: accion,
    ofertaElegida: ofertaElegida,
    aviso: aviso,
    caducada: caducada ?? this.caducada,
  );

  OfertasEstado haciendo(Accion? accion, {String? oferta, String? aviso}) =>
      OfertasEstado(
        ofertas: ofertas,
        enVivo: enVivo,
        sinRed: sinRed,
        caducada: caducada,
        accion: accion,
        ofertaElegida: oferta,
        aviso: aviso,
      );
}

/// De mejor a peor: primero la moneda más usada (dos monedas no se pueden comparar), luego precio y minutos.
List<Oferta> ordenarOfertas(List<Oferta> ofertas) {
  final veces = <String, int>{};
  for (final o in ofertas) {
    veces[o.moneda] = (veces[o.moneda] ?? 0) + 1;
  }
  int comparar(Oferta a, Oferta b) {
    if (a.moneda != b.moneda) {
      final v = veces[b.moneda]!.compareTo(veces[a.moneda]!);
      return v != 0 ? v : a.moneda.compareTo(b.moneda);
    }
    final precio = a.precio.compareTo(b.precio);
    if (precio != 0) return precio;
    final minutos = (a.llegaMin ?? 999).compareTo(b.llegaMin ?? 999);
    return minutos != 0 ? minutos : a.distancia.compareTo(b.distancia);
  }

  return [...ofertas]..sort(comparar);
}

/// Las ofertas del pedido abierto. Solo gasta datos entre `delante(true)` y `delante(false)`: canal en vivo y una
/// consulta al conectar; sin canal, una consulta cada 20 s.
class OfertasControl extends Notifier<OfertasEstado> {
  static const cadaCuanto = Duration(seconds: 20);

  /// Si el canal no conecta en este rato, se consulta sin esperarlo.
  static const _esperaCanal = Duration(seconds: 3);

  StreamSubscription<Aviso>? _canal;
  Timer? _proxima;
  Timer? _caducidad;
  bool _delante = false;
  bool _consultando = false;
  bool _otraVez = false;

  /// Una acción se quedó sin respuesta: al volver la red hay que mirar si el servidor la hizo.
  bool _comprobar = false;

  PedidosRepositorio get _repo => ref.read(pedidosRepositorioProvider);
  PedidoEnCursoControl get _enCurso => ref.read(pedidoEnCursoProvider.notifier);
  EnCurso? get _pedido => ref.read(pedidoEnCursoProvider).value;

  @override
  OfertasEstado build() {
    ref.onDispose(_parar);
    return OfertasEstado(caducada: _haCaducado);
  }

  bool get _haCaducado {
    final pedido = _pedido;
    return pedido != null && !pedido.caduca.isAfter(ref.read(relojProvider)());
  }

  /// La pantalla está (o deja de estar) a la vista con la app en primer plano.
  void delante({required bool visible}) {
    if (visible == _delante) return;
    if (!visible) return _parar();
    final pedido = _pedido;
    if (pedido == null || !pedido.abierta) return;
    if (_haCaducado) {
      state = state.con(caducada: true);
      return;
    }
    _delante = true;
    state = state.con(enVivo: false);
    _caducidad = Timer(
      pedido.caduca.difference(ref.read(relojProvider)()),
      _caducar,
    );
    _proxima = Timer(_esperaCanal, consultar);
    _canal = ref
        .read(avisosPedidosProvider)
        .deCliente()
        .listen(_alAvisar, onError: (_) => _sinCanal());
  }

  void _parar() {
    _delante = false;
    _otraVez = false;
    _canal?.cancel().ignore();
    _canal = null;
    _proxima?.cancel();
    _proxima = null;
    _caducidad?.cancel();
    _caducidad = null;
  }

  void _caducar() {
    _parar();
    state = state.con(caducada: true);
  }

  void _alAvisar(Aviso a) {
    if (!_delante) return;
    if (a.solicitudId != null && a.solicitudId != _pedido?.solicitud.id) return;
    switch (a.tipo) {
      case TipoAviso.conectado:
        state = state.con(enVivo: true);
        unawaited(consultar());
      case TipoAviso.caido:
        _sinCanal();
      case TipoAviso.ofertas:
        unawaited(consultar());
      case TipoAviso.viaje:
        _comprobar = true;
        unawaited(consultar());
    }
  }

  /// El canal avisa de cada intento fallido: eso no puede disparar una consulta cada vez.
  void _sinCanal() {
    if (!_delante) return;
    final estabaVivo = state.enVivo;
    state = state.con(enVivo: false);
    if (estabaVivo || _proxima == null) _programar();
  }

  void _programar() {
    _proxima?.cancel();
    _proxima = null;
    if (_delante && !_consultando && (!state.enVivo || state.sinRed)) {
      _proxima = Timer(cadaCuanto, consultar);
    }
  }

  /// Pide las ofertas. Si ya hay una consulta en marcha, repite al acabar en vez de lanzar otra a la vez.
  Future<void> consultar() async {
    final id = _pedido?.solicitud.id;
    if (!_delante || id == null) return;
    if (_consultando) {
      _otraVez = true;
      return;
    }
    _consultando = true;
    _proxima?.cancel();
    _proxima = null;
    try {
      do {
        _otraVez = false;
        final ofertas = await _repo.ofertasRecibidas(id);
        if (!ref.mounted) return;
        if (_comprobar) {
          await _enCurso.recomprobar();
          if (!ref.mounted) return;
          _comprobar = false;
          // Ya no está abierta: no hay más ofertas que pedir.
          if (!(_pedido?.abierta ?? false)) return _parar();
        }
        state = state.con(ofertas: ordenarOfertas(ofertas), sinRed: false);
      } while (_otraVez && _delante);
    } on PedidoFallido {
      if (ref.mounted) state = state.con(sinRed: true);
    } finally {
      _consultando = false;
      if (ref.mounted) _programar();
    }
  }

  /// Acepta una oferta. El segundo toque se ignora y, si se perdió la respuesta, repetir no acepta dos veces.
  Future<void> aceptar(Oferta oferta) =>
      _hacer(Accion.aceptar, oferta: oferta.id, sinRespuesta: 'Sin conexión: no sabemos si llegó. Toca otra vez el mismo botón; no se acepta dos veces.', () async {
        final pedido = _pedido;
        if (pedido == null) return;
        // Aunque se salga de la pantalla antes de la respuesta, el viaje queda apuntado.
        final enCurso = _enCurso;
        final viaje = await _repo.aceptarOferta(oferta.id);
        enCurso.poner(
          pedido.con(
            solicitud: pedido.solicitud.conEstado(EstadoSolicitud.asignada),
            viaje: viaje,
          ),
        );
      });

  Future<void> rechazarTodas() => _hacer(
    Accion.rechazar,
    sinRespuesta: 'Sin conexión: no se pudieron rechazar. Inténtalo de nuevo.',
    () async {
      final pedido = _pedido;
      if (pedido == null) return;
      await _repo.rechazarOfertas(pedido.solicitud.id);
      if (ref.mounted) state = state.con(ofertas: const []);
    },
  );

  Future<void> cancelar() => _hacer(Accion.cancelar, sinRespuesta: 'Sin conexión: no sabemos si se canceló. Inténtalo de nuevo; repetirlo no hace daño.', () async {
    final pedido = _pedido;
    if (pedido == null) return;
    final enCurso = _enCurso;
    try {
      await _repo.cancelarSolicitud(pedido.solicitud.id);
    } on PedidoFallido catch (e) {
      if (e.motivo != MotivoFallo.noExiste) rethrow;
    }
    enCurso.poner(null);
  });

  Future<void> _hacer(
    Accion accion,
    Future<void> Function() operacion, {
    required String sinRespuesta,
    String? oferta,
  }) async {
    if (state.accion != null) return;
    state = state.haciendo(accion, oferta: oferta);
    String? aviso;
    try {
      await operacion();
    } on PedidoFallido catch (e) {
      if (!ref.mounted) return;
      aviso = e.motivo == MotivoFallo.sinRed ? sinRespuesta : e.mensaje;
      if (e.dudoso) _comprobar = true;
      if (e.cambioDeEstado) {
        try {
          await _enCurso.recomprobar();
        } on PedidoFallido {
          _comprobar = true;
        }
      }
      // Tras un corte, esta consulta (o su repetición) es la que descubre si el servidor llegó a hacerlo.
      if (ref.mounted) unawaited(consultar());
    }
    if (ref.mounted) state = state.haciendo(null, aviso: aviso);
  }
}

final NotifierProvider<OfertasControl, OfertasEstado> ofertasProvider =
    NotifierProvider.autoDispose<OfertasControl, OfertasEstado>(
      OfertasControl.new,
    );
