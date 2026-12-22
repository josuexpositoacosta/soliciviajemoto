import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/features/lugares/guardar_lugar_pantalla.dart';
import 'package:soliciviajemoto/features/lugares/mis_lugares.dart';
import 'package:soliciviajemoto/features/lugares/mis_lugares_pantalla.dart';
import 'package:soliciviajemoto/features/lugares/pedir_a.dart';

/// Casa, Trabajo, los demás y lo último pedido, a un toque de Pedir.
class AccesosRapidos extends ConsumerWidget {
  const new({super.key, this.cerca});

  final LatLng? cerca;

  /// Aquí solo lo más usado: el resto está en «Mis lugares».
  static const _maxOtros = 3;
  static const _maxRecientes = 2;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mios = ref.watch(misLugaresProvider).value ?? const MisLugares();
    final ultimo = mios.recientes.firstOrNull;
    final recientes = mios.recientes
        .skip(1)
        .where((r) => !mios.guardados.any((g) => g.lugar.punto == r.punto))
        .take(_maxRecientes);
    return Wrap(
      spacing: Medidas.s,
      runSpacing: Medidas.s,
      children: [
        for (final clase in [ClaseLugar.casa, ClaseLugar.trabajo])
          if (mios.de(clase) case final g?)
            _chip(context, ref, g)
          else
            ChipOpcion(
              key: Key('acceso-anadir-${clase.name}'),
              texto: 'Añadir ${clase.nombre.toLowerCase()}',
              icono: Icons.add,
              seleccionado: false,
              alPulsar: () => GuardarLugarPantalla.abrir(
                context,
                clase: clase,
                cerca: cerca,
              ),
            ),
        for (final g in mios.otros.take(_maxOtros)) _chip(context, ref, g),
        if (ultimo != null)
          ChipOpcion(
            key: const Key('pedir-otra-vez'),
            texto: 'Pedir otra vez: ${ultimo.texto}',
            icono: Icons.replay,
            seleccionado: false,
            alPulsar: () => pedirA(context, ref, ultimo, otraVez: true),
          ),
        for (final r in recientes)
          ChipOpcion(
            texto: r.texto,
            icono: Icons.history,
            seleccionado: false,
            alPulsar: () => pedirA(context, ref, r),
          ),
        ChipOpcion(
          key: const Key('mis-lugares'),
          texto: 'Mis lugares',
          icono: Icons.bookmarks,
          seleccionado: false,
          alPulsar: () => MisLugaresPantalla.abrir(context, ref, cerca: cerca),
        ),
      ],
    );
  }

  Widget _chip(BuildContext context, WidgetRef ref, LugarGuardado g) =>
      ChipOpcion(
        key: Key('acceso-${g.etiqueta}'),
        texto: g.etiqueta,
        icono: g.clase.icono,
        seleccionado: false,
        alPulsar: () => pedirA(context, ref, g.destino),
      );
}
