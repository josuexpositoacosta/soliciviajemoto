/// Los esquemas de «Esto vas a hacer»: qué clase de pantalla va a ver y, en amarillo, lo que se toca. Son nuestros: no copian
/// ninguna pantalla de Transfermóvil ni de la operadora. El lector de pantalla no los lee: el texto de al lado lo dice todo.
library;

import 'package:flutter/material.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/features/pago/pasos_banco.dart';

enum DibujoPaso {
  menu,
  clave,
  lista,
  llamar,
  ventana,
  sms;

  /// El de cada clase de paso.
  static DibujoPaso de(TipoPaso tipo) => switch (tipo) {
    TipoPaso.ir => menu,
    TipoPaso.entrar => clave,
    _ => lista,
  };
}

class EsquemaPaso extends StatelessWidget {
  const new(this.cual, {super.key});

  final DibujoPaso cual;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    Widget raya(
      double x,
      double y,
      double ancho, {
      double alto = 6,
      Color? color,
      Color? borde,
    }) => Positioned(
      left: x,
      top: y,
      width: ancho,
      height: alto,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: color ?? p.tenue.withValues(alpha: 0.45),
          borderRadius: BorderRadius.circular(3),
          border: borde == null ? null : Border.all(color: borde, width: 1.5),
        ),
      ),
    );
    Widget icono(
      IconData icono,
      double x,
      double y,
      double lado,
      Color color,
    ) => Positioned(
      left: x,
      top: y,
      child: Icon(icono, size: lado, color: color),
    );
    const amarillo = Colores.primario;
    final piezas = switch (cual) {
      DibujoPaso.menu => [
        raya(8, 8, 26, alto: 10, color: amarillo),
        raya(8, 27, 52),
        raya(8, 38, 64),
        raya(8, 49, 44),
        icono(Icons.touch_app, 26, 10, 24, p.texto),
      ],
      DibujoPaso.clave => [
        icono(Icons.lock, 29, 6, 22, amarillo),
        raya(10, 34, 60, alto: 16, color: p.superficie, borde: amarillo),
        for (final x in const [20.0, 32.0, 44.0, 56.0])
          raya(x, 40, 5, alto: 5, color: p.texto),
      ],
      DibujoPaso.lista => [
        raya(8, 9, 50),
        raya(8, 22, 64, alto: 14, color: amarillo),
        raya(8, 43, 56),
        raya(8, 53, 40, alto: 4),
        icono(Icons.touch_app, 46, 27, 24, p.texto),
      ],
      DibujoPaso.llamar => [
        raya(16, 8, 48, alto: 7, color: p.texto),
        icono(Icons.dialpad, 10, 24, 28, p.tenue),
        Positioned(
          left: 44,
          top: 24,
          child: Container(
            width: 28,
            height: 28,
            decoration: BoxDecoration(color: p.exito, shape: BoxShape.circle),
            child: const Icon(Icons.call, size: 18, color: Colores.blanco),
          ),
        ),
      ],
      DibujoPaso.ventana => [
        raya(8, 6, 64, alto: 48, color: p.superficie),
        raya(14, 12, 48, alto: 5),
        raya(14, 21, 36, alto: 5),
        raya(14, 32, 52, alto: 15, color: p.superficie, borde: amarillo),
      ],
      DibujoPaso.sms => [
        icono(Icons.sms, 10, 8, 24, p.primarioTexto),
        raya(40, 12, 30, alto: 5),
        raya(40, 21, 22, alto: 5),
        raya(34, 38, 38, alto: 14, color: amarillo),
        icono(Icons.touch_app, 46, 38, 20, p.texto),
      ],
    };
    return ExcludeSemantics(
      child: Container(
        width: 80,
        height: 60,
        clipBehavior: Clip.antiAlias,
        foregroundDecoration: BoxDecoration(
          borderRadius: BorderRadius.circular(Medidas.radioS),
          border: Border.all(color: p.borde),
        ),
        decoration: BoxDecoration(
          color: p.superficieAlta,
          borderRadius: BorderRadius.circular(Medidas.radioS),
        ),
        child: Stack(children: piezas),
      ),
    );
  }
}
