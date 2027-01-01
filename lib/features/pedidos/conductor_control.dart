import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/core/copia_local.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/features/auxilio/auxilio_control.dart';
import 'package:soliciviajemoto/features/inicio/compartir_posicion.dart';
import 'package:soliciviajemoto/features/pedidos/domicilio.dart';
import 'package:soliciviajemoto/features/pedidos/entregas.dart';
import 'package:soliciviajemoto/features/pedidos/mi_dia.dart';
import 'package:soliciviajemoto/features/pedidos/pedido.dart';
import 'package:soliciviajemoto/features/pedidos/pedidos_repositorio.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';

/// Tocó «Te eligió un cliente»: se busca su solicitud hasta dar con ella (`id`) o hasta que se deja de insistir.
class SolicitudTocada extends Notifier<({bool buscando, String? id})> {
  @override
  ({bool buscando, String? id}) build() {
    ref.watch(usuarioConPerfilProvider);
    return (buscando: false, id: null);
  }

  void buscar() => state = (buscando: true, id: null);

  void acabar([String? id]) => state = (buscando: false, id: id);
}

final solicitudTocadaProvider =
    NotifierProvider<SolicitudTocada, ({bool buscando, String? id})>(
      SolicitudTocada.new,
    );

@immutable
class ConductorEstado {
  const new({
    this.solicitudes,
    this.hayMas = false,
    this.pidiendoMas = false,
    this.falloMas,
    this.sinPosicion = false,
    this.consultando = false,
    this.fallo,
    this.viajes,
    this.falloViajes = false,
    this.noticia,
  });

  /// null = aún no se ha consultado (o no está disponible).
  final List<SolicitudCercana>? solicitudes;

  /// Puede haber otras detrás de la última.
  final bool hayMas;
  final bool pidiendoMas;

  /// Por qué no llegaron las siguientes.
  final PedidoFallido? falloMas;

  /// El servidor aún no sabe dónde está: que no encuentre solicitudes no quiere decir que no las haya.
  final bool sinPosicion;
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
/// Solo gasta datos con la app delante: el canal en vivo avisa de los viajes y de que un cliente le eligió, y las
/// solicitudes se piden cada 60 s únicamente con ellas a la vista, en el mapa o en la lista, y el conductor disponible.
class ConductorControl extends Notifier<ConductorEstado> {
  static const cadaCuanto = Duration(seconds: 60);

  /// Si el canal no conecta en este rato, los viajes se consultan sin esperarlo.
  static const _esperaCanal = Duration(seconds: 3);

  /// Las solicitudes de la apertura se buscaron con la última posición guardada. Si está a más de estos metros de donde
  /// resulta estar, se piden otra vez.
  ///
  /// Con la lista delante ya se trabaja con ese margen: la posición se manda cada 300 m y la lista cada 60 s, que en moto
  /// son otros 700 m. Menos no la haría más exacta de lo normal, y sobre los 10 km que se buscan cambia poco.
  static const lejos = 1000.0;

  /// Si la consulta tras tocar el aviso falla o no trae la suya, cuándo se repite. Después, al ritmo de siempre.
  static const _repetirTocada = [Duration(seconds: 3), Duration(seconds: 8)];
  static const _distancia = Distance(calculator: Haversine());

  StreamSubscription<Aviso>? _canal;
  Timer? _espera;
  Timer? _ritmo;
  Timer? _repetir;
  int _repetidas = 0;
  bool _delante = false;
  bool _lista = false;
  bool _enVivo = false;
  bool _pidiendoSolicitudes = false;
  bool _otraVezSolicitudes = false;

  /// Cuántas veces se ha empezado la lista: unas siguientes pedidas antes ya no encajan.
  int _tanda = 0;
  bool _pidiendoViajes = false;
  bool _otraVezViajes = false;

  /// Hace menos de un minuto que se pidieron las solicitudes.
  bool _reciente = false;

  /// Aún no se ha mirado lo que trajo la apertura.
  bool _alAbrir = true;

  /// Desde dónde se buscaron las de la apertura, hasta que se sepa dónde está de verdad.
  LatLng? _desde;

  /// Ofertas sin respuesta, por solicitud: reintentar la misma usa el mismo id.
  final _sinRespuesta = <String, NuevaOferta>{};

