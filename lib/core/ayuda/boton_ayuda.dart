import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/core/ayuda/capa_ayuda.dart';
import 'package:soliciviajemoto/core/ayuda/memoria_ayuda.dart';
import 'package:soliciviajemoto/core/ayuda/pasos.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';

/// El «?» de una pantalla. Al tocarlo enseña su recorrido y, donde hay [puedeSola], la primera vez sale solo. Si en
/// el mismo sitio cambia la [guia], hay que darle `key: ValueKey(guia.id)`.
class BotonAyuda extends ConsumerStatefulWidget {
  const new({
    required this.guia,
    super.key,
    this.puedeSola,
    this.enViaje,
    this.vidrio = true,
  });

  final GuiaAyuda guia;

  /// Sobre el mapa o un dibujo; en una cabecera, como los demás botones.
  final bool vidrio;

  /// Si ahora puede salir solo: con la pantalla cargada y sin pedir ningún permiso. null = nunca sale solo.
  final bool Function()? puedeSola;

  /// Hay un viaje o un pedido en curso: no sale solo, y si había salido solo, se quita.
  final bool Function()? enViaje;

  @override
  ConsumerState<BotonAyuda> createState() => _BotonAyudaState();
}

class _BotonAyudaState extends ConsumerState<BotonAyuda> {
  /// Ya salió o ya se había visto.
  bool _resuelto = false;
  bool _probando = false;

  bool get _enViaje => widget.enViaje?.call() ?? false;

  /// Delante de todo, con la app activa (una ventana de permiso la deja inactiva) y sin viaje.
  bool get _buenMomento {
    final estado = WidgetsBinding.instance.lifecycleState;
    return mounted &&
        (estado == null || estado == AppLifecycleState.resumed) &&
        (ModalRoute.of(context)?.isCurrent ?? false) &&
        Visibility.of(context) &&
        TickerMode.valuesOf(context).enabled &&
        (widget.puedeSola?.call() ?? false) &&
        !_enViaje;
  }

  Future<void> _salirSola() async {
    if (_resuelto || _probando || !_buenMomento) return;
    _probando = true;
    try {
      final memoria = ref.read(memoriaAyudaProvider);
      final vista = await memoria.vista(widget.guia.memoria);
      if (vista) _resuelto = true;
      if (vista || !_buenMomento || !mounted) return;
      var enViaje = widget.enViaje;
      final salio = mostrarAyuda(
        context,
        widget.guia,
        cerrarSi: () => enViaje?.call() ?? false,
      );
      // Se apunta al salir: aunque cierren la app a la mitad, no vuelve.
      _resuelto = true;
      unawaited(
        salio.then((habia) async {
          enViaje = null;
          if (!habia) _resuelto = false;
        }),
      );
      await memoria.marcarVista(widget.guia.memoria);
    } finally {
      _probando = false;
    }
  }

  Future<void> _tocar() async {
    final avisos = ScaffoldMessenger.of(context);
    _resuelto = true;
    unawaited(ref.read(memoriaAyudaProvider).marcarVista(widget.guia.memoria));
    if (await mostrarAyuda(context, widget.guia)) return;
    avisos.showSnackBar(
      const SnackBar(
        content: Text(
          'Ahora no hay nada que explicar aquí. Toca «?» cuando la pantalla termine de cargar.',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!_resuelto && widget.puedeSola != null) {
      // Con la pantalla ya dibujada.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_salirSola());
      });
    }
    return BotonRedondo(
      key: const Key('boton-ayuda'),
      icono: Icons.question_mark,
      descripcion: 'Ayuda',
      tono: widget.vidrio ? TonoRedondo.vidrio : TonoRedondo.tonal,
      alPulsar: () => unawaited(_tocar()),
    );
  }
}
