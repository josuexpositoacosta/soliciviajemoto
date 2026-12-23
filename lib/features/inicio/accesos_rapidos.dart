import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/features/inicio/mapa_cerca.dart';
import 'package:soliciviajemoto/features/lugares/guardar_lugar_pantalla.dart';
import 'package:soliciviajemoto/features/lugares/mis_lugares.dart';
import 'package:soliciviajemoto/features/lugares/pedir_a.dart';

/// Debajo del buscador: Casa y Trabajo, a un toque de Pedir, y los filtros. Los demás lugares y los últimos destinos están
/// en el buscador.
class AccesosRapidos extends ConsumerWidget {
  const new({
    required this.filtrando,
    required this.alFiltrar,
    super.key,
    this.cerca,
  });

  final LatLng? cerca;

  /// Hay filtros puestos: el botón lo dice, porque pueden faltar conductores en el mapa.
  final bool filtrando;
  final VoidCallback alFiltrar;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mios = ref.watch(misLugaresProvider).value ?? const MisLugares();
    final p = Paleta.de(context);
    return Row(
      children: [
        // Los nombres se desplazan si no caben; los filtros se ven siempre.
        Flexible(
          child: SingleChildScrollView(
            key: const Key('fila-accesos'),
            scrollDirection: Axis.horizontal,
            clipBehavior: Clip.none,
            child: Row(
              children: [
                for (final clase in [ClaseLugar.casa, ClaseLugar.trabajo]) ...[
                  if (mios.de(clase) case final g?)
                    PildoraMapa(
                      key: Key('acceso-${g.etiqueta}'),
                      texto: g.etiqueta,
                      icono: clase.icono,
                      color: p.primarioTexto,
                      ayuda: 'Pedir un viaje allí',
                      alPulsar: () => pedirA(context, ref, g.destino),
                    )
                  else
                    PildoraMapa(
                      key: Key('acceso-anadir-${clase.name}'),
                      texto: clase == ClaseLugar.casa
                          ? 'Añadir casa'
                          : clase.nombre,
                      descripcion: 'Añadir ${clase.nombre.toLowerCase()}',
                      icono: Icons.add,
                      color: p.primarioTexto,
                      ayuda: 'Guardarlo para pedir con un toque',
                      alPulsar: () => GuardarLugarPantalla.abrir(
                        context,
                        clase: clase,
                        cerca: cerca,
                      ),
                    ),
                  const SizedBox(width: Medidas.s),
                ],
              ],
            ),
          ),
        ),
        _BotonFiltros(filtrando: filtrando, alPulsar: alFiltrar),
      ],
    );
  }
}

class _BotonFiltros extends StatelessWidget {
  const new({required this.filtrando, required this.alPulsar});

  final bool filtrando;
  final VoidCallback alPulsar;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    final texto = filtrando
        ? 'Filtrar conductores. Hay filtros puestos'
        : 'Filtrar conductores';
    return Tooltip(
      message: texto,
      excludeFromSemantics: true,
      child: Semantics(
        button: true,
        label: texto,
        child: DecoratedBox(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            boxShadow: p.sombraElevada,
          ),
          child: Material(
            color: filtrando ? Colores.primario : p.superficie,
            shape: CircleBorder(side: BorderSide(color: p.borde)),
            child: InkWell(
              key: const Key('abrir-filtros'),
              customBorder: const CircleBorder(),
              onTap: alPulsar,
              child: SizedBox.square(
                dimension: Medidas.altoToque,
                child: Icon(
                  Icons.tune,
                  size: 22,
                  color: filtrando ? Colores.sobrePrimario : p.texto,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
