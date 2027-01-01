/// Las visitas y llamadas, que se mandan en grupo como los contactos con conductores, y las denuncias hechas sin red.
/// Nunca abren conexión: salen cuando la app ya estaba hablando con el servidor.
library;

import 'dart:async';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/core/copia_local.dart';
import 'package:soliciviajemoto/core/fallos.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/features/auth/auth_repositorio.dart';
import 'package:soliciviajemoto/features/funciones/funciones.dart';
import 'package:soliciviajemoto/features/negocios/cola_articulos.dart';
import 'package:soliciviajemoto/features/negocios/foto_negocio.dart';
import 'package:soliciviajemoto/features/negocios/negocios_repositorio.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

/// Nada de esto lanza: contar no puede estorbar a una llamada.
class PorMandar {
  new({
    required this._usuario,
    this._servidor,
    this._copia = const CopiaLocal(),
    this._ahora = DateTime.now,
    this._arranque = arranqueDelTelefono,
  });

  final String? Function() _usuario;

  /// null: solo se apunta.
  final ServidorNegocios? _servidor;
  final CopiaLocal _copia;
  final DateTime Function() _ahora;
  final Future<Arranque?> Function() _arranque;

  /// Los cambios del dueño en lo que vende.
  late final articulos = ColaArticulos(_usuario, _copia, _ahora);

  /// Las fotos de sus negocios.
  late final fotos = ColaFotos(_usuario, _copia);

  /// Sesión (401, 403, 42501, PGRST3xx), servidor o base sin poder ahora (429, 5xx, PGRST0xx y las clases 08, 40, 53 y 57).
  static final _deMomento = RegExp(
    r'^(401|403|408|429|5\d\d|42501|PGRST[03]\d\d|(08|40|53|57)[0-9A-Z]{3})$',
  );

  static const porEnvio = 50;
  static const tope = 100;
  static const caducan = Duration(days: 7);
  static const trasFallo = Duration(minutes: 10);

  /// Las visitas esperan a juntarse: si no, cada ficha abierta costaría otra petición.
  static const juntar = 10;
  static const esperaMaxima = Duration(minutes: 10);

  Future<void>? _cola;
  bool _enviando = false;
  DateTime? _fallo;

  Future<T> _enOrden<T>(Future<T> Function() hacer) {
    final r = (_cola ?? Future<void>.value()).then((_) => hacer());
    _cola = r.then<void>((_) {}, onError: (_) {});
    return r;
  }

  Future<(List<Map<String, dynamic>>, List<Map<String, dynamic>>)> _leer(
    String usuario,
  ) async {
    final d = await _copia.leer(usuario, ParteCopia.negociosPorMandar);
    List<Map<String, dynamic>> lista(Object? l) => [
      if (l is List) ...l.whereType<Map<String, dynamic>>(),
    ];
    return (lista(d?['toques']), lista(d?['denuncias']));
  }

  Future<void> _cambiar(
    String usuario,
    void Function(
      List<Map<String, dynamic>> toques,
      List<Map<String, dynamic>> denuncias,
    )
    cambio,
  ) => _enOrden(() async {
    // Salió mientras se mandaba: escribir ahora pisaría lo de la otra cuenta. Repetir una denuncia no la duplica.
    if (_usuario() != usuario) return;
    final (toques, denuncias) = await _leer(usuario);
    cambio(toques, denuncias);
    await _copia.guardar(usuario, ParteCopia.negociosPorMandar, {
      'toques': toques.sublist(max(0, toques.length - tope)),
      'denuncias': denuncias,
    });
  });

  /// [que]: `visita` o `llamada` (vale también WhatsApp).
  Future<void> apuntar(String negocio, String que) async {
    try {
      final usuario = _usuario();
      if (usuario == null) return;
      final en = _ahora();
      final arranque = await _arranque();
      await _cambiar(
        usuario,
        (toques, _) => toques.add({
          'negocio': negocio,
          'que': que,
          'en': en.millisecondsSinceEpoch,
          'arranque': ?arranque?.numero,
          'ms': ?arranque?.ms,
        }),
      );
    } on Object {
      // Solo se pierde la cuenta de este toque.
    }
  }

