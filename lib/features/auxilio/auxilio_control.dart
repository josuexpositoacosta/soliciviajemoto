import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/core/copia_local.dart';
import 'package:soliciviajemoto/core/red/aviso_red.dart';
import 'package:soliciviajemoto/core/red/espera_red.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/features/auxilio/auxilio.dart';
import 'package:soliciviajemoto/features/auxilio/auxilio_listas.dart';
import 'package:soliciviajemoto/features/funciones/funciones.dart';
import 'package:soliciviajemoto/features/pedidos/pedidos_repositorio.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';

/// Lo que se tocó para salir de una ayuda, mientras el servidor no lo sepa. Con `dejar` es «No puedo ir».
typedef CierreAuxilio = ({
  String id,
  bool dejar,
  bool cancelar,
  String? gracias,
});

@immutable
class AuxilioEstado {
  const new({
    this.pedido,
    this.actual,
    this.cerca,
    this.cierre,
    this.quiere,
    this.seFue,
    this.noSalio = false,
    this.enviando = false,
    this.sinRed = false,
    this.visto,
  });

  /// Pedida desde este teléfono, sin saber aún si salió. Repetirla lleva siempre su mismo id.
  final PedidoAuxilio? pedido;

  /// Ya se intentó mandar [pedido] y no hubo respuesta.
  final bool noSalio;

  /// La que pidió o a la que va. Cerrada sigue aquí hasta que la persona lo ha visto.
  final Auxilio? actual;

  /// La de otro, a la que puede ir.
  final Auxilio? cerca;

  /// Terminada o cancelada aquí, y el servidor aún no lo sabe.
  final CierreAuxilio? cierre;

  /// Lo que puso en «Quiero ayudar a otros», mientras el servidor no lo sepa.
  final bool? quiere;

  /// Quien iba a ayudarle y ya no puede: se vuelve a buscar.
  final String? seFue;
  final bool enviando;

  /// La última consulta falló: [actual] es lo que se sabía a las [visto].
  final bool sinRed;
  final DateTime? visto;

  bool get hay => pedido != null || actual != null;

  /// Va hacia quien la pidió: el otro lo ve venir.
  bool get enCamino =>
      actual?.soy == SoyAuxilio.ayuda &&
      actual?.estado == EstadoAuxilio.enCamino &&
      actual?.llegadaEn == null;

  AuxilioEstado con({
    PedidoAuxilio? Function()? pedido,
    Auxilio? Function()? actual,
    Auxilio? Function()? cerca,
    CierreAuxilio? Function()? cierre,
    bool? Function()? quiere,
    String? Function()? seFue,
    bool? noSalio,
    bool? enviando,
    bool? sinRed,
    DateTime? visto,
  }) => AuxilioEstado(
    pedido: pedido == null ? this.pedido : pedido(),
    actual: actual == null ? this.actual : actual(),
    cerca: cerca == null ? this.cerca : cerca(),
    cierre: cierre == null ? this.cierre : cierre(),
    quiere: quiere == null ? this.quiere : quiere(),
    seFue: seFue == null ? this.seFue : seFue(),
    noSalio: noSalio ?? this.noSalio,
    enviando: enviando ?? this.enviando,
    sinRed: sinRed ?? this.sinRed,
    visto: visto ?? this.visto,
  );
}

/// La ayuda del conductor, la pida o la dé. Se guarda en el teléfono: al volver a abrir sigue ahí.
///
/// No pregunta cada poco: los cambios llegan por el canal del conductor ([alAvisar], desde `ConductorControl`) y, con la app
/// escondida, en la respuesta de cada posición ([alMoverse]). Solo se consulta al conectar, al caducar y al volver la red.
class AuxilioControl extends Notifier<AuxilioEstado> {
  /// Lo que un pedido que no salió vale todavía: después, quien lo pidió ya no está donde dijo.
  static const vale = Duration(minutes: 10);

  /// Lo guardado se olvida cuando el servidor borra el punto y las gracias.
  static const seGuarda = Duration(hours: 24);

  late EsperaRed _espera;
  Timer? _caduca;
  Timer? _caducaCerca;

