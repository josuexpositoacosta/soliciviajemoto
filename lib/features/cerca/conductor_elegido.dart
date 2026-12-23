import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/features/cerca/ficha.dart';

/// Abrir la tarjeta de un conductor desde fuera del inicio (el buscador, «Mis conductores»…):
///
/// ```dart
/// ref.read(conductorElegidoProvider.notifier).abrir(ficha);
/// ```
///
/// El inicio pasa a su pestaña, lleva el mapa hasta él si se sabe dónde está y enseña su tarjeta con «Pedir a…». Quien
/// llama desde otra pantalla solo tiene que cerrarse.
class ConductorElegido extends Notifier<Ficha?> {
  @override
  Ficha? build() => null;

  void abrir(Ficha ficha) => state = ficha;

  /// Lo recoge el inicio, una sola vez.
  Ficha? tomar() {
    final ficha = state;
    if (ficha != null) state = null;
    return ficha;
  }
}

final conductorElegidoProvider = NotifierProvider<ConductorElegido, Ficha?>(
  ConductorElegido.new,
);
