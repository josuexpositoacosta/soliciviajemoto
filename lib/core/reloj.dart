import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Lo que le falta al reloj del teléfono para ir en hora. Cero si va bien, que es casi siempre: entonces nada cambia.
Duration _falta = Duration.zero;

/// Menos que esto no se toca: la respuesta del servidor pudo tardar en llegar.
const _seNota = Duration(minutes: 2);

const _claveHora = 'hora_servidor';

/// La hora del teléfono, puesta en hora.
DateTime deVerdad(DateTime delTelefono) => delTelefono.add(_falta);

DateTime ahoraDeVerdad() => deVerdad(DateTime.now());

/// Al revés: lo que marca el reloj del teléfono en ese momento. Para las alarmas de Android y para lo que mide el tiempo con
/// el contador y necesita la hora sin corregir (la licencia y la tarjeta guardada).
DateTime delTelefono(DateTime deVerdad) => deVerdad.subtract(_falta);

/// El servidor acaba de decir la hora en una respuesta cualquiera: no gasta datos.
void ponerEnHora(DateTime servidor) {
  final falta = servidor.difference(DateTime.now());
  final nueva = falta.abs() < _seNota ? Duration.zero : falta;
  // Si es la misma, no baila con lo que tarde cada respuesta.
  if (nueva == _falta ||
      nueva != Duration.zero && (nueva - _falta).abs() < _seNota) {
    return;
  }
  _falta = nueva;
  unawaited(_guardarHora());
}

Future<void> _guardarHora() async {
  try {
    final prefs = await SharedPreferences.getInstance();
    final a = _falta == Duration.zero ? null : await arranqueDelTelefono();
    if (a == null) {
      await prefs.remove(_claveHora);
      return;
    }
    await prefs.setString(
      _claveHora,
      jsonEncode([ahoraDeVerdad().millisecondsSinceEpoch, a.numero, a.ms]),
    );
  } on Object {
    // La vuelve a decir la próxima respuesta.
  }
}

/// Al arrancar, para que sin internet también valga. Con el contador: da igual si entretanto cambió la hora.
// shortcut: tras reiniciar el teléfono no se sabe y vale la suya hasta la primera respuesta del servidor.
Future<void> recuperarHora() async {
  try {
    final prefs = await SharedPreferences.getInstance();
    final texto = prefs.getString(_claveHora);
    if (texto == null) return;
    if (jsonDecode(texto) case [
      final int hora,
      final int numero,
      final int ms,
    ]) {
      final a = await arranqueDelTelefono();
      if (a == null || a.numero != numero || a.ms < ms) return;
      ponerEnHora(DateTime.fromMillisecondsSinceEpoch(hora + a.ms - ms));
    }
  } on Object {
    // Vale la del teléfono.
  }
}

/// La hora de verdad: la del teléfono, corregida si el servidor dice que está mal puesta. En las pruebas se sustituye por un
/// reloj que se puede adelantar. Para enseñarla o elegirla, `hora_cuba.dart`.
final relojProvider = Provider<DateTime Function()>((ref) => ahoraDeVerdad);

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
