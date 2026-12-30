import 'package:flutter/material.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/features/cerca/cerca.dart';
import 'package:soliciviajemoto/features/perfil/transporte.dart';

/// Hasta dónde y qué transportes se ven. Filtra lo que ya está en el teléfono: cambiarlo no gasta datos.
class FiltrosCerca extends StatelessWidget {
  const new({
    required this.filtro,
    required this.hay,
    required this.alCambiar,
    super.key,
  });

  final FiltroCerca filtro;

  /// Los tipos de los conductores que se conocen: de los demás no hay nada que enseñar.
  final Set<TipoTransporte> hay;
  final ValueChanged<FiltroCerca> alCambiar;

  @override
  Widget build(BuildContext context) {
    final tipos = [
      for (final t in TipoTransporte.values)
        // El puesto sale siempre: si no, no se podría quitar.
        if (hay.contains(t) || filtro.tipos.contains(t)) t,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Fila(
          key: const Key('filtro-distancia'),
          children: [
            // De la que más enseña a la que menos: la de siempre se ve sin deslizar.
            for (final m in filtro.paradas.reversed)
              ChipOpcion(
                key: Key('hasta-$m'),
                texto: distanciaCorta(m),
                descripcion: 'Hasta ${distanciaCorta(m)}',
                icono: filtro.metros == m ? Icons.check : null,
                seleccionado: filtro.metros == m,
                alPulsar: () => alCambiar(filtro.con(metros: m)),
              ),
          ],
        ),
        if (tipos.length > 1 || filtro.tipos.isNotEmpty) ...[
          const SizedBox(height: Medidas.xs),
          _Fila(
            key: const Key('fila-tipos'),
            children: [
              ChipOpcion(
                key: const Key('filtro-todos'),
                texto: 'Todos',
                icono: filtro.tipos.isEmpty ? Icons.check : Icons.commute,
                seleccionado: filtro.tipos.isEmpty,
                alPulsar: () => alCambiar(
                  FiltroCerca(tope: filtro.tope, metros: filtro.metros),
                ),
              ),
              for (final t in tipos)
                ChipOpcion(
                  key: Key('filtro-${t.name}'),
                  texto: t.nombre,
                  icono: filtro.tipos.contains(t) ? Icons.check : t.icono,
                  seleccionado: filtro.tipos.contains(t),
                  alPulsar: () => alCambiar(filtro.con(alternar: t)),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

/// Fichas en una línea que se desliza: en varias, la lista quedaría fuera de la vista.
class _Fila extends StatelessWidget {
  const new({required this.children, super.key});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    child: Row(spacing: Medidas.s, children: children),
  );
}

/// «500 m», «2 km»: sin decimales, son cifras redondas.
String distanciaCorta(int metros) =>
    metros < 1000 ? '$metros m' : '${metros ~/ 1000} km';
