import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// La hora del teléfono. En las pruebas se sustituye por un reloj que se puede adelantar.
final relojProvider = Provider<DateTime Function()>((ref) => DateTime.now);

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

/// Cuánto hace de algo apuntado a la hora [en] y con el contador en ([numero], [ms]). Sin reiniciar el teléfono lo dice el
/// contador, que no cambia al poner la hora; si no, la hora, y si la atrasaron, cero.
Duration haceDesde({
  required DateTime en,
  required int? numero,
  required int? ms,
  required DateTime ahora,
  required Arranque? arranque,
}) {
  if (arranque != null && ms != null && numero == arranque.numero) {
    final hace = arranque.ms - ms;
    if (hace >= 0) return Duration(milliseconds: hace);
  }
  final hace = ahora.difference(en);
  return hace.isNegative ? Duration.zero : hace;
}

/// En las pruebas se sustituye por un contador que se puede mover.
final arranqueProvider = Provider<Future<Arranque?> Function()>(
  (ref) => arranqueDelTelefono,
);