  /// A las que dijo «Ahora no»: no vuelven a salir aunque el servidor aún no lo sepa.
  final _descartadas = <String>{};
  String? _usuario;
  Future<void> _leido = Future.value();

  /// De una en una: una respuesta vieja no pisa a otra más nueva.
  Future<void> _cola = Future.value();
  bool _enCola = false;

  /// El canal está abierto, y si ya se preguntó una vez por si había alguna de antes.
  bool _conectado = false;
  bool _preguntado = false;

  AuxilioRepositorio get _repo => ref.read(auxilioRepositorioProvider);
  DateTime get _ahora => ref.read(relojProvider)();
  bool get _encendida => ref.read(funcionesProvider).auxilio != null;

  @override
  AuxilioEstado build() {
    final r = ref;
    final espera = _espera = EsperaRed(
      vuelve: () => r.read(avisoRedProvider).vuelve,
      ahora: r.read(relojProvider),
      intentar: () => unawaited(alDia()),
    );
    r.onDispose(() {
      espera.dejar();
      _caduca?.cancel();
      _caducaCerca?.cancel();
    });
    final id = _usuario = r.watch(usuarioConPerfilProvider);
    _cola = Future.value();
    _enCola = _conectado = _preguntado = false;
    _caduca?.cancel();
    _descartadas.clear();
    r.listen(funcionesProvider.select((f) => f.auxilio != null), (_, si) {
      if (si && _conectado) unawaited(alDia());
    });
    _leido = id == null ? Future.value() : _leer(r, id);
    return const AuxilioEstado();
  }

  Future<void> _leer(Ref r, String usuario) async {
    final f = await r
        .read(copiaLocalProvider)
        .leer(usuario, ParteCopia.auxilio);
    if (f == null || !r.mounted) return;
    try {
      final limite = _ahora.subtract(seGuarda);
      final pedido = switch (f['pedido']) {
        final Map<String, dynamic> p => PedidoAuxilio.desde(p),
        _ => null,
      };
      final actual = switch (f['actual']) {
        final Map<String, dynamic> a => Auxilio.desde(a, ahora: _ahora),
        _ => null,
      };
      state = AuxilioEstado(
        pedido: pedido != null && pedido.en.isAfter(limite) ? pedido : null,
        actual: actual?.creadoEn?.isAfter(limite) ?? false ? actual : null,
        cierre: switch (f['cierre']) {
          {'id': final String id} && final Map<String, dynamic> c => (
            id: id,
            dejar: c['dejar'] == true,
            cancelar: c['cancelar'] == true,
            gracias: c['gracias'] as String?,
          ),
          _ => null,
        },
        quiere: f['quiere'] as bool?,
        seFue: f['se_fue'] as String?,
        visto: DateTime.tryParse('${f['visto']}')?.toLocal(),
        noSalio: true,
      );
    } on Object {
      // Guardado por otra versión de la app.
      return;
    }
    _programarCaduca();
    if (state.cierre != null || state.pedido != null || state.quiere != null) {
      unawaited(alDia());
    }
  }

  void _poner(AuxilioEstado nuevo, {bool guardar = true}) {
    if (!ref.mounted) return;
    state = nuevo;
    if (guardar) unawaited(_guardar());
  }

  Future<void> _guardar() async {
    final usuario = _usuario;
    if (usuario == null) return;
    final copia = ref.read(copiaLocalProvider);
    final AuxilioEstado(:pedido, :actual, :cierre, :quiere, :seFue, :visto) =
        state;
    if (pedido == null && actual == null && cierre == null && quiere == null) {
      return await copia.quitar(ParteCopia.auxilio);
    }
    await copia.guardar(usuario, ParteCopia.auxilio, {
      // `CopiaLocal.borrar` no se lleva lo que falta por mandar.
      if (cierre != null) 'pendiente': true,
      'pedido': ?pedido?.aMapa(),
      'actual': ?actual?.aMapa(),
      if (cierre != null)
        'cierre': {
          'id': cierre.id,
          if (cierre.dejar) 'dejar': true,
          if (cierre.cancelar) 'cancelar': true,
          'gracias': ?cierre.gracias,
        },
      'quiere': ?quiere,
      'se_fue': ?seFue,
      'visto': ?visto?.toUtc().toIso8601String(),
    });
  }

