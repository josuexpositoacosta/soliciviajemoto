/// Lo que se le pide al servidor de los negocios y lo último visto, que se enseña sin internet diciendo de cuándo es.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/core/copia_local.dart';
import 'package:soliciviajemoto/core/hora_cuba.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/features/funciones/funciones.dart';
import 'package:soliciviajemoto/features/negocios/foto_negocio.dart';
import 'package:soliciviajemoto/features/negocios/negocio.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';

/// Una función del servidor con sus parámetros. main.dart pone la de verdad.
typedef ServidorNegocios = Future<Object?> Function(
  String funcion,
  Map<String, dynamic> datos,
);

final servidorNegociosProvider = Provider<ServidorNegocios>(
  (ref) =>
      (_, _) async => null,
);

/// Lo que se busca. [punto] es el mismo en todas las páginas, aunque la persona se mueva.
typedef Busqueda = ({LatLng punto, int? categoria, String texto, bool lejos});

/// Lo que llegó de una búsqueda o de una ficha, sin tocar: así se guarda.
typedef Pagina = ({List<dynamic> filas, Object? tras});

class NegociosRepositorio {
  new(this._servidor);

  final ServidorNegocios _servidor;

  Future<Object?> listas(String? tiene) =>
      _servidor('negocio_listas', {'p_tiene': tiene});

  Future<Pagina> cerca(Busqueda b, {Object? tras}) async {
    final r = await _servidor('negocios_cerca', {
      'p_lat': b.punto.latitude,
      'p_lon': b.punto.longitude,
      'p_categoria': ?b.categoria,
      // Con una letra sola el servidor no busca.
      if (b.texto.runes.length >= 2) 'p_texto': b.texto,
      if (b.lejos) 'p_lejos': true,
      'p_tras': ?tras,
    });
    if (r is Map && r['filas'] is List) {
      return (filas: r['filas'] as List, tras: r['tras']);
    }
    return (filas: const <dynamic>[], tras: null);
  }

  Future<Object?> ficha(String id) => _servidor('negocio', {'p_id': id});

  /// Una página del catálogo; la primera sin [seccion] ni [texto] trae además `secciones`.
  Future<Map<String, dynamic>> articulos(
    String id, {
    String? clase,
    String? seccion,
    String texto = '',
    Object? tras,
  }) async {
    final r = await _servidor('negocio_articulos', {
      'p_id': id,
      'p_clase': ?clase,
      'p_seccion': ?seccion,
      if (texto.runes.length >= 2) 'p_texto': texto,
      'p_tras': ?tras,
    });
    return r is Map<String, dynamic> ? r : const {};
  }

  Future<void> denunciar(Map<String, dynamic> datos) =>
      _servidor('denunciar_negocio', datos);

  static const _fotosAMano = 5;
  final _fotos = <String, Uint8List>{};

  /// La [foto] de un negocio, o de la caché: volver a verla no gasta datos.
  Future<Uint8List> foto(String id, String foto) async {
    if (_fotos.remove(foto) case final vista?) return _fotos[foto] = vista;
    final r = await _servidor(traerFoto, {'p_id': id, 'p_foto': foto});
    if (r is! String) throw const FormatException(traerFoto);
    final bytes = base64Decode(r);
    if (_fotos.length >= _fotosAMano) _fotos.remove(_fotos.keys.first);
    return _fotos[foto] = bytes;
  }

  // Lo del dueño. Repetir cualquiera de estas no cambia nada: el id lo pone el teléfono.

  Future<Object?> mios() => _servidor('mis_negocios', {});

  Future<Object?> guardar(String id, Map<String, dynamic> datos) =>
      _servidor('guardar_negocio', {'p_id': id, 'p_datos': datos});

  Future<Object?> guardarArticulos(
    String id,
    List<Map<String, dynamic>> lote,
  ) => _servidor('guardar_articulos', {'p_id': id, 'p_lote': lote});

  Future<Object?> enviar(String id) =>
      _servidor('enviar_negocio', {'p_id': id});

  /// Sin [hasta], hasta que lo abra.
  Future<Object?> pausar(String id, DateTime? hasta) => _servidor(
    'pausar_negocio',
    {'p_id': id, 'p_hasta': hasta == null ? null : _dia(hasta)},
  );

  Future<Object?> abrir(String id) => _servidor('abrir_negocio', {'p_id': id});

  Future<Object?> renovar(String id) =>
      _servidor('renovar_negocio', {'p_id': id});

  Future<Object?> confirmarPrecios(String id) =>
      _servidor('confirmar_precios', {'p_id': id});

  Future<Object?> ponerOferta(
    String id, {
    required String oferta,
    required String texto,
    required DateTime hasta,
  }) => _servidor('poner_oferta_negocio', {
    'p_id': id,
    'p_oferta': oferta,
    'p_texto': texto,
    'p_hasta': _dia(hasta),
  });

  Future<Object?> quitarOferta(String id, String oferta) =>
      _servidor('quitar_oferta_negocio', {'p_id': id, 'p_oferta': oferta});

  Future<void> borrar(String id) => _servidor('borrar_negocio', {'p_id': id});

  static String _dia(DateTime d) =>
      enCuba(d).fecha.toIso8601String().substring(0, 10);
}

final negociosRepositorioProvider = Provider<NegociosRepositorio>(
  (ref) => NegociosRepositorio(ref.watch(servidorNegociosProvider)),
);

typedef BusquedaGuardada = ({
  Busqueda busqueda,
  List<dynamic> filas,
  Object? tras,
  DateTime en,
});

/// La última búsqueda y las fichas y catálogos abiertos en los últimos 7 días, de la cuenta con sesión.
class NegociosGuardados {
  new(this._usuario, this._copia, this._ahora);

