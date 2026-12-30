import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/features/cerca/cerca.dart';
import 'package:soliciviajemoto/features/funciones/funciones.dart';
import 'package:soliciviajemoto/features/inicio/memoria_inicio.dart';

/// Hasta dónde y qué transportes se enseñan. Se recuerda en el teléfono; cambiarlo no pide nada al servidor.
class FiltroCercaControl extends Notifier<FiltroCerca> {
  bool _tocado = false;

  @override
  FiltroCerca build() {
    _tocado = false;
    final tope = ref.watch(funcionesProvider.select((f) => f.cercaKm)) * 1000;
    unawaited(_recordar(ref, tope));
    return FiltroCerca(tope: tope);
  }

  Future<void> _recordar(Ref r, int tope) async {
    final guardado = await r.read(memoriaInicioProvider).filtro(tope: tope);
    // Mientras se leía pudo cambiar el tope: vale lo que lea la otra.
    if (r.mounted && !_tocado && state.tope == tope) state = guardado;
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
