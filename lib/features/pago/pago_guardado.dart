/// El diario del pago (docs/17, «Si se interrumpe el pago»): cada paso se escribe en el teléfono y se comprueba antes de
/// darlo, para volver al mismo sitio aunque se apague. Una ficha solo se borra cuando el servidor la tiene cerrada: ni al
/// salir de la cuenta ni por la hora. Del SMS pegado aquí no llega nada: solo el número.
library;

import 'dart:async';

import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/core/copia_local.dart';
import 'package:soliciviajemoto/core/fallos.dart';
import 'package:soliciviajemoto/core/red/aviso_red.dart';
import 'package:soliciviajemoto/core/red/espera_red.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/features/auth/auth_repositorio.dart';
import 'package:soliciviajemoto/features/licencia/licencia.dart';
import 'package:soliciviajemoto/features/pago/almacen_pago.dart';
import 'package:soliciviajemoto/features/pago/en_espera.dart';
import 'package:soliciviajemoto/features/pago/envio_pago.dart';
import 'package:soliciviajemoto/features/pago/ficha_pago.dart';
import 'package:soliciviajemoto/features/pago/hora_recordatorio.dart';
import 'package:soliciviajemoto/features/pago/mi_pago.dart';
import 'package:soliciviajemoto/features/pago/pasos_banco.dart';
import 'package:soliciviajemoto/features/pago/tarjeta_guardada.dart';
import 'package:soliciviajemoto/features/pedidos/pedidos_repositorio.dart'
    show nuevoIdProvider;
import 'package:soliciviajemoto/features/perfil/perfil.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

class PagoGuardado {
  const new({
    this.cargado = false,
    this.datos,
    this.tarjeta,
    this.fichas = const [],
    this.sinEscribir = const {},
    this.respuestasSolas = 0,
  });

  final bool cargado;

  /// Lo último de `mi_pago`, sin `cobro`. Es solo una copia: al salir de la cuenta se borra.
  final Map<String, dynamic>? datos;

  /// Los bancos y sus pasos: los del servidor o, si no, los de fábrica.
  List<PasosBanco> get bancos => pasosDeBancos(datos?['pasos']);

  /// A dónde se paga, con cuándo se vio. Antes de enseñarla hay que mirar [TarjetaGuardada.hace].
  final TarjetaGuardada? tarjeta;

  /// Lo último visto, sin a dónde pagar.
  MiPago? get visto => datos == null ? null : MiPago.desde(datos!);

  /// Lo mismo, con la tarjeta guardada.
  MiPago? get vistoConTarjeta => datos == null || tarjeta == null
      ? null
      : MiPago.desde({...datos!, ...tarjeta!.datos});

  /// Los pagos sin cerrar de esta cuenta, del más viejo al más nuevo.
  final List<FichaPago> fichas;

  /// Los que el teléfono no pudo guardar: solo están en la memoria.
  final Set<String> sinEscribir;

  /// Cuántas veces contestó el servidor a algo que se mandó solo.
  final int respuestasSolas;

  /// Los que cuentan para lo que debe ahora.
  Iterable<FichaPago> get _deAhora => fichas.where((f) => !f.deMas);

  /// Por dónde iba: el último a medias o, si no hay, el último. Uno de más no cuenta: lo que haga ahora es otro pago.
  FichaPago? get enCurso =>
      _deAhora.where((f) => f.aMedias).lastOrNull ?? _deAhora.lastOrNull;

  bool get enRevision =>
      MiPago.revisando(datos?['estado']) ||
      _deAhora.any((f) => f.servidor == ServidorPago.loTiene);

  /// En qué está lo último que tiene el servidor, si lo dijo. Los de más, no: están en [fichas].
  EnEspera? get espera => _deAhora
      .where((f) => f.servidor == ServidorPago.loTiene)
      .lastOrNull
      ?.espera;

