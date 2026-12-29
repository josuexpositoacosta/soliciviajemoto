/// Los cambios del dueño en lo que vende: se guardan en el teléfono y salen en grupo con `guardar_articulos`. Repetir un
/// envío no duplica nada: el id lo pone el teléfono.
library;

import 'dart:async';
import 'dart:convert';

import 'package:soliciviajemoto/core/copia_local.dart';
import 'package:soliciviajemoto/features/negocios/negocios_repositorio.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

/// Lo de un artículo sin mandar: `cambio` (lo que viaja), `visto` (cómo queda, para enseñarlo), `nuevo` (no está en el
/// servidor), `intentado` (pudo llegar), `tras` (antes de ese momento no sale: se puede deshacer) y `motivo` (el
/// servidor no lo quiso).
typedef Entrada = Map<String, dynamic>;

/// Algo cambió en la cola de [negocio]. [mandados] es lo que ya guardó el servidor y [resumen], lo que contestó.
typedef Envio = ({
  String negocio,
  List<Map<String, dynamic>> mandados,
  Object? resumen,
});

/// Cómo queda un artículo con su cambio puesto. Lo que se vacía va en null.
Map<String, dynamic> aplicarCambio(
  Map<String, dynamic>? fila,
  Map<String, dynamic> cambio,
) => {
  ...?fila,
  ...cambio,
  // Un precio puesto ahora ya no es viejo.
  if (cambio.containsKey('precio')) 'viejo': null,
}..removeWhere((k, v) => v == null || k == 'borrar');

class ColaArticulos {
  new(this._usuario, this._copia, this._ahora);

  final String? Function() _usuario;
  final CopiaLocal _copia;
  final DateTime Function() _ahora;

  /// Los que admite un envío.
  static const porLote = 100;

  /// Con estos contesta que no lo quiere; con lo demás se reintenta.
  static const _rechazos = {'23514', 'PT409', '22023', 'PT404'};

  final _oyentes = StreamController<Envio>.broadcast();
  Stream<Envio> get cambios => _oyentes.stream;

  Future<void>? _cola;
  Future<void>? _envio;

  Future<T> _enOrden<T>(Future<T> Function() hacer) {
    final r = (_cola ?? Future<void>.value()).then((_) => hacer());
    _cola = r.then<void>((_) {}, onError: (_) {});
    return r;
  }

  Future<Map<String, Map<String, Entrada>>> _leer(String usuario) async {
    final d = await _copia.leer(usuario, ParteCopia.articulosPorMandar);
    return {
      for (final MapEntry(:key, :value) in (d ?? const {}).entries)
        if (value is Map<String, dynamic>)
          key: {
            for (final e in value.entries)
              if (e.value case final Entrada entrada) e.key: entrada,
          },
    };
  }

  /// Cambia lo de un negocio y avisa.
  Future<void> _escribir(
    String usuario,
    String negocio,
    void Function(Map<String, Entrada> suyas) como, {
    List<Map<String, dynamic>> mandados = const [],
    Object? resumen,
  }) async {
    await _enOrden(() async {
      final todo = await _leer(usuario);
      final suyas = todo[negocio] ?? <String, Entrada>{};
      como(suyas);
      if (suyas.isEmpty) {
        todo.remove(negocio);
      } else {
        todo[negocio] = suyas;
      }
      await _copia.guardar(usuario, ParteCopia.articulosPorMandar, todo);
    });
    _oyentes.add((negocio: negocio, mandados: mandados, resumen: resumen));
  }

  Future<Map<String, Entrada>> leer(String negocio) async {
    final usuario = _usuario();
    if (usuario == null) return {};
    return (await _enOrden(() => _leer(usuario)))[negocio] ?? {};
  }

  /// Apunta un cambio sobre lo que ya hubiera sin mandar. [visto] es el artículo antes de él.
  Future<void> apuntar(
    String negocio,
    Map<String, dynamic> cambio, {
    Map<String, dynamic>? visto,
    bool nuevo = false,
    DateTime? tras,
  }) async {
    final usuario = _usuario();
    if (usuario == null) return;
    final id = cambio['id'] as String;
    final borrar = cambio['borrar'] == true;
    await _escribir(usuario, negocio, (suyas) {
      final antes = suyas[id];
      final esNuevo = antes?['nuevo'] as bool? ?? nuevo;
      // Nunca salió del teléfono: no hay nada que borrar allí.
      if (borrar && esNuevo && antes?['intentado'] != true) {
        suyas.remove(id);
        return;
      }
      final previo = antes?['cambio'] as Map<String, dynamic>?;
      suyas[id] = {
        'cambio': borrar || previo?['borrar'] == true
            ? cambio
            : {...?previo, ...cambio},
        'visto': aplicarCambio(
          antes?['visto'] as Map<String, dynamic>? ?? visto,
          cambio,
        ),
        'nuevo': esNuevo,
        'intentado': antes?['intentado'] == true,
        'tras': ?tras?.millisecondsSinceEpoch,
      };
    });
  }

