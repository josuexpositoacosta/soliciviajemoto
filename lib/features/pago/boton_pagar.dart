import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/features/licencia/licencia.dart';
import 'package:soliciviajemoto/features/pago/en_espera.dart';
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
    final (esperando, empezado) = ref.watch(
      licenciaProvider.select((v) {
        final l = v.value;
        final enOtro = l != null && !l.esteTelefono;
        final loTiene = l?.espera?.loTiene ?? false;
        return (
          (l?.esperando ?? false) ||
              enOtro && loTiene ||
              l?.enPausaPor == 'pago_en_revision',
          enOtro && l.espera?.paso == PasoEspera.empezado,
        );
      }),
    );
    return Boton(
      key: const Key('pagar-mi-plan'),
      texto: guardado.enRevision || esperando
          ? 'Ver mi pago'
          : guardado.aMedias || empezado
          ? 'Seguir pagando'
          : PagarPantalla.titulo,
      icono: Icons.payments,
      tipo: tipo,
      alPulsar: () => PagarPantalla.abrir(
        context,
        adelantado:
            ref
                .read(licenciaProvider)
                .value
                ?.antesDelCobro(ref.read(relojProvider)()) ??
            false,
      ),
    );
  }
}
