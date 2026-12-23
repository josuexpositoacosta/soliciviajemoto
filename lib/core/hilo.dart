import 'dart:async';
import 'dart:isolate';
import 'dart:typed_data';

/// Otro hilo con algo pesado ya montado ([M]: un índice, las calles…). Contesta en orden, y ni montarlo ni preguntarle
/// paran la pantalla.
class Hilo<M extends Object> {
  new _(this._isolate, this._ordenes, this._respuestas) {
    _respuestas.handler = (Object? mensaje) {
      final (int id, Object? valor, String? fallo) =
          mensaje! as (int, Object?, String?);
      final espera = _esperan.remove(id);
      if (fallo == null) {
        espera?.complete(valor);
      } else {
        espera?.completeError(StateError(fallo));
      }
    };
  }

  final Isolate _isolate;
  final SendPort _ordenes;
  final RawReceivePort _respuestas;
  final Map<int, Completer<Object?>> _esperan = {};
  int _ultimo = 0;

  /// [datos] se ceden, no se copian. [montar] tiene que ser una función suelta o estática: viaja al otro hilo.
  static Future<Hilo<M>> abrir<M extends Object>(
    ByteData datos,
    M Function(Uint8List) montar, {
    required String nombre,
  }) async {
    final respuestas = RawReceivePort();
    final listo = Completer<SendPort>();
    respuestas.handler = (Object? m) => m is SendPort
        ? listo.complete(m)
        : listo.completeError(StateError('$m'));
    try {
      final isolate = await Isolate.spawn(_trabajar, (
        TransferableTypedData.fromList([datos]),
        montar,
        respuestas.sendPort,
      ), debugName: nombre);
      return Hilo._(isolate, await listo.future, respuestas);
    } on Object {
      respuestas.close();
      rethrow;
    }
  }

  /// La [orden] viaja al otro hilo con lo que use: solo datos, nada de la pantalla.
  Future<Object?> pide(Object? Function(M montado) orden) {
    final espera = Completer<Object?>();
    _esperan[++_ultimo] = espera;
    _ordenes.send((_ultimo, _suelta(orden)));
    return espera.future;
  }

  /// Estática para que no se lleve el hilo entero consigo.
  static Object? Function(Object) _suelta<M>(Object? Function(M) orden) =>
      (montado) => orden(montado as M);

  void cerrar() {
    _isolate.kill(priority: Isolate.immediate);
    _respuestas.close();
    for (final e in _esperan.values) {
      e.completeError(StateError('El hilo se cerró'));
    }
    _esperan.clear();
  }

  static void _trabajar(
    (TransferableTypedData, Object Function(Uint8List), SendPort) inicio,
  ) {
    final (datos, montar, salida) = inicio;
    final Object montado;
    try {
      montado = montar(datos.materialize().asUint8List());
    } on Object catch (e) {
      salida.send('No se pudo abrir: $e');
      return;
    }
    final ordenes = RawReceivePort();
    ordenes.handler = (Object? mensaje) {
      final (int id, Object? Function(Object) orden) =
          mensaje! as (int, Object? Function(Object));
      try {
        salida.send((id, orden(montado), null));
      } on Object catch (e) {
        salida.send((id, null, '$e'));
      }
    };
    salida.send(ordenes.sendPort);
  }
}
