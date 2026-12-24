/// Lo del pago que se recuerda en el teléfono: lo último visto (sin la tarjeta), si está en revisión y por dónde iba, para
/// no perderse al cambiar a Transfermóvil aunque Android cierre la app. Del SMS pegado aquí no llega nada: solo el número.
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/core/copia_local.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';

class PagoGuardado {
  const new({
    this.cargado = false,
    this.datos,
    this.revisionDesde,
    this.pagandoDesde,
    this.adelantado = false,
    this.hechos = const {},
    this.numero = '',
  });

  factory desde(Map<String, dynamic> f) {
    DateTime? hora(String campo) => f[campo] is int
        ? DateTime.fromMillisecondsSinceEpoch(f[campo] as int)
        : null;
    return PagoGuardado(
      cargado: true,
      datos: f['datos'] as Map<String, dynamic>?,
      revisionDesde: hora('revision'),
      pagandoDesde: hora('pagando'),
      adelantado: f['adelantado'] == true,
      hechos: {...(f['hechos'] as List? ?? const []).cast<String>()},
      numero: f['numero'] as String? ?? '',
    );
  }

  /// Lo que dura «en revisión»: lo mismo que lo da por bueno el servidor.
  static const revision = Duration(days: 3);

  /// Cuánto se ofrece seguir un pago a medias.
  static const aMediasDurante = Duration(hours: 24);

  final bool cargado;

  /// Lo último de `mi_pago`, sin `cobro`.
  final Map<String, dynamic>? datos;
  final DateTime? revisionDesde;
  final DateTime? pagandoDesde;
  final bool adelantado;

  /// Los pasos ya dados.
  final Set<String> hechos;

  /// El número escrito y aún sin enviar.
  final String numero;

  bool enRevision(DateTime ahora) =>
      revisionDesde != null && ahora.difference(revisionDesde!) < revision;

  bool aMedias(DateTime ahora) =>
      pagandoDesde != null && ahora.difference(pagandoDesde!) < aMediasDurante;

  Map<String, dynamic> aMapa() => {
    'datos': ?datos,
    'revision': ?revisionDesde?.millisecondsSinceEpoch,
    'pagando': ?pagandoDesde?.millisecondsSinceEpoch,
    'adelantado': adelantado,
    'hechos': [...hechos],
    'numero': numero,
  };
}

class PagoGuardadoControl extends Notifier<PagoGuardado> {
  late Future<void> _carga;

  /// Termina cuando ya se leyó lo guardado.
  Future<void> get listo => _carga;

  @override
  PagoGuardado build() {
    final id = ref.watch(usuarioConPerfilProvider);
    _carga = _leer(id);
    return const PagoGuardado();
  }

  Future<void> _leer(String? id) async {
    final r = ref;
    final copia = id == null
        ? null
        : await r.read(copiaLocalProvider).leer(id, ParteCopia.pago);
    await null;
    if (!r.mounted) return;
    try {
      state = PagoGuardado.desde(copia ?? const {});
    } on Object {
      // Guardado por otra versión de la app.
      state = const PagoGuardado(cargado: true);
    }
  }

  DateTime get _ahora => ref.read(relojProvider)();

  Future<void> _poner(PagoGuardado Function(PagoGuardado antes) cambio) async {
    await _carga;
    if (!ref.mounted) return;
    state = cambio(state);
    final id = ref.read(usuarioConPerfilProvider);
    if (id == null) return;
    await ref
        .read(copiaLocalProvider)
        .guardar(id, ParteCopia.pago, state.aMapa());
  }

  /// Lo que acaba de contestar el servidor, ya sin la tarjeta.
  Future<void> visto(Map<String, dynamic> datos, {required bool enRevision}) =>
      _poner(
        (a) => PagoGuardado(
          cargado: true,
          datos: datos,
          revisionDesde: enRevision
              ? (a.enRevision(_ahora) ? a.revisionDesde : _ahora)
              : null,
          pagandoDesde: a.pagandoDesde,
          adelantado: a.adelantado,
          hechos: a.hechos,
          numero: a.numero,
        ),
      );

  /// Dio un paso del pago, o escribió su número.
  Future<void> pagando({
    required bool adelantado,
    String? hecho,
    String? numero,
  }) => _poner(
    (a) => PagoGuardado(
      cargado: true,
      datos: a.datos,
      revisionDesde: a.revisionDesde,
      pagandoDesde: _ahora,
      adelantado: adelantado,
      hechos: {...a.hechos, ?hecho},
      numero: numero ?? a.numero,
    ),
  );

  /// Ya avisó o ya se confirmó: no hay nada a medias.
  Future<void> terminado({required bool enRevision}) => _poner(
    (a) => PagoGuardado(
      cargado: true,
      datos: a.datos,
      revisionDesde: enRevision ? _ahora : null,
    ),
  );
}

final pagoGuardadoProvider =
    NotifierProvider<PagoGuardadoControl, PagoGuardado>(
      PagoGuardadoControl.new,
    );