  final String? Function() _usuario;
  final CopiaLocal _copia;
  final DateTime Function() _ahora;

  static const duran = Duration(days: 7);
  static const fichas = 20;

  Future<BusquedaGuardada?> busqueda() async {
    final usuario = _usuario();
    if (usuario == null) return null;
    final d = await _copia.leer(usuario, ParteCopia.negocios);
    if (d == null) return null;
    if (d case {
      'en': final int en,
      'lat': final num lat,
      'lon': final num lon,
      'filas': final List<dynamic> filas,
    }) {
      return (
        busqueda: (
          punto: LatLng(lat.toDouble(), lon.toDouble()),
          categoria: d['categoria'] as int?,
          texto: d['texto'] as String? ?? '',
          lejos: d['lejos'] == true,
        ),
        filas: filas,
        tras: d['tras'],
        en: DateTime.fromMillisecondsSinceEpoch(en),
      );
    }
    return null;
  }

  Future<void> guardarBusqueda(Busqueda b, Pagina p) async {
    final usuario = _usuario();
    if (usuario == null) return;
    await _copia.guardar(usuario, ParteCopia.negocios, {
      'en': _ahora().millisecondsSinceEpoch,
      'lat': b.punto.latitude,
      'lon': b.punto.longitude,
      'categoria': b.categoria,
      'texto': b.texto,
      'lejos': b.lejos,
      'filas': p.filas,
      'tras': p.tras,
    });
  }

  Future<Map<String, dynamic>> _fichas(String usuario, ParteCopia parte) async {
    final d = await _copia.leer(usuario, parte);
    final limite = _ahora().subtract(duran).millisecondsSinceEpoch;
    return {
      for (final MapEntry(:key, :value) in (d ?? const {}).entries)
        if (value case {'en': final int en} when en >= limite) key: value,
    };
  }

  /// [parte]: las fichas, o lo visto de los catálogos.
  Future<({Object? ficha, DateTime en})?> ficha(
    String id, {
    ParteCopia parte = ParteCopia.negociosFichas,
  }) async {
    final usuario = _usuario();
    if (usuario == null) return null;
    final f = (await _fichas(usuario, parte))[id] as Map<String, dynamic>?;
    return f == null
        ? null
        : (
            ficha: f['ficha'],
            en: DateTime.fromMillisecondsSinceEpoch(f['en'] as int),
          );
  }

  /// Con [ficha] null se olvida: ese negocio ya no está.
  Future<void> guardarFicha(
    String id,
    Object? ficha, {
    ParteCopia parte = ParteCopia.negociosFichas,
  }) async {
    final usuario = _usuario();
    if (usuario == null) return;
    final todas = await _fichas(usuario, parte)
      ..remove(id);
    if (ficha != null) {
      todas[id] = {'en': _ahora().millisecondsSinceEpoch, 'ficha': ficha};
    }
    // Las más viejas salen primero: la última abierta va al final.
    final claves = todas.keys.toList();
    claves.take(max(0, claves.length - fichas)).forEach(todas.remove);
    await _copia.guardar(usuario, parte, todas);
    // Tampoco sale en lo último buscado.
    if (ficha == null && parte == ParteCopia.negociosFichas) {
      final d = await _copia.leer(usuario, ParteCopia.negocios);
      if (d?['filas'] case final List<dynamic> filas) {
        await _copia.guardar(usuario, ParteCopia.negocios, {
          ...?d,
          'filas': [
            for (final f in filas)
              if (f is! Map || f['id'] != id) f,
          ],
        });
      }
    }
  }
}

final negociosGuardadosProvider = Provider<NegociosGuardados>(
  (ref) => NegociosGuardados(
    () => ref.read(usuarioConPerfilProvider),
    ref.watch(copiaLocalProvider),
    ref.watch(relojProvider),
  ),
);

/// Las categorías y los motivos: las guardadas y, al pedirlas, las que hayan cambiado.
class ListasNegociosControl extends Notifier<ListasNegocios> {
  bool _pedidas = false;

  @override
  ListasNegocios build() {
    ref.watch(usuarioConPerfilProvider);
    _pedidas = false;
    return const ListasNegocios();
  }

  /// Las guardadas, sin pedir nada.
  Future<void> recordar() async {
    final id = ref.read(usuarioConPerfilProvider);
    if (id == null || state.categorias.isNotEmpty) return;
    final r = ref;
    final guardadas = ListasNegocios.leer(
      await r.read(copiaLocalProvider).leer(id, ParteCopia.negociosListas),
    );
    if (r.mounted && guardadas != null) state = guardadas;
  }

  /// Una vez por arranque basta. Sin red vale lo que hay.
  Future<void> pedir() async {
    final id = ref.read(usuarioConPerfilProvider);
    if (id == null || _pedidas) return;
    _pedidas = true;
    final r = ref;
    final copia = r.read(copiaLocalProvider);
    await recordar();
    if (!r.mounted) return;
    try {
      final datos = await r
          .read(negociosRepositorioProvider)
          .listas(state.version);
      final nuevas = ListasNegocios.leer(datos);
      if (!r.mounted || nuevas == null) return;
      state = nuevas;
      await copia.guardar(
        id,
        ParteCopia.negociosListas,
        datos! as Map<String, dynamic>,
      );
    } on Exception catch (e) {
      if (!r.mounted) return;
      _pedidas = false;
      r.read(funcionesProvider.notifier).siSeApago(e);
    }
  }
}

final listasNegociosProvider =
    NotifierProvider<ListasNegociosControl, ListasNegocios>(
      ListasNegociosControl.new,
    );
