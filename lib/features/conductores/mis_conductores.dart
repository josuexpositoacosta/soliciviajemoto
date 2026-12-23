import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/core/copia_local.dart';
import 'package:soliciviajemoto/core/red/aviso_red.dart';
import 'package:soliciviajemoto/core/red/espera_red.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/features/conductores/conductores_repositorio.dart';
import 'package:soliciviajemoto/features/pedidos/pedido.dart';
import 'package:soliciviajemoto/features/pedidos/pedidos_repositorio.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';

@immutable
class MisConductoresEstado {
  const new({this.lista, this.hora, this.cargando = false, this.fallo});

  /// null = aún no se sabe.
  final List<ConductorGuardado>? lista;

  /// Cuándo contestó el servidor por última vez.
  final DateTime? hora;
  final bool cargando;

  /// Por qué no se pudo consultar: [lista] es la del teléfono.
  final PedidoFallido? fallo;

  /// Si están disponibles o no solo vale recién consultado.
  bool reciente(DateTime ahora) =>
      fallo == null &&
      hora != null &&
      ahora.difference(hora!) < const Duration(minutes: 10);
}

/// «Mis conductores» del cliente. Se consulta al abrir la pestaña y, si falló por la red, cuando vuelve con la pestaña
/// delante; nunca en bucle. Sin red vale la copia del teléfono, con sus números. Lo que el servidor ya no devuelve se borra
/// también de la copia.
class MisConductoresControl extends Notifier<MisConductoresEstado> {
  /// Ir y venir entre pestañas no vuelve a preguntar.
  static const _recien = Duration(minutes: 1);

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
    r.onDispose(espera.dejar);
    final id = ref.watch(usuarioConPerfilProvider);
    _copiaLeida = id == null ? Future.value() : _leerCopia(ref, id);
    return const MisConductoresEstado();
  }

  Future<void> _leerCopia(Ref r, String usuario) async {
    final copia = await r
        .read(copiaLocalProvider)
        .leer(usuario, ParteCopia.conductores);
    if (copia == null || !r.mounted) return;
    try {
      final hora = copia['hora'] as int?;
      state = MisConductoresEstado(
        lista: [
          for (final f in copia['lista'] as List)
            ConductorGuardado.desde(f as Map<String, dynamic>),
        ],
        hora: hora == null ? null : DateTime.fromMillisecondsSinceEpoch(hora),
        cargando: state.cargando,
      );
    } on Object {
      // Guardada por otra versión de la app.
    }
  }

  void _poner(
    String usuario,
    List<ConductorGuardado> lista, {
    required DateTime? hora,
    bool cargando = false,
    PedidoFallido? fallo,
  }) {
    state = MisConductoresEstado(
      lista: lista,
      hora: hora,
      cargando: cargando,
      fallo: fallo,
    );
    unawaited(
      ref.read(copiaLocalProvider).guardar(usuario, ParteCopia.conductores, {
        'hora': hora?.millisecondsSinceEpoch,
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
    state = MisConductoresEstado(
      lista: state.lista,
      hora: state.hora,
      cargando: true,
    );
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
      _poner(usuario, nueva, hora: ahora);
    } on PedidoFallido catch (e) {
      if (!r.mounted) return;
      state = MisConductoresEstado(
        lista: state.lista,
        hora: state.hora,
        fallo: e,
      );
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
    if (viaje == null) return;
    // Ya se sabe todo del viaje: queda en el teléfono sin otra consulta.
    _poner(
      usuario,
      [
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
      ],
      hora: state.hora,
      cargando: state.cargando,
      fallo: state.fallo,
    );
  }

  /// Lanza [PedidoFallido]; entonces sigue en la lista.
  Future<void> quitar(ConductorGuardado conductor) async {
    final r = ref;
    final usuario = r.read(usuarioConPerfilProvider);
    if (usuario == null) return;
    try {
      await r.read(conductoresRepositorioProvider).quitar(conductor.id);
    } on PedidoFallido catch (e) {
      if (r.mounted && e.motivo == MotivoFallo.sinRed) {
        _cambioSinRed = true;
        _fallo(e);
      }
      rethrow;
    }
    if (!r.mounted) return;
    _cambios++;
    _poner(
      usuario,
      [
        for (final c in state.lista ?? const <ConductorGuardado>[])
          if (c.id != conductor.id) c,
      ],
      hora: state.hora,
      cargando: state.cargando,
      fallo: state.fallo,
    );
    // Si estaba sin red, ya la hay.
    if (_cambioSinRed || state.fallo != null) unawaited(actualizar());
  }
}

final misConductoresProvider =
    NotifierProvider<MisConductoresControl, MisConductoresEstado>(
      MisConductoresControl.new,
    );
