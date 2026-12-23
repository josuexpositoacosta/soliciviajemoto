import 'package:flutter/material.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/barra_pasos.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/features/cerca/cerca.dart';
import 'package:soliciviajemoto/features/perfil/transporte.dart';

/// Hasta dónde y qué transportes se ven. Filtra lo que ya está en el teléfono: moverlo no gasta datos.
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
    final paso = FiltroCerca.paradas.indexOf(filtro.metros);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        BarraPasos(
          key: const Key('barra-distancia'),
          etiqueta: 'Ver hasta',
          textos: [for (final m in FiltroCerca.paradas) distanciaCorta(m)],
          paso: paso < 0 ? FiltroCerca.paradas.length - 1 : paso,
          menos: 'Más cerca',
          mas: 'Más lejos',
          alCambiar: (i) =>
              alCambiar(filtro.con(metros: FiltroCerca.paradas[i])),
        ),
        if (tipos.length > 1 || filtro.tipos.isNotEmpty) ...[
          const SizedBox(height: Medidas.s),
          SingleChildScrollView(
            key: const Key('fila-tipos'),
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                ChipOpcion(
                  key: const Key('filtro-todos'),
                  texto: 'Todos',
                  icono: filtro.tipos.isEmpty ? Icons.check : Icons.commute,
                  seleccionado: filtro.tipos.isEmpty,
                  alPulsar: () => alCambiar(FiltroCerca(metros: filtro.metros)),
                ),
                for (final t in tipos) ...[
                  const SizedBox(width: Medidas.s),
                  ChipOpcion(
                    key: Key('filtro-${t.name}'),
                    texto: t.nombre,
                    icono: filtro.tipos.contains(t) ? Icons.check : t.icono,
                    seleccionado: filtro.tipos.contains(t),
                    alPulsar: () => alCambiar(filtro.con(alternar: t)),
                  ),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }
}

/// «500 m», «2 km»: sin decimales, son cifras redondas.
String distanciaCorta(int metros) =>
    metros < 1000 ? '$metros m' : '${metros ~/ 1000} km';
