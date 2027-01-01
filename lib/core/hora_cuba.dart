/// La hora de Cuba: la que la persona lee y elige, la misma en todos los teléfonos y en el servidor, esté como esté la zona
/// del teléfono.
///
/// En la app una hora es siempre un momento (`DateTime`). Solo se pasa a la de Cuba al enseñarla, con [enCuba], y al
/// elegirla, con [momentoEnCuba]. Lo vigila `test/hora_cuba_test.dart`.
library;

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soliciviajemoto/core/reloj.dart';

const _clave = 'hora_cuba';

/// Los minutos de Cuba respecto a UTC y, detrás, cada cambio: cuándo, en segundos, y los minutos desde entonces. Es lo que se
/// sabía al hacer la app; manda lo que diga el servidor (`hora_cuba` en `abrir_app`).
List<int> _cambios = const [-300, 1772946000, -240, 1825563600, -300];

@visibleForTesting
List<int> get cambiosDeHora => _cambios;

@visibleForTesting
set cambiosDeHora(List<int> cambios) => _cambios = cambios;

/// null si no se entiende: vale lo que se sabía.
List<int>? _leer(Object? dato) {
  if (dato is! List || dato.length.isEven || dato.any((n) => n is! int)) {
    return null;
  }
  final c = dato.cast<int>();
  for (var i = 0; i < c.length; i += 2) {
    if (c[i].abs() > 14 * 60) return null;
    if (i >= 4 && c[i - 1] <= c[i - 3]) return null;
  }
  return [...c];
}

/// Lo que dijo el servidor. Se guarda en el teléfono: sin internet vale lo último. No es de ninguna cuenta.
Future<void> recibirHoraCuba(Object? dato) async {
  final cambios = _leer(dato);
  if (cambios == null || listEquals(cambios, _cambios)) return;
  _cambios = cambios;
  try {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_clave, jsonEncode(cambios));
  } on Object {
    // Lo vuelve a decir la próxima vez.
  }
}

/// Al arrancar, antes de enseñar nada.
Future<void> recuperarHoraCuba() async {
  try {
    final prefs = await SharedPreferences.getInstance();
    final texto = prefs.getString(_clave);
    if (texto != null) _cambios = _leer(jsonDecode(texto)) ?? _cambios;
  } on Object {
    // Vale lo que se sabía al hacer la app.
  }
}

int _minutos(DateTime momento) {
  final s = momento.millisecondsSinceEpoch ~/ 1000;
  var minutos = _cambios.first;
  for (var i = 1; i < _cambios.length; i += 2) {
    if (s >= _cambios[i]) minutos = _cambios[i + 1];
  }
  return minutos;
}

/// Los minutos de Cuba respecto a UTC en ese momento, para los avisos que pone Android con la app cerrada.
int minutosDeCuba(DateTime momento) => _minutos(momento);

/// Lo que marca el reloj en Cuba. No es un `DateTime` a propósito: ni se compara con un momento ni se convierte dos veces.
extension type const HoraCuba._(DateTime _d) {
  int get ano => _d.year;
  int get mes => _d.month;
  int get dia => _d.day;

  /// 1 es lunes.
  int get diaSemana => _d.weekday;
  int get hora => _d.hour;
  int get minuto => _d.minute;

  /// El día sin la hora, para contar días.
  DateTime get fecha => DateTime.utc(ano, mes, dia);
}

/// La única forma de pasar un momento a la hora de Cuba.
HoraCuba enCuba(DateTime momento) =>
    HoraCuba._(momento.toUtc().add(Duration(minutes: _minutos(momento))));

/// El momento en que en Cuba es ese día y esa hora. Un día o un minuto de más pasan al siguiente, como en `DateTime`.
DateTime momentoEnCuba(
  int ano,
  int mes,
  int dia, [
  int hora = 0,
  int minuto = 0,
]) {
  final marca = DateTime.utc(ano, mes, dia, hora, minuto);
  DateTime menos(int minutos) => marca.subtract(Duration(minutes: minutos));
  return menos(_minutos(menos(_minutos(marca)))).toLocal();
}

/// Un día suelto del servidor, sin hora («2026-12-30»): cuándo empieza en Cuba.
DateTime diaDeCuba(String texto) {
  final d = DateTime.parse(texto);
  return momentoEnCuba(d.year, d.month, d.day);
}

/// Cuántos minutos va por delante de la hora de Cuba el reloj que la persona ve en su teléfono; negativo, por detrás.
int adelantoDelTelefono(DateTime ahora) {
  final t = delTelefono(ahora).toLocal();
  return (t.difference(ahora) + t.timeZoneOffset).inSeconds ~/ 60 -
      _minutos(ahora);
}
