import 'package:flutter/material.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';

/// «hace 2 min» bajo un marcador: cuándo se supo de él por última vez. Se ajusta al ancho para no tapar el mapa.
class LetreroMapa extends StatelessWidget {
  const new(this.texto, {super.key, this.tenue = false});

  static const alto = 24.0;

  final String texto;

  /// De hace rato.
  final bool tenue;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    return IgnorePointer(
      child: SizedBox(
        height: alto,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
            decoration: BoxDecoration(
              color: p.superficie,
              borderRadius: BorderRadius.circular(Medidas.radioPildora),
              border: Border.all(color: p.borde),
            ),
            child: Text(
              texto,
              maxLines: 1,
              style: TextStyle(
                fontSize: Letra.mini,
                fontWeight: FontWeight.w700,
                color: tenue ? p.tenue : p.texto,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
