import 'package:flutter/material.dart';

/// El widget con `Key(parte)` que está a la vista bajo [raiz]: no se entra en las pestañas ocultas ni en lo que no se
/// dibuja. null si no está.
Element? buscarParte(BuildContext raiz, String parte) {
  final clave = Key(parte);
  Element? hallado;
  void mirar(Element e) {
    if (hallado != null) return;
    final w = e.widget;
    if (w is Offstage && w.offstage) return;
    if (w is Visibility && !w.visible) return;
    if (w.key == clave) {
      final caja = e.findRenderObject();
      if (caja is RenderBox && caja.hasSize && !caja.size.isEmpty) {
        hallado = e;
        return;
      }
    }
    e.visitChildren(mirar);
  }

  raiz.visitChildElements(mirar);
  return hallado;
}