  /// Viajes que ha cerrado él: que desaparezcan no es noticia.
  final _cerrados = <String>{};

  /// Llegadas ya apuntadas: una consulta que salió antes no puede borrarlas.
  final _llegadas = <String, DateTime>{};
  String? _elegido;

  PedidosRepositorio get _repo => ref.read(pedidosRepositorioProvider);

  @override
  ConductorEstado build() {
    final id = ref.watch(usuarioConPerfilProvider);
    _alAbrir = true;
    _desde = null;
    ref
      ..onDispose(_parar)
      ..listen(compartirPosicionProvider.select((e) => e.enviada), (_, punto) {
        if (punto != null) _alEnviarPosicion(punto);
      })
      // Lo cambió en su perfil: al volver, la lista ya es otra.
      ..listen(perfilProvider.select((p) => p.value?.aceptaDomicilios), (
        antes,
        ahora,
      ) {
        if (antes == null || ahora == null) return;
        _alAbrir = false;
        _otraVez();
      })
      ..listen(viajesQueLlevaProvider, (_, quedan) => _alCerrarse(quedan))
      ..listen(entregasProvider, _alTocarEntrega)
      ..listen(solicitudTocadaProvider.select((t) => t.buscando), (_, busca) {
        _repetir?.cancel();
        _repetidas = 0;
        // La que ya está en marcha vale: si no la trae, se repite.
        if (busca && !_pidiendoSolicitudes) _otraVez();
      });
    if (id != null) unawaited(_abrirCopia(ref, id));
    return const ConductorEstado();
  }

  /// Tocó algo en un domicilio, o el servidor contestó a lo que tocó.
  void _alTocarEntrega(
    Map<String, EntregaLocal>? antes,
    Map<String, EntregaLocal> ahora,
  ) {
    for (final MapEntry(key: id, value: vieja)
        in (antes ?? const <String, EntregaLocal>{}).entries) {
      final nueva = ahora[id];
      // Ya no se guarda: una consulta que salió antes no puede devolverlo.
      if (nueva == null && vieja.cerrado) _cerrados.add(id);
      if (nueva != null &&
          (nueva.rechazo != vieja.rechazo || vieja.cerrado && !nueva.cerrado)) {
        unawaited(consultarViajes());
      }
      if (nueva != null && nueva.domicilio.entrega != vieja.domicilio.entrega) {
        unawaited(ref.read(miDiaProvider.notifier).actualizar());
      }
    }
    if (state.viajes case final viajes?) {
      _poner(viajes: _segunTelefono(viajes));
      _guardarCopia();
    }
  }

  /// [viajes] con lo que se tocó aquí y el servidor quizá no sabe: sin los ya entregados.
  List<Viaje> _segunTelefono(List<Viaje> viajes) {
    final entregas = ref.read(entregasProvider);
    return [
      for (final v in viajes)
        if (!(entregas[v.id]?.cerrado ?? false))
          switch ((v.domicilio, entregas[v.id]?.domicilio)) {
            (final d?, final suyo?) => v.conDomicilio(
              d.con({
                'recogido_en': suyo.recogidoEn?.toUtc().toIso8601String(),
                'quedan': suyo.quedan,
                if (!suyo.sinCodigo) 'sin_codigo': false,
              }),
            ),
            _ => v,
          },
    ];
  }

  /// Los viajes de la última vez, para tener el teléfono y la recogida sin red. Los olvidados hace más de 12 h, no.
  Future<void> _abrirCopia(Ref r, String usuario) async {
    final copia = await r
        .read(copiaLocalProvider)
        .leer(usuario, ParteCopia.viajes);
    if (copia == null || !r.mounted || state.viajes != null) return;
    try {
      final ahora = r.read(relojProvider)();
      final viajes = [
        for (final f in copia['viajes'] as List)
          Viaje.desde(f as Map<String, dynamic>),
      ].where((v) => !v.olvidado(ahora)).toList();
      if (viajes.isNotEmpty) _poner(viajes: _segunTelefono(viajes));
    } on Object {
      // Guardada por otra versión de la app.
    }
  }