  Future<T> _enTurno<T>(Future<T> Function() hacer) {
    final turno = _cola.then((_) => _leido).then((_) => hacer());
    _cola = turno.then((_) {}, onError: (_) {});
    return turno;
  }

  // ——— Pedir ———

  /// null si salió. Si no se sabe, el pedido se queda en el estado y se repite con su mismo id.
  Future<PedidoFallido?> pedir({
    required String tipo,
    required String? icono,
    required bool pago,
    required String? nota,
    required LatLng punto,
  }) async {
    await _leido;
    if (state.enviando) return null;
    _poner(
      state.con(
        pedido: () => PedidoAuxilio(
          id: state.pedido?.id ?? ref.read(nuevoIdProvider)(),
          tipo: tipo,
          icono: icono,
          pago: pago,
          nota: nota,
          punto: punto,
          en: _ahora,
        ),
        // La de antes ya se vio.
        actual: () => null,
        seFue: () => null,
        noSalio: false,
      ),
    );
    return await mandarPedido();
  }

  /// true si el que no salió se puede mandar tal cual.
  bool get pedidoVale =>
      state.pedido != null &&
      _ahora.difference(state.pedido!.en).abs() < vale;

  /// «Mandar otra vez».
  Future<PedidoFallido?> mandarPedido() async {
    if (state.pedido == null || state.enviando) return null;
    _poner(state.con(enviando: true), guardar: false);
    return await _enTurno(() async {
      final pedido = state.pedido;
      try {
        if (pedido == null) return null;
        // La anterior sin cerrar no dejaría abrir otra.
        final antes = await _mandarCierre();
        if (state.cierre != null) {
          _poner(state.con(noSalio: true));
          return antes;
        }
        final r = ref;
        final ficha = await _repo.pedir(pedido);
        if (!r.mounted) return null;
        _espera.dejar();
        _recibir(ficha);
        return null;
      } on PedidoFallido catch (e) {
        _fallo(e);
        if (e.dudoso) {
          _poner(state.con(noSalio: true));
          _espera.falto();
          return e;
        }
        _poner(state.con(pedido: () => null));
        if (e.campo == 'tipo') {
          unawaited(
            ref.read(listasAuxilioProvider.notifier).pedir(otraVez: true),
          );
        }
        // Ya tenía una, quizá pedida desde otro teléfono.
        if (e.campo == 'en_marcha' || e.campo == 'ayudando') {
          await _consultar(null);
        }
        return e;
      } finally {
        _poner(state.con(enviando: false), guardar: false);
      }
    });
  }

  /// «Ya no hace falta» con el pedido sin salir. Por si llegó sin que lo sepamos, también se cancela.
  Future<PedidoFallido?> olvidarPedido() async {
    final pedido = state.pedido;
    if (pedido == null || state.enviando) return null;
    return await _cerrar(
      (id: pedido.id, dejar: false, cancelar: true, gracias: null),
      quedar: false,
    );
  }

  // ——— Ir a ayudar ———

  /// «Voy a ayudar» con la que está [AuxilioEstado.cerca].
  Future<PedidoFallido?> voy(String id) => _voy(id, llegue: false);

  Future<PedidoFallido?> llegue() async {
    final id = state.actual?.id;
    return id == null ? null : await _voy(id, llegue: true);
  }

  Future<PedidoFallido?> _voy(String id, {required bool llegue}) async {
    if (state.enviando) return null;
    _poner(state.con(enviando: true), guardar: false);
    return await _enTurno(() async {
      try {
        final antes = await _mandarCierre();
        if (state.cierre != null) return antes;
        final r = ref;
        final ficha = await _repo.voy(id, llegue: llegue);
        if (r.mounted) _recibir(ficha);
        return null;
      } on PedidoFallido catch (e) {
        _fallo(e);
        if (e.cambioDeEstado) await _consultar(id);
        return e;
      } finally {
        _poner(state.con(enviando: false), guardar: false);
      }
    });
  }

