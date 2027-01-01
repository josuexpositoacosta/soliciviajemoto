/// PA3 · La espera del SMS del pago (docs/17, §1). Es una comodidad: pagar, pegar el SMS y escribir el número funcionan igual
/// sin ella, y ningún final dice que no se pagó.
library;

import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/features/pago/ficha_pago.dart';
import 'package:soliciviajemoto/features/pago/lector_sms.dart';
import 'package:soliciviajemoto/features/pago/mi_pago.dart' show Descuadre;
import 'package:soliciviajemoto/features/pago/pago_guardado.dart';
import 'package:soliciviajemoto/features/pago/sms_pago.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';

enum FaseSms {
  nada,
  esperando,

  /// La pregunta de Android está delante.
  preguntando,

  /// Leído y cuadra todo: se manda sin preguntarle.
  cuadra,

  /// Leído: «¿Es este tu pago?».
  revisar,

  /// En sus últimas operaciones hay varias que pueden ser: elige él.
  elegir,

  /// Llegaron sus últimas operaciones y ninguna cuadra. No quiere decir que no pagara.
  noEsta,
  noPermitio,
  tarde,
  sinEntender,
  fallo;

  /// Ocupa la pantalla del pago.
  bool get tapa => this != nada && this != esperando;

  /// Leído, y la persona o la pantalla del pago aún no han terminado con él.
  bool get leido => this == cuadra || this == revisar || this == elegir;

  /// Merece abrir la pantalla del pago si la persona está en otra. «No permitir» no: no se insiste.
  bool get abre => tapa && this != preguntando && this != noPermitio;
}

/// Algo que decir sin quitar la pantalla.
enum NotaSms {
  /// Este teléfono no puede esperar el SMS.
  noPuede,

  /// Leyó un mensaje que no era de un pago, y sigue esperando.
  otro,

  /// Era de un pago que ya se mandó.
  repetido,
}

class EsperaSms {
  const new({
    this.fase = FaseSms.nada,
    this.sms,
    this.descuadre,
    this.nota,
    this.opciones = const [],
    this.sinCuadrar = false,
    this.origen = 'sms',
  });

  final FaseSms fase;

  /// Lo leído, en [FaseSms.revisar] y [FaseSms.fallo].
  final SmsPago? sms;

  /// Lo que no coincide con lo que se debe. Se explica y se deja seguir.
  final Descuadre? descuadre;
  final NotaSms? nota;

  /// Entre las que elige, en [FaseSms.elegir].
  final List<SmsPago> opciones;

  /// Ninguna de [opciones] es de lo que debe: quizá cambió el importe sin querer.
  final bool sinCuadrar;

  /// De dónde salió el número: `sms`, `lista` o `escrito`.
  final String origen;
}

class EsperaSmsControl extends Notifier<EsperaSms> {
  /// El de ahora: la pantalla puede cerrarse después que la app.
  Ref? _actual;
  String? _usuario;

  /// Con la pregunta delante o leyendo la respuesta.
  bool _ocupado = false;

  /// El número que había antes de apuntar el del SMS, por si no era ese.
  ({String numero, String? origen})? _antes;

  @override
  EsperaSms build() {
    final r = _actual = ref;
    final lector = r.read(lectorSmsProvider);
    final id = r.watch(usuarioConPerfilProvider);
    // Salió o entró otra cuenta: esa espera era de la anterior.
    if (_usuario != null && _usuario != id) unawaited(lector.dejar());
    _usuario = id;
    _ocupado = false;
    _antes = null;
    lector.alLlegar = () => unawaited(_mirar());
    final ciclo = AppLifecycleListener(onResume: () => unawaited(_mirar()));
    r
      ..onDispose(() {
        ciclo.dispose();
        lector.alLlegar = null;
      })
      ..listen(pagoGuardadoProvider, (_, _) => _segunDiario());
    if (id != null) unawaited(_mirar());
    return const EsperaSms();
  }

  /// La ficha que puede recibir un SMS: empezó a esperarlo y el servidor aún no tiene su número.
  FichaPago? get _ficha {
    final f = ref.read(pagoGuardadoProvider).enCurso;
    return f != null &&
            f.pasos.contains(PasoPago.esperarSms) &&
            f.respuesta != RespuestaPago.no &&
            f.numeroServidor == null &&
            f.servidor != ServidorPago.rechazado &&
            !(f.porMandar && f.numero.isNotEmpty)
        ? f
        : null;
  }

  String _clave(FichaPago f) => '$_usuario/${f.id}';

  /// Antes de abrir Transfermóvil o el marcador, y hay que esperarla: el SMS que llegue antes de empezar no se puede pedir.
  /// Nunca impide pagar. [alSalir]: se va a pagar ya, y la espera empieza de nuevo para que no caduque allí.
  Future<void> empezar(DatosVistos vistos, {bool alSalir = false}) async {
    final r = ref;
    await r
        .read(pagoGuardadoProvider.notifier)
        .paso(PasoPago.esperarSms, vistos);
    if (r.mounted && !_ocupado) await _esperar(r, deNuevo: alSalir);
  }

