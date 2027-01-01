/// El número de transacción de una transferencia. Sin Flutter y sin guardar nada: de un mensaje pegado solo sale el número.
library;

/// Más que esto no es un número: es un mensaje entero.
const largoMaximoNumero = 24;

final _separadores = RegExp(r'[\s.\-]');
final _completo = RegExp(r'^(?=.*[0-9])[A-Z0-9]{8,20}$');
final _tarjeta = RegExp(r'^92[0-9]{14}$');
final _trasTransaccion = RegExp(
  // El punto, por la «ó»: hay teléfonos que la cambian por otro signo.
  r'transacci.n\s*[:#.]*\s*([a-z0-9]{8,20})(?![a-z0-9])',
  caseSensitive: false,
);

/// El número entero de una tarjeta de Cuba: nunca es el de una transacción, ni se guarda ni se manda.
bool esTarjeta(String texto) =>
    _tarjeta.hasMatch(texto.replaceAll(_separadores, ''));

/// [texto] como número de transacción: 8 a 20 letras o cifras, con alguna cifra. Si no lo es, null.
String? numeroValido(String texto) {
  final n = texto.replaceAll(_separadores, '').toUpperCase();
  return _completo.hasMatch(n) && !esTarjeta(n) ? n : null;
}

/// El número de un SMS de Transfermóvil, o [texto] si ya es solo el número. null si no se encuentra o hay varios
/// distintos.
String? numeroDelSms(String texto) {
  final hallados = {
    for (final m in _trasTransaccion.allMatches(texto))
      ?numeroValido(m.group(1)!),
  };
  if (hallados.length == 1) return hallados.single;
  if (hallados.isNotEmpty || texto.trim().length > largoMaximoNumero) {
    return null;
  }
  return numeroValido(texto);
}
