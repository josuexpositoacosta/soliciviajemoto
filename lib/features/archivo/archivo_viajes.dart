import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/core/copia_local.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/features/archivo/archivo_repositorio.dart';
import 'package:soliciviajemoto/features/pedidos/mi_dia.dart';
import 'package:soliciviajemoto/features/pedidos/pedidos_repositorio.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';

@immutable
class ArchivoEstado {
  const new({
    this.lista,
    this.mas = false,
    this.hora,
    this.cargando = false,
    this.cargandoMas = false,
    this.fallo,
    this.falloMas,
  });

  /// null = aún no se sabe.
  final List<ViajePasado>? lista;
  final bool mas;

  /// Cuándo contestó el servidor por última vez.
  final DateTime? hora;
  final bool cargando;
  final bool cargandoMas;

  /// Por qué no se pudo consultar: [lista] es la del teléfono.
  final PedidoFallido? fallo;

  /// Por qué no llegaron los más viejos.
  final PedidoFallido? falloMas;

  ArchivoEstado con({
    List<ViajePasado>? lista,
    bool? mas,
    DateTime? hora,
    bool? cargando,
    bool? cargandoMas,
    PedidoFallido? Function()? fallo,
    PedidoFallido? Function()? falloMas,
  }) => ArchivoEstado(
    lista: lista ?? this.lista,
    mas: mas ?? this.mas,
    hora: hora ?? this.hora,
    cargando: cargando ?? this.cargando,
    cargandoMas: cargandoMas ?? this.cargandoMas,
    fallo: fallo == null ? this.fallo : fallo(),
    falloMas: falloMas == null ? this.falloMas : falloMas(),
  );
}

/// Los viajes pasados; siendo conductor, solo los que hizo, para «Mi día». Se consulta al verlos, nunca en bucle; con
/// copia en el teléfono solo se baja lo nuevo.
class ArchivoControl extends Notifier<ArchivoEstado> {
  /// Ir y venir entre pestañas no vuelve a preguntar.
  static const _recien = Duration(minutes: 1);

  /// Lo que se guarda en el teléfono; más atrás se vuelve a pedir.
  static const enCopia = 40;

  /// El archivo llega hasta aquí.
  static const _plazo = Duration(days: 366);

  bool _pidiendo = false;
  bool _conductor = false;
  DateTime? _consultado;

  /// Lo apuntado en esta sesión: una consulta que salió antes no puede borrarlo.
  final _apuntados = <String, (double, String)>{};
  Future<void> _copiaLeida = Future.value();

  @override
  ArchivoEstado build() {
    _pidiendo = false;
    _consultado = null;
    _apuntados.clear();
    final id = ref.watch(usuarioConPerfilProvider);
    _conductor = ref.watch(
      perfilProvider.select((p) => p.value?.rol == Rol.conductor),
    );
    _copiaLeida = id == null ? Future.value() : _leerCopia(ref, id);
    return const ArchivoEstado();
  }

  List<ViajePasado> _vigentes(List<ViajePasado> lista) {
    final limite = ref.read(relojProvider)().subtract(_plazo);
    return [
      for (final v in lista)
        if (v.archivadoEn.isAfter(limite)) v,
    ];
  }

  Future<void> _leerCopia(Ref r, String usuario) async {
    final datos = await r
        .read(copiaLocalProvider)
        .leer(usuario, ParteCopia.archivo);
    if (datos == null || !r.mounted) return;
    // La de cliente no sirve de conductor, ni al revés.
    if ((datos['conductor'] ?? false) != _conductor) return;
    try {
      state = state.con(
        lista: _vigentes([
          for (final f in datos['lista'] as List)
            ViajePasado.deFila(f as Map<String, dynamic>),
        ]),
        mas: datos['mas'] as bool,
        hora: DateTime.fromMillisecondsSinceEpoch(datos['hora'] as int),
      );
    } on Object {
      // Guardada por otra versión de la app.
    }
  }

  List<ViajePasado> _conApuntados(List<ViajePasado> lista) => [
    for (final v in lista)
      if (_apuntados[v.id] case (final importe, final moneda))
        v.cobrado(importe, moneda)
      else
        v,
  ];

