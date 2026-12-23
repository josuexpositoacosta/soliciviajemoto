import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/features/licencia/licencia.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart'
    show Nota, TonoNota;

/// El botón «Volver a comprobar» de la licencia, y encima lo que contestó.
class VolverAComprobar extends ConsumerStatefulWidget {
  const new({
    super.key,
    this.tipo = TipoBoton.primario,
    this.siBien = 'Comprobado ahora mismo: todo sigue igual.',
  });

  final TipoBoton tipo;

  /// Lo que se dice si el servidor contestó y se sigue en la misma pantalla.
  final String siBien;

  @override
  ConsumerState<VolverAComprobar> createState() => _VolverAComprobarState();
}

class _VolverAComprobarState extends ConsumerState<VolverAComprobar> {
  bool _comprobando = false;
  Comprobacion? _resultado;

  Future<void> _comprobar() async {
    setState(() {
      _comprobando = true;
      _resultado = null;
    });
    final r = await ref.read(licenciaProvider.notifier).volverAComprobar();
    // Si cambió lo que se puede hacer, el router ya abrió otra pantalla.
    if (!mounted) return;
    setState(() {
      _comprobando = false;
      _resultado = r;
    });
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (_resultado case final resultado?) ...[
        Semantics(
          liveRegion: true,
          child: Nota(
            key: const Key('resultado-comprobar'),
            texto: switch (resultado) {
              Comprobacion.sinRed => 'Sin conexión: no se pudo comprobar. Activa los datos o el Wi-Fi e inténtalo de nuevo.',
              Comprobacion.servidor => 'El servidor no pudo responder. Inténtalo de nuevo en un momento.',
              Comprobacion.bien => widget.siBien,
            },
            icono: switch (resultado) {
              Comprobacion.sinRed => Icons.cloud_off,
              Comprobacion.servidor => Icons.error,
              Comprobacion.bien => Icons.check_circle,
            },
            tono: resultado == Comprobacion.bien
                ? TonoNota.exito
                : TonoNota.error,
          ),
        ),
        const SizedBox(height: Medidas.sm),
      ],
      Boton(
        key: const Key('boton-comprobar-licencia'),
        texto: 'Volver a comprobar',
        icono: Icons.refresh,
        tipo: widget.tipo,
        cargando: _comprobando,
        alPulsar: _comprobar,
      ),
    ],
  );
}
