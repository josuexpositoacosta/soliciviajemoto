import 'package:flutter/material.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';

/// Por dónde va el alta. El cliente tiene dos pasos y el conductor, tres: antes de elegir no se sabe ([total] null).
class PasoRegistro extends StatelessWidget {
  const new({required this.paso, super.key, this.total});

  final int paso;
  final int? total;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      // El texto ya lo dice.
      ExcludeSemantics(
        child: ProgresoPasos(paso: paso, total: total ?? 3),
      ),
      const SizedBox(height: Medidas.s),
      Text(
        total == null ? 'Paso $paso' : 'Paso $paso de $total',
        style: TextStyle(
          fontSize: Letra.pequeno,
          fontWeight: FontWeight.w600,
          color: Paleta.de(context).tenue,
        ),
      ),
    ],
  );
}
