/// A qué hora se recuerda un pago: nunca de noche. Lógica pura, con la hora de Cuba.
library;

import 'package:soliciviajemoto/core/hora_cuba.dart';

/// Salió a pagar y no volvió: lo que se espera antes de preguntarle.
const esperaSinVolver = Duration(hours: 2);

/// Sin el ajuste del servidor (`buscar_h`), lo que se espera para recordarle que busque su número.
const esperaBuscar = Duration(hours: 6);

const _abre = 9;
const _cierra = 21;

/// [t] o, si cae de noche, las 9 de la mañana siguientes.
DateTime horaDeRecordar(DateTime t) {
  final d = enCuba(t);
  if (d.hora < _abre) return momentoEnCuba(d.ano, d.mes, d.dia, _abre);
  if (d.hora >= _cierra) return momentoEnCuba(d.ano, d.mes, d.dia + 1, _abre);
  return t;
}

/// «No puedo ahora»: esta noche a las 8 o, si ya es tarde, mañana a las 9.
DateTime horaDeLuego(DateTime ahora) {
  final d = enCuba(ahora);
  return d.hora < 18
      ? momentoEnCuba(d.ano, d.mes, d.dia, 20)
      : momentoEnCuba(d.ano, d.mes, d.dia + 1, _abre);
}

/// «Hoy por la noche». null si ya pasó o no es para hoy ni para mañana.
String? cuandoTexto(DateTime? cuando, DateTime ahora) {
  if (cuando == null || !cuando.isAfter(ahora)) return null;
  final c = enCuba(cuando);
  final dias = c.fecha.difference(enCuba(ahora).fecha).inDays;
  if (dias > 1) return null;
  final parte = c.hora < 12
      ? 'por la mañana'
      : c.hora < 19
      ? 'por la tarde'
      : 'por la noche';
  return '${dias == 0 ? 'Hoy' : 'Mañana'} $parte';
}
