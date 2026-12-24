/// Lo que recuerda que falta comprobar el número: el aviso del inicio y la fila del perfil.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/core/ui/fila.dart';
import 'package:soliciviajemoto/features/numero/numero.dart';
import 'package:soliciviajemoto/features/numero/numero_pantalla.dart';
import 'package:soliciviajemoto/features/pedidos/formato.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart';

const _titulo = 'Comprueba tu número';

/// «antes del 6 de julio», solo si aún está a tiempo.
String? _plazo(Numero n, DateTime ahora) {
  final antes = n.antes;
  return n.estado.porMandar && antes != null && antes.isAfter(ahora)
      ? 'antes del ${fechaLargaTexto(antes, ahora)}'
      : null;
}

/// El aviso discreto del inicio del conductor: una línea.
class AvisoNumero extends ConsumerWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final n = ref.watch(numeroProvider).value;
    if (n == null) return const SizedBox.shrink();
    final plazo = _plazo(n, ref.read(relojProvider)());
    return EnlaceAccion(
      key: const Key('aviso-numero'),
      texto: n.estado == EstadoNumero.enRevision
          ? 'Tu número: lo estamos revisando'
          : [_titulo, ?plazo].join(', '),
      icono: Icons.sms,
      alPulsar: () => NumeroPantalla.abrir(context),
    );
  }
}

/// La fila del perfil.
class FilaNumero extends ConsumerWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final n = ref.watch(numeroProvider).value;
    if (n == null) return const SizedBox.shrink();
    final plazo = _plazo(n, ref.read(relojProvider)());
    return FilaAccion(
      key: const Key('boton-numero'),
      icono: Icons.sms,
      titulo: _titulo,
      detalle: switch (n.estado) {
        EstadoNumero.enRevision => 'Lo estamos revisando',
        EstadoNumero.deOtraCuenta => 'Mira qué puedes hacer',
        _ =>
          plazo == null
              ? 'Con un SMS'
              : '${plazo[0].toUpperCase()}${plazo.substring(1)}',
      },
      alPulsar: () => NumeroPantalla.abrir(context),
    );
  }
}
