/// Qué dice un SMS de Transfermóvil. Lógica pura: el texto entra, salen estos datos y el resto se olvida. El saldo no se
/// mira nunca.
library;

import 'package:soliciviajemoto/core/hora_cuba.dart';
import 'package:soliciviajemoto/features/pago/ficha_pago.dart';
import 'package:soliciviajemoto/features/pago/numero_sms.dart';

enum TipoSms {
  /// Una transferencia que hizo esta persona.
  pago,

  /// El banco dice que ese intento no salió.
  fallo,

  /// Parece de una transferencia, pero no se encuentra su número.
  sinEntender,

  /// Otra cosa: el saldo, una recarga, dinero que le mandaron a él, sus últimas operaciones…
  otro,
}

class SmsPago {
  const new(
    this.tipo, {
    this.numero = '',
    this.importe,
    this.moneda,
    this.fecha,
    this.tarjetaFin,
    this.motivo,
  });

  final TipoSms tipo;

  /// El de transacción; vacío si no es un [TipoSms.pago].
  final String numero;
  final num? importe;
  final String? moneda;
  final DateTime? fecha;

  /// Las 4 últimas cifras de a dónde fue el dinero.
  final String? tarjetaFin;

  /// Por qué no salió, con las palabras del banco. Solo se enseña.
  final String? motivo;
}

/// Lo que no coincide con lo que se debe. null en cada cosa: coincide o no se sabe.
typedef Descuadre = ({num? importe, String? tarjetaFin});

const _acentos = {'á': 'a', 'é': 'e', 'í': 'i', 'ó': 'o', 'ú': 'u'};

/// En minúsculas y sin acentos, letra a letra.
String _llano(String texto) => texto
    .toLowerCase()
    .replaceAllMapped(RegExp('[áéíóú]'), (m) => _acentos[m[0]]!);

final _movimiento = RegExp(r'\b(?:db|cr)\b');
final _transferida = RegExp(r'transferencia fue completada|ha realizado una transferencia');
final _saldo = RegExp(r'saldo[^0-9\n]{0,30}[0-9][0-9.,]*');
final _fallo = RegExp(r'\bfallo la transferencia|transferencia (?:fallida|no fue completada)');
final _recibida = RegExp(r'ha realizado una transferencia a la cuenta');
final _monto = RegExp(
  r'(?:monto|importe)\s*:?\s*([0-9](?:[0-9.,]*[0-9])?)\s*(cup|cuc|usd|mlc)?\b',
);
final _fecha = RegExp(r'(?<![0-9])([0-9]{1,2})[/-]([0-9]{1,2})[/-]([0-9]{4})(?![0-9])');
final _destino = RegExp(r'beneficiario\s*:?\s*[0-9]{4}[0-9x*\s]{4,16}?([0-9]{4})(?![0-9x*])');

SmsPago leerSms(String texto) {
  final llano = _llano(texto);
  if (_fallo.firstMatch(llano) case final f?) {
    // Si alguna letra rara cambió el largo, no se adivina.
    final motivo = llano.length == texto.length
        ? _motivo(texto.substring(f.end))
        : null;
    return SmsPago(TipoSms.fallo, motivo: motivo);
  }
  final sinSaldo = llano.replaceAll(_saldo, ' ');
  // Dinero que le mandaron a él, o una lista de movimientos: el número que traen no es el de su pago.
  if (!llano.contains('transferencia') ||
      _recibida.hasMatch(llano) ||
      _movimiento.allMatches(sinSaldo).length > 1) {
    return const SmsPago(TipoSms.otro);
  }
  final numero = numeroDelSms(texto);
  if (numero == null || texto.trim().length <= largoMaximoNumero) {
    return const SmsPago(TipoSms.sinEntender);
  }
  final monto = _monto.firstMatch(sinSaldo);
  return SmsPago(
    TipoSms.pago,
    numero: numero,
    importe: monto == null ? null : _cantidad(monto[1]!),
    moneda: monto?[2]?.toUpperCase(),
    fecha: _dia(_fecha.firstMatch(llano)),
    tarjetaFin: _destino.firstMatch(llano)?[1],
  );
}

final _cantidadMoneda = RegExp(r'([0-9](?:[0-9.,]*[0-9])?)\s*[;,|]?\s*(cup|cuc|usd|mlc)\b');
final _palabra = RegExp('[a-z0-9]+');
final _referencia = RegExp(r'\bref\s*:\s*([a-z0-9]+)');