  void _guardarCopia() {
    final id = ref.read(usuarioConPerfilProvider);
    final viajes = state.viajes;
    if (id == null || viajes == null) return;
    final copia = ref.read(copiaLocalProvider);
    unawaited(
      viajes.isEmpty
          ? copia.quitar(ParteCopia.viajes)
          : copia.guardar(id, ParteCopia.viajes, {
              'viajes': [for (final v in viajes) v.aMapa()],
            }),
    );
  }

  void _poner({
    List<SolicitudCercana>? solicitudes,
    bool sinSolicitudes = false,
    bool? hayMas,
    bool? pidiendoMas,
    PedidoFallido? Function()? falloMas,
    bool? sinPosicion,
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
      ref
          .read(clienteABordoProvider.notifier)
          .poner(
            [for (final v in viajes) ?v.llegadaEn ?? v.domicilio?.recogidoEn]
                .lastOrNull,
          );
    }
    state = ConductorEstado(
      solicitudes: sinSolicitudes ? null : solicitudes ?? state.solicitudes,
      hayMas: hayMas ?? state.hayMas,
      pidiendoMas: pidiendoMas ?? state.pidiendoMas,
      falloMas: falloMas == null ? state.falloMas : falloMas(),
      sinPosicion: sinPosicion ?? state.sinPosicion,
      consultando: consultando ?? state.consultando,
      fallo: fallo == null ? state.fallo : fallo(),
      viajes: viajes ?? state.viajes,
      falloViajes: falloViajes ?? state.falloViajes,
      noticia: noticia == null ? state.noticia : noticia(),
    );
    if (viajes != null) ref.read(viajesQueLlevaProvider.notifier).poner(viajes);
  }

  /// Al mandar la posición, el servidor dijo que alguno ya no sigue. Delante se mira qué pasó; con la app escondida se
  /// quita aquí y se cuenta al volver.
  void _alCerrarse(List<Viaje>? quedan) {
    final tenia = state.viajes;
    if (tenia == null || quedan == null) return;
    final perdido = tenia
        .where((v) => !quedan.any((q) => q.id == v.id))
        .firstOrNull;
    if (perdido == null) return;
    if (_delante) return unawaited(consultarViajes());
    _poner(viajes: quedan, noticia: () => _noticiaDe(perdido));
    _guardarCopia();
  }

  static String _noticiaDe(Viaje v) => v.domicilio == null
      ? 'El viaje con ${v.nombre} ya no está en curso: el cliente lo canceló o lo dio por terminado.'
      : 'El domicilio de ${v.nombre} ya no está en curso: lo canceló.';

  /// La app está (o deja de estar) en primer plano.
  void app({required bool delante}) {
    if (delante == _delante) return;
    if (!delante) return _parar();
    _delante = true;
    _enVivo = false;
    // Escondida no se entera de nada ni corre el reloj del minuto: lo que hay ya no vale, tampoco en otra pestaña.
    _reciente = false;
    // Lo que tocó sin internet: quizá ya lo hay.
    unawaited(ref.read(entregasProvider.notifier).mandar());
    _espera = Timer(_esperaCanal, consultarViajes);
    _canal = ref
        .read(avisosPedidosProvider)
        .deConductor()
        .listen(_alAvisar, onError: (_) => _enVivo = false);
    _marcarRitmo();
    if (_lista) unawaited(consultarSolicitudes());
    ref.read(miDiaProvider.notifier).alVolver();
  }

  /// Las solicitudes, en el mapa o en la lista, están a la vista y el conductor disponible.
  void lista({required bool activa, required bool disponible}) {
    if (!disponible && ref.read(solicitudTocadaProvider).buscando) {
      ref.read(solicitudTocadaProvider.notifier).acabar();
    }
    if (!disponible && (state.solicitudes != null || state.fallo != null)) {
      _poner(sinSolicitudes: true, fallo: () => null);
      _reciente = false;
    }
    if (activa == _lista) return;
    _lista = activa;
    if (activa) _siHaceFalta();
  }

  /// Al volver de otra pantalla, lo de hace menos de un minuto vale.
  void _siHaceFalta() {
    if (!_lista || !_delante || _reciente) return;
    _marcarRitmo();
    unawaited(consultarSolicitudes());
  }

