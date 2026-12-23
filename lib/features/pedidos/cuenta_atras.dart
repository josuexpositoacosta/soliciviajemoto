import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/features/pedidos/pedido_en_curso.dart';

/// Lo que le queda al pedido. Solo se vuelve a dibujar cuando cambia lo que se lee: de minuto en minuto y, en el último,
/// cada segundo. Que caduque lo decide `OfertasControl`.
class CuentaAtras extends ConsumerStatefulWidget {
  const new({required this.caduca, required this.construir, super.key});

  final DateTime caduca;
  final Widget Function(BuildContext context, Duration falta) construir;

  @override
  ConsumerState<CuentaAtras> createState() => _CuentaAtrasState();
}

class _CuentaAtrasState extends ConsumerState<CuentaAtras> {
  Timer? _reloj;

  Duration get _real => widget.caduca.difference(ref.read(relojProvider)());

  @override
  void initState() {
    super.initState();
    _programar();
  }

  @override
  void didUpdateWidget(CuentaAtras antes) {
    super.didUpdateWidget(antes);
    if (antes.caduca != widget.caduca) _programar();
  }

  void _programar() {
    _reloj?.cancel();
    final real = _real;
    if (real <= Duration.zero) return;
    final segundos = (real.inMilliseconds / 1000).ceil();
    // Cuando falte esto, [restanteTexto] dirá otra cosa.
    final siguiente = real > duracionPedido
        ? duracionPedido - const Duration(minutes: 1)
        : segundos > 60
        ? Duration(minutes: (segundos / 60).ceil() - 1)
        : Duration(seconds: segundos - 1);
    _reloj = Timer(real - siguiente, () => setState(_programar));
  }

  @override
  void dispose() {
    _reloj?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final real = _real;
    // Con la hora del teléfono mal puesta saldrían cifras absurdas.
    return widget.construir(
      context,
      real < Duration.zero
          ? Duration.zero
          : real > duracionPedido
          ? duracionPedido
          : real,
    );
  }
}
