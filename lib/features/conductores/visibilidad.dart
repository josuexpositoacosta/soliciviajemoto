import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/core/copia_local.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/features/conductores/conductores_repositorio.dart';
import 'package:soliciviajemoto/features/pedidos/pedidos_repositorio.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';

@immutable
class VisibilidadEstado {
  const new({
    this.permisos,
    this.cargando = false,
    this.encendiendo,
    this.fallo,
    this.porApagar = const {},
    this.sinEnviar = false,
  });

  /// null = aún no se sabe.
  final Permisos? permisos;
  final bool cargando;

  /// El que se está encendiendo ahora mismo.
  final Permiso? encendiendo;

  /// Por qué no se pudo consultar: [permisos] es lo último que se supo.
  final PedidoFallido? fallo;

  /// Apagados aquí, sin que el servidor lo haya confirmado.
  final Set<Permiso> porApagar;

  /// Ya se intentó y no llegó: se repite solo.
  final bool sinEnviar;

  bool pendiente(Permiso p) => sinEnviar && porApagar.contains(p);

  VisibilidadEstado con({
    Permisos? permisos,
    bool? cargando,
    Permiso? Function()? encendiendo,
    PedidoFallido? Function()? fallo,
    Set<Permiso>? porApagar,
    bool? sinEnviar,
  }) => VisibilidadEstado(
    permisos: permisos ?? this.permisos,
    cargando: cargando ?? this.cargando,
    encendiendo: encendiendo == null ? this.encendiendo : encendiendo(),
    fallo: fallo == null ? this.fallo : fallo(),
    porApagar: porApagar ?? this.porApagar,
    sinEnviar: sinEnviar ?? this.sinEnviar,
  );
}

/// La ficha pública, lo que enseña y «Que me guarden mis clientes» del conductor. Se consulta al abrir su perfil.
///
/// La pantalla nunca enseña apagado algo que siga encendido sin arreglarlo: apagar vale al momento y, sin red, se repite
/// hasta que llegue, aunque se cierre la app. Si al encender se pierde la respuesta, también se manda apagar.
class VisibilidadControl extends Notifier<VisibilidadEstado> {
  static const _recien = Duration(minutes: 1);

  /// Cambios hechos aquí: una lectura empezada antes de uno ya no vale.
  int _cambios = 0;
  DateTime? _consultado;
  Timer? _espera;
  Future<void> _copiaLeida = Future.value();

  /// Los cambios van al servidor de uno en uno: apagar y encender seguidos no pueden llegar al revés.
  Future<void> _fila = Future.value();

  @override
  VisibilidadEstado build() {
    _consultado = null;
    _copiaLeida = Future.value();
    ref.onDispose(() => _espera?.cancel());
    final id = ref.watch(usuarioConPerfilProvider);
    final rol = ref.watch(perfilProvider.select((p) => p.value?.rol));
    if (id == null || rol == null) return const VisibilidadEstado();
    if (rol == Rol.conductor) {
      _copiaLeida = _leerCopia(ref, id);
    } else {
      // El servidor apaga la ficha al pasar a cliente.
      unawaited(ref.read(copiaLocalProvider).quitar(ParteCopia.visibilidad));
    }
    return const VisibilidadEstado();
  }

  Future<void> _leerCopia(Ref r, String usuario) async {
    final copia = r.read(copiaLocalProvider);
    final datos = await copia.leer(usuario, ParteCopia.visibilidad);
    final porApagar = {
      for (final p in Permiso.values)
        if (await copia.marcado(usuario, p.porApagar)) p,
    };
    if (!r.mounted) return;
    Permisos? permisos;
    try {
      permisos = datos == null ? null : Permisos.desde(datos);
    } on Object {
      // Guardados por otra versión de la app.
    }
    state = state.con(
      permisos: _sin(permisos, porApagar),
      porApagar: porApagar,
    );
    if (porApagar.isNotEmpty) unawaited(_apagarPendientes(r, usuario, 0));
  }

  static Permisos? _sin(Permisos? permisos, Set<Permiso> apagados) =>
      apagados.fold(permisos, (todos, p) => todos?.con(p, si: false));

  Future<void> _enFila(Future<void> Function() cambio) {
    final turno = _fila.then((_) => cambio());
    _fila = turno.then((_) {}, onError: (_) {});
    return turno;
  }

  void _guardarCopia(String usuario) {
    if (state.permisos case final permisos?) {
      unawaited(
        ref
            .read(copiaLocalProvider)
            .guardar(usuario, ParteCopia.visibilidad, permisos.aMapa()),
      );
    }
  }

  /// Le dice al servidor lo que quedó por apagar; si no llega, lo repite más tarde. Nunca falla.
  Future<void> _apagarPendientes(Ref r, String usuario, int intento) {
    final repo = r.read(conductoresRepositorioProvider);
    final copia = r.read(copiaLocalProvider);
    _espera?.cancel();
    return _enFila(() async {
      if (!r.mounted) return;
      try {
        for (final p in state.porApagar) {
          await repo.permitir(p, si: false);
          await copia.desmarcar(p.porApagar);
          if (!r.mounted) return;
          state = state.con(porApagar: {...state.porApagar}..remove(p));
        }
        state = state.con(sinEnviar: false);
      } on PedidoFallido {
        if (!r.mounted) return;
        state = state.con(sinEnviar: true);
        _repetir(r, usuario, intento);
      }
    });
  }