  /// El servidor busca su pago y mientras puede trabajar, con lo que se sabe de su licencia [l]. Recién avisado, la licencia
  /// aún dice que debe: vale igual, salvo que ya se le hubiera rechazado uno.
  bool sigueTrabajando(Licencia? l) =>
      ((espera ?? l?.espera)?.loTiene ?? false) && trabajaSiAvisa(l);

  /// Lo mismo, en cuanto el servidor tenga su aviso. Solo es lo que se sabe aquí: si hay una regla que lo para, lo dice él al contestar.
  bool trabajaSiAvisa(Licencia? l) =>
      l != null &&
      (l.valida ||
          l.esteTelefono &&
              l.enPausaPor == 'sin_pagar' &&
              !fichas.any(
                (f) => f.tuvoRechazo || (f.espera?.enPausa ?? false),
              ));

  bool get aMedias => enCurso?.aMedias ?? false;

  /// Los que se quedarían aquí al salir de la cuenta: contestó y no salió, o pudo pagar y no ha contestado.
  List<FichaPago> get pendientes =>
      fichas.where((f) => f.sinMandar || f.sinContestar).toList();

  /// Avisó o pagó alguna vez, con lo que sabe este teléfono.
  bool get hayPagos =>
      pendientes.isNotEmpty ||
      fichas.any((f) => f.recibida) ||
      (datos != null && MiPago.desde(datos!).historial.isNotEmpty);

  bool get adelantado => aMedias && enCurso!.datos.adelantado;

  /// Los pasos ya dados.
  Set<String> get hechos => aMedias ? enCurso!.pasos : const {};

  /// El número escrito y aún sin enviar.
  String get numero => aMedias ? enCurso!.numero : '';

  PagoGuardado _con({
    Map<String, dynamic>? datos,
    TarjetaGuardada? Function()? tarjeta,
    List<FichaPago>? fichas,
    Set<String>? sinEscribir,
    int? respuestasSolas,
  }) => PagoGuardado(
    cargado: cargado,
    datos: datos ?? this.datos,
    tarjeta: tarjeta == null ? this.tarjeta : tarjeta(),
    fichas: fichas ?? this.fichas,
    sinEscribir: sinEscribir ?? this.sinEscribir,
    respuestasSolas: respuestasSolas ?? this.respuestasSolas,
  );
}

/// Ya no se puede mandar: salió de la cuenta o entró otra. La ficha se queda para cuando vuelva.
class AvisoAnulado implements Exception {
  const new();
}

typedef _Cuenta = ({Ref r, String usuario, AlmacenPago almacen});

class PagoGuardadoControl extends Notifier<PagoGuardado> {
  /// Con estos códigos el servidor dice que no a este aviso. Los demás fallos se vuelven a intentar.
  static const _negativas = {'22023', '22P02', '23514', 'PT409', 'PT412'};

  late Future<void> _carga;
  EsperaRed? _espera;
  Timer? _otraVez;
  Future<void>? _ronda;

  /// Los avisos salen de uno en uno.
  Future<void> _cola = Future.value();
  ({Ref r, FichaPago ficha, bool solo, Future<ResultadoAviso> resultado})?
  _vuelo;

  /// Cuántos avisos ha contestado el servidor: lo que se le preguntó antes de uno ya no vale.
  int _contestados = 0;

  /// La pantalla de pago mira ella la licencia al cerrarse: hacerlo antes la cerraría.
  bool pantallaAbierta = false;

  /// Se va a abrir en cuanto haya dónde.
  bool abriendoPantalla = false;

  /// Y quien la abre ya dijo «Ya pagué» en el aviso.
  bool yaPagoAlAbrir = false;

  /// Termina cuando ya se leyó lo guardado.
  Future<void> get listo => _carga;

  @override
  PagoGuardado build() {
    final r = ref;
    final id = r.watch(usuarioConPerfilProvider);
    _ronda = null;
    final ciclo = AppLifecycleListener(onResume: _alVolver);
    r
      ..onDispose(() {
        ciclo.dispose();
        _espera?.dejar();
        _espera = null;
        _otraVez?.cancel();
        _otraVez = null;
      })
      ..listen(licenciaProvider, (_, _) => unawaited(_segunLicencia()));
    _carga = _leer(r, id);
    if (id != null) unawaited(enviarPendientes());
    return const PagoGuardado();
  }

