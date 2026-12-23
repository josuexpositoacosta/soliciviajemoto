import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/core/copia_local.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/features/auth/auth_repositorio.dart';
import 'package:uuid/uuid.dart';

/// Cómo tocó el cliente para hablar con un conductor.
enum Medio { llamada, sms }

/// De dónde salió el teléfono del conductor: con eso el servidor sabe a quién contarle el toque, sin que la app tenga que
/// conocer su identificador.
class Origen {
  /// Su ficha pública.
  const new ficha(this.id) : clave = 'ficha';

  /// El viaje acordado con él (la solicitud).
  const new viaje(this.id) : clave = 'viaje';

  /// Lo guardado en «Mis conductores».
  const new guardado(this.id) : clave = 'guardado';

  final String clave;
  final String id;
}

/// El reloj del teléfono que nadie puede cambiar: cuántas veces se ha encendido y cuánto lleva encendido.
typedef Arranque = ({int numero, int ms});

/// null si el teléfono no lo dice.
Future<Arranque?> arranqueDelTelefono() async {
  try {
    final r = await const MethodChannel('soliciviajemoto/telefono')
        .invokeMapMethod<String, int>('arranque');
    final numero = r?['numero'];
    final ms = r?['ms'];
    return numero == null || ms == null ? null : (numero: numero, ms: ms);
  } on PlatformException {
    return null;
  } on MissingPluginException {
    return null;
  }
}

/// Los toques en «Llamar» y «SMS» (docs/15, «Contar el uso»). Se apuntan en el teléfono y se mandan en grupo cuando la app
/// ya está hablando con el servidor: aquí nunca se abre una conexión por ellos.
///
/// Nada de esto lanza: contar no puede estorbar a una llamada.
class Contactos {
  new({
    required this._usuario,
    this._enviar,
    this._copia = const CopiaLocal(),
    this._ahora = DateTime.now,
    this._arranque = arranqueDelTelefono,
  });

  final String? Function() _usuario;

  /// `registrar_contactos`. null: solo se apunta.
  final Future<void> Function(List<Map<String, dynamic>>)? _enviar;
  final CopiaLocal _copia;
  final DateTime Function() _ahora;
  final Future<Arranque?> Function() _arranque;

  /// Los que admite el servidor cada vez.
  static const porEnvio = 50;

  /// Los que se guardan como mucho: pasado esto se olvidan los más viejos.
  static const tope = 100;

  /// Uno más viejo ya no lo cuenta el servidor.
  static const caducan = Duration(days: 7);

  /// Lo que se espera tras un envío fallido.
  static const trasFallo = Duration(minutes: 10);

  Future<void>? _cola;
  bool _enviando = false;
  DateTime? _fallo;

  /// Leer y guardar, de uno en uno: dos toques seguidos no se pisan.
  Future<T> _enOrden<T>(Future<T> Function() hacer) {
    final r = (_cola ?? Future<void>.value()).then((_) => hacer());
    _cola = r.then<void>((_) {}, onError: (_) {});
    return r;
  }

  Future<List<Map<String, dynamic>>> _leer(String usuario) async {
    final datos = await _copia.leer(usuario, ParteCopia.contactos);
    final lista = datos?['lista'];
    if (lista is! List) return [];
    return [
      for (final t in lista)
        if (t is Map<String, dynamic> && t['id'] is String && t['en'] is int) t,
    ];
  }

  Future<void> _guardar(String usuario, List<Map<String, dynamic>> lista) =>
      _copia.guardar(usuario, ParteCopia.contactos, {'lista': lista});

  Future<void> apuntar(Medio medio, Origen origen) async {
    try {
      final usuario = _usuario();
      if (usuario == null) return;
      final en = _ahora();
      final arranque = await _arranque();
      await _enOrden(() async {
        final lista = await _leer(usuario)
          ..add({
            // Lo crea el teléfono: repetir el envío no duplica.
            'id': const Uuid().v4(),
            'medio': medio.name,
            'clave': origen.clave,
            'de': origen.id,
            'en': en.millisecondsSinceEpoch,
            'arranque': ?arranque?.numero,
            'ms': ?arranque?.ms,
          });
        await _guardar(usuario, lista.sublist(max(0, lista.length - tope)));
      });
    } on Object {
      // Solo se pierde la cuenta de este toque.
    }
  }

  /// Cuánto hace del toque [t]. Sin reiniciar el teléfono lo dice su reloj interno, que no cambia al poner la hora; si no,
  /// la hora, y si la atrasaron, cero.
  static Duration _hace(
    Map<String, dynamic> t,
    DateTime ahora,
    Arranque? arranque,
  ) {
    if (arranque != null && t['arranque'] == arranque.numero) {
      final ms = arranque.ms - (t['ms'] as int);
      if (ms >= 0) return Duration(milliseconds: ms);
    }
    final hace = ahora.difference(
      DateTime.fromMillisecondsSinceEpoch(t['en'] as int),
    );
    return hace.isNegative ? Duration.zero : hace;
  }

  /// Manda lo pendiente, hasta [porEnvio]. Lo llama la red cuando acaba de contestar y queda libre.
  Future<void> enviar() async {
    final enviar = _enviar;
    final usuario = _usuario();
    if (enviar == null || usuario == null || _enviando) return;
    final fallo = _fallo;
    if (fallo != null && _ahora().difference(fallo).abs() < trasFallo) return;
    _enviando = true;
    try {
      final lista = await _enOrden(() => _leer(usuario));
      if (lista.isEmpty) return;
      final arranque = await _arranque();
      final ahora = _ahora();
      final fuera = <Object?>{};
      final grupo = <Map<String, dynamic>>[];
      for (final t in lista) {
        final hace = _hace(t, ahora, arranque);
        if (hace > caducan) {
          fuera.add(t['id']);
        } else if (grupo.length < porEnvio) {
          grupo.add({
            'id': t['id'],
            'medio': t['medio'],
            'hace_s': hace.inSeconds,
            '${t['clave']}': t['de'],
          });
        }
      }
      if (grupo.isNotEmpty) {
        // Pudo salir de la cuenta mientras se leía.
        if (_usuario() != usuario) return;
        await enviar(grupo);
        fuera.addAll(grupo.map((t) => t['id']));
      }
      if (fuera.isNotEmpty && _usuario() == usuario) {
        await _enOrden(() async {
          // Leído otra vez: pudo tocar mientras se enviaba.
          final quedan = await _leer(usuario)
            ..removeWhere((t) => fuera.contains(t['id']));
          await _guardar(usuario, quedan);
        });
      }
      _fallo = null;
    } on Object {
      _fallo = _ahora();
    } finally {
      _enviando = false;
    }
  }
}

/// En la app de verdad `main` pone el que además envía.
final contactosProvider = Provider<Contactos>(
  (ref) => Contactos(
    usuario: () => ref.read(authRepositorioProvider).actual?.id,
    copia: ref.read(copiaLocalProvider),
    ahora: ref.read(relojProvider),
  ),
);