  void _repetir(Ref r, String usuario, int intento) {
    const esperas = PerfilControl.reintentos;
    _espera?.cancel();
    _espera = Timer(
      esperas[min(intento, esperas.length - 1)],
      () => _apagarPendientes(r, usuario, intento + 1),
    );
  }

  /// La app vuelve a estar delante: si quedó algo por apagar, ahora.
  void alVolver() {
    final usuario = ref.read(usuarioConPerfilProvider);
    if (usuario == null || !state.sinEnviar) return;
    unawaited(_apagarPendientes(ref, usuario, 0));
  }

  /// Se abrió el perfil.
  Future<void> abrir() async {
    final antes = _consultado;
    final ahora = ref.read(relojProvider)();
    if (state.fallo == null &&
        antes != null &&
        ahora.difference(antes) < _recien) {
      return;
    }
    await actualizar();
  }

  Future<void> actualizar() async {
    final r = ref;
    final usuario = r.read(usuarioConPerfilProvider);
    if (usuario == null || state.cargando) return;
    await _copiaLeida;
    if (!r.mounted || state.cargando) return;
    state = state.con(cargando: true, fallo: () => null);
    final antes = _cambios;
    try {
      final leidos = await r.read(conductoresRepositorioProvider).permisos();
      if (!r.mounted) return;
      if (antes == _cambios) {
        _consultado = r.read(relojProvider)();
        state = state.con(permisos: _sin(leidos, state.porApagar));
        _guardarCopia(usuario);
      }
      state = state.con(cargando: false);
      if (state.sinEnviar) unawaited(_apagarPendientes(r, usuario, 0));
    } on PedidoFallido catch (e) {
      if (!r.mounted) return;
      state = state.con(cargando: false, fallo: () => e);
    }
  }

  /// Pone o, con null, quita la tarifa orientativa. Lanza [PedidoFallido]; repetirlo no hace daño.
  Future<void> ponerTarifa(Tarifa? tarifa) async {
    final r = ref;
    final usuario = r.read(usuarioConPerfilProvider);
    if (usuario == null) return;
    _cambios++;
    await r.read(conductoresRepositorioProvider).ponerTarifa(tarifa);
    if (!r.mounted) return;
    _cambios++;
    state = state.con(permisos: state.permisos?.conTarifa(tarifa));
    _guardarCopia(usuario);
  }

  /// Al momento, también sin red. Nunca falla.
  Future<void> apagar(Permiso p) async {
    final r = ref;
    final usuario = r.read(usuarioConPerfilProvider);
    if (usuario == null) return;
    _cambios++;
    state = state.con(
      permisos: state.permisos?.con(p, si: false),
      porApagar: {...state.porApagar, p},
    );
    _guardarCopia(usuario);
    await r.read(copiaLocalProvider).marcar(usuario, p.porApagar, puesta: true);
    if (r.mounted) await _apagarPendientes(r, usuario, 0);
  }

  /// Lanza [PedidoFallido]; entonces sigue apagado.
  Future<void> encender(Permiso p) async {
    final r = ref;
    final usuario = r.read(usuarioConPerfilProvider);
    if (usuario == null || state.encendiendo != null) return;
    final repo = r.read(conductoresRepositorioProvider);
    final copia = r.read(copiaLocalProvider);
    _cambios++;
    state = state.con(encendiendo: () => p);
    try {
      await _enFila(() async {
        // Antes de pedirlo: si la app se cierra o se pierde la respuesta, acaba apagado, que es lo que se vio.
        await copia.marcar(usuario, p.porApagar, puesta: true);
        await repo.permitir(p, si: true, viendo: state.permisos);
        await copia.desmarcar(p.porApagar);
        if (!r.mounted) return;
        // Aquí y no después: el siguiente de la fila ya tiene que verlo encendido.
        _cambios++;
        state = state.con(
          permisos: state.permisos?.con(p, si: true),
          porApagar: {...state.porApagar}..remove(p),
          encendiendo: () => null,
        );
        _guardarCopia(usuario);
      });
    } on PedidoFallido catch (e) {
      if (!e.dudoso && !state.porApagar.contains(p)) {
        await copia.desmarcar(p.porApagar);
      }
      if (r.mounted) {
        state = state.con(encendiendo: () => null);
        if (e.dudoso) {
          state = state.con(
            porApagar: {...state.porApagar, p},
            sinEnviar: true,
          );
          _repetir(r, usuario, 0);
        }
      }
      rethrow;
    }
  }
}

final visibilidadProvider =
    NotifierProvider<VisibilidadControl, VisibilidadEstado>(
      VisibilidadControl.new,
    );
