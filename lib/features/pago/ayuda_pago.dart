/// Lo que lleva escrito el mensaje de «Necesito ayuda con mi pago» (PA7). Lógica pura. Nunca la tarjeta ni el PIN.
library;

import 'package:soliciviajemoto/features/pago/mi_pago.dart';
import 'package:soliciviajemoto/features/pago/pago_guardado.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';

/// El aviso del servidor que es el pago de ahora.
AvisoServidor? avisoDeAhora(PagoGuardado guardado, MiPago? pago) {
  final avisos = pago?.avisos ?? const <AvisoServidor>[];
  final id = guardado.enCurso?.idAviso;
  return avisos.where((a) => a.id == id).firstOrNull ??
      avisos.where((a) => a.paso.loTiene && !a.deMas).firstOrNull;
}

/// Su número de transacción: el que tiene el servidor o el que se dio aquí.
String? numeroDeAhora(PagoGuardado guardado, MiPago? pago) {
  final f = guardado.enCurso;
  final n =
      f?.numeroServidor ?? avisoDeAhora(guardado, pago)?.numero ?? f?.numero;
  return n == null || n.isEmpty ? null : n;
}

final _comoTarjeta = RegExp(r'^\d{16}$');

String textoAyudaPago({
  required Perfil? perfil,
  required PagoGuardado guardado,
  required MiPago? pago,
}) {
  final tel = perfil?.telefono;
  final plan = pago?.plan;
  final suyo = avisoDeAhora(guardado, pago);
  final aviso = suyo?.corto;
  final otra = suyo?.descuadre?.tarjetaFin;
  final numero = numeroDeAhora(guardado, pago);
  return [
    'Hola. Soy ${perfil?.nombre ?? ''}${tel == null ? '' : ', teléfono $tel'}.',
    'Necesito ayuda con el pago de mi plan${plan == null ? '' : ' (${dinero(plan.importe, plan.moneda)})'}.',
    if (aviso != null) 'Aviso $aviso.',
    // Quien puso su tarjeta en la casilla del número no la manda.
    if (numero != null && !_comoTarjeta.hasMatch(numero))
      'Transacción $numero.',
    if (otra != null) 'Fue a una tarjeta que termina en $otra.',
  ].join(' ');
}

const _conTilde = 'áéíóúüñÁÉÍÓÚÜÑ';
const _sinTilde = 'aeiouunAEIOUUN';

/// Para un SMS, sin tildes: con ellas caben 70 letras en vez de 160 y costaría el doble.
String textoParaSms(String texto) => texto.replaceAllMapped(
  RegExp('[$_conTilde]'),
  (m) => _sinTilde[_conTilde.indexOf(m[0]!)],
);