  /// Va a pedir sus últimas operaciones: su SMS se espera igual que el del pago, también si el servidor ya tiene el aviso.
  Future<void> empezarABuscar() async {
    final r = ref;
    await r
        .read(pagoGuardadoProvider.notifier)
        .pasoDeEste(PasoPago.esperarSms);
    if (r.mounted && !_ocupado) await _esperar(r, deNuevo: true);
  }

  /// Al abrir la pantalla del pago se vuelve a esperar aunque hiciera mucho.
  Future<void> alAbrir() => _mirar(renovar: true);

  Future<void> _mirar({bool renovar = false}) async {
    final r = ref;
    // Tocó «No permitir»: hasta que él lo diga no se le pregunta por otro.
    if (state.fase == FaseSms.noPermitio && !renovar) return;
    await r.read(pagoGuardadoProvider.notifier).listo;
    if (!r.mounted || _usuario == null || _sinHueco) return;
    final lector = r.read(lectorSmsProvider);
    final e = await lector.estado();
    if (!r.mounted || _sinHueco) return;
    final f = _ficha;
    if (e.clave != null && (f == null || e.clave != _clave(f))) {
      // De otra cuenta o de un pago ya terminado: no se usa.
      await lector.dejar();
      if (!r.mounted || _sinHueco || !renovar) return;
    } else if (e.llego && f != null) {
      // Sin pago que lo espere, preguntar no lo quita y volvería a mirar sin parar.
      return await _preguntar(r);
    }
    if (f != null && (renovar || e.viva)) await _esperar(r);
  }

  bool get _sinHueco => _ocupado || state.fase.leido;

  Future<void> _esperar(Ref r, {NotaSms? nota, bool deNuevo = false}) async {
    final f = _ficha;
    if (f == null) return;
    final inicio = await r
        .read(lectorSmsProvider)
        .esperar(_clave(f), deNuevo: deNuevo);
    if (!r.mounted) return;
    switch (inicio) {
      case InicioEspera.llego:
        if (!_sinHueco) await _preguntar(r);
      case InicioEspera.esperando:
        // Lo que se está explicando no se quita: se espera por detrás.
        if (!state.fase.tapa) {
          state = EsperaSms(
            fase: FaseSms.esperando,
            nota: nota ?? (state.nota == NotaSms.noPuede ? null : state.nota),
          );
        }
      case InicioEspera.noPuede:
        if (!state.fase.tapa) state = const EsperaSms(nota: NotaSms.noPuede);
    }
  }

  static bool get _delante {
    final ciclo = WidgetsBinding.instance.lifecycleState;
    return ciclo == null || ciclo == AppLifecycleState.resumed;
  }

  Future<void> _preguntar(Ref r) async {
    // Con la app detrás, Android no deja: se pregunta al volver.
    if (!_delante) return;
    _ocupado = true;
    try {
      final f = _ficha;
      if (f == null) return;
      state = const EsperaSms(fase: FaseSms.preguntando);
      final respuesta = await r.read(lectorSmsProvider).preguntar();
      // Cambió de cuenta con la pregunta delante: ese mensaje no se usa.
      if (!r.mounted) return;
      switch (respuesta.como) {
        case RespuestaSms.no:
          state = const EsperaSms(fase: FaseSms.noPermitio);
        case RespuestaSms.tarde:
          state = const EsperaSms(fase: FaseSms.tarde);
        case RespuestaSms.permitido:
          await _leido(r, f.id, respuesta.texto);
      }
    } finally {
      if (r.mounted) {
        _ocupado = false;
        // Pudo llegar otro mientras se leía este.
        unawaited(_mirar());
      }
    }
  }

  Future<void> _leido(Ref r, String id, String texto) async {
    final f = _ficha;
    // Mientras se preguntaba, ese pago se cerró o empezó otro.
    if (f == null || f.id != id) {
      state = const EsperaSms();
      return;
    }
    if (leerLista(texto) case final lista?) return await _deLaLista(r, f, lista);
    final sms = leerSms(texto);
    switch (sms.tipo) {
      case TipoSms.otro:
        state = const EsperaSms(fase: FaseSms.esperando, nota: NotaSms.otro);
        await _esperar(r, nota: NotaSms.otro);
      case TipoSms.fallo:
        state = EsperaSms(fase: FaseSms.fallo, sms: sms);
        await _esperar(r);
      case TipoSms.sinEntender:
        state = const EsperaSms(fase: FaseSms.sinEntender);
        await _esperar(r);
      case TipoSms.pago:
        final guardado = r.read(pagoGuardadoProvider);
        if (guardado.fichas.any((o) => o.numeroServidor == sms.numero)) {
          state = const EsperaSms(
            fase: FaseSms.esperando,
            nota: NotaSms.repetido,
          );
          return await _esperar(r, nota: NotaSms.repetido);
        }
        final mal = descuadre(sms, f.datos);
        // Si cuadra se apunta ya, por si se apaga. Si no, cuando la persona diga que es el suyo.
        if (mal == null) await _apuntar(r, f, sms.numero);
        if (!r.mounted) return;
        state = EsperaSms(
          fase: cuadra(sms, f.datos, desde: f.pasoEn)
              ? FaseSms.cuadra
              : FaseSms.revisar,
          sms: sms,
          descuadre: mal,
        );
    }
  }

