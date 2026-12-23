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
  const new({super.key, this.cerca, this.enFila = false});

  final LatLng? cerca;

  /// Todos en una fila que se desplaza, con textos cortos: sobre el mapa cada línea cuenta.
  final bool enFila;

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
    final lugares = ChipOpcion(
      key: const Key('mis-lugares'),
      texto: enFila ? 'Lugares' : 'Mis lugares',
      descripcion: 'Mis lugares',
      icono: Icons.bookmarks,
      seleccionado: false,
      alPulsar: () => MisLugaresPantalla.abrir(context, ref, cerca: cerca),
    );
    final accesos = [
      for (final clase in [ClaseLugar.casa, ClaseLugar.trabajo])
        if (mios.de(clase) case final g?)
          _chip(context, ref, g)
        else
          ChipOpcion(
            key: Key('acceso-anadir-${clase.name}'),
            texto: enFila
                ? clase.nombre
                : 'Añadir ${clase.nombre.toLowerCase()}',
            descripcion: 'Añadir ${clase.nombre.toLowerCase()}',
            // Con un «+»: se distingue de la que ya está guardada.
            icono: !enFila
                ? Icons.add
                : clase == ClaseLugar.casa
                ? Icons.add_home
                : Icons.add_business,
            seleccionado: false,
            alPulsar: () =>
                GuardarLugarPantalla.abrir(context, clase: clase, cerca: cerca),
          ),
      // En la fila, donde se ve sin desplazarla: los lleva a todos.
      if (enFila) lugares,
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
      if (!enFila) lugares,
    ];
    if (!enFila) {
      return Wrap(spacing: Medidas.s, runSpacing: Medidas.s, children: accesos);
    }
    // Un sitio de nombre muy largo pasa a otra línea antes que ocupar más de una pantalla.
    final maximo = MediaQuery.sizeOf(context).width - 2 * Medidas.m;
    return SingleChildScrollView(
      key: const Key('fila-accesos'),
      scrollDirection: Axis.horizontal,
      // Se ve pasar hasta el borde de la pantalla: así se nota que hay más.
      clipBehavior: Clip.none,
      child: Row(
        children: [
          for (final (i, acceso) in accesos.indexed) ...[
            if (i > 0) const SizedBox(width: Medidas.s),
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: maximo),
              child: acceso,
            ),
          ],
        ],
      ),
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
