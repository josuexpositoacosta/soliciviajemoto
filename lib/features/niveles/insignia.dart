import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/features/funciones/funciones.dart';
import 'package:soliciviajemoto/features/niveles/nivel.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart';

/// El nivel de un conductor junto a su nombre. Con la función apagada no sale, aunque quede una ficha guardada con él.
class InsigniaNivel extends ConsumerWidget {
  const new(this.nombre, {super.key});

  final String nombre;

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      ref.watch(funcionesProvider.select((f) => f.niveles))
      ? Padding(
          padding: const EdgeInsets.only(top: Medidas.xs),
          child: Etiqueta(
            texto: nombre,
            icono: Icons.workspace_premium,
            tono: Tono.primario,
          ),
        )
      : const SizedBox.shrink();
}

/// «Enseñar mi insignia», en «Lo que ven los clientes» y en «Mi nivel». En el primer nivel no hay insignia que ocultar.
class InterruptorInsignia extends ConsumerStatefulWidget {
  const new({
    super.key,
    this.relleno = const EdgeInsets.all(Medidas.m),
    this.corto = false,
  });

  final EdgeInsets relleno;

  /// En el perfil: título corto y, encendido, sin explicación.
  final bool corto;

  @override
  ConsumerState<InterruptorInsignia> createState() =>
      _InterruptorInsigniaState();
}

class _InterruptorInsigniaState extends ConsumerState<InterruptorInsignia> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(ref.read(nivelProvider.notifier).alVer());
    });
  }

  @override
  Widget build(BuildContext context) {
    final estado = ref.watch(nivelProvider);
    final datos = estado.datos;
    if (datos == null || datos.nivel == 1) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FilaInterruptor(
          key: const Key('interruptor-insignia'),
          titulo: widget.corto ? 'Mi insignia' : 'Enseñar mi insignia',
          icono: widget.corto ? Icons.workspace_premium : null,
          detalle: estado.ensena
              ? (widget.corto
                    ? null
                    : 'Los clientes ven «${datos.nombre}» junto a tu nombre')
              : estado.porOcultar
              ? 'Oculta. Falta enviarlo: se manda al volver la conexión'
              : 'Oculta: los clientes no la ven',
          valor: estado.ensena,
          cambiando: estado.cambiando,
          relleno: widget.relleno,
          alCambiar: (si) =>
              unawaited(ref.read(nivelProvider.notifier).ensenar(si: si)),
        ),
        if (estado.falloInsignia case final fallo?)
          Nota(
            key: const Key('fallo-insignia'),
            texto: 'Sigue oculta. $fallo',
            icono: Icons.error,
            tono: TonoNota.error,
          ),
      ],
    );
  }
}
