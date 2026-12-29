/// «Más servicios»: la entrada a lo nuevo desde el inicio. Los negocios, para todos; las actividades, solo para el conductor.
/// Sin nada encendido no sale.
library;

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:soliciviajemoto/core/router/rutas.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_viaje.dart'
    show letraMuyGrande;

/// Los del conductor. Con uno solo se abre directamente; con los dos, se elige.
Future<void> abrirServiciosConductor(
  BuildContext context, {
  required bool negocios,
  required bool actividades,
}) async {
  final ruta = negocios && actividades
      ? await abrirHoja<String>(
          context,
          titulo: 'Más servicios',
          cuerpo: (context, _) => const _Cuadros(),
          pie: (context) => [
            Boton(
              key: const Key('cerrar-servicios'),
              texto: 'Cerrar',
              tipo: TipoBoton.tonal,
              alPulsar: () => Navigator.of(context).pop(),
            ),
          ],
        )
      : negocios
      ? Rutas.negocios
      : Rutas.actividades;
  if (ruta != null && context.mounted) context.push(ruta).ignore();
}

class _Cuadros extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) {
    const negocios = _Cuadro(
      key: Key('servicio-negocios'),
      ruta: Rutas.negocios,
      icono: Icons.storefront,
      titulo: 'Negocios',
      detalle: 'Mecánicos, piezas y comida',
    );
    const actividades = _Cuadro(
      key: Key('servicio-actividades'),
      ruta: Rutas.actividades,
      icono: Icons.celebration,
      titulo: 'Actividades',
      detalle: 'Dónde hay gente hoy',
    );
    // Con la letra muy grande no caben al lado sin partir las palabras.
    return letraMuyGrande(context)
        ? const Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              negocios,
              SizedBox(height: Medidas.sm),
              actividades,
            ],
          )
        : const IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: negocios),
                SizedBox(width: Medidas.sm),
                Expanded(child: actividades),
              ],
            ),
          );
  }
}

class _Cuadro extends StatelessWidget {
  const new({
    required this.ruta,
    required this.icono,
    required this.titulo,
    required this.detalle,
    super.key,
  });

  final String ruta;
  final IconData icono;
  final String titulo;
  final String detalle;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    final radio = BorderRadius.circular(Medidas.radioTarjeta);
    return Semantics(
      container: true,
      button: true,
      child: Material(
        color: p.superficieAlta,
        borderRadius: radio,
        child: InkWell(
          borderRadius: radio,
          onTap: () => Navigator.of(context).pop(ruta),
          child: Padding(
            padding: const EdgeInsets.all(Medidas.sm),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(icono, size: 28, color: p.primarioTexto),
                const SizedBox(height: Medidas.xs),
                Text(
                  titulo,
                  style: const TextStyle(
                    fontSize: Letra.grande,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: Medidas.xxs),
                Text(
                  detalle,
                  style: TextStyle(fontSize: Letra.pequeno, color: p.tenue),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// El del cliente, junto a «Pedir viaje»: él no tiene actividades.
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
        onTap: () => context.push(Rutas.negocios).ignore(),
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
