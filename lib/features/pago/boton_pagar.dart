import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/features/licencia/licencia.dart';
import 'package:soliciviajemoto/features/pago/pagar_pantalla.dart';
import 'package:soliciviajemoto/features/pago/pago_guardado.dart';

/// El botón que lleva a «Pagar mi plan», diciendo en qué va: por pagar, a medias o en revisión.
class BotonPagar extends ConsumerWidget {
  const new({super.key, this.tipo = TipoBoton.primario});

  final TipoBoton tipo;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final guardado = ref.watch(pagoGuardadoProvider);
    // Con la app recién instalada, de su pago solo se sabe por la licencia.
    final esperando = ref.watch(
      licenciaProvider.select((l) => l.value?.esperando ?? false),
    );
    return Boton(
      key: const Key('pagar-mi-plan'),
      texto: guardado.enRevision || esperando
          ? 'Ver mi pago'
          : guardado.aMedias
          ? 'Seguir pagando'
          : PagarPantalla.titulo,
      icono: Icons.payments,
      tipo: tipo,
      alPulsar: () => PagarPantalla.abrir(context),
    );
  }
}
