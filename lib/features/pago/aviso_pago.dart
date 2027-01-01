import 'package:flutter/material.dart';
import 'package:soliciviajemoto/features/pago/ficha_pago.dart';
import 'package:soliciviajemoto/features/pago/mis_pagos_pantalla.dart';
import 'package:soliciviajemoto/features/pago/pagar_pantalla.dart';
import 'package:soliciviajemoto/features/pago/pago_guardado.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart';

/// Lo que le queda por hacer con su pago, para el inicio y «Mi plan». Una sola cosa a la vez. Dice lo mismo que el aviso del
/// teléfono, que puede no salir.
enum FranjaPago {
  sinMandar('Pago sin mandar'),
  contestar('¿Llegaste a pagar?'),
  porBuscar('Falta encontrar tu pago');

  new(this.corto);

  /// null: nada, o ya no depende de él. [ahora]: la hora del teléfono, solo para saber si ya tocaba recordárselo.
  static FranjaPago? de(PagoGuardado guardado, DateTime ahora) {
    final pendientes = guardado.pendientes;
    if (pendientes.any((f) => f.sinMandar)) return sinMandar;
    if (pendientes.isNotEmpty) return contestar;
    final f = guardado.enCurso;
    if (f == null || !f.porBuscar) return null;
    final yaToca = !(f.recordar?.isAfter(ahora) ?? true);
    return f.respuesta == RespuestaPago.noSe || yaToca ? porBuscar : null;
  }

  final String corto;
}

/// La franja del inicio. Con un viaje delante no se pone.
class AvisoPago extends StatelessWidget {
  const new(this.franja, {super.key});

  final FranjaPago franja;

  @override
  Widget build(BuildContext context) {
    final (texto, icono, boton, abrir) = switch (franja) {
      FranjaPago.sinMandar => (
        'Pago sin mandar. Está guardado: no pagues otra vez.',
        Icons.cloud_off,
        'Ver mis pagos',
        MisPagosPantalla.abrir,
      ),
      FranjaPago.contestar => (
        '¿Llegaste a pagar? Dínoslo aquí.',
        Icons.help,
        'Terminar mi pago',
        PagarPantalla.abrir,
      ),
      FranjaPago.porBuscar => (
        'Buscamos tu pago. Ayúdanos a encontrarlo: no pagues otra vez.',
        Icons.search,
        'Buscar mi pago',
        PagarPantalla.abrir,
      ),
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Mucha gente toca el recuadro. TalkBack tiene el enlace de debajo, que hace lo mismo.
        GestureDetector(
          excludeFromSemantics: true,
          onTap: () => abrir(context),
          child: Nota(
            key: const Key('aviso-pago'),
            texto: texto,
            icono: icono,
            tono: TonoNota.aviso,
          ),
        ),
        EnlaceAccion(
          key: const Key('aviso-pagar'),
          texto: boton,
          icono: Icons.arrow_forward,
          alPulsar: () => abrir(context),
        ),
      ],
    );
  }
}