  void _parar() {
    _delante = false;
    _canal?.cancel().ignore();
    _canal = null;
    _espera?.cancel();
    _ritmo?.cancel();
    _repetir?.cancel();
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
      // Sin ninguna ayuda abierta no usa la red.
      final ayuda = ref.read(auxilioProvider);
      if (ayuda.hay && (!_enVivo || ayuda.sinRed)) {
        unawaited(ref.read(auxilioProvider.notifier).alDia());
      }
    });
  }

  void _alAvisar(Aviso a) {
    // El canal es el mismo: no se abre otro.
    ref.read(auxilioProvider.notifier).alAvisar(a);
    switch (a.tipo) {
      case TipoAviso.conectado:
        _enVivo = true;
        unawaited(consultarViajes());
      case TipoAviso.viaje:
        unawaited(consultarViajes());
      case TipoAviso.pedido:
        // Lo de la apertura es de antes de que le eligieran.
        _alAbrir = false;
        _otraVez();
      case TipoAviso.caido || TipoAviso.sinRed:
        _enVivo = false;
      case TipoAviso.ofertas ||
          TipoAviso.posicion ||
          // Los lleva «AuxilioControl».
          TipoAviso.auxilio ||
          TipoAviso.auxilioPosicion:
        break;
    }
  }

  /// Lo último que se pidió, o se está pidiendo, ya no vale. Con la lista tapada se pide al volver a ella, aunque haga
  /// menos de un minuto de la anterior.
  void _otraVez() {
    _reciente = false;
    if (_pidiendoSolicitudes) {
      _otraVezSolicitudes = true;
    } else if (_lista) {
      unawaited(consultarSolicitudes());
    }
  }

  /// El servidor ya sabe dónde está. Solo importa si las solicitudes de la apertura se buscaron desde otro sitio.
  void _alEnviarPosicion(LatLng punto) {
    final desde = _desde;
    _desde = null;
    final seMovio = desde != null && _distancia(desde, punto) > lejos;
    if (!state.sinPosicion && !seMovio) return;
    _poner(sinPosicion: false);
    _otraVez();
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
    _otraVezSolicitudes = false;
    _tanda++;
    final antes = state.solicitudes ?? const <SolicitudCercana>[];
    _poner(consultando: true);
    try {
      final junta = _alAbrir ? await _repo.solicitudesAlAbrir() : null;
      if (!ref.mounted) return;
      _alAbrir = false;
      if (junta != null) {
        _desde = junta.desde;
        _poner(sinPosicion: junta.lista == null);
        // Pudo mandarse mientras llegaba.
        final enviada = ref.read(compartirPosicionProvider).enviada;
        if (enviada != null) _alEnviarPosicion(enviada);
      }
      final lista = [
        ...?(junta == null ? await _repo.solicitudesCercanas() : junta.lista),
      ];
      final primeras = lista.length;
      var hayMas = primeras == SolicitudCercana.porPagina;
      // Las que ya había cargado se refrescan también, y una página más si las nuevas empujaron fuera a la última: si no,
      // desaparecería la que mira.
      int sitioDe(String? id) => lista.indexWhere((s) => s.id == id);
      while (ref.mounted &&
          hayMas &&
          antes.isNotEmpty &&
          (lista.length < antes.length || sitioDe(antes.last.id) < 0) &&
          lista.length < antes.length + SolicitudCercana.porPagina) {
        hayMas = await _traerMas(lista);
      }
      // Lo que sobra se vuelve a pedir si llega hasta ahí: que cada refresco no pida más que el anterior.
      final caben = [
        primeras,
        antes.length,
        sitioDe(antes.lastOrNull?.id) + 1,
      ].reduce(math.max);
      if (lista.length > caben) {
        lista.length = caben;
        hayMas = true;
      }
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
        // Ninguna, pero sin saber dónde está o con otra consulta detrás: no se da por bueno.
        final seSabe =
            lista.isNotEmpty || !(state.sinPosicion || _otraVezSolicitudes);
        _poner(
          solicitudes: seSabe ? lista : null,
          hayMas: hayMas,
          fallo: () => null,
          falloMas: () => null,
        );
      }
    } on PedidoFallido catch (e) {
      _poner(fallo: () => e);
    } finally {
      _pidiendoSolicitudes = false;
      _poner(consultando: false);
    }
    // Le eligieron mientras tanto: esa respuesta puede no traerlo.
    if (_otraVezSolicitudes && ref.mounted) {
      _reciente = false;
      if (_lista) await consultarSolicitudes();
    } else {
      _mirarTocada();
    }
  }

  /// Tras cada consulta, si entró por el aviso de que le eligieron.
  void _mirarTocada() {
    if (!ref.mounted || !ref.read(solicitudTocadaProvider).buscando) return;
    final suya = state.solicitudes
        ?.where((s) => s.paraTi && s.oferta == null)
        .firstOrNull;
    if (suya != null || _repetidas == _repetirTocada.length) {
      return ref.read(solicitudTocadaProvider.notifier).acabar(suya?.id);
    }
    _repetir?.cancel();
    _repetir = Timer(_repetirTocada[_repetidas++], _otraVez);
  }

  /// Añade a [lista] las que siguen a la última, sin repetidas. Devuelve si puede haber más.
  Future<bool> _traerMas(List<SolicitudCercana> lista) async {
    final pagina = await _repo.solicitudesCercanas(tras: lista.last.id);
    final ids = {for (final s in lista) s.id};
    final nuevas = [
      for (final s in pagina)
        if (ids.add(s.id)) s,
    ];
    lista.addAll(nuevas);
    return nuevas.isNotEmpty && pagina.length == SolicitudCercana.porPagina;
  }

  /// Las que siguen a las que ya hay. Si falla, lo dice en [ConductorEstado.falloMas] y repetirlo no hace daño.
  Future<void> masSolicitudes() async {
    final lista = [...?state.solicitudes];
    if (lista.isEmpty ||
        !state.hayMas ||
        state.pidiendoMas ||
        _pidiendoSolicitudes ||
        !_delante) {
      return;
    }
    final habia = lista.length;
    final tanda = _tanda;
    _poner(pidiendoMas: true, falloMas: () => null);
    try {
      final hayMas = await _traerMas(lista);
      if (!ref.mounted || tanda != _tanda) return;
      // Lo suyo pudo cambiar mientras: se añade a lo de ahora.
      if (state.solicitudes case final ahora?) {
        _poner(solicitudes: [...ahora, ...lista.skip(habia)], hayMas: hayMas);
      }
    } on PedidoFallido catch (e) {
      if (tanda == _tanda) _poner(falloMas: () => e);
    } finally {
      _poner(pidiendoMas: false);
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
        final leidos = await _repo.viajesActuales();
        if (!ref.mounted) return;
        final ahora = _segunTelefono([
          for (final v in leidos)
            if (v.soyConductor && !_cerrados.contains(v.id)) _conLlegada(v),
        ]);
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
          noticia: perdido == null ? null : () => _noticiaDe(perdido),
        );
        _guardarCopia();
        // Quizá lo terminó el cliente: cuenta en «Mi día».
        if (perdido != null) {
          unawaited(ref.read(miDiaProvider.notifier).actualizar());
        }
      } while (_otraVezViajes && _delante);
    } on PedidoFallido {
      _poner(falloViajes: true);
    } finally {
      _pidiendoViajes = false;
    }
  }

  Viaje _conLlegada(Viaje v) => switch (_llegadas[v.id]) {
    final hora? when v.llegadaEn == null => v.conLlegada(hora),
    _ => v,
  };

  /// «Ya llegué»: avisa al cliente. Lanza [PedidoFallido]; repetirlo tras un corte no avisa dos veces.
  Future<void> llegar(Viaje v) async {
    try {
      final hora = await _repo.yaLlegue(v.id);
      if (!ref.mounted) return;
      _llegadas[v.id] = hora;
      _poner(viajes: [...?state.viajes?.map(_conLlegada)]);
      _guardarCopia();
    } on PedidoFallido catch (e) {
      if (ref.mounted && e.cambioDeEstado) unawaited(consultarViajes());
      rethrow;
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
    required double? precio,
    required String? moneda,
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
  Future<void> terminar(Viaje v) async {
    await _cerrar(v, _repo.terminarViaje);
    if (ref.mounted) unawaited(ref.read(miDiaProvider.notifier).actualizar());
  }

  /// Cancela el viaje. Un domicilio, con [motivo]. Lanza [PedidoFallido].
  Future<void> cancelar(Viaje v, {MotivoNoLlevar? motivo}) =>
      _cerrar(v, (id) => _repo.cancelarViaje(id, motivo: motivo));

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
      _guardarCopia();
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
