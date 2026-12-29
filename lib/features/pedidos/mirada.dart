import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soliciviajemoto/features/pedidos/conductor_control.dart';
import 'package:soliciviajemoto/features/pedidos/pedido.dart';

/// Cuál de las solicitudes mira el conductor y cuáles acaban de llegar. Lo comparten el mapa y la lista.
@immutable
class Mirada {
  const new({
    this.lista = const [],
    this.nuevas = const [],
    this.elegida,
    this.perdida = false,
  });

  /// Las que ya ha podido ver. Un refresco no las cambia de sitio.
  final List<SolicitudCercana> lista;

  /// Las que llegaron después: esperan a que las pida.
  final List<SolicitudCercana> nuevas;
  final String? elegida;

  /// La que miraba ya no está y se enseña otra.
  final bool perdida;

  SolicitudCercana? get actual =>
      lista.where((s) => s.id == elegida).firstOrNull;

  int get indice => lista.indexWhere((s) => s.id == elegida);
}

class Miradas extends Notifier<Mirada> {
  /// Lo último que trajo el servidor, en su orden: primero la que le eligió y después las más próximas.
  List<SolicitudCercana> _ultimas = const [];

  /// La consulta la pidió él: lo que traiga no espera.
  bool _pedida = false;

  /// Se están pidiendo las siguientes: van detrás de las que ya mira.
  bool _siguientes = false;

  /// Cuántas antes del final se piden las siguientes al pasar de una en una.
  static const _cerca = 3;

  @override
  Mirada build() {
    _ultimas = const [];
    _pedida = false;
    _siguientes = false;
    ref.listen(
      conductorProvider.select((e) => e.solicitudes),
      (_, lista) => state = _con(state, lista ?? const []),
    );
    return _con(
      const Mirada(),
      ref.read(conductorProvider).solicitudes ?? const [],
    );
  }

  Mirada _con(Mirada antes, List<SolicitudCercana> ahora) {
    _ultimas = ahora;
    if (ahora.isEmpty) return const Mirada();
    final porId = {for (final s in ahora) s.id: s};
    final vistas = [for (final s in antes.lista) ?porId[s.id]];
    // Sin nada que mirar no hay a quién molestar.
    final todas = _pedida || vistas.isEmpty;
    final yaEstaban = {
      for (final s in vistas) s.id,
      if (_siguientes)
        for (final s in antes.nuevas) s.id,
    };
    final otras = [
      if (!todas)
        for (final s in ahora)
          if (!yaEstaban.contains(s.id)) s,
    ];
    final lista = todas
        ? ahora
        : _siguientes
        ? [...vistas, ...otras]
        : vistas;
    final sigue = porId.containsKey(antes.elegida);
    return Mirada(
      lista: lista,
      nuevas: _siguientes && !todas
          ? [for (final s in antes.nuevas) ?porId[s.id]]
          : otras,
      elegida: sigue
          ? antes.elegida
          : lista[antes.indice.clamp(0, lista.length - 1)].id,
      perdida: sigue
          ? antes.perdida
          : antes.elegida != null &&
                // Si ya es un viaje suyo, no se perdió.
                ref.read(conductorProvider).viaje(antes.elegida!) == null,
    );
  }

  /// Pasa a [id]. Si es de las que acaban de llegar, entran todas.
  void ver(String id) {
    final esNueva = state.nuevas.any((s) => s.id == id);
    state = Mirada(
      lista: esNueva ? _ultimas : state.lista,
      nuevas: esNueva ? const [] : state.nuevas,
      elegida: id,
    );
  }

  /// La primera de las que acaban de llegar.
  void verNuevas() {
    if (state.nuevas.firstOrNull case final s?) ver(s.id);
  }

  /// La siguiente (1) o la anterior (-1), dando la vuelta.
  void pasar(int cuanto) {
    final lista = state.lista;
    if (lista.isEmpty) return;
    ver(lista[(state.indice + cuanto) % lista.length].id);
    if (cuanto > 0 && state.indice >= lista.length - _cerca) {
      unawaited(pedirMas());
    }
  }

  /// Las que siguen a las que ya hay, sin mover lo que mira.
  Future<void> pedirMas() async {
    // Ya se están pidiendo: la marca es de la otra llamada.
    if (_siguientes) return;
    _siguientes = true;
    try {
      await ref.read(conductorProvider.notifier).masSolicitudes();
    } finally {
      _siguientes = false;
    }
  }

  /// «Actualizar». La que mira sigue siendo la misma.
  Future<void> actualizar() async {
    _pedida = true;
    try {
      await ref.read(conductorProvider.notifier).actualizar();
    } finally {
      _pedida = false;
    }
  }
}

final NotifierProvider<Miradas, Mirada> miradaProvider =
    NotifierProvider.autoDispose<Miradas, Mirada>(Miradas.new);

/// La última vista que eligió el conductor, guardada en el teléfono. Si no se puede leer o guardar, el mapa.
class MemoriaVista {
  const new();

  static const clave = 'solicitudes_en_lista';

  Future<bool> enLista() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getBool(clave) ?? false;
    } on Exception {
      return false;
    }
  }

  Future<void> guardar({required bool enLista}) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(clave, enLista);
    } on Exception {
      // Solo se pierde la preferencia.
    }
  }
}

final memoriaVistaProvider = Provider<MemoriaVista>(
  (ref) => const MemoriaVista(),
);