/// Lo que salió de su cuenta (`DB`) en el SMS de sus últimas operaciones; null si [texto] no es esa lista. Lo que entró y lo
/// que no se entiende se salta. De la lista no se guarda nada: se elige la línea que cuadra y el resto se olvida.
List<SmsPago>? leerLista(String texto) {
  final llano = _llano(texto);
  if (_fallo.hasMatch(llano) || _transferida.hasMatch(llano)) return null;
  final sinSaldo = llano.replaceAll(_saldo, ' ');
  // Cada operación va de su fecha a la siguiente: BANDEC pone el número antes de «Db» y el Metropolitano, después del
  // importe. Sin fecha, o con varios Db o Cr, no es una operación: así el saldo de varias cuentas no pasa por lista.
  final fechas = _fecha.allMatches(sinSaldo).toList();
  var entendidas = 0;
  final salidas = <SmsPago>[];
  for (final (i, f) in fechas.indexed) {
    final trozo = sinSaldo.substring(
      f.start,
      i + 1 < fechas.length ? fechas[i + 1].start : sinSaldo.length,
    );
    final marcas = _movimiento.allMatches(trozo).toList();
    if (marcas.length != 1) continue;
    final m = marcas.single;
    final despues = trozo.substring(m.end);
    final monto = _cantidadMoneda.firstMatch(despues);
    if (monto == null) continue;
    final numero = [
      for (final p in _referencia.allMatches(trozo)) ?numeroValido(p[1]!),
      for (final p in _palabra.allMatches(despues, monto.end))
        ?numeroValido(p[0]!),
    ].firstOrNull;
    if (numero == null) continue;
    entendidas++;
    if (m[0] != 'db') continue;
    salidas.add(
      SmsPago(
        TipoSms.pago,
        numero: numero,
        importe: _cantidad(monto[1]!),
        moneda: monto[2]!.toUpperCase(),
        fecha: _dia(f),
      ),
    );
  }
  return entendidas == 0 ? null : salidas;
}

/// Las de [lista] que pueden ser su pago: por el importe y, si las hay, desde su último pago confirmado. [usados]: los números
/// que ya dio.
List<SmsPago> lasQueCuadran(
  List<SmsPago> lista,
  DatosVistos vistos, {
  Set<String> usados = const {},
}) {
  final iguales = [
    for (final s in lista)
      if (!usados.contains(s.numero) &&
          vistos.importe != null &&
          descuadre(s, vistos) == null)
        s,
  ];
  final ultimo = DateTime.tryParse(vistos.ultimoPago ?? '');
  if (ultimo == null) return iguales;
  final u = enCuba(ultimo);
  final dia = momentoEnCuba(u.ano, u.mes, u.dia);
  final nuevas = [
    for (final s in iguales)
      if (s.fecha == null || !s.fecha!.isBefore(dia)) s,
  ];
  // Un pago puede confirmarse días después de hacerse: antes que decir que no está, se enseña.
  return nuevas.isEmpty ? iguales : nuevas;
}

/// Lo que va tras los primeros dos puntos, corto y sin números largos.
String? _motivo(String texto) {
  final i = texto.indexOf(':');
  if (i < 0) return null;
  final m = texto
      .substring(i + 1)
      .replaceAll(RegExp('[0-9]{4,}'), '…')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  if (m.isEmpty) return null;
  final corto = m.length > 120 ? '${m.substring(0, 120).trimRight()}…' : m;
  return corto.endsWith('.') ? corto.substring(0, corto.length - 1) : corto;
}

/// «500.00», «1,500.00», «1.500,00» o «1500».
num? _cantidad(String s) {
  final ultimo = s.lastIndexOf(RegExp('[.,]'));
  final decimales = ultimo < 0 ? 0 : s.length - ultimo - 1;
  // Con tres cifras detrás separa los miles.
  if (ultimo < 0 || decimales > 2) {
    return num.tryParse(s.replaceAll(RegExp('[.,]'), ''));
  }
  final entero = s.substring(0, ultimo).replaceAll(RegExp('[.,]'), '');
  return num.tryParse('$entero.${s.substring(ultimo + 1)}');
}

DateTime? _dia(RegExpMatch? m) {
  if (m == null) return null;
  final (d, mes, a) = (int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!));
  final fecha = momentoEnCuba(a, mes, d);
  final c = enCuba(fecha);
  return c.dia == d && c.mes == mes ? fecha : null;
}

/// Compara con lo que la app le enseñó. null: cuadra, o no hay con qué compararlo.
Descuadre? descuadre(SmsPago sms, DatosVistos vistos) {
  final debe = vistos.importe;
  final pago = sms.importe;
  final otraMoneda =
      sms.moneda != null &&
      vistos.moneda != null &&
      sms.moneda != vistos.moneda!.toUpperCase();
  final otroImporte =
      debe != null &&
      pago != null &&
      (otraMoneda || (debe - pago).abs() >= 0.005);
  final fin = sms.tarjetaFin;
  final otraTarjeta =
      fin != null && vistos.tarjetaFin != null && fin != vistos.tarjetaFin;
  if (!otroImporte && !otraTarjeta) return null;
  return (
    importe: otroImporte ? pago : null,
    tarjetaFin: otraTarjeta ? fin : null,
  );
}
