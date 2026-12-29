import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/core/copia_local.dart';
import 'package:soliciviajemoto/features/funciones/funciones.dart';
import 'package:soliciviajemoto/features/pedidos/domicilio_listas.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';

/// Qué te pudo pasar y a qué números llamar, puesto desde control (`auxilio_listas`). El número va en `dato`.
typedef ListasAuxilio = ({
  List<FichaDomicilio> tipos,
  List<FichaDomicilio> emergencias,
  String? version,
});

/// Las de fábrica: los números de emergencia se ven sin internet y sin haberlos bajado nunca.
const ListasAuxilio listasDeFabrica = (
  tipos: [
    (nombre: 'Ponche', dato: null, icono: 'ponche'),
    (nombre: 'Sin gasolina', dato: null, icono: 'gasolina'),
    (nombre: 'Avería', dato: null, icono: 'averia'),
    (nombre: 'Remolque', dato: null, icono: 'remolque'),
  ],
  emergencias: [
    (nombre: 'Ambulancia', dato: '104', icono: 'ambulancia'),
    (nombre: 'Bomberos', dato: '105', icono: 'bomberos'),
    (nombre: 'Policía', dato: '106', icono: 'policia'),
  ],
  version: null,
);

/// null si no trae qué elegir o a quién llamar.
ListasAuxilio? leerListasAuxilio(Object? f) {
  if (f is! Map) return null;
  final tipos = leerFichas(f['tipos']);
  final emergencias = [
    for (final e in leerFichas(f['emergencias']))
      if (e.dato != null) e,
  ];
  if (tipos.isEmpty || emergencias.isEmpty) return null;
  return (
    tipos: tipos,
    emergencias: emergencias,
    version: switch (f['v']) {
      final String v => v,
      _ => null,
    },
  );
}

/// Las pide diciendo la versión que se tiene: null si es la misma. main.dart pone la de verdad.
final pedirListasAuxilioProvider = Provider<PedirListas>(
  (ref) =>
      (_) async => null,
);

/// Las guardadas en el teléfono o las de fábrica. No consulta hasta que «Necesito ayuda» llama a [pedir].
class ListasAuxilioControl extends Notifier<ListasAuxilio> {
  bool _pedidas = false;

  @override
  ListasAuxilio build() {
    ref.watch(usuarioConPerfilProvider);
    _pedidas = false;
    return listasDeFabrica;
  }

  /// Una vez por arranque basta; [otraVez] si el servidor dice que cambiaron. Sin red vale lo que hay.
  Future<void> pedir({bool otraVez = false}) async {
    final id = ref.read(usuarioConPerfilProvider);
    if (id == null || _pedidas && !otraVez) return;
    _pedidas = true;
    final r = ref;
    final copia = r.read(copiaLocalProvider);
    final guardadas = leerListasAuxilio(
      await copia.leer(id, ParteCopia.listasAuxilio),
    );
    if (!r.mounted) return;
    if (guardadas != null) state = guardadas;
    try {
      final datos = await r.read(pedirListasAuxilioProvider)(
        guardadas?.version,
      );
      final nuevas = leerListasAuxilio(datos);
      if (!r.mounted || nuevas == null) return;
      state = nuevas;
      await copia.guardar(
        id,
        ParteCopia.listasAuxilio,
        datos! as Map<String, dynamic>,
      );
    } on Exception catch (e) {
      if (!r.mounted) return;
      _pedidas = false;
      r.read(funcionesProvider.notifier).siSeApago(e);
    }
  }
}

final listasAuxilioProvider =
    NotifierProvider<ListasAuxilioControl, ListasAuxilio>(
      ListasAuxilioControl.new,
    );
