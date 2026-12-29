/// A qué hora se recuerda un pago: nunca de noche. Lógica pura, con la hora del teléfono, que aquí solo decide cuándo avisar.
library;

/// Salió a pagar y no volvió: lo que se espera antes de preguntarle.
const esperaSinVolver = Duration(hours: 2);

/// Sin el ajuste del servidor (`buscar_h`), lo que se espera para recordarle que busque su número.
const esperaBuscar = Duration(hours: 6);

const _abre = 9;
const _cierra = 21;

/// [t] o, si cae de noche, las 9 de la mañana siguientes.
DateTime horaDeRecordar(DateTime t) {
  final d = t.toLocal();
  if (d.hour < _abre) return DateTime(d.year, d.month, d.day, _abre);
  if (d.hour >= _cierra) return DateTime(d.year, d.month, d.day + 1, _abre);
  return d;
}

/// «No puedo ahora»: esta noche a las 8 o, si ya es tarde, mañana a las 9.
DateTime horaDeLuego(DateTime ahora) {
  final d = ahora.toLocal();
  return d.hour < 18
      ? DateTime(d.year, d.month, d.day, 20)
      : DateTime(d.year, d.month, d.day + 1, _abre);
}

/// «Hoy por la noche». null si ya pasó o no es para hoy ni para mañana.
String? cuandoTexto(DateTime? cuando, DateTime ahora) {
  if (cuando == null || !cuando.isAfter(ahora)) return null;
  final c = cuando.toLocal();
  final a = ahora.toLocal();
  final dias = DateTime.utc(c.year, c.month, c.day)
      .difference(DateTime.utc(a.year, a.month, a.day))
      .inDays;
  if (dias > 1) return null;
  final parte = c.hour < 12
      ? 'por la mañana'
      : c.hour < 19
      ? 'por la tarde'
      : 'por la noche';
  return '${dias == 0 ? 'Hoy' : 'Mañana'} $parte';
}
