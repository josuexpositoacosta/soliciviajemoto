/// «Más servicios»: la entrada a lo nuevo desde el inicio. Hoy solo son los negocios; sin ellos encendidos no sale.
library;

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:soliciviajemoto/core/router/rutas.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';

void abrirServicios(BuildContext context) =>
    context.push(Rutas.negocios).ignore();

/// Junto a «Pedir viaje».
class BotonServicios extends StatelessWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    final radio = BorderRadius.circular(Medidas.radioControl);
    return Material(
      color: p.superficieAlta,
      borderRadius: radio,
      child: InkWell(
        key: const Key('mas-servicios'),
        borderRadius: radio,
        onTap: () => abrirServicios(context),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: Medidas.altoControl),
          child: const Padding(
            padding: EdgeInsets.all(Medidas.xs),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.apps, size: 22),
                // Se encoge antes que partir «servicios».
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    'Más\nservicios',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: Letra.mini,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
