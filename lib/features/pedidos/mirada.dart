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

  @override
  Mirada build() {
    _ultimas = const [];
    _pedida = false;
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
    final lista = todas ? ahora : vistas;
    final sigue = porId.containsKey(antes.elegida);
    return Mirada(
      lista: lista,
      nuevas: todas
          ? const []
          : [
              for (final s in ahora)
                if (!vistas.any((v) => v.id == s.id)) s,
            ],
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
