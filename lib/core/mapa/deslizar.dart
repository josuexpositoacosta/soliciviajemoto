import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/core/mapa/encuadre.dart';
import 'package:soliciviajemoto/core/mapa/mapa_cuba.dart';

/// El hijo de un marcador que, al cambiar de [punto], va hasta el nuevo en vez de saltar. Solo se vuelve a pintar él, no el
/// mapa. Con las animaciones del teléfono apagadas, salta.
class Deslizar extends StatefulWidget {
  const new({required this.punto, required this.child, super.key});

  /// El mismo que el de su marcador.
  final LatLng punto;
  final Widget child;

  static const duracion = Duration(seconds: 1);

  @override
  State<Deslizar> createState() => _DeslizarState();
}

class _DeslizarState extends State<Deslizar>
    with SingleTickerProviderStateMixin {
  /// Más lejos no se ve de dónde viene.
  static const _maximo = 1500.0;

  late final _control = AnimationController(
    vsync: this,
    duration: Deslizar.duracion,
    value: 1,
  );
  late final Animation<double> _avance = CurvedAnimation(
    parent: _control,
    curve: Curves.easeInOut,
  );

  /// De dónde salió, en píxeles desde el punto de ahora.
  Offset _desde = Offset.zero;

  Offset get _falta => _desde * (1 - _avance.value);

  @override
  void didUpdateWidget(Deslizar anterior) {
    super.didUpdateWidget(anterior);
    if (widget.punto == anterior.punto) return;
    final zoom = MapaCuba.zoomDe(context);
    final desde = zoom == null
        ? Offset.zero
        : (enMundo(anterior.punto) - enMundo(widget.punto)) *
                  (256 * math.pow(2, zoom).toDouble()) +
              _falta;
    if (MediaQuery.disableAnimationsOf(context) || desde.distance > _maximo) {
      _desde = Offset.zero;
      _control.value = 1;
    } else {
      _desde = desde;
      _control.forward(from: 0).ignore();
    }
  }

  @override
  void dispose() {
    _control.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _avance,
    child: widget.child,
    builder: (context, hijo) =>
        Transform.translate(offset: _falta, child: hijo),
  );
}
