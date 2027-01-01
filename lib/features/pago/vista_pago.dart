/// Qué se ve en «Tu pago» en cada momento (docs/17, «Un solo camino para volver»). Lógica pura: con lo que sabe el servidor y lo
/// que quedó escrito en el teléfono sale siempre el mismo sitio, también tras apagarse.
library;

import 'package:soliciviajemoto/features/pago/eleccion_pago.dart';
import 'package:soliciviajemoto/features/pago/ficha_pago.dart';
import 'package:soliciviajemoto/features/pago/mi_pago.dart';
import 'package:soliciviajemoto/features/pago/pago_guardado.dart';

enum VistaPago {
  cargando,

  /// Hace falta internet para saber a dónde se paga.
  sinRed,
  gratis,
  noToca,

  /// Debe, pero quien cobra aún no puso tarjeta o precio.
  sinCobro,

  /// Llegó una parte: cuánto falta.
  parte,

  /// Cuánto es y de qué banco es su tarjeta.
  banco,

  /// Por Transfermóvil o por código.
  forma,

  /// «Esto vas a hacer», con ese banco y esa forma.
  resumen,

  /// Por Transfermóvil: el paso por el que va.
  paso,

  /// Por código: entrar, decir que entró o transferir ([TramoCodigo]).
  codigo,

  /// «Otras formas», y a dónde lleva cada una.
  formas,
  copiar,
  otroTelefono,
  otraTarjeta,

  /// «¿Ya pagaste?».
  pregunta,

  /// PA5: no sabe si pagó. El servidor lo busca, o lo buscará en cuanto lo sepa.
  noSe,

  /// PA5: «No puedo ahora».
  luego,

  /// PA4: pegar el SMS o escribir el número.
  numero,

  /// PA4: sus últimas operaciones.
  buscar,

  /// Puso el número y falta que diga que es el suyo.
  revisar,
  mandando,

  /// Contestó y el servidor aún no lo sabe.
  guardado,

  /// Lo mismo, y además el teléfono no pudo escribirlo.
  noGuardado,

  /// El servidor no aceptó el aviso.
  negado,

  /// El servidor lo tiene y lo busca.
  esperando,
  rechazado,
  confirmado,

  /// Dijo que al final no pagó.
  cerrado;

  /// Enseña a dónde pagar: sin tarjeta o sin precio no se puede.
  bool get pagando => switch (this) {
    banco ||
    forma ||
    resumen ||
    paso ||
    codigo ||
    formas ||
    copiar ||
    otroTelefono ||
    otraTarjeta => true,
    _ => false,
  };
}

/// Por dónde va quien paga por código.
enum TramoCodigo { entrar, entraste, transferir }

/// Con los pasos que ya dio. [hayEntrar]: hace falta entrar en el banco antes de transferir. [dentro]: acaba de decir que entró.
/// Si fue hace rato se le pregunta: el banco lo saca solo.
TramoCodigo tramoCodigo(
  Set<String> hechos, {
  required bool hayEntrar,
  required bool dentro,
}) => !hayEntrar || dentro
    ? TramoCodigo.transferir
    : estuvoDentro(hechos) || hechos.contains(PasoPago.codigoEntrar)
    ? TramoCodigo.entraste
    : TramoCodigo.entrar;

/// Dijo alguna vez que entró en su banco.
bool estuvoDentro(Set<String> hechos) =>
    hechos.contains(PasoPago.codigoDentro) ||
    hechos.contains(PasoPago.codigoTransferir);

/// PA5, si le toca: dijo que no sabe, o que ahora no puede buscarlo, y nadie tiene su número. Un servidor que no dice si hace
/// falta confirmar es el de antes, y con él todo sigue como estaba.
VistaPago? _sinSaber(FichaPago f, MiPago? pago) {
  final luego = f.pasos.contains(PasoPago.luego);
  if (pago?.confirmacion == null || !f.sinNumero) return null;
  if (f.respuesta != RespuestaPago.noSe && !luego) return null;
  return luego ? VistaPago.luego : VistaPago.noSe;
}

/// [elegida]: a dónde quiso ir la persona. Se respeta mientras no haya algo más urgente que decirle. `sinRed`: ya contestó
/// «Todavía no» y falta ver la tarjeta, así que no se le pregunta otra vez. [entrada]: por dónde empieza a pagar, según lo que
/// ya eligió. [forma]: la que eligió; si no consta, la de sus pasos.
VistaPago vistaPago({
  required MiPago? pago,
  required PagoGuardado guardado,
  VistaPago? elegida,
  VistaPago entrada = VistaPago.banco,
  FormaPago? forma,
  bool cargando = false,
  bool sinRed = false,
  bool mandando = false,
  bool confirmado = false,
  bool adelantado = false,
}) {
  if (mandando) return VistaPago.mandando;
  if (confirmado) return VistaPago.confirmado;
  if (elegida == VistaPago.numero || elegida == VistaPago.buscar) {
    return elegida!;
  }
  final f = guardado.enCurso;
  if (f != null && f.aMedias) {
    if (f.porMandar) {
      return guardado.sinEscribir.contains(f.id)
          ? VistaPago.noGuardado
          : _sinSaber(f, pago) ?? VistaPago.guardado;
    }
    if (f.negado != null) return VistaPago.negado;
    if (f.numeroSinMandar) return VistaPago.revisar;
  }
  // El servidor ya tiene su pago: ni se le pregunta ni se le enseña a dónde pagar.
  if (guardado.enRevision || (pago?.enRevision ?? false)) {
    return (f != null && f.porBuscar ? _sinSaber(f, pago) : null) ??
        VistaPago.esperando;
  }
  if (elegida == VistaPago.pregunta || elegida == VistaPago.cerrado) {
    return elegida!;
  }
  final sePuede = pago?.sePuedePagar ?? false;
  if (sePuede && elegida != null && elegida.pagando) return elegida;
  if (f != null && f.aMedias) {
    // Pudo pagar y no consta: antes de nada se le pregunta, también sin internet.
    if (f.porPreguntar &&
        (f.salioAPagar || f.respuesta != null) &&
        elegida != VistaPago.sinRed) {
      return VistaPago.pregunta;
    }
    if (sePuede && f.pasos.isNotEmpty) {
      if (f.desdeOtro) return VistaPago.otroTelefono;
      final porCodigo = forma == null
          ? f.porCodigo
          : forma == FormaPago.codigo;
      // Sin saber su banco no hay pasos que enseñarle: los datos sueltos valen para cualquiera.
      return switch ((porCodigo, entrada == VistaPago.banco)) {
        (true, true) => VistaPago.banco,
        (true, false) => VistaPago.codigo,
        (false, true) => VistaPago.copiar,
        (false, false) => VistaPago.paso,
      };
    }
  }
  if (pago == null) return cargando ? VistaPago.cargando : VistaPago.sinRed;
  if (pago.rechazado) return VistaPago.rechazado;
  if (pago.gratis) return VistaPago.gratis;
  if (pago.partes != null && (elegida == null || cargando)) {
    return VistaPago.parte;
  }
  if (!pago.debe && !adelantado) return VistaPago.noToca;
  // Antes de enseñarle a dónde pagar: quizá ya pagó en el otro.
  if (sePuede) {
    return f != null && f.empezadaFuera
        ? VistaPago.pregunta
        : entrada;
  }
  // Si no hay tarjeta guardada, que falte no dice nada hasta preguntar.
  return cargando
      ? VistaPago.cargando
      : sinRed
      ? VistaPago.sinRed
      : VistaPago.sinCobro;
}
