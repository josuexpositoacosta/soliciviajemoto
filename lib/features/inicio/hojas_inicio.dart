import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/features/conductores/contactar.dart';
import 'package:soliciviajemoto/features/conductores/mis_conductores.dart';
import 'package:soliciviajemoto/features/inicio/resumen_cerca.dart';
import 'package:soliciviajemoto/features/inicio/tarjetas_mapa.dart';
import 'package:soliciviajemoto/features/pedidos/borrador.dart';
import 'package:soliciviajemoto/features/pedidos/formato.dart'
    show primerNombre;
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart';

/// «Pedido sin enviar»: a dónde iba y cómo dejarlo. Mientras se envía lo dice, y ya no se puede dejar.
class TarjetaSinEnviar extends ConsumerWidget {
  const new({required this.detalle, required this.alBorrar, super.key});

  final String detalle;
  final VoidCallback alBorrar;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = Paleta.de(context);
    final enviando = ref.watch(
      pedidoSinEnviarProvider.select((e) => e?.enviando ?? false),
    );
    return Row(
      key: const Key('pedido-sin-enviar'),
      children: [
        IconoCirculo(icono: enviando ? Icons.sync : Icons.edit_note),
        const SizedBox(width: Medidas.sm),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                enviando ? 'Enviando tu pedido…' : 'Pedido sin enviar',
                style: const TextStyle(
                  fontSize: Letra.cuerpo,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: Medidas.xxs),
              Text(
                enviando ? 'Tarda unos segundos.' : detalle,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: Letra.pequeno, color: p.tenue),
              ),
            ],
          ),
        ),
        if (!enviando) ...[
          const SizedBox(width: Medidas.s),
          BotonRedondo(
            key: const Key('borrar-borrador'),
            icono: Icons.close,
            descripcion: 'Borrar el pedido sin enviar',
            alPulsar: alBorrar,
          ),
        ],
      ],
    );
  }
}

/// Sin red lo que funciona es llamar: los de «Mis conductores», que ya están en el teléfono. No pide nada.
class LlamarSinRed extends ConsumerWidget {
  const new({required this.maximo, super.key});

  final int maximo;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lista = ref.watch(misConductoresProvider.select((e) => e.visibles));
    final guardados = [
      ...?lista?.where((c) => c.telefono != null).take(maximo),
    ];
    if (guardados.isEmpty) return const SizedBox.shrink();
    return Column(
      key: const Key('llamar-sin-red'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Nota(texto: 'Llamar funciona sin internet', icono: Icons.call),
        for (final c in guardados)
          Padding(
            padding: const EdgeInsets.only(top: Medidas.s),
            child: Row(
              children: [
                Expanded(
                  flex: 5,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        c.nombre,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: Letra.cuerpo,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (c.tipo case final tipo?)
                        Text(
                          [tipo.nombre, ?c.marca].join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: Letra.pequeno,
                            color: Paleta.de(context).tenue,
                          ),
                        ),
                    ],
                  ),
                ),
                Expanded(
                  flex: 4,
                  child: AccionesTelefono(
                    telefono: c.telefono!,
                    nombre: primerNombre(c.nombre),
                    origen: Origen.guardado(c.id),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// Lo de arriba de «Todos»: cuántos hay, actualizar, buscar uno y las fichas que filtran al tocarlas.
class CabezaLista extends StatelessWidget {
  const new({
    required this.titulo,
    required this.detalle,
    required this.filtros,
    required this.cargando,
    required this.alActualizar,
    required this.alBuscar,
    required this.alCerrar,
    super.key,
  });

  final String titulo;
  final String detalle;
  final Widget filtros;
  final bool cargando;
  final VoidCallback alActualizar;
  final VoidCallback alBuscar;
  final VoidCallback alCerrar;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    final radio = BorderRadius.circular(Medidas.radioControl);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(child: TituloCerca(titulo: titulo)),
            const SizedBox(width: Medidas.s),
            BotonRedondo(
              key: const Key('boton-actualizar'),
              icono: cargando ? Icons.hourglass_empty : Icons.refresh,
              descripcion: cargando ? 'Actualizando…' : 'Actualizar',
              alPulsar: cargando ? null : alActualizar,
            ),
            const SizedBox(width: Medidas.s),
            BotonRedondo(
              key: const Key('cerrar-lista'),
              icono: Icons.close,
              descripcion: 'Volver al mapa',
              alPulsar: alCerrar,
            ),
          ],
        ),
        const SizedBox(height: Medidas.xs),
        DetalleCerca(detalle),
        const SizedBox(height: Medidas.s),
        MergeSemantics(
          child: Semantics(
            button: true,
            hint: 'Buscar un conductor',
            child: Material(
              color: p.superficieAlta,
              borderRadius: radio,
              child: InkWell(
                key: const Key('inicio-buscar-conductor'),
                borderRadius: radio,
                onTap: alBuscar,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    minHeight: Medidas.altoToque,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: Medidas.sm,
                      vertical: Medidas.xs,
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.search, color: p.tenue),
                        const SizedBox(width: Medidas.s),
                        Expanded(
                          child: Text(
                            'Nombre, teléfono o chapa',
                            style: TextStyle(
                              fontSize: Letra.cuerpo,
                              color: p.tenue,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: Medidas.s),
        filtros,
      ],
    );
  }
}