  /// «Ahora no» a la que está cerca.
  Future<void> ahoraNo() async {
    final id = state.cerca?.id;
    if (id == null) return;
    _descartadas.add(id);
    _poner(state.con(cerca: () => null), guardar: false);
    await _descartar(id);
  }

  Future<void> _descartar(String id) async {
    try {
      await _enTurno(() => _repo.dejar(id));
    } on PedidoFallido {
      // Si el servidor la vuelve a decir, se repite.
    }
  }

  /// «Quiero ayudar a otros». Vale ya: sin internet se guarda y sale solo al volver. Devuelve por qué no se pudo.
  Future<PedidoFallido?> quieroAyudar({required bool si}) async {
    await _leido;
    _poner(state.con(quiere: () => si, cerca: si ? null : () => null));
    return await _enTurno(_mandarQuiere);
  }

  /// Dentro de un turno.
  Future<PedidoFallido?> _mandarQuiere() async {
    final si = state.quiere;
    if (si == null) return null;
    final r = ref;
    PedidoFallido? fallo;
    try {
      await _repo.quieroAyudar(si: si);
    } on PedidoFallido catch (e) {
      if (!r.mounted) return e;
      _fallo(e);
      if (e.dudoso) {
        _espera.falto();
        return e;
      }
      if (e.motivo == MotivoFallo.sinSesion) return e;
      fallo = e;
    }
    if (!r.mounted) return fallo;
    if (fallo == null) r.read(perfilProvider.notifier).ponerAyudar(si: si);
    // Pudo cambiarlo otra vez mientras tanto: ese sale detrás.
    if (state.quiere == si) {
      _poner(state.con(quiere: () => null, sinRed: false));
    }
    if (state.pedido == null && state.cierre == null) _espera.dejar();
    return fallo;
  }

  // ——— Terminar ———

  /// «Ya me ayudaron» y «Ya lo ayudé». Queda a la vista para dar o recibir las gracias.
  Future<PedidoFallido?> terminar() => _salir(quedar: true);

  /// «Cancelar el aviso» y «Avisar que no venga».
  Future<PedidoFallido?> cancelar() => _salir(cancelar: true);

  /// «Avisar que no puedo ir».
  Future<PedidoFallido?> noPuedoIr() => _salir(dejar: true);

  /// Las gracias y listo: null, sin decir nada.
  Future<PedidoFallido?> agradecer(String? gracias) async {
    if (gracias == null) {
      visto();
      return null;
    }
    return await _salir(gracias: gracias);
  }

  /// La persona ya vio cómo acabó.
  void visto() {
    if (state.actual?.vivo ?? true) return;
    _poner(state.con(actual: () => null, seFue: () => null));
  }

  Future<PedidoFallido?> _salir({
    bool cancelar = false,
    bool dejar = false,
    bool quedar = false,
    String? gracias,
  }) async {
    final id = state.actual?.id;
    if (id == null) return null;
    return await _cerrar(
      (id: id, dejar: dejar, cancelar: cancelar, gracias: gracias),
      quedar: quedar,
    );
  }

  /// Vale ya, también sin internet: se guarda antes de mandarlo y sale solo cuando se pueda.
  Future<PedidoFallido?> _cerrar(
    CierreAuxilio cierre, {
    required bool quedar,
  }) async {
    _caduca?.cancel();
    _poner(
      state.con(
        cierre: () => cierre,
        pedido: () => null,
        seFue: () => null,
        actual: () => quedar
            ? state.actual?.cambiada({'estado': EstadoAuxilio.terminado.clave})
            : null,
      ),
    );
    return await _enTurno(_mandarCierre);
  }

  /// Dentro de un turno. Devuelve por qué no se pudo; si es por la red, se repite sola.
  Future<PedidoFallido?> _mandarCierre() async {
    final c = state.cierre;
    if (c == null) return null;
    PedidoFallido? fallo;
    try {
      await (c.dejar
          ? _repo.dejar(c.id)
          : _repo.cerrar(c.id, gracias: c.gracias, cancelar: c.cancelar));
    } on PedidoFallido catch (e) {
      fallo = e;
      _fallo(e);
      if (e.dudoso) {
        _espera.falto();
        return e;
      }
      if (e.motivo == MotivoFallo.sinSesion) return e;
    }
    // Las gracias pudieron añadirse mientras tanto: esas aún faltan.
    if (state.cierre == c) {
      _poner(state.con(cierre: () => null, sinRed: false));
      if (state.pedido == null) _espera.dejar();
    }
    // Ya estaba cerrada.
    return fallo?.cambioDeEstado ?? true ? null : fallo;
  }