  /// Volvió a la app sin haberla cerrado. Si el fallo no fue de la red, nadie más avisa de que ya se puede. Sin nada pendiente
  /// no se consulta.
  void _alVolver() {
    _otraVez?.cancel();
    _otraVez = null;
    if (state.sinEscribir.isNotEmpty || state.fichas.any((f) => f.porMandar)) {
      unawaited(enviarPendientes());
    }
  }

  Future<void> _leer(Ref r, String? id) async {
    Map<String, dynamic>? datos;
    TarjetaGuardada? tarjeta;
    var fichas = const <FichaPago>[];
    if (id != null) {
      final copia = r.read(copiaLocalProvider);
      final almacen = r.read(almacenPagoProvider);
      final viejo = await almacen.pasarViejo(id, copia);
      datos = await copia.leer(id, ParteCopia.pagoVisto) ?? viejo?.datos;
      fichas = await almacen.leer(id);
      final pasada = viejo?.ficha;
      if (pasada != null && !fichas.any((f) => f.id == pasada.id)) {
        fichas = _ordenadas([...fichas, pasada]);
      }
      try {
        if (datos != null) MiPago.desde(datos);
      } on Object {
        // Guardado por otra versión de la app: se vuelve a pedir.
        datos = null;
      }
      final guardada = await copia.leer(id, ParteCopia.tarjetaPago);
      tarjeta = TarjetaGuardada.desde(guardada);
      if (guardada != null) {
        final ahora = r.read(relojProvider);
        final arranque = await r.read(arranqueProvider)();
        if (tarjeta?.hace(delTelefono(ahora()), arranque) == null) {
          tarjeta = null;
          await copia.quitar(ParteCopia.tarjetaPago);
        }
      }
    }
    await null;
    if (!r.mounted) return;
    state = PagoGuardado(
      cargado: true,
      datos: datos,
      tarjeta: tarjeta,
      fichas: fichas,
    );
  }

  static List<FichaPago> _ordenadas(List<FichaPago> fichas) =>
      fichas..sort((a, b) => a.orden.compareTo(b.orden));

  /// La cuenta abierta, con lo suyo ya leído. null sin cuenta o si cambió mientras se leía.
  Future<_Cuenta?> _abierta() async {
    final r = ref;
    await _carga;
    if (!r.mounted) return null;
    final usuario = r.read(usuarioConPerfilProvider);
    if (usuario == null) return null;
    return (r: r, usuario: usuario, almacen: r.read(almacenPagoProvider));
  }

  /// Cambia la ficha aquí y en el teléfono; [f] null la borra, porque el servidor la tiene cerrada. false: no se escribió.
  Future<bool> _poner(_Cuenta c, String id, FichaPago? f) async {
    if (c.r.mounted) {
      state = state._con(
        fichas: _ordenadas([
          for (final otra in state.fichas)
            if (otra.id != id) otra,
          ?f,
        ]),
      );
    }
    final bien = f == null
        ? await c.almacen.quitar(c.usuario, id)
        : await c.almacen.escribir(c.usuario, f);
    if (c.r.mounted) {
      final falta = !bien && f != null;
      if (falta != state.sinEscribir.contains(id)) {
        state = state._con(
          sinEscribir: falta
              ? {...state.sinEscribir, id}
              : ({...state.sinEscribir}..remove(id)),
        );
      }
    }
    return bien;
  }

  FichaPago? _ficha(String id) =>
      state.fichas.where((f) => f.id == id).firstOrNull;

  FichaPago _nueva(_Cuenta c, {bool soloVista = false}) => FichaPago(
    id: c.r.read(nuevoIdProvider)(),
    orden: (state.fichas.lastOrNull?.orden ?? 0) + 1,
    soloVista: soloVista,
  );

