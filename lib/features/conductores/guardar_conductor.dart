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

/// «Guardar en Mis conductores», al terminar el viaje [solicitud].
class GuardarConductor extends ConsumerStatefulWidget {
  const new({required this.solicitud, required this.viaje, super.key});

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
    final quien = viaje == null ? 'este conductor' : primerNombre(viaje.nombre);
    final fallo = _fallo;
    // Prefiere que no le guarden, borró su cuenta…: insistir no sirve.
    final sePuede = fallo == null || !fallo.cambioDeEstado;
    return Tarjeta(
      key: const Key('guardar-conductor'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_guardado)
            Semantics(
              liveRegion: true,
              child: Row(
                children: [
                  Icon(Icons.check_circle, color: p.exito),
                  const SizedBox(width: Medidas.s),
                  const Expanded(
                    child: Text(
                      'Guardado en Mis conductores. Está en la pestaña «Mis viajes».',
                      style: TextStyle(
                        fontSize: Letra.cuerpo,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            )
          else ...[
            Text(
              '¿Quieres volver a viajar con $quien?',
              style: const TextStyle(
                fontSize: Letra.cuerpo,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: Medidas.xs),
            Text(
              viaje?.telefono == null
                  ? 'Tendrás a mano su nombre y su transporte.'
                  : 'Tendrás a mano su transporte y su teléfono, también sin internet.',
              style: TextStyle(fontSize: Letra.pequeno, color: p.tenue),
            ),
            if (fallo != null) ...[
              const SizedBox(height: Medidas.s),
              Nota(
                key: const Key('fallo-guardar-conductor'),
                texto: fallo.mensaje,
                icono: Icons.error,
                error: true,
              ),
            ],
            if (sePuede) ...[
              const SizedBox(height: Medidas.sm),
              Boton(
                key: const Key('boton-guardar-conductor'),
                texto: 'Guardar en Mis conductores',
                tipo: TipoBoton.tonal,
                icono: Icons.bookmark_add,
                cargando: _guardando,
                alPulsar: _guardar,
              ),
            ],
          ],
        ],
      ),
    );
  }
}