  // ——— Estar al día ———

  /// Desde el canal del conductor.
  void alAvisar(Aviso a) {
    switch (a.tipo) {
      case TipoAviso.conectado:
        _conectado = true;
        unawaited(alDia());
      case TipoAviso.auxilio:
        if (a.solicitudId case final id?) {
          unawaited(_enTurno(() => _alDia(id)));
        }
      case TipoAviso.auxilioPosicion:
        final f = state.actual;
        final punto = a.punto;
        if (punto == null ||
            f == null ||
            f.id != a.solicitudId ||
            f.soy != SoyAuxilio.pide ||
            f.estado != EstadoAuxilio.enCamino ||
            f.con == null) {
          return;
        }
        _poner(
          state.con(
            actual: () => f.cambiada({
              'con': {
                ...f.con!.aMapa(),
                'lat': punto.latitude,
                'lon': punto.longitude,
                'visto_en': _ahora.toUtc().toIso8601String(),
              },
            }),
          ),
          guardar: false,
        );
      case TipoAviso.caido || TipoAviso.sinRed:
        _conectado = false;
      case TipoAviso.ofertas ||
          TipoAviso.viaje ||
          TipoAviso.pedido ||
          TipoAviso.posicion:
        break;
    }
  }

  /// Lo que contestó el servidor al mandar la posición. Solo pregunta si no es lo que ya se sabe.
  ///
  /// «Ya llegó» no viene ahí: con la app escondida, que no tiene canal, quien espera lo pregunta al mandar la suya.
  Future<void> alMoverse(AuxilioDicho? dicho, {required bool aLaVista}) async {
    final f = state.actual;
    if (dicho == null) {
      if (f != null && f.vivo) return await _enTurno(() => _alDia(f.id));
      if (state.cerca != null) {
        _poner(state.con(cerca: () => null), guardar: false);
      }
      return;
    }
    final (:id, :estado) = dicho;
    if (_descartadas.contains(id)) return await _descartar(id);
    final sabida = f?.id == id ? f : state.cerca;
    final puedeLlegar =
        !aLaVista &&
        f?.id == id &&
        f!.soy == SoyAuxilio.pide &&
        f.estado == EstadoAuxilio.enCamino &&
        f.llegadaEn == null;
    if (sabida?.id == id && sabida!.estado.clave == estado && !puedeLlegar) {
      return;
    }
    await _enTurno(() => _alDia(id));
  }

  /// Pregunta cómo sigue la que haya abierta. Sin ninguna no usa la red, salvo una vez por si se pidió antes de perder lo
  /// guardado.
  Future<void> alDia() async {
    if (pedidoVale) {
      await mandarPedido();
      return;
    }
    if (_enCola) return;
    _enCola = true;
    await _enTurno(() async {
      _enCola = false;
      await _alDia(null);
    });
  }

  /// Dentro de un turno. [id]: la que dice el canal.
  Future<void> _alDia(String? id) async {
    if (!ref.mounted) return;
    if ((await _mandarQuiere())?.dudoso ?? false) return;
    if (!ref.mounted) return;
    await _mandarCierre();
    if (!ref.mounted || state.cierre != null) return;
    final f = state.actual;
    final abierta = f != null && f.vivo ? f.id : state.cerca?.id;
    // Uno sin respuesta puede haber llegado.
    final cual = id ?? state.pedido?.id ?? abierta;
    if (cual == null) {
      if (_preguntado || f != null || !_encendida) return;
    }
    if (await _consultar(cual)) _preguntado = true;
  }

