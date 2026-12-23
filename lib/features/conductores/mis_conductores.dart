import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/core/copia_local.dart';
import 'package:soliciviajemoto/core/red/aviso_red.dart';
import 'package:soliciviajemoto/core/red/espera_red.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/features/auth/auth_repositorio.dart';
import 'package:soliciviajemoto/features/conductores/conductores_repositorio.dart';
import 'package:soliciviajemoto/features/conductores/ultimo_viaje.dart';
import 'package:soliciviajemoto/features/pedidos/pedido.dart';
import 'package:soliciviajemoto/features/pedidos/pedidos_repositorio.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';

/// Por dónde va quitar a uno.
enum Quitando {
  /// Aún se puede deshacer: no se ha enviado nada.
  contando,
  enviando,
}

@immutable
class MisConductoresEstado {
  const new({
    this.lista,
    this.hora,
    this.cargando = false,
    this.fallo,
    this.quitando = const {},
    this.sinQuitar = const {},
  });

  /// null = aún no se sabe. Con los que se están quitando, que siguen hasta que lo sepa el servidor.
  final List<ConductorGuardado>? lista;

  /// Cuándo contestó el servidor por última vez.
  final DateTime? hora;
  final bool cargando;

  /// Por qué no se pudo consultar: [lista] es la del teléfono.
  final PedidoFallido? fallo;

  /// Los que se acaban de quitar, por su id.
  final Map<String, Quitando> quitando;

  /// Los que no se pudieron quitar, y por qué.
  final Map<String, PedidoFallido> sinQuitar;

  /// La lista sin los que se están quitando: para todo lo que no sea su propia pantalla.
  List<ConductorGuardado>? get visibles => quitando.isEmpty
      ? lista
      : [
          for (final c in lista ?? const <ConductorGuardado>[])
            if (!quitando.containsKey(c.id)) c,
        ];

  /// Si están disponibles o no solo vale recién consultado.
  bool reciente(DateTime ahora) =>
      fallo == null &&
      hora != null &&
      ahora.difference(hora!) < const Duration(minutes: 10);

  MisConductoresEstado con({
    List<ConductorGuardado>? lista,
    DateTime? hora,
    bool? cargando,
    PedidoFallido? Function()? fallo,
    Map<String, Quitando>? quitando,
    Map<String, PedidoFallido>? sinQuitar,
  }) => MisConductoresEstado(
    lista: lista ?? this.lista,
    hora: hora ?? this.hora,
    cargando: cargando ?? this.cargando,
    fallo: fallo == null ? this.fallo : fallo(),
    quitando: quitando ?? this.quitando,
    sinQuitar: sinQuitar ?? this.sinQuitar,
  );
}

/// La lista que hay en la copia del teléfono de [usuario]; null si no hay o es de otra versión de la app.
Future<(List<ConductorGuardado>, DateTime?)?> _deCopia(
  CopiaLocal copia,
  String usuario,
) async {
  final datos = await copia.leer(usuario, ParteCopia.conductores);
  if (datos == null) return null;
  try {
    final hora = datos['hora'] as int?;
    return (
      [
        for (final f in datos['lista'] as List)
          ConductorGuardado.desde(f as Map<String, dynamic>),
      ],
      hora == null ? null : DateTime.fromMillisecondsSinceEpoch(hora),
    );
  } on Object {
    return null;
  }
}

/// Los guardados en el teléfono cuando ni el perfil se pudo cargar: para llamarles igual.
final conductoresDelTelefonoProvider =
    FutureProvider.autoDispose<List<ConductorGuardado>>((ref) async {
      final id = ref.watch(usuarioProvider.select((u) => u.value?.id));
      if (id == null) return const [];
      final leido = await _deCopia(ref.read(copiaLocalProvider), id);
      return [
        for (final c in leido?.$1 ?? const <ConductorGuardado>[])
          if (c.telefono != null) c,
      ];
    }, retry: (_, _) => null);