  /// Deja la entrada como estaba ([entrada] null: sin nada). Para «Deshacer» y para descartar lo rechazado.
  Future<void> reponer(String negocio, String id, Entrada? entrada) async {
    final usuario = _usuario();
    if (usuario == null) return;
    await _escribir(usuario, negocio, (suyas) {
      if (entrada == null) {
        suyas.remove(id);
      } else {
        suyas[id] = entrada;
      }
    });
  }

  /// Ya no se puede deshacer: puede salir.
  Future<void> soltar(String negocio, String id) async {
    final usuario = _usuario();
    if (usuario == null) return;
    await _escribir(usuario, negocio, (suyas) => suyas[id]?.remove('tras'));
  }

  /// El negocio se borró: nada suyo sale ya.
  Future<void> olvidar(String negocio) async {
    final usuario = _usuario();
    if (usuario == null) return;
    await _escribir(usuario, negocio, (suyas) => suyas.clear());
  }

  /// Manda lo que haya. Lanza si no llega al servidor o falla él; lo que no quiere queda con su motivo.
  Future<void> enviar(ServidorNegocios servidor) =>
      _envio ??= _enviar(servidor).whenComplete(() => _envio = null);

  bool _toca(Entrada e) =>
      e['motivo'] == null &&
      (e['tras'] as int? ?? 0) <= _ahora().millisecondsSinceEpoch;

  Future<void> _enviar(ServidorNegocios servidor) async {
    final usuario = _usuario();
    if (usuario == null) return;
    while (_usuario() == usuario) {
      final todo = await _enOrden(() => _leer(usuario));
      final negocio = todo.keys
          .where((n) => todo[n]!.values.any(_toca))
          .firstOrNull;
      if (negocio == null) return;
      final lote = [
        for (final e in todo[negocio]!.values.where(_toca).take(porLote))
          e['cambio'] as Map<String, dynamic>,
      ];
      final ids = [for (final c in lote) c['id'] as String];
      await _escribir(usuario, negocio, (suyas) {
        for (final id in ids) {
          suyas[id]?['intentado'] = true;
        }
      });
      final Object? resumen;
      try {
        resumen = await servidor('guardar_articulos', {
          'p_id': negocio,
          'p_lote': lote,
        });
      } on PostgrestException catch (e) {
        if (!_rechazos.contains(e.code)) rethrow;
        await _escribir(usuario, negocio, (suyas) => _rechazar(suyas, ids, e));
        continue;
      }
      final enviado = {for (final c in lote) c['id']: jsonEncode(c)};
      await _escribir(
        usuario,
        negocio,
        (suyas) {
          for (final id in ids) {
            final e = suyas[id];
            if (e == null) continue;
            // Si lo volvió a cambiar mientras salía, sale otra vez.
            if (jsonEncode(e['cambio']) == enviado[id]) {
              suyas.remove(id);
            } else {
              e['nuevo'] = false;
            }
          }
        },
        mandados: lote,
        resumen: resumen,
      );
    }
  }

  /// El servidor no guarda nada del lote: se aparta el que estorba y el resto vuelve a salir.
  static void _rechazar(
    Map<String, Entrada> suyas,
    List<String> ids,
    PostgrestException e,
  ) {
    final enLote = [for (final id in ids) if (suyas[id] != null) id];
    String? ultimo(bool Function(Entrada e) cual) =>
        enLote.where((id) => cual(suyas[id]!)).lastOrNull;
    Map<dynamic, dynamic> cambio(Entrada e) => e['cambio'] as Map;
    final culpable = e.code == 'PT404'
        ? null
        : enLote.contains(e.hint)
        ? e.hint
        : e.details == 'tope'
        ? ultimo((v) => v['nuevo'] == true && cambio(v)['borrar'] != true)
        : e.details == 'secciones'
        ? ultimo((v) => cambio(v)['seccion'] != null)
        : null;
    final motivo = switch (e.code) {
      '22023' => 'Esta versión de la app no sirve para eso. Actualízala',
      'PT404' => 'Ese negocio ya no está',
      _ => e.message.isEmpty ? 'El servidor no lo aceptó' : e.message,
    };
    for (final id in culpable == null ? enLote : [culpable]) {
      suyas[id] = {
        ...suyas[id]!,
        'motivo': motivo,
        if (suyas[id]!['nuevo'] == true) 'intentado': false,
      };
    }
  }
}