  /// Antes de dar [paso]: hay que esperarla y después hacerlo. false: no quedó escrito; se puede seguir y se dice.
  ///
  /// Si lo anterior ya lo tiene el servidor, esto es otro pago.
  Future<bool> paso(String paso, DatosVistos vistos) async {
    final c = await _abierta();
    if (c == null) return false;
    final antes = state.enCurso;
    final f = antes == null || antes.recibida ? _nueva(c) : antes;
    var nueva = f.conPaso(paso, vistos, cuando: c.r.read(relojProvider)());
    if (paso == PasoPago.abrir || paso == PasoPago.codigoTransferir) {
      nueva = _recordando(c, nueva, esperaSinVolver);
    }
    return await _poner(c, f.id, nueva);
  }

  /// [f] con su aviso del teléfono puesto para dentro de [espera]. Es uno por pago: el que ya salió no se repite.
  FichaPago _recordando(_Cuenta c, FichaPago f, Duration espera) {
    final ahora = c.r.read(relojProvider)();
    final puesto = f.recordar;
    return puesto != null && !puesto.isAfter(ahora)
        ? f
        : f.conRecordatorio(horaDeRecordar(ahora.add(espera)));
  }

  Duration get _hastaBuscar {
    final datos = state.datos;
    return (datos == null ? null : MiPago.desde(datos).buscar) ?? esperaBuscar;
  }

  /// «No puedo ahora»: se lo recuerda el teléfono, aunque ya le hubiera avisado antes, porque lo pide él.
  Future<bool> dejarParaLuego() async {
    final c = await _abierta();
    final f = state.enCurso;
    if (c == null || f == null) return false;
    return await _poner(
      c,
      f.id,
      f
          .conPaso(PasoPago.luego, f.datos)
          .conRecordatorio(horaDeLuego(c.r.read(relojProvider)())),
    );
  }

  /// Apunta [paso] en el pago de ahora, también si el servidor ya lo tiene: no empieza otro.
  Future<bool> pasoDeEste(String paso) async {
    final c = await _abierta();
    final f = state.enCurso;
    if (c == null || f == null) return false;
    return await _poner(c, f.id, f.conPaso(paso, f.datos));
  }

  /// Tiene su número de transacción, todavía sin mandar. Vacío: lo quitó.
  Future<bool> anotarNumero(
    String numero,
    DatosVistos vistos, {
    String? origen,
    Descuadre? descuadre,
  }) async {
    final c = await _abierta();
    if (c == null) return false;
    final antes = state.enCurso;
    if ((antes?.soloVista ?? true) && numero.isEmpty) return true;
    final f = antes ?? _nueva(c);
    final nueva = f.conNumero(
      numero,
      vistos,
      origen: origen,
      descuadre: descuadre,
    );
    return await _poner(
      c,
      f.id,
      nueva.recordar == null && nueva.numeroSinMandar
          ? _recordando(c, nueva, esperaSinVolver)
          : nueva,
    );
  }

  /// Contestó a «¿Llegaste a pagar?». Se escribe y, escrito o no, se intenta mandar enseguida. Con «No», la ficha se borra
  /// cuando el servidor lo sabe. Para «Ya pagué» con la persona esperando la respuesta, [avisar].
  Future<bool> responder(RespuestaPago respuesta, DatosVistos vistos) async {
    final c = await _abierta();
    if (c == null) return false;
    final arranque = await c.r.read(arranqueProvider)();
    if (!c.r.mounted) return false;
    final antes = state.enCurso ?? _nueva(c);
    var f = antes
        .conNumero(antes.numero, vistos)
        .contestada(respuesta, arranque, cuando: c.r.read(relojProvider)());
    if (respuesta != RespuestaPago.no) f = _recordando(c, f, _hastaBuscar);
    final escrito = await _poner(c, f.id, f);
    unawaited(enviarPendientes());
    return escrito;
  }

