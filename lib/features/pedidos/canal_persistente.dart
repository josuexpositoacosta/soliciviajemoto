import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:soliciviajemoto/features/pedidos/pedidos_repositorio.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    show RealtimeSubscribeStatus;

/// Un canal de Realtime ya pedido, y la conexión (websocket) por la que va.
abstract interface class CanalAbierto {
  /// La conexión está hecha. false = sin hacer, cortada o colgada a medias.
  bool get conexionAbierta;

  Future<void> cerrar();

  /// Tira la conexión para que el próximo canal haga una nueva.
  Future<void> cortarConexion();
}

/// Pide el canal y avisa de cada cambio. null si no hay sesión.
typedef AbrirCanal = CanalAbierto? Function(
  void Function(RealtimeSubscribeStatus estado, Object? error) alCambiar,
);

/// Mantiene vivo un canal de Realtime mientras se escucha.
///
/// realtime_client (2.13.2) reintenta casi todo solo, pero hay tres casos en los que se queda parado para siempre o
/// durante minutos, y aquí se arreglan pidiendo el canal de nuevo:
/// - El servidor rechaza la entrada (p. ej. sesión sin renovar tras un corte): no vuelve a probar.
/// - La conexión se queda «conectando»: no tiene plazo, y mientras tanto no empieza otra.
/// - El servidor cierra el canal: lo olvida.
///
/// Cada intento espera más que el anterior. Si la librería se recupera sola antes, el intento se anula.
class CanalPersistente {
  new({required this._abrir, required this._emitir, this._apuntar = _enLog});

  final AbrirCanal _abrir;
  final void Function(TipoAviso) _emitir;
  final void Function(String motivo) _apuntar;

  static const primeraEspera = Duration(seconds: 5);
  static const esperaMaxima = Duration(minutes: 1);

  /// Conectado este rato, el próximo corte vuelve a la primera espera.
  static const estable = Duration(minutes: 1);

  /// Cerrar no puede dejar parado el siguiente intento.
  static const _plazoCierre = Duration(seconds: 10);

  CanalAbierto? _canal;
  Timer? _reintento;
  Timer? _asentado;
  int _fallos = 0;

  /// Los avisos de un canal ya sustituido no cuentan.
  int _vuelta = 0;
  bool _sinRespuesta = false;
  bool _terminado = false;

  static void _enLog(String motivo) => debugPrint('Avisos en vivo: $motivo');

  void empezar() {
    if (_terminado) return;
    final vuelta = ++_vuelta;
    _canal = _abrir((estado, error) {
      if (vuelta == _vuelta && !_terminado) _alCambiar(estado, error);
    });
    if (_canal == null) _caido('sin sesión');
  }

  Future<void> terminar() async {
    _terminado = true;
    _reintento?.cancel();
    _asentado?.cancel();
    final canal = _canal;
    _canal = null;
    await canal?.cerrar();
  }

  void _alCambiar(RealtimeSubscribeStatus estado, Object? error) {
    _sinRespuesta = estado == RealtimeSubscribeStatus.timedOut;
    if (estado != RealtimeSubscribeStatus.subscribed) {
      return _caido(
        [estado.name, if (error != null) motivoLimpio(error)].join(': '),
        sinRed: error != null && esSinInternet(error),
      );
    }
    _reintento?.cancel();
    _reintento = null;
    _asentado?.cancel();
    _asentado = Timer(estable, () => _fallos = 0);
    if (_fallos > 0) _apuntar('conectado tras $_fallos fallos');
    _emitir(TipoAviso.conectado);
  }

  void _caido(String motivo, {bool sinRed = false}) {
    _asentado?.cancel();
    _emitir(sinRed ? TipoAviso.sinRed : TipoAviso.caido);
    // La librería avisa de cada uno de sus intentos: solo cuenta el primero.
    if (_reintento != null) return;
    final espera = _espera(_fallos++);
    final conexion = _canal?.conexionAbierta ?? false ? 'abierta' : 'sin abrir';
    _apuntar(
      '$motivo · conexión $conexion · intento $_fallos en ${espera.inSeconds} s',
    );
    _reintento = Timer(espera, () => unawaited(_reabrir()));
  }

  static Duration _espera(int fallos) {
    final espera = primeraEspera * (1 << fallos.clamp(0, 4));
    return espera < esperaMaxima ? espera : esperaMaxima;
  }

  Future<void> _reabrir() async {
    _reintento = null;
    _vuelta++;
    final canal = _canal;
    _canal = null;
    if (canal != null) {
      // Con la conexión hecha basta otro canal, que gasta mucho menos. Si tampoco contesta a la segunda, está muerta.
      final cortar = !canal.conexionAbierta || (_sinRespuesta && _fallos > 1);
      try {
        await canal.cerrar().timeout(_plazoCierre);
        if (cortar) await canal.cortarConexion().timeout(_plazoCierre);
      } on Object catch (e) {
        _apuntar('al cerrar: ${motivoLimpio(e)}');
      }
    }
    empezar();
  }
}

/// El teléfono no tiene internet (no es que el servidor rechace o tarde).
bool esSinInternet(Object error) => RegExp(
  'Failed host lookup|Network is unreachable|No route to host',
  caseSensitive: false,
).hasMatch('$error');

/// El motivo de un fallo, sin direcciones, claves ni identificadores de nadie.
String motivoLimpio(Object error) {
  final texto = '$error'
      .replaceAll(RegExp(r'\b\w+://\S+'), '<url>')
      .replaceAll(RegExp(r'\beyJ[\w.-]+'), '<token>')
      .replaceAll(RegExp(r'\bsb_\w+'), '<clave>')
      .replaceAll(RegExp(r'[\w.+-]+@[\w-]+\.[\w.-]+'), '<correo>')
      .replaceAll(
        RegExp(
          '[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}',
          caseSensitive: false,
        ),
        '<id>',
      );
  return texto.length > 160 ? '${texto.substring(0, 160)}…' : texto;
}
