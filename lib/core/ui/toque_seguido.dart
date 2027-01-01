import 'package:flutter/material.dart';

/// Quien toca dos veces seguidas no acciona lo que acaba de salir debajo del dedo: recién puesta la pantalla, y cada vez que
/// cambia [momento], los toques no cuentan durante [espera]. Lo que se ve no cambia, tampoco para el lector de pantalla.
class SinToqueSeguido extends StatefulWidget {
  const new({required this.child, super.key, this.momento});

  /// Más que un doble toque y menos de lo que se tarda en leer un botón.
  static const espera = Duration(milliseconds: 600);

  final Object? momento;
  final Widget child;

  @override
  State<SinToqueSeguido> createState() => _SinToqueSeguidoState();
}

class _SinToqueSeguidoState extends State<SinToqueSeguido>
    with SingleTickerProviderStateMixin {
  late final _reloj =
      AnimationController(
          vsync: this,
          duration: SinToqueSeguido.espera,
          // Con las animaciones quitadas en el teléfono, la espera es la misma.
          animationBehavior: AnimationBehavior.preserve,
        )
        ..addStatusListener((s) {
          if (s.isCompleted) setState(() {});
        })
        ..forward();

  @override
  void didUpdateWidget(SinToqueSeguido antes) {
    super.didUpdateWidget(antes);
    if (antes.momento != widget.momento) _reloj.forward(from: 0);
  }

  @override
  void dispose() {
    _reloj.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.passthrough,
    children: [
      widget.child,
      if (!_reloj.isCompleted) const Positioned.fill(child: AbsorbPointer()),
    ],
  );
}