  /// «Ya pagué»: lo escribe y lo manda ahora. Lanza lo que lance el envío; la ficha se queda y, si fue la red, sale sola.
  Future<ResultadoAviso> avisar(
    DatosVistos vistos, {
    String? numero,
    String? origen,
    Descuadre? descuadre,
  }) async {
    final c = await _abierta();
    if (c == null) throw const AvisoAnulado();
    final arranque = await c.r.read(arranqueProvider)();
    if (!c.r.mounted) throw const AvisoAnulado();
    final antes = state.enCurso ?? _nueva(c);
    final contestada = antes
        .conNumero(
          // Sin número no se borra uno que ya había dado, salvo que el servidor ya lo sepa.
          numero ?? (antes.recibida ? '' : antes.numero),
          vistos,
          origen: origen,
          descuadre: descuadre,
        )
        .contestada(
          RespuestaPago.si,
          arranque,
          cuando: c.r.read(relojProvider)(),
        );
    final f = _recordando(c, contestada, _hastaBuscar);
    await _poner(c, f.id, f);
    try {
      return await _mandar(c, f);
    } on Exception catch (e) {
      if (e is! AvisoAnulado && Fallo.de(e) == Fallo.red) _esperarRed(c.r);
      rethrow;
    }
  }

  /// Manda lo que el servidor aún no sabe: al abrir, al volver la red, o cuando se le pida. Nunca lanza.
  Future<void> enviarPendientes() => _ronda ??= _rondar(ref);

  Future<void> _rondar(Ref r) async {
    try {
      final c = await _abierta();
      if (c == null) return;
      for (final id in state.sinEscribir) {
        final f = _ficha(id);
        if (f != null) await _poner(c, id, f);
        if (!r.mounted) return;
      }
      final servidor = r.read(servidorAvisosProvider);
      final probadas = <String>{};
      var contestadas = 0;
      var sinRed = false;
      while (r.mounted && !sinRed) {
        final f = state.fichas
            .where(
              (f) =>
                  f.porMandar &&
                  (servidor.aceptaId ||
                      f.numero.isNotEmpty && f.respuesta != RespuestaPago.no) &&
                  !probadas.contains(_envio(f)),
            )
            .firstOrNull;
        if (f == null) break;
        probadas.add(_envio(f));
        try {
          final r = await _mandar(c, f, solo: true);
          if (!r.cerrado) contestadas++;
        } on AvisoAnulado {
          return;
        } on Exception catch (e) {
          sinRed = Fallo.de(e) == Fallo.red;
        }
      }
      if (!r.mounted) return;
      if (sinRed) {
        _esperarRed(r);
      } else {
        _espera?.dejar();
      }
      if (contestadas > 0) {
        state = state._con(
          respuestasSolas: state.respuestasSolas + contestadas,
        );
        if (!pantallaAbierta) {
          unawaited(r.read(licenciaProvider.notifier).volverAComprobar());
        }
      }
    } finally {
      // Con otra cuenta, la ronda ya es otra.
      if (r.mounted) _ronda = null;
    }
  }

  static String _envio(FichaPago f) =>
      '${f.id} ${f.numero} ${f.respuesta?.name}';

  void _esperarRed(Ref r) {
    if (!r.mounted) return;
    (_espera ??= EsperaRed(
      vuelve: () => r.read(avisoRedProvider).vuelve,
      ahora: r.read(relojProvider),
      intentar: () => unawaited(enviarPendientes()),
    )).falto();
  }

  /// Nunca dos a la vez: el mismo aviso comparte el viaje y otro espera a que acabe. [solo]: no lo pidió la persona ahora.
  Future<ResultadoAviso> _mandar(
    _Cuenta c,
    FichaPago f, {
    bool solo = false,
  }) {
    final otro = _vuelo;
    if (otro != null &&
        identical(otro.r, c.r) &&
        otro.ficha.mismoEnvio(f) &&
        (solo || !otro.solo)) {
      return otro.resultado;
    }
    final resultado = _cola.then((_) => _enviar(c, f, solo: solo));
    _vuelo = (r: c.r, ficha: f, solo: solo, resultado: resultado);
    void fin() {
      if (identical(_vuelo?.resultado, resultado)) _vuelo = null;
    }

    _cola = resultado.then((_) => fin(), onError: (_) => fin());
    return resultado;
  }

