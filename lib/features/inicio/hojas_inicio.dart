import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/fila.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/features/cerca/cerca.dart';
import 'package:soliciviajemoto/features/cerca/filtros_cerca.dart';
import 'package:soliciviajemoto/features/conductores/contactar.dart';
import 'package:soliciviajemoto/features/conductores/mis_conductores.dart';
import 'package:soliciviajemoto/features/inicio/resumen_cerca.dart';
import 'package:soliciviajemoto/features/inicio/tarjetas_mapa.dart';
import 'package:soliciviajemoto/features/lugares/mis_lugares.dart';
import 'package:soliciviajemoto/features/lugares/pedir_a.dart';
import 'package:soliciviajemoto/features/pedidos/borrador.dart';
import 'package:soliciviajemoto/features/pedidos/formato.dart'
    show primerNombre;
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart';

/// «Otra vez»: repite el último destino, diciendo cuál es. No sale hasta que hay un viaje.
class OtraVez extends ConsumerWidget {
  const new({required this.destino, super.key});

  final DestinoViaje destino;

  /// Más lejos que esto, quien lo pidió ya está en otra provincia: con un toque sería un error. Sigue en «Últimos destinos».
  static const _lejos = 100000.0;

  static bool aMano(DestinoViaje destino, LatLng? yo) {
    final punto = destino.punto;
    return punto == null || yo == null || const Distance()(yo, punto) <= _lejos;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = Paleta.de(context);
    return Semantics(
      button: true,
      child: InkWell(
        key: const Key('pedir-otra-vez'),
        borderRadius: BorderRadius.circular(Medidas.radioControl),
        onTap: () => pedirA(context, ref, destino, otraVez: true),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: Medidas.altoControl),
          child: Row(
            children: [
              const IconoCirculo(icono: Icons.replay),
              const SizedBox(width: Medidas.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Otra vez',
                      style: TextStyle(
                        fontSize: Letra.cuerpo,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      destino.texto,
                      // Hay direcciones de tres líneas: el botón tiene que seguir a la vista.
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      semanticsLabel: destino.texto,
                      style: TextStyle(fontSize: Letra.pequeno, color: p.tenue),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right, color: p.tenue),
            ],
          ),
        ),
      ),
    );
  }
}

/// «Pedir domicilio», debajo de «Pedir viaje»: sin esto no se ve que se puede mandar un paquete.
class PedirDomicilio extends ConsumerWidget {
  const new({super.key, this.cerca});

  final LatLng? cerca;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Material(
    color: Paleta.de(context).superficieAlta,
    borderRadius: BorderRadius.circular(Medidas.radioControl),
    clipBehavior: Clip.antiAlias,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: Medidas.sm),
      child: FilaAccion(
        key: const Key('pedir-domicilio'),
        icono: Icons.inventory_2,
        tono: Tono.primario,
        titulo: 'Pedir domicilio',
        detalle: 'Manda o recibe un paquete',
        suelta: true,
        alPulsar: () => buscarYMandar(context, ref, cerca: cerca),
      ),
    ),
  );
}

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

/// Lo de arriba de la lista: cuántos hay, actualizar, y qué filtros lleva puestos (tocarlos los abre).
class CabezaLista extends StatelessWidget {
  const new({
    required this.titulo,
    required this.detalle,
    required this.filtro,
    required this.cargando,
    required this.alActualizar,
    required this.alFiltrar,
    required this.alCerrar,
    super.key,
  });

  final String titulo;
  final String detalle;
  final FiltroCerca filtro;
  final bool cargando;
  final VoidCallback alActualizar;
  final VoidCallback alFiltrar;
  final VoidCallback alCerrar;

  @override
  Widget build(BuildContext context) {
    final tipos = filtro.tipos;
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
        Wrap(
          spacing: Medidas.s,
          runSpacing: Medidas.s,
          children: [
            ChipOpcion(
              key: const Key('filtro-distancia'),
              texto: 'Hasta ${distanciaCorta(filtro.metros)}',
              icono: Icons.tune,
              seleccionado: false,
              alPulsar: alFiltrar,
            ),
            ChipOpcion(
              key: const Key('filtro-tipos'),
              texto: switch (tipos.length) {
                0 => 'Todos',
                1 => tipos.first.nombre,
                final n => '$n tipos',
              },
              icono: tipos.length == 1 ? tipos.first.icono : Icons.commute,
              seleccionado: tipos.isNotEmpty,
              alPulsar: alFiltrar,
            ),
          ],
        ),
      ],
    );
  }
}

/// «¿Quién quieres ver?» y los filtros. El mapa los enseña al momento, sin pedir nada.
class CabezaFiltros extends StatelessWidget {
  const new({required this.alCerrar, super.key});

  final VoidCallback alCerrar;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: Semantics(
          header: true,
          child: Text(
            '¿Quién quieres ver?',
            style: Letra.titular(
              Letra.grande,
              color: Paleta.de(context).texto,
              espaciado: 0,
            ),
          ),
        ),
      ),
      BotonRedondo(
        key: const Key('cerrar-filtros'),
        icono: Icons.close,
        descripcion: 'Cerrar',
        alPulsar: alCerrar,
      ),
    ],
  );
}
