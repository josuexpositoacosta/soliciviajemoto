import 'package:flutter_riverpod/flutter_riverpod.dart';

/// El conductor que se pidió «Ver en el mapa» desde otra pantalla, por el identificador de su ficha.
///
/// Quien lo pide lo pone y va a `Rutas.inicio`. El inicio del cliente lo recoge con [VerEnMapa.tomar] al volver a estar a la
/// vista: abre su pestaña y el mapa, y lo elige. Puede no estar ya entre los cercanos: entonces no elige a nadie.
class VerEnMapa extends Notifier<String?> {
  @override
  String? build() => null;

  // Un método se lee mejor que asignar desde fuera.
  // ignore: use_setters_to_change_properties
  void pedir(String ficha) => state = ficha;

  /// Una sola vez.
  String? tomar() {
    final ficha = state;
    state = null;
    return ficha;
  }
}

final verEnMapaProvider = NotifierProvider<VerEnMapa, String?>(VerEnMapa.new);