  Future<void> _deLaLista(Ref r, FichaPago f, List<SmsPago> lista) async {
    final usados = {
      for (final o in r.read(pagoGuardadoProvider).fichas) ?o.numeroServidor,
    };
    final suyas = lasQueCuadran(lista, f.datos, usados: usados);
    switch (suyas) {
      case []:
        final otras = lasDeEseDia(lista, f.pasoEn, usados: usados);
        if (otras.isNotEmpty) {
          state = EsperaSms(
            fase: FaseSms.elegir,
            opciones: otras,
            sinCuadrar: true,
            origen: 'lista',
          );
          return;
        }
        state = const EsperaSms(fase: FaseSms.noEsta);
        await _esperar(r);
      case [final una]:
        await _apuntar(r, f, una.numero, 'lista');
        if (!r.mounted) return;
        state = EsperaSms(fase: FaseSms.revisar, sms: una, origen: 'lista');
      case _:
        state = EsperaSms(
          fase: FaseSms.elegir,
          opciones: suyas,
          origen: 'lista',
        );
    }
  }

  /// Dice cuál de las [EsperaSms.opciones] es la suya. null: ninguna.
  Future<void> elegir(SmsPago? cual) async {
    final r = ref;
    final f = _ficha;
    if (state.fase != FaseSms.elegir) return;
    if (cual == null || f == null) {
      state = const EsperaSms(fase: FaseSms.noEsta);
      return await _esperar(r);
    }
    final mal = descuadre(cual, f.datos);
    state = EsperaSms(
      fase: FaseSms.revisar,
      sms: cual,
      descuadre: mal,
      origen: 'lista',
    );
    if (mal == null) await _apuntar(r, f, cual.numero, 'lista');
  }

  Future<void> _apuntar(
    Ref r,
    FichaPago f,
    String numero, [
    String origen = 'sms',
    Descuadre? descuadre,
  ]) async {
    _antes = (numero: f.numero, origen: f.origen);
    await r
        .read(pagoGuardadoProvider.notifier)
        .anotarNumero(numero, f.datos, origen: origen, descuadre: descuadre);
  }

  /// «Sí, es mi pago»: queda apuntado. Lo manda la pantalla, que después llama a [cerrar].
  Future<void> aceptar() async {
    final r = ref;
    final f = _ficha;
    final sms = state.sms;
    if (state.fase != FaseSms.revisar || f == null || sms == null) return;
    final mal = state.descuadre;
    if (f.numero != sms.numero || mal != null) {
      await _apuntar(r, f, sms.numero, state.origen, mal);
    }
  }

  /// «No es este»: se quita y se espera otro.
  Future<void> noEsEste() async {
    final r = ref;
    final f = _ficha;
    final antes = _antes;
    final sms = state.sms;
    state = const EsperaSms();
    _antes = null;
    if (f != null && antes != null && f.numero == sms?.numero) {
      await r
          .read(pagoGuardadoProvider.notifier)
          .anotarNumero(
            antes.numero,
            f.datos,
            origen: antes.origen ?? 'escrito',
          );
    }
    if (r.mounted) await _esperar(r);
  }

  /// «No era el de mi pago: seguir esperando», tras «No permitir».
  Future<void> seguirEsperando() async {
    final r = ref;
    if (state.fase != FaseSms.noPermitio) return;
    state = const EsperaSms();
    await _esperar(r, deNuevo: true);
  }

  /// Vuelve a los datos del pago. Si queda algo que esperar, se sigue esperando, salvo que no lo permitiera.
  void cerrar() {
    final noPermitio = state.fase == FaseSms.noPermitio;
    _antes = null;
    state = const EsperaSms();
    if (_ficha == null || noPermitio) {
      unawaited(ref.read(lectorSmsProvider).dejar());
    } else {
      unawaited(_mirar());
    }
  }

  /// Salió de la pantalla: lo ya leído y explicado no vuelve a salir. «¿Es este tu pago?», sí.
  void alSalir() {
    if (!(_actual?.mounted ?? false)) return;
    // Lo que cuadraba ya quedó escrito, aunque no haya terminado de mandarse.
    if (state.fase == FaseSms.cuadra || state.fase.tapa && !_sinHueco) {
      cerrar();
    }
  }

  /// El pago ya está en el servidor o dijo que no pagó: no hay nada que esperar.
  void _segunDiario() {
    if (state.fase != FaseSms.esperando || _ficha != null) return;
    state = const EsperaSms();
    unawaited(ref.read(lectorSmsProvider).dejar());
  }
}

final esperaSmsProvider = NotifierProvider<EsperaSmsControl, EsperaSms>(
  EsperaSmsControl.new,
);
