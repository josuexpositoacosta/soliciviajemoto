/// La foto de un negocio: elegirla con el selector de Android, guardarla en el teléfono y subirla sola, sin que el resto
/// de la ficha espere por ella.
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/core/copia_local.dart';
import 'package:soliciviajemoto/features/negocios/negocios_repositorio.dart';
import 'package:soliciviajemoto/features/negocios/por_mandar.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

const subirFoto = 'subir_foto_negocio';
const traerFoto = 'foto_negocio';

/// Lo que admite el servidor.
const maximoFoto = 60 * 1024;

/// La que elija, ya pequeña y sin los datos del original, o por qué no se pudo. Sin ninguna de las dos, no eligió.
Future<({Uint8List? jpg, String? fallo})> elegirFoto() async {
  Uint8List? jpg;
  String? fallo;
  try {
    jpg = await const MethodChannel('soliciviajemoto/foto')
        .invokeMethod<Uint8List>('elegir', maximoFoto);
  } on PlatformException catch (e) {
    fallo = e.code == 'sin_selector'
        ? 'Este teléfono no tiene con qué elegir fotos.'
        : 'Esa foto no se puede usar. Prueba con otra.';
  } on MissingPluginException {
    fallo = 'Aquí no se pueden elegir fotos.';
  }
  return (jpg: jpg, fallo: fallo);
}

const noSeGuardoFoto =
    'No se pudo guardar la foto. Mira si el teléfono tiene sitio.';

/// Una sin subir. Con [lista] sale sola; sin ella, es del formulario y espera a «Guardar». [motivo]: el servidor no la
/// quiso.
typedef FotoSinSubir = ({
  String id,
  String jpg,
  bool lista,
  String? motivo,
});

/// Una por negocio: elegir otra la sustituye. Repetir una subida no duplica nada: el id lo pone el teléfono.
class ColaFotos {
  new(this._usuario, this._copia);

  final String? Function() _usuario;
  final CopiaLocal _copia;

  final _oyentes = StreamController<({String negocio, Object? fila})>.broadcast();

  /// Cambió la de ese negocio; con `fila`, lo que contestó el servidor al guardarla.
  Stream<({String negocio, Object? fila})> get cambios => _oyentes.stream;

  /// Ya contestadas: si el teléfono no deja apuntarlo, no salen otra vez.
  final _contestadas = <String>{};

  Future<void>? _cola;
  Future<void>? _envio;

  Future<T> _enOrden<T>(Future<T> Function() hacer) {
    final r = (_cola ?? Future<void>.value()).then((_) => hacer());
    _cola = r.then<void>((_) {}, onError: (_) {});
    return r;
  }

  Future<Map<String, FotoSinSubir>> _leer(String usuario) async => {
    for (final MapEntry(:key, :value)
        in (await _copia.leer(usuario, ParteCopia.negociosFotos) ?? const {})
            .entries)
      if (value case final Map<String, dynamic> v)
        if (v case {
          'id': final String id,
          'jpg': final String jpg,
          'lista': final bool lista,
        })
          key: (
            id: id,
            jpg: jpg,
            lista: lista,
            motivo: v['motivo'] as String?,
          ),
  };

  /// false si no se pudo escribir en el teléfono.
  Future<bool> _cambiar(
    String negocio,
    FotoSinSubir? Function(FotoSinSubir? antes) como, {
    Object? fila,
  }) async {
    final usuario = _usuario();
    if (usuario == null) return false;
    final bien = await _enOrden(() async {
      final todas = await _leer(usuario);
      final antes = todas.remove(negocio);
      final f = como(antes);
      if (f == antes) return true;
      return _copia.guardar(usuario, ParteCopia.negociosFotos, {
        for (final MapEntry(:key, value: v) in {
          ...todas,
          negocio: ?f,
        }.entries)
          key: {
            'id': v.id,
            'jpg': v.jpg,
            'lista': v.lista,
            'motivo': ?v.motivo,
          },
      });
    });
    _oyentes.add((negocio: negocio, fila: fila));
    return bien;
  }

  Future<FotoSinSubir?> leer(String negocio) async {
    final usuario = _usuario();
    if (usuario == null) return null;
    return (await _enOrden(() => _leer(usuario)))[negocio];
  }

  Future<bool> poner(String negocio, String id, Uint8List jpg) => _cambiar(
    negocio,
    (_) => (id: id, jpg: base64Encode(jpg), lista: false, motivo: null),
  );

  Future<void> quitar(String negocio) => _cambiar(negocio, (_) => null);

  /// Su dueño ya guardó lo demás: puede salir, también si antes no la quisieron.
  Future<void> soltar(String negocio) => _cambiar(negocio, (f) {
    if (f == null) return null;
    if (f.motivo != null) _contestadas.remove(f.id);
    return (id: f.id, jpg: f.jpg, lista: true, motivo: null);
  });

  /// Sube las que tocan, de una en una. Lanza si no llega al servidor o falla él; se repite en la próxima ocasión.
  Future<void> enviar(ServidorNegocios servidor) =>
      _envio ??= _enviar(servidor).whenComplete(() => _envio = null);

  Future<void> _enviar(ServidorNegocios servidor) async {
    final usuario = _usuario();
    while (usuario != null && _usuario() == usuario) {
      final toca = (await _enOrden(() => _leer(usuario))).entries
          .where(
            (e) =>
                e.value.lista &&
                e.value.motivo == null &&
                !_contestadas.contains(e.value.id),
          )
          .firstOrNull;
      if (toca == null) return;
      final f = toca.value;
      Object? fila;
      String? motivo;
      try {
        fila = await servidor(subirFoto, {
          'p_id': toca.key,
          'p_foto': f.id,
          'p_jpg': f.jpg,
        });
      } on PostgrestException catch (e) {
        // Con estos no la quiere, y repetirla gastaría datos para nada; con lo demás se reintenta.
        if (!const {'23514', 'PT409', '22023', 'PT404', 'PT410'}
            .contains(e.code)) {
          rethrow;
        }
        // Ese negocio ya no está.
        if (e.code != 'PT404') {
          motivo = e.message.isEmpty ? 'El servidor no la aceptó' : e.message;
        }
      }
      _contestadas.add(f.id);
      if (_usuario() != usuario) return;
      await _cambiar(
        toca.key,
        // Si mientras eligió otra, esa sigue pendiente.
        (ahora) => ahora?.id != f.id
            ? ahora
            : motivo == null
            ? null
            : (id: f.id, jpg: f.jpg, lista: true, motivo: motivo),
        fila: fila,
      );
    }
  }
}

/// La que falta por subir de un negocio, al día.
final fotoSinSubirProvider = FutureProvider.autoDispose
    .family<FotoSinSubir?, String>((ref, negocio) {
      final cola = ref.watch(porMandarProvider).fotos;
      final oye = cola.cambios.listen((e) {
        if (e.negocio == negocio) ref.invalidateSelf();
      });
      ref.onDispose(oye.cancel);
      return cola.leer(negocio);
    });