  /// Dentro de un turno. false si no hubo respuesta.
  Future<bool> _consultar(String? id) async {
    final r = ref;
    final Auxilio? ficha;
    try {
      ficha = await _repo.actual(id);
    } on PedidoFallido catch (e) {
      _fallo(e);
      if (e.dudoso && r.mounted) _espera.falto();
      return false;
    }
    // Pudo salir de la cuenta mientras tanto.
    if (!r.mounted) return false;
    if (state.pedido == null) _espera.dejar();
    if (ficha != null) {
      _recibir(ficha);
      return true;
    }
    _poner(
      state.con(
        actual: id != null && state.actual?.id == id ? () => null : null,
        cerca: id == null || state.cerca?.id == id ? () => null : null,
        sinRed: false,
      ),
    );
    return true;
  }

  void _fallo(PedidoFallido e) {
    if (!ref.mounted) return;
    if (e.motivo == MotivoFallo.apagada) {
      unawaited(ref.read(funcionesProvider.notifier).volverAPedir());
    }
    if (e.dudoso) _poner(state.con(sinRed: true), guardar: false);
  }

  void _recibir(Auxilio ficha) {
    if (ficha.soy == SoyAuxilio.cerca) {
      final vale = ficha.vivo && !_descartadas.contains(ficha.id);
      _poner(
        state.con(
          cerca: () => vale ? ficha : null,
          sinRed: false,
          visto: _ahora,
        ),
      );
      _caducaCerca?.cancel();
      if (!vale) return;
      _caducaCerca = Timer(_falta(ficha.caducaEn), () {
        if (state.cerca?.id != ficha.id) return;
        _poner(state.con(cerca: () => null), guardar: false);
      });
      return;
    }
    final antes = state.actual;
    final laMisma = antes?.id == ficha.id;
    // Un aviso tardío de otra que ya vio cerrarse. Las gracias sí se enseñan aunque lleguen después.
    if (!laMisma &&
        !ficha.vivo &&
        state.pedido?.id != ficha.id &&
        (antes != null ||
            ficha.gracias == null ||
            ficha.soy != SoyAuxilio.ayuda)) {
      return;
    }
    final pide = ficha.soy == SoyAuxilio.pide;
    final buscando = ficha.estado == EstadoAuxilio.buscando;
    final seLeFue =
        laMisma &&
        pide &&
        buscando &&
        antes!.estado == EstadoAuxilio.enCamino;
    if (pide &&
        ficha.estado == EstadoAuxilio.enCamino &&
        !(laMisma && antes!.estado == EstadoAuxilio.enCamino)) {
      HapticFeedback.vibrate().ignore();
    }
    _poner(
      state.con(
        // Al cerrarse deja de decir a cuántos se avisó.
        actual: () => laMisma && ficha.avisados == null
            ? ficha.cambiada({'avisados': antes!.avisados})
            : ficha,
        pedido: state.pedido?.id == ficha.id ? () => null : null,
        cerca: () => null,
        seFue: seLeFue
            ? () => antes.con?.nombre ?? 'Quien iba a ayudarte'
            : buscando && laMisma
            ? null
            : () => null,
        sinRed: false,
        visto: _ahora,
      ),
    );
    _programarCaduca();
  }

  /// Al caducar se pregunta, por si justo alguien dijo que va.
  void _programarCaduca() {
    _caduca?.cancel();
    final f = state.actual;
    final fin = f?.caducaEn;
    if (f == null || !f.vivo || fin == null) return;
    _caduca = Timer(_falta(fin), () {
      unawaited(alDia());
      _programarCaduca();
    });
  }

  /// Lo que queda hasta [fin]. Con el reloj del teléfono adelantado, un rato: ni ya ni sin parar.
  Duration _falta(DateTime? fin) {
    const alMenos = Duration(minutes: 5);
    if (fin == null) return alMenos;
    final falta = fin.difference(_ahora) + const Duration(seconds: 2);
    return falta > Duration.zero ? falta : alMenos;
  }
}

final auxilioProvider = NotifierProvider<AuxilioControl, AuxilioEstado>(
  AuxilioControl.new,
);

/// «Quiero ayudar a otros»: lo que puso en este teléfono o, si ya se mandó, lo que dice el servidor.
bool quiereAyudar(AuxilioEstado e, Perfil? perfil) =>
    e.quiere ?? perfil?.quiereAyudar ?? false;
