/// Textos de precios, distancias y horas de los pedidos.
library;

/// «unos 4 min»; con uno, «cerca de 1 min».
String unosMin(int minutos) =>
    minutos == 1 ? 'cerca de 1 min' : 'unos $minutos min';

/// Lo mismo para el lector de pantalla: «Unos 4 minutos», «Alrededor de 1 minuto».
String unosMinutos(int minutos) =>
    minutos == 1 ? 'Alrededor de 1 minuto' : 'Unos $minutos minutos';

/// «150», «1 500», «150,50».
String precioTexto(double precio) {
  final centavos = (precio * 100).round();
  final entero = '${centavos ~/ 100}'.replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+$)'),
    (_) => '\u00A0',
  );
  final resto = centavos % 100;
  return resto == 0 ? entero : '$entero,${'$resto'.padLeft(2, '0')}';
}

/// «a 400 m», «a 1,2 km». La distancia ya viene redondeada a 100 m; 0 es «a menos de 100 m».
String distanciaTexto(int metros) => metros < 100
    ? 'a menos de 100 m'
    : metros < 1000
    ? 'a $metros m'
    : 'a ${(metros / 1000).toStringAsFixed(1).replaceAll('.', ',')} km';

/// «Viaje de unos 3,2 km en línea recta». Entre puntos aproximados: más detalle engañaría.
String largoTexto(double metros) => 'Viaje de ${rectaTexto(metros)}';

/// Lo mismo sin «Viaje de»: «unos 3,2 km en línea recta».
String rectaTexto(double metros) =>
    '${metros < 200 ? '' : 'unos '}${_recta(metros)} en línea recta';

String _recta(double metros) => metros < 200
    ? 'menos de 200 m'
    : metros < 950
    ? '${(metros / 100).round() * 100} m'
    : '${(metros / 1000).toStringAsFixed(1).replaceAll('.', ',')} km';

/// «3 viajes», «1 viaje».
String viajesTexto(int n) => n == 1 ? '1 viaje' : '$n viajes';

const _dias = [
  'lunes',
  'martes',
  'miércoles',
  'jueves',
  'viernes',
  'sábado',
  'domingo',
];

DateTime _dia(DateTime d) => DateTime.utc(d.year, d.month, d.day);

/// «Hoy», «Mañana», «Viernes 25».
String diaTexto(DateTime dia, DateTime ahora) {
  final faltan = _dia(dia).difference(_dia(ahora)).inDays;
  if (faltan == 0) return 'Hoy';
  if (faltan == 1) return 'Mañana';
  final nombre = _dias[dia.weekday - 1];
  return '${nombre[0].toUpperCase()}${nombre.substring(1)} ${dia.day}';
}

/// «Hoy», «Ayer», «Viernes 18».
String pasadoTexto(DateTime dia, DateTime ahora) =>
    _dia(ahora).difference(_dia(dia)).inDays == 1
    ? 'Ayer'
    : diaTexto(dia, ahora);

const _meses = [
  'ene',
  'feb',
  'mar',
  'abr',
  'may',
  'jun',
  'jul',
  'ago',
  'sep',
  'oct',
  'nov',
  'dic',
];

/// Para el archivo, que llega a 12 meses: «Hoy», «Ayer», «18 mar» y, de otro año, «18 mar 2025».
String fechaPasadaTexto(DateTime dia, DateTime ahora) {
  final hace = _dia(ahora).difference(_dia(dia)).inDays;
  if (hace == 0) return 'Hoy';
  if (hace == 1) return 'Ayer';
  final fecha = '${dia.day} ${_meses[dia.month - 1]}';
  return dia.year == ahora.year ? fecha : '$fecha ${dia.year}';
}

const _mesesEnteros = [
  'enero',
  'febrero',
  'marzo',
  'abril',
  'mayo',
  'junio',
  'julio',
  'agosto',
  'septiembre',
  'octubre',
  'noviembre',
  'diciembre',
];

/// Para un plazo, con la hora del teléfono: «23 de julio» y, de otro año, «23 de julio de 2027».
String fechaLargaTexto(DateTime dia, DateTime ahora) {
  final d = dia.toLocal();
  final fecha = '${d.day} de ${_mesesEnteros[d.month - 1]}';
  return d.year == ahora.year ? fecha : '$fecha de ${d.year}';
}

/// «15:30» o «3:30 p. m.», según el ajuste del teléfono.
String horaTexto(DateTime hora, {required bool de24}) {
  final minutos = '${hora.minute}'.padLeft(2, '0');
  if (de24) return '${hora.hour}:$minutos';
  final h = hora.hour % 12 == 0 ? 12 : hora.hour % 12;
  return '$h:$minutos ${hora.hour < 12 ? 'a. m.' : 'p. m.'}';
}

/// Lo que falta para caducar: «28 min» y, en el último minuto, «45 s».
String restanteTexto(Duration falta) {
  if (falta <= Duration.zero) return '0 s';
  final segundos = (falta.inMilliseconds / 1000).ceil();
  return segundos >= 60 ? '${(segundos / 60).ceil()} min' : '$segundos s';
}

/// «Quedan 28 min», «Queda 1 min».
String quedaTexto(Duration falta) {
  final texto = restanteTexto(falta);
  return '${texto.startsWith('1 ') ? 'Queda' : 'Quedan'} $texto';
}

/// «2 ofertas», «1 oferta».
String ofertasTexto(int n) => n == 1 ? '1 oferta' : '$n ofertas';

/// «Hoy», «Mañana», «Vie 25»: para los botones pequeños.
String diaCorto(DateTime dia, DateTime ahora) {
  final texto = diaTexto(dia, ahora);
  final numero = texto.indexOf(' ');
  return numero < 0
      ? texto
      : '${texto.substring(0, 3)}${texto.substring(numero)}';
}

/// «Yunior» de «Yunior Pérez».
String primerNombre(String nombre) => nombre.trim().split(RegExp(r'\s+')).first;

String inicialesDe(String nombre) {
  final partes = nombre.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty);
  final letras = partes.take(2).map((p) => String.fromCharCode(p.runes.first));
  return letras.isEmpty ? '?' : letras.join().toUpperCase();
}

/// «a las 15:04», «a la 1:05».
String aLasTexto(DateTime hora, {required bool de24}) {
  final esLaUna = hora.hour == 1 || (!de24 && hora.hour == 13);
  return 'a ${esLaUna ? 'la' : 'las'} ${horaTexto(hora, de24: de24)}';
}

/// Cuando no se fijó el precio: el conductor y el cliente lo hablan entre ellos.
const precioAAcordar = 'Precio a acordar';

/// «150 CUP», o «Precio a acordar» sin precio.
String importeTexto(double? precio, String? moneda) =>
    precio == null ? precioAAcordar : '${precioTexto(precio)} $moneda';
