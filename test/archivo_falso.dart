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
    String? antes,
    String? antesId,
    String? desde,
  }) async {
    llamadas.add(
      antes != null
          ? 'viajes antes $antesId'
          : desde != null
          ? 'viajes desde $desde'
          : 'viajes',
    );
    await freno?.future;
    if (fallo case final f?) throw f;
    var todos = viajes;
    if (antes != null) {
      todos = todos.skip(todos.indexWhere((v) => v.id == antesId) + 1).toList();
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
