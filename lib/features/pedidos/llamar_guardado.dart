import 'package:flutter/material.dart';
import 'package:soliciviajemoto/core/ui/cabecera.dart';
import 'package:soliciviajemoto/features/conductores/mis_conductores_vista.dart';

/// Los conductores guardados, encima del pedido, para llamar sin internet. Sale lo que hay en el teléfono: abrirla no
/// consulta nada.
void abrirGuardados(BuildContext context) => Navigator.of(context)
    .push(
      MaterialPageRoute<void>(
        builder: (_) => const Scaffold(
          body: SafeArea(
            child: Column(
              children: [
                Cabecera(titulo: 'Llamar a un conductor'),
                Expanded(child: MisConductores()),
              ],
            ),
          ),
        ),
      ),
    )
    .ignore();