/// «Mis conductores» del cliente. Se consulta al abrir la pestaña y, si falló por la red, cuando vuelve con la pestaña
/// delante; nunca en bucle. Sin red vale la copia del teléfono, con sus números. Lo que el servidor ya no devuelve se borra
/// también de la copia.
///
/// Quitar a uno espera [paraDeshacer] sin enviar nada. Si la app se cierra antes, sigue guardado: es lo que se puede arreglar.
class MisConductoresControl extends Notifier<MisConductoresEstado> {
  /// Ir y venir entre pestañas no vuelve a preguntar.
  static const _recien = Duration(minutes: 1);

  /// Lo que se puede deshacer al quitar a uno, y con el lector de pantalla, que tarda más en llegar al botón.
  static const paraDeshacer = Duration(seconds: 6);
  static const paraDeshacerLector = Duration(seconds: 20);

  /// Los que esperan para quitarse: cuánto, y su reloj (null con la app escondida).
  final _cuentas = <String, (Duration, Timer?)>{};

  /// Cambios hechos aquí: una respuesta pedida antes de uno ya no vale.
  int _cambios = 0;
  bool _pidiendo = false;
  DateTime? _consultado;

  /// La pestaña está delante.
  bool _mirando = false;

  /// Un cambio falló por la red: la lista está bien, pero hay que saber cuándo vuelve.
  bool _cambioSinRed = false;
  late EsperaRed _espera;
  Future<void> _copiaLeida = Future.value();

  @override
  MisConductoresEstado build() {
    _pidiendo = false;
    _consultado = null;
    _cambioSinRed = false;
    final r = ref;
    final espera = _espera = EsperaRed(
      vuelve: () => r.read(avisoRedProvider).vuelve,
      ahora: r.read(relojProvider),
      intentar: () => unawaited(actualizar()),
    );
    r.onDispose(() {
      espera.dejar();
      for (final (_, reloj) in _cuentas.values) {
        reloj?.cancel();
      }
      _cuentas.clear();
    });
    final id = ref.watch(usuarioConPerfilProvider);
    _copiaLeida = id == null ? Future.value() : _leerCopia(ref, id);
    return const MisConductoresEstado();
  }

  Future<void> _leerCopia(Ref r, String usuario) async {
    final leido = await _deCopia(r.read(copiaLocalProvider), usuario);
    if (leido == null || !r.mounted) return;
    state = state.con(lista: leido.$1, hora: leido.$2);
  }

  void _poner(String usuario, List<ConductorGuardado> lista) {
    state = state.con(lista: lista);
    unawaited(
      ref.read(copiaLocalProvider).guardar(usuario, ParteCopia.conductores, {
        'hora': state.hora?.millisecondsSinceEpoch,
        'lista': [for (final c in lista) c.aMapa()],
      }),
    );
  }

  /// Si la pestaña está a la vista. Solo entonces se espera a que vuelva la red.
  void mirar({required bool si}) {
    _mirando = si;
    if (!si) {
      _espera.dejar();
    } else if (_cambioSinRed || state.fallo?.motivo == MotivoFallo.sinRed) {
      _espera.falto();
    }
  }

  void _fallo(PedidoFallido e) {
    if (e.motivo != MotivoFallo.sinRed) {
      _espera.dejar();
    } else if (_mirando) {
      _espera.falto();
    }
  }

  /// Se abrió la pestaña o la app volvió con ella delante.
  Future<void> abrir() async {
    final antes = _consultado;
    final ahora = ref.read(relojProvider)();
    if (state.fallo == null &&
        !_cambioSinRed &&
        antes != null &&
        ahora.difference(antes) < _recien) {
      return;
    }
    await actualizar();
  }

  Future<void> actualizar() async {
    final r = ref;
    final usuario = r.read(usuarioConPerfilProvider);
    if (usuario == null || _pidiendo) return;
    _pidiendo = true;
    await _copiaLeida;
    if (!r.mounted) return;
    state = state.con(cargando: true, fallo: () => null);
    try {
      List<ConductorGuardado> nueva;
      int antes;
      do {
        antes = _cambios;
        nueva = await r.read(conductoresRepositorioProvider).misConductores();
        if (!r.mounted) return;
      } while (antes != _cambios);
      final ahora = r.read(relojProvider)();
      _consultado = ahora;
      _cambioSinRed = false;
      _espera.dejar();
      state = state.con(
        hora: ahora,
        cargando: false,
        // Ya hay red: se puede volver a probar.
        sinQuitar: {
          for (final MapEntry(:key, :value) in state.sinQuitar.entries)
            if (value.motivo != MotivoFallo.sinRed) key: value,
        },
      );
      _poner(usuario, nueva);
    } on PedidoFallido catch (e) {
      if (!r.mounted) return;
      state = state.con(cargando: false, fallo: () => e);
      _fallo(e);
    }
    _pidiendo = false;
  }