  /// [datos], los parámetros de `denunciar_negocio`.
  Future<void> apuntarDenuncia(Map<String, dynamic> datos) async {
    final usuario = _usuario();
    if (usuario == null) return;
    await _cambiar(usuario, (_, denuncias) => denuncias.add(datos));
  }

  Future<void> enviar() async {
    final servidor = _servidor;
    final usuario = _usuario();
    if (servidor == null || usuario == null || _enviando) return;
    final fallo = _fallo;
    if (fallo != null && _ahora().difference(fallo).abs() < trasFallo) return;
    _enviando = true;
    try {
      final (toques, denuncias) = await _enOrden(() => _leer(usuario));
      for (final d in denuncias) {
        if (_usuario() != usuario) return;
        try {
          await servidor('denunciar_negocio', d);
        } on PostgrestException catch (e) {
          // De sesión o pasajero: se queda. Si no, el servidor no la quiere (ya no está, demasiadas, apagado).
          if (_deMomento.hasMatch(e.code ?? '')) rethrow;
        }
        await _cambiar(
          usuario,
          (_, quedan) => quedan.removeWhere((q) => q['p_id'] == d['p_id']),
        );
      }
      await _enviarToques(servidor, usuario, toques);
      await articulos.enviar(servidor);
      // Lo que más pesa, al final.
      await fotos.enviar(servidor);
      _fallo = null;
    } on Object {
      _fallo = _ahora();
    } finally {
      _enviando = false;
    }
  }

  Future<void> _enviarToques(
    ServidorNegocios servidor,
    String usuario,
    List<Map<String, dynamic>> toques,
  ) async {
    if (toques.isEmpty) return;
    final arranque = await _arranque();
    final ahora = _ahora();
    final grupo = <Map<String, dynamic>>[];
    final fuera = <(Object?, Object?, Object?)>{};
    var mayor = Duration.zero;
    for (final t in toques) {
      final hace = haceDesde(
        en: DateTime.fromMillisecondsSinceEpoch(t['en'] as int),
        numero: t['arranque'] as int?,
        ms: t['ms'] as int?,
        ahora: ahora,
        arranque: arranque,
      );
      final clave = (t['negocio'], t['que'], t['en']);
      if (hace > caducan) {
        fuera.add(clave);
      } else if (grupo.length < porEnvio) {
        if (hace > mayor) mayor = hace;
        grupo.add({
          'negocio': t['negocio'],
          'que': t['que'],
          'hace_s': hace.inSeconds,
        });
        fuera.add(clave);
      }
    }
    if (grupo.isNotEmpty && grupo.length < juntar && mayor < esperaMaxima) {
      return;
    }
    if (grupo.isNotEmpty) {
      if (_usuario() != usuario) return;
      try {
        await servidor('contar_negocios', {'p_lote': grupo});
      } on PostgrestException catch (e) {
        // Apagado: se tiran.
        if (e.code != codigoApagada) rethrow;
      }
    }
    await _cambiar(
      usuario,
      (quedan, _) => quedan.removeWhere(
        (t) => fuera.contains((t['negocio'], t['que'], t['en'])),
      ),
    );
  }
}

/// ¿No llegó al servidor? Entonces se puede guardar y mandar después.
bool sinRedPara(Object error) => Fallo.de(error) == Fallo.red;

/// En la app de verdad `main` pone el que además envía.
final porMandarProvider = Provider<PorMandar>(
  (ref) => PorMandar(
    usuario: () => ref.read(authRepositorioProvider).actual?.id,
    copia: ref.read(copiaLocalProvider),
    ahora: ref.read(relojProvider),
    arranque: ref.read(arranqueProvider),
  ),
);
