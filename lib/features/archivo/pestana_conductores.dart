import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/core/ayuda/boton_ayuda.dart';
import 'package:soliciviajemoto/core/ayuda/pasos.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/features/archivo/archivo_viajes.dart';
import 'package:soliciviajemoto/features/archivo/lista_viajes.dart';
import 'package:soliciviajemoto/features/conductores/mis_conductores.dart';
import 'package:soliciviajemoto/features/conductores/mis_conductores_vista.dart';

/// La pestaña «Conductores» del cliente: «Mis conductores» y sus viajes pasados.
class PestanaConductores extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<PestanaConductores> createState() => _PestanaConductoresState();
}

class _PestanaConductoresState extends ConsumerState<PestanaConductores> {
  bool _viajes = false;

  @override
  Widget build(BuildContext context) => SafeArea(
    bottom: false,
    child: Column(
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: Medidas.anchoMaximo),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              Medidas.m,
              Medidas.s,
              Medidas.m,
              0,
            ),
            child: Segmentado<bool>(
              key: const Key('conductores-o-viajes'),
              opciones: const [
                (valor: false, texto: 'Conductores', icono: null),
                (valor: true, texto: 'Viajes', icono: null),
              ],
              valor: _viajes,
              alCambiar: (v) {
                setState(() => _viajes = v);
                // Pudo guardar a uno desde un viaje.
                if (!v) {
                  unawaited(ref.read(misConductoresProvider.notifier).abrir());
                }
              },
            ),
          ),
        ),
        Expanded(
          child: IndexedStack(
            index: _viajes ? 1 : 0,
            sizing: StackFit.expand,
            children: const [MisConductores(), _MisViajes()],
          ),
        ),
      ],
    ),
  );
}

class _MisViajes extends ConsumerWidget {
  const new();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cargando = ref.watch(archivoProvider.select((e) => e.cargando));
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: Medidas.anchoMaximo),
        child: CustomScrollView(
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.all(Medidas.m),
              sliver: SliverMainAxisGroup(
                slivers: [
                  SliverToBoxAdapter(
                    child: Column(
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Semantics(
                                header: true,
                                child: Text(
                                  'Mis viajes',
                                  style: Theme.of(
                                    context,
                                  ).textTheme.headlineSmall,
                                ),
                              ),
                            ),
                            if (!cargando)
                              BotonRedondo(
                                key: const Key('actualizar-viajes'),
                                icono: Icons.refresh,
                                descripcion: 'Actualizar',
                                alPulsar: () => unawaited(
                                  ref
                                      .read(archivoProvider.notifier)
                                      .actualizar(),
                                ),
                              ),
                            const SizedBox(width: Medidas.s),
                            const BotonAyuda(
                              guia: guiaMisViajes,
                              vidrio: false,
                            ),
                          ],
                        ),
                        const SizedBox(height: Medidas.sm),
                      ],
                    ),
                  ),
                  const ListaViajes(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