  /// Apunta lo cobrado en un viaje a acordar. Esa fila no se vuelve a bajar: se cambia la copia. Lanza [PedidoFallido].
  Future<void> apuntarCobrado(String id, double importe, String moneda) async {
    final r = ref;
    final usuario = r.read(usuarioConPerfilProvider);
    await r
        .read(pedidosRepositorioProvider)
        .apuntarCobrado(id, importe, moneda);
    if (!r.mounted || usuario == null) return;
    await _copiaLeida;
    if (!r.mounted) return;
    _apuntados[id] = (importe, moneda);
    if (state.lista case final lista?) {
      state = state.con(lista: _conApuntados(lista));
      if (state.hora != null) _guardar(usuario);
    }
    unawaited(r.read(miDiaProvider.notifier).actualizar());
  }

  void _guardar(String usuario) {
    final lista = state.lista!;
    unawaited(
      ref.read(copiaLocalProvider).guardar(usuario, ParteCopia.archivo, {
        'hora': state.hora!.millisecondsSinceEpoch,
        'mas': state.mas || lista.length > enCopia,
        'conductor': _conductor,
        'lista': [for (final v in lista.take(enCopia)) v.aMapa()],
      }),
    );
  }

  /// Se pusieron a la vista.
  Future<void> abrir() async {
    final antes = _consultado;
    if (state.fallo == null &&
        antes != null &&
        ref.read(relojProvider)().difference(antes) < _recien) {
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
      final antes = state.lista ?? const <ViajePasado>[];
      // Con lo que falta por apuntar a medio bajar, lo nuevo iría detrás de lo que no se ha visto: se empieza de cero.
      final desde = antes.isEmpty || (state.mas && antes.last.falta)
          ? null
          : antes
                .reduce((a, b) => b.archivadoEn.isAfter(a.archivadoEn) ? b : a)
                .archivado;
      final nueva = await r
          .read(archivoRepositorioProvider)
          .misViajes(desde: desde, conductor: _conductor);
      if (!r.mounted) return;
      final ahora = r.read(relojProvider)();
      _consultado = ahora;
      // Si lo nuevo no cupo, lo de antes dejaría un hueco en medio: se vuelve a pedir bajando.
      final solo = desde == null || nueva.mas;
      final ids = {for (final v in nueva.viajes) v.id};
      state = state.con(
        lista: _conApuntados(
          solo
              ? nueva.viajes
              : _vigentes(
                  [
                    ...nueva.viajes,
                    for (final v in antes)
                      if (!ids.contains(v.id)) v,
                    // Como los da el servidor: la última es la marca para pedir más.
                  ]..sort(ViajePasado.orden((v) => v.falta)),
                ),
        ),
        mas: solo ? nueva.mas : state.mas,
        hora: ahora,
        cargando: false,
        falloMas: () => null,
      );
      _guardar(usuario);
    } on PedidoFallido catch (e) {
      if (!r.mounted) return;
      state = state.con(cargando: false, fallo: () => e);
    }
    _pidiendo = false;
  }

  /// Los veinte anteriores.
  Future<void> verMas() async {
    final r = ref;
    final usuario = r.read(usuarioConPerfilProvider);
    final ultimo = state.lista?.lastOrNull;
    if (usuario == null || ultimo == null || _pidiendo) return;
    _pidiendo = true;
    state = state.con(cargandoMas: true, falloMas: () => null);
    try {
      final pagina = await r
          .read(archivoRepositorioProvider)
          .misViajes(tras: ultimo, conductor: _conductor);
      if (!r.mounted) return;
      final ids = {for (final v in pagina.viajes) v.id};
      state = state.con(
        // Uno apuntado entre medias vuelve a llegar, ya en su fecha: vale el de ahora.
        lista: _conApuntados([
          for (final v in state.lista!)
            if (!ids.contains(v.id)) v,
          ...pagina.viajes,
        ]),
        mas: pagina.mas,
        cargandoMas: false,
      );
      _guardar(usuario);
    } on PedidoFallido catch (e) {
      if (!r.mounted) return;
      state = state.con(cargandoMas: false, falloMas: () => e);
    }
    _pidiendo = false;
  }
}

final archivoProvider = NotifierProvider<ArchivoControl, ArchivoEstado>(
  ArchivoControl.new,
);

/// El contacto de un viaje, solo mientras se mira: no se guarda en el teléfono, para no saltarse lo que el conductor oculte.
final contactoViajeProvider = FutureProvider.autoDispose
    .family<Contacto?, String>(
      (ref, id) => ref.read(archivoRepositorioProvider).contacto(id),
      retry: (_, _) => null,
    );
