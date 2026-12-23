import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/features/conductores/mis_conductores.dart';
import 'package:soliciviajemoto/features/pedidos/formato.dart';
import 'package:soliciviajemoto/features/pedidos/pedido.dart';
import 'package:soliciviajemoto/features/pedidos/pedidos_repositorio.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart';

/// «Guardar conductor», al terminar el viaje [solicitud].
class GuardarConductor extends ConsumerStatefulWidget {
  const new({
    required this.solicitud,
    required this.viaje,
    super.key,
    this.soloBoton = false,
  });

  /// Sin la tarjeta con su nombre: ya se ve encima.
  final bool soloBoton;

  final String solicitud;

  /// null si no se llegaron a traer los datos del conductor: se guarda igual.
  final Viaje? viaje;

  @override
  ConsumerState<GuardarConductor> createState() => _GuardarConductorState();
}

class _GuardarConductorState extends ConsumerState<GuardarConductor> {
  bool _guardando = false;
  bool _guardado = false;
  PedidoFallido? _fallo;

  Future<void> _guardar() async {
    if (_guardando) return;
    setState(() {
      _guardando = true;
      _fallo = null;
    });
    try {
      await ref
          .read(misConductoresProvider.notifier)
          .guardar(widget.solicitud, widget.viaje);
      if (mounted) setState(() => _guardado = true);
    } on PedidoFallido catch (e) {
      if (mounted) setState(() => _fallo = e);
    } finally {
      if (mounted) setState(() => _guardando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    final viaje = widget.viaje;
    final transporte = viaje == null
        ? ''
        : [
            ?viaje.tipo?.nombre,
            [?viaje.marca, ?viaje.color?.toLowerCase()].join(' '),
          ].where((t) => t.isNotEmpty).join(' · ');
    final fallo = _fallo;
    // Prefiere que no le guarden, borró su cuenta…: insistir no sirve.
    final sePuede = fallo == null || !fallo.cambioDeEstado;
    final contenido = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!widget.soloBoton)
          Row(
            children: [
              if (viaje != null) ...[
                Avatar(iniciales: inicialesDe(viaje.nombre)),
                const SizedBox(width: Medidas.sm),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      viaje?.nombre ?? 'Tu conductor',
                      style: const TextStyle(
                        fontSize: Letra.grande,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (transporte.isNotEmpty) ...[
                      const SizedBox(height: Medidas.xxs),
                      Text(
                        transporte,
                        style: TextStyle(
                          fontSize: Letra.pequeno,
                          color: p.tenue,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        if (fallo != null) ...[
          const SizedBox(height: Medidas.s),
          Nota(
            key: const Key('fallo-guardar-conductor'),
            texto: fallo.mensaje,
            icono: Icons.error,
            tono: TonoNota.error,
          ),
        ],
        if (_guardado) ...[
          const SizedBox(height: Medidas.sm),
          Semantics(
            liveRegion: true,
            child: const Align(
              alignment: Alignment.centerLeft,
              child: Etiqueta(
                key: Key('conductor-guardado'),
                texto: 'Guardado en Conductores',
                icono: Icons.bookmark_added,
              ),
            ),
          ),
        ] else if (sePuede) ...[
          const SizedBox(height: Medidas.sm),
          Boton(
            key: const Key('boton-guardar-conductor'),
            texto: _guardando
                ? 'Guardando…'
                : fallo != null
                ? 'Reintentar'
                : 'Guardar conductor',
            tipo: TipoBoton.tonal,
            icono: fallo == null ? Icons.bookmark_add : Icons.refresh,
            cargando: _guardando,
            alPulsar: _guardar,
          ),
        ],
      ],
    );
    return widget.soloBoton
        ? contenido
        : Tarjeta(
            key: const Key('guardar-conductor'),
            borde: p.borde,
            child: contenido,
          );
  }
}