  Future<ResultadoAviso> _enviar(
    _Cuenta c,
    FichaPago f, {
    required bool solo,
  }) async {
    // Con otra cuenta abierta no se manda: iría a su nombre.
    if (!c.r.mounted ||
        c.r.read(authRepositorioProvider).actual?.id != c.usuario) {
      throw const AvisoAnulado();
    }
    final arranque = await c.r.read(arranqueProvider)();
    if (!c.r.mounted) throw const AvisoAnulado();
    try {
      final r = await c.r
          .read(servidorAvisosProvider)
          .avisar(AvisoPago.de(f, hace: f.hace(arranque)), solo: solo);
      _contestados++;
      final rechazado =
          c.r.mounted &&
          (state.datos?['estado'] == 'rechazado' ||
              state.fichas.any((a) => a.tuvoRechazo));
      await _alContestar(c, f.id, (a) => a.conRespuesta(r, f, trasRechazo: rechazado));
      if (c.r.mounted) await _juntarRepetidas(c, f.id);
      if (c.r.mounted && !r.cerrado && !r.deMas) await _apuntarEstado(c, r);
      if (r.espera case final espera?
          when c.r.mounted && !rechazado && !r.deMas) {
        c.r.read(licenciaProvider.notifier).apuntarEspera(c.usuario, espera);
      }
      return r;
    } on PostgrestException catch (e) {
      if (esPasajero(e)) {
        // Una vez: si sigue igual, la próxima es al volver a la app.
        if (c.r.mounted) {
          _otraVez ??= Timer(
            const Duration(minutes: 1),
            () => unawaited(enviarPendientes()),
          );
        }
      } else if (_negativas.contains(e.code)) {
        await _alContestar(
          c,
          f.id,
          (a) => a.mismoEnvio(f) ? a.conNegativa(motivoNegado(e)) : a,
        );
      }
      rethrow;
    }
  }

  /// La respuesta es de quien lo mandó, aunque ya haya otra cuenta: entonces se apunta solo en su diario.
  Future<void> _alContestar(
    _Cuenta c,
    String id,
    FichaPago? Function(FichaPago a) cambio,
  ) async {
    final fichas = c.r.mounted
        ? state.fichas
        : await c.almacen.leer(c.usuario);
    final antes = fichas.where((f) => f.id == id).firstOrNull;
    if (antes == null) return;
    await _poner(c, id, cambio(antes));
  }

  /// El servidor dijo que [id] es un pago que aquí ya estaba en otra ficha: queda una. La que tenga otro número sin mandar
  /// espera a que le contesten.
  Future<void> _juntarRepetidas(_Cuenta c, String id) async {
    for (final otra in [...state.fichas]) {
      final f = _ficha(id);
      if (f == null || !c.r.mounted) return;
      if (otra.id == id || otra.idAviso != f.idAviso || otra.porMandar) {
        continue;
      }
      // Primero la que se queda: cortado a mitad, sobran dos y no falta ninguna.
      if (await _poner(c, id, f.juntaCon(otra))) await _poner(c, otra.id, null);
    }
  }

  Future<void> _apuntarEstado(_Cuenta c, ResultadoAviso r) async {
    // Ya avisó: como hace el servidor, no se le enseña dónde pagar otra vez.
    if (const {'en_revision', 'confirmado'}.contains(r.estado)) {
      await _quitarTarjeta(c);
      if (!c.r.mounted) return;
    }
    final antes = state.datos;
    if (antes == null) return;
    await _verDatos(
      c,
      {...antes}
        ..remove('estado')
        ..remove('motivo')
        ..addAll({
          if (r.estado != 'confirmado') 'estado': r.estado,
          'motivo': ?r.motivo,
        }),
    );
  }

