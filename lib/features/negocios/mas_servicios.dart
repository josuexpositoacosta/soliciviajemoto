/// «Más servicios»: la entrada única a lo nuevo desde el inicio. Sin nada encendido no sale; con una sola cosa la abre.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:soliciviajemoto/core/router/rutas.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/fila.dart';
import 'package:soliciviajemoto/features/funciones/funciones.dart';
import 'package:soliciviajemoto/features/lugares/pedir_a.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';

void _abrirNegocios(BuildContext context) =>
    context.push(Rutas.negocios).ignore();

/// El cliente con domicilio encendido elige; si solo están los negocios, se abren.
Future<void> abrirServicios(BuildContext context, WidgetRef ref) async {
  final domicilio =
      ref.read(funcionesProvider).domicilio != null &&
      ref.read(perfilProvider).value?.rol != Rol.conductor;
  if (!domicilio) return _abrirNegocios(context);
  final pedir = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (hoja) => SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(Medidas.m, 0, Medidas.m, Medidas.m),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Más servicios', style: Theme.of(hoja).textTheme.titleLarge),
          const SizedBox(height: Medidas.s),
          ListaFilas(
            filas: [
              FilaAccion(
                key: const Key('servicio-domicilio'),
                icono: Icons.inventory_2,
                titulo: 'Domicilio',
                detalle: 'Manda o recibe algo',
                alPulsar: () => Navigator.of(hoja).pop(true),
              ),
              FilaAccion(
                key: const Key('servicio-negocios'),
                icono: Icons.storefront,
                titulo: 'Negocios',
                detalle: 'Mecánicos, comida y tiendas',
                alPulsar: () => Navigator.of(hoja).pop(false),
              ),
            ],
          ),
        ],
      ),
    ),
  );
  if (pedir == null || !context.mounted) return;
  if (!pedir) return _abrirNegocios(context);
  pedirCon(context, ref, (b) => b.pideDomicilio = true);
}

/// Junto a «Pedir viaje».
class BotonServicios extends ConsumerWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = Paleta.de(context);
    final radio = BorderRadius.circular(Medidas.radioControl);
    return Material(
      color: p.superficieAlta,
      borderRadius: radio,
      child: InkWell(
        key: const Key('mas-servicios'),
        borderRadius: radio,
        onTap: () => abrirServicios(context, ref),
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
