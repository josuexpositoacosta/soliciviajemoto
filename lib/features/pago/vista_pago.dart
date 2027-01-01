/// Qué se ve en «Tu pago» en cada momento (docs/17, «Un solo camino para volver»). Lógica pura: con lo que sabe el servidor y lo
/// que quedó escrito en el teléfono sale siempre el mismo sitio, también tras apagarse.
library;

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

  /// PA1, paso 1: cuánto es y qué va a pasar.
  prepara,

  /// PA1, paso 2: «Así se rellena».
  rellena,

  /// PA2, paso 2: por código.
  codigo,

  /// PA1, paso 2: el QR, para pagar desde otro teléfono.
  otroTelefono,

  /// Paso 3: «¿Llegaste a pagar?».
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
  confirmado;

  /// El paso de la barra. 5: los cuatro, hechos. null: no se está pagando.
  int? get paso => switch (this) {
    cargando || gratis || noToca || sinCobro => null,
    sinRed || prepara => 1,
    rellena || codigo || otroTelefono => 2,
    pregunta || noSe => 3,
    confirmado => 5,
    _ => 4,
  };
}

/// PA5, si le toca: dijo que no sabe, o que ahora no puede buscarlo, y nadie tiene su número. Un servidor que no dice si hace
/// falta confirmar es el de antes, y con él todo sigue como estaba.
VistaPago? _sinSaber(FichaPago f, MiPago? pago) {
  final luego = f.pasos.contains(PasoPago.luego);
  if (pago?.confirmacion == null || !f.sinNumero) return null;
  if (f.respuesta != RespuestaPago.noSe && !luego) return null;
  return luego ? VistaPago.luego : VistaPago.noSe;
}

/// [elegida]: a dónde quiso ir la persona. Se respeta mientras no haya algo más urgente que decirle. `sinRed`: ya contestó
/// «Todavía no» y falta ver la tarjeta, así que no se le pregunta otra vez.
VistaPago vistaPago({
  required MiPago? pago,
  required PagoGuardado guardado,
  VistaPago? elegida,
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
  if (elegida == VistaPago.pregunta) return VistaPago.pregunta;
  final sePuede = pago?.sePuedePagar ?? false;
  if (sePuede &&
      const {
        VistaPago.prepara,
        VistaPago.rellena,
        VistaPago.codigo,
        VistaPago.otroTelefono,
      }.contains(elegida)) {
    return elegida!;
  }
  if (f != null && f.aMedias) {
    // Pudo pagar y no consta: antes de nada se le pregunta, también sin internet.
    if (f.porPreguntar &&
        (f.salioAPagar || f.respuesta != null) &&
        elegida != VistaPago.sinRed) {
      return VistaPago.pregunta;
    }
    if (sePuede && f.pasos.isNotEmpty) {
      return f.porCodigo
          ? VistaPago.codigo
          : f.desdeOtro
          ? VistaPago.otroTelefono
          : VistaPago.rellena;
    }
  }
  if (pago == null) return cargando ? VistaPago.cargando : VistaPago.sinRed;
  if (pago.rechazado) return VistaPago.rechazado;
  if (pago.gratis) return VistaPago.gratis;
  if (!pago.debe && !adelantado) return VistaPago.noToca;
  // Antes de enseñarle a dónde pagar: quizá ya pagó en el otro.
  if (sePuede) {
    return f != null && f.empezadaFuera
        ? VistaPago.pregunta
        : VistaPago.prepara;
  }
  // Si no hay tarjeta guardada, que falte no dice nada hasta preguntar.
  return cargando
      ? VistaPago.cargando
      : sinRed
      ? VistaPago.sinRed
      : VistaPago.sinCobro;
}