  Future<void> _verDatos(_Cuenta c, Map<String, dynamic> datos) async {
    state = state._con(datos: datos);
    await c.r
        .read(copiaLocalProvider)
        .guardar(c.usuario, ParteCopia.pagoVisto, datos);
  }

  /// Guarda a dónde se paga para cuando no haya internet, o lo quita si el servidor ya no lo enseña. Con el servidor de antes
  /// no se guarda.
  Future<void> _verTarjeta(
    _Cuenta c,
    Map<String, dynamic> datos,
    MiPago pago, {
    required bool adelantado,
  }) async {
    final sabe = c.r.read(servidorAvisosProvider).aceptaId;
    if (sabe && pago.sePuedePagar) {
      final arranque = await c.r.read(arranqueProvider)();
      if (!c.r.mounted) return;
      final nueva = TarjetaGuardada(
        datos: MiPago.soloTarjetas(datos),
        vista: delTelefono(c.r.read(relojProvider)()),
        arranque: arranque,
        gracia: TarjetaGuardada.graciaDe(datos['tarjeta_gracia_dias']),
      );
      state = state._con(tarjeta: () => nueva);
      await c.r
          .read(copiaLocalProvider)
          .guardar(c.usuario, ParteCopia.tarjetaPago, nueva.aMapa());
      return;
    }
    // Si solo es que todavía no le toca, no dice nada de la tarjeta.
    final noToca =
        !pago.debe && !adelantado && !pago.gratis && !pago.enRevision;
    if (!sabe || !noToca) await _quitarTarjeta(c);
  }

  Future<void> _quitarTarjeta(_Cuenta c) async {
    if (state.tarjeta == null) return;
    state = state._con(tarjeta: () => null);
    await c.r.read(copiaLocalProvider).quitar(ParteCopia.tarjetaPago);
  }

  /// Pregunta al servidor cómo va (`mi_pago`) y pone al día el diario. `confirmado`: lo que estaba en revisión ya está
  /// pagado. Lanza lo que lance la red.
  Future<({MiPago pago, bool confirmado})> mirar({
    required bool adelantado,
  }) async {
    final servidor = ref.read(servidorAvisosProvider);
    final c = await _abierta();
    // Dijo que no y vuelve a mirar a dónde pagar: primero se cierra lo de antes, para no cerrar después lo nuevo.
    if (c != null &&
        state.fichas.any(
          (f) => f.porMandar && f.respuesta == RespuestaPago.no,
        )) {
      await enviarPendientes();
    }
    while (true) {
      final antes = _contestados;
      final id = c == null || !c.r.mounted ? null : await _idParaPagar(c);
      final datos = await servidor.miPago(
        adelantado: adelantado,
        id: id,
        pasos: versionDePasos(state.datos?['pasos']),
      );
      final pago = MiPago.desde(datos);
      if (c == null || !c.r.mounted) return (pago: pago, confirmado: false);
      // Avisó mientras se preguntaba: esta respuesta es de antes y volvería a pedirle que pague.
      if (antes != _contestados) continue;
      final confirmado = await _segunServidor(
        c,
        pago,
        adelantado: adelantado,
      );
      if (c.r.mounted) {
        // Sin tarjeta que enseñar el servidor no manda los códigos, y hacen falta para mirar sus últimas operaciones.
        final vistos = pago.cobro == null ? state.datos : null;
        await _verDatos(c, {
          'codigos': ?vistos?['codigos'],
          'bancos': ?vistos?['bancos'],
          ...MiPago.sinTarjeta(datos),
          // Solo los manda si cambiaron.
          'pasos': ?(datos['pasos'] ?? state.datos?['pasos']),
        });
      }
      if (c.r.mounted) {
        await _verTarjeta(c, datos, pago, adelantado: adelantado);
      }
      if (c.r.mounted) unawaited(enviarPendientes());
      // Si lo que llegó es una parte, su plan aún no está pagado.
      return (pago: pago, confirmado: confirmado && pago.partes == null);
    }
  }

