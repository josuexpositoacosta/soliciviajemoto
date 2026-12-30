import 'dart:async';

import 'package:soliciviajemoto/features/archivo/archivo_repositorio.dart';
import 'package:soliciviajemoto/features/pedidos/pedidos_repositorio.dart';

/// El archivo en memoria, con las páginas de veinte del servidor. [viajes], el último primero.
class ArchivoFalso implements ArchivoRepositorio {
  List<ViajePasado> viajes = [];
  final contactos = <String, Contacto>{};

  /// Cada llamada: «viajes», «viajes antes v10», «viajes desde …», «contacto v1».
  final llamadas = <String>[];

  /// Si no es null, todo falla con él.
  PedidoFallido? fallo;

  /// Si no es null, esperan a que se complete.
  Completer<void>? freno;

  @override
  Future<PaginaViajes> misViajes({
    ViajePasado? tras,
    String? desde,
    bool conductor = false,
  }) async {
    llamadas.add(
      tras != null
          ? 'viajes antes ${tras.id}'
          : desde != null
          ? 'viajes desde $desde'
          : 'viajes',
    );
    await freno?.future;
    if (fallo case final f?) throw f;
    final orden = ViajePasado.orden((v) => v.falta);
    var todos = viajes;
    if (conductor) {
      final ahora = DateTime.now();
      todos = [
        for (final v in viajes)
          if (v.soyConductor)
            ViajePasado.deFila({
              ...v.aMapa(),
              'falta': v.sePuedeApuntar(ahora),
            }),
      ]..sort(orden);
      // Como el servidor: lo que va detrás de la marca, aunque esa fila ya no esté ahí.
      if (tras != null) todos.removeWhere((v) => orden(tras, v) >= 0);
    } else if (tras != null) {
      todos = todos.skip(todos.indexWhere((v) => v.id == tras.id) + 1).toList();
    }
    if (desde != null) {
      final marca = DateTime.parse(desde);
      todos = [
        for (final v in todos)
          if (v.archivadoEn.isAfter(marca)) v,
      ];
    }
    return PaginaViajes(todos.take(20).toList(), mas: todos.length > 20);
  }

  @override
  Future<Contacto?> contacto(String id) async {
    llamadas.add('contacto $id');
    if (fallo case final f?) throw f;
    return contactos[id];
  }
}
