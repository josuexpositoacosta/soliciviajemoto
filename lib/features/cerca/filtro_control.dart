import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/features/cerca/cerca.dart';
import 'package:soliciviajemoto/features/inicio/memoria_inicio.dart';

/// Hasta dónde y qué transportes se enseñan. Se recuerda en el teléfono; cambiarlo no pide nada al servidor.
class FiltroCercaControl extends Notifier<FiltroCerca> {
  bool _tocado = false;

  @override
  FiltroCerca build() {
    _tocado = false;
    unawaited(_recordar(ref));
    return const FiltroCerca();
  }

  Future<void> _recordar(Ref r) async {
    final guardado = await r.read(memoriaInicioProvider).filtro();
    if (r.mounted && !_tocado) state = guardado;
  }

  void poner(FiltroCerca filtro) {
    _tocado = true;
    state = filtro;
    unawaited(ref.read(memoriaInicioProvider).guardarFiltro(filtro));
  }
}

final filtroCercaProvider = NotifierProvider<FiltroCercaControl, FiltroCerca>(
  FiltroCercaControl.new,
);