  /// Guarda al del viaje terminado [solicitud]. Lanza [PedidoFallido].
  Future<void> guardar(String solicitud, Viaje? viaje) async {
    final r = ref;
    final usuario = r.read(usuarioConPerfilProvider);
    if (usuario == null) return;
    final id = await r.read(conductoresRepositorioProvider).guardar(solicitud);
    await _copiaLeida;
    if (!r.mounted) return;
    _cambios++;
    // Al abrir la pestaña se piden sus datos de ahora.
    _consultado = null;
    r.read(ultimoViajeProvider.notifier).olvidar(solicitud);
    // Lo acababa de quitar y se arrepintió por este camino.
    deshacer(id);
    if (viaje == null) return;
    // Ya se sabe todo del viaje: queda en el teléfono sin otra consulta.
    _poner(usuario, [
      ConductorGuardado(
        id: id,
        nombre: viaje.nombre,
        tipo: viaje.tipo,
        marca: viaje.marca,
        color: viaje.color,
        telefono: viaje.telefono,
      ),
      for (final c in state.lista ?? const <ConductorGuardado>[])
        if (c.id != id) c,
    ]);
  }

  /// Lo quita de la vista y, si en [plazo] no se deshace, del servidor. Si falla, vuelve a la lista con el motivo.
  void quitar(ConductorGuardado conductor, {Duration plazo = paraDeshacer}) {
    final id = conductor.id;
    if (state.quitando.containsKey(id)) return;
    _contar(id, plazo);
    state = state.con(
      quitando: {...state.quitando, id: Quitando.contando},
      sinQuitar: {...state.sinQuitar}..remove(id),
    );
  }

  void _contar(String id, Duration plazo) =>
      _cuentas[id] = (plazo, Timer(plazo, () => unawaited(_enviarQuitar(id))));

  /// Solo mientras no se haya enviado.
  void deshacer(String id) {
    final cuenta = _cuentas.remove(id);
    if (cuenta == null) return;
    cuenta.$2?.cancel();
    state = state.con(quitando: {...state.quitando}..remove(id));
  }

  /// Con la app escondida nadie puede deshacer: la cuenta se para y, al volver, empieza otra vez.
  void esconder() {
    for (final MapEntry(key: id, value: (plazo, reloj))
        in _cuentas.entries.toList()) {
      reloj?.cancel();
      _cuentas[id] = (plazo, null);
    }
  }

  void volver() {
    for (final MapEntry(key: id, value: (plazo, reloj))
        in _cuentas.entries.toList()) {
      if (reloj == null) _contar(id, plazo);
    }
  }

  Future<void> _enviarQuitar(String id) async {
    final r = ref;
    _cuentas.remove(id);
    final usuario = r.read(usuarioConPerfilProvider);
    if (usuario == null) return;
    state = state.con(quitando: {...state.quitando, id: Quitando.enviando});
    try {
      await r.read(conductoresRepositorioProvider).quitar(id);
    } on PedidoFallido catch (e) {
      if (!r.mounted) return;
      state = state.con(
        quitando: {...state.quitando}..remove(id),
        sinQuitar: {...state.sinQuitar, id: e},
      );
      if (e.motivo == MotivoFallo.sinRed) {
        _cambioSinRed = true;
        _fallo(e);
      }
      return;
    }
    if (!r.mounted) return;
    _cambios++;
    state = state.con(quitando: {...state.quitando}..remove(id));
    _poner(usuario, [
      for (final c in state.lista ?? const <ConductorGuardado>[])
        if (c.id != id) c,
    ]);
    // Si estaba sin red, ya la hay.
    if (_cambioSinRed || state.fallo != null) unawaited(actualizar());
  }
}

final misConductoresProvider =
    NotifierProvider<MisConductoresControl, MisConductoresEstado>(
      MisConductoresControl.new,
    );
