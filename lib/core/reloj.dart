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

/// En las pruebas se sustituye por un contador que se puede mover.
final arranqueProvider = Provider<Future<Arranque?> Function()>(
  (ref) => arranqueDelTelefono,
);
