import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Pide que el inicio enseñe su primera pestaña: sube uno cada vez.
class VolverAlInicio extends Notifier<int> {
  @override
  int build() => 0;

  void pestana() => state++;

  /// Cierra lo que haya encima del inicio y va a su primera pestaña: las solicitudes, para el conductor.
  void ir(BuildContext context) {
    pestana();
    Navigator.of(context).popUntil((ruta) => ruta.isFirst);
  }
}

final volverAlInicioProvider = NotifierProvider<VolverAlInicio, int>(
  VolverAlInicio.new,
);