  /// Con qué id se piden los datos para pagar: el del pago en curso o uno nuevo, que se escribe antes de pedirlos. Así, si se
  /// apaga después de verlos, es el mismo.
  Future<String> _idParaPagar(_Cuenta c) async {
    final f = state.enCurso;
    if (f != null && f.servidor != ServidorPago.olvidado) return f.idAviso;
    final nueva = _nueva(c, soloVista: true);
    await _poner(c, nueva.id, nueva);
    return nueva.id;
  }

  Future<bool> _segunServidor(
    _Cuenta c,
    MiPago pago, {
    required bool adelantado,
  }) async {
    final guardado = state;
    final avisos = repartirAvisos(guardado.fichas, pago);
    final aceptaId = c.r.read(servidorAvisosProvider).aceptaId;
    var confirmado = false;
    for (final FichaPago(:id) in guardado.fichas) {
      // La de ahora: pudo dar otro paso mientras se escribía la anterior.
      final f = _ficha(id);
      if (f == null) continue;
      var nueva = f.conMiPago(pago, aceptaId: aceptaId, aviso: avisos[id]);
      if (nueva != null && f.soloVista) {
        // Si no se le enseñó a dónde pagar ni había nada de antes, no hay nada empezado.
        nueva = nueva.soloVista && pago.cobro == null
            ? null
            : nueva.conVista(DatosVistos.de(pago, adelantado: adelantado));
      }
      // Uno de más puede cerrarse por rechazado: no se da por confirmado.
      if (nueva == null && f.servidor == ServidorPago.loTiene && !f.deMas) {
        confirmado = true;
      }
      if (!identical(nueva, f)) await _poner(c, f.id, nueva);
      if (!c.r.mounted) return false;
    }
    // Avisó desde otro teléfono: aquí no hay ficha, solo lo que dijo el servidor la otra vez.
    final datos = guardado.datos;
    if (guardado.fichas.every((f) => f.soloVista) &&
        MiPago.revisando(datos?['estado'])) {
      final deAntes = FichaPago(
        id: '',
        orden: 0,
        datos: DatosVistos.de(MiPago.desde(datos!), adelantado: false),
        servidor: ServidorPago.loTiene,
      );
      confirmado = deAntes.conMiPago(pago, aceptaId: aceptaId) == null;
    }
    return confirmado;
  }

  /// La licencia trae otra fecha de pago: lo que estaba en revisión era del mes anterior.
  Future<void> _segunLicencia() async {
    final c = await _abierta();
    if (c == null) return;
    final licencia = c.r.read(licenciaProvider).value;
    final pagarAntes = licencia?.pagarAntes;
    if (pagarAntes == null || (licencia?.espera?.loTiene ?? false)) return;
    for (final FichaPago(:id) in state.fichas) {
      final f = _ficha(id);
      if (f == null) continue;
      final nueva = f.conFechaDePago(pagarAntes);
      if (!identical(nueva, f)) await _poner(c, f.id, nueva);
      if (!c.r.mounted) return;
    }
    final datos = state.datos;
    final para = datos?['para'];
    if (MiPago.revisando(datos?['estado']) &&
        para is String &&
        FichaPago.esOtroMes(DateTime.tryParse(para), pagarAntes)) {
      await _verDatos(c, {...datos!}..remove('estado'));
    }
  }

  /// Al borrar la cuenta, no al salir de ella. false: el teléfono no pudo quitarlo todo.
  Future<bool> borrarCuenta() async {
    final c = await _abierta();
    if (c == null) return false;
    state = const PagoGuardado(cargado: true);
    return await c.almacen.borrarCuenta(c.usuario);
  }
}

final pagoGuardadoProvider =
    NotifierProvider<PagoGuardadoControl, PagoGuardado>(
      PagoGuardadoControl.new,
    );
