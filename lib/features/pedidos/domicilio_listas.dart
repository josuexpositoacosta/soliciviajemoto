import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/core/copia_local.dart';
import 'package:soliciviajemoto/features/funciones/funciones.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';

/// Una línea de las listas; [dato] solo en lo que no se lleva.
typedef FichaDomicilio = ({String nombre, String? dato, String? icono});

/// Las líneas de una lista de control; lo que no se entienda se salta.
List<FichaDomicilio> leerFichas(Object? f) => [
  if (f is List)
    for (final x in f)
      if (x case {'nombre': final String nombre})
        (
          nombre: nombre,
          dato: switch (x) {
            {'dato': final String d} => d,
            _ => null,
          },
          icono: switch (x) {
            {'icono': final String i} => i,
            _ => null,
          },
        ),
];

/// Lo que se puede elegir en DO1, puesto desde control (`domicilio_listas`).
@immutable
class ListasDomicilio {
  const new({
    required this.tipos,
    required this.tamanos,
    required this.noSeLleva,
    this.conQue = false,
    this.version,
  });

  /// null si no trae qué elegir.
  static ListasDomicilio? leer(Object? f) {
    if (f is! Map) return null;
    final tipos = leerFichas(f['tipos']);
    final tamanos = [
      if (f['tamanos'] case final List<dynamic> t) ...t.whereType<String>(),
    ];
    if (tipos.isEmpty || tamanos.isEmpty) return null;
    return ListasDomicilio(
      tipos: tipos,
      tamanos: tamanos,
      noSeLleva: leerFichas(f['no_se_lleva']),
      conQue: f['que'] == true,
      version: switch (f['v']) {
        final String v => v,
        _ => null,
      },
    );
  }

  /// Las de fábrica: para rellenar sin internet antes de haberlas bajado nunca. El servidor comprueba lo elegido.
  static const fabrica = ListasDomicilio(
    tipos: [
      (nombre: 'Comida', dato: null, icono: 'comida'),
      (nombre: 'Medicina', dato: null, icono: 'medicina'),
      (nombre: 'Papeles', dato: null, icono: 'papeles'),
      (nombre: 'Paquete', dato: null, icono: 'paquete'),
      (nombre: 'Otro', dato: null, icono: 'otros'),
    ],
    tamanos: ['Cabe en mochila', 'Una caja', 'No cabe en moto'],
    noSeLleva: [
      (
        nombre: 'Dinero suelto u oro',
        dato: 'Solo lo que se cobra al entregar',
        icono: 'dinero',
      ),
      (
        nombre: 'Gasolina, gas o balas',
        dato: 'Nada que arda o explote',
        icono: 'fuego',
      ),
      (
        nombre: 'Medicinas controladas o drogas',
        dato: 'Ni nada prohibido por la ley',
        icono: 'medicina',
      ),
      (
        nombre: 'Animales vivos',
        dato: 'Salvo que el conductor lo acepte',
        icono: 'animales',
      ),
    ],
  );

  final List<FichaDomicilio> tipos;
  final List<String> tamanos;
  final List<FichaDomicilio> noSeLleva;

  /// El servidor guarda qué es lo de tipo «Otro» y se lo enseña a los conductores. Uno que no, lo perdería: no se pregunta.
  final bool conQue;
  final String? version;
}

/// Pide las listas diciendo la versión que se tiene: null si es la misma. main.dart pone la de verdad.
typedef PedirListas = Future<Object?> Function(String? tiene);

final pedirListasProvider = Provider<PedirListas>(
  (ref) =>
      (_) async => null,
);

/// Las guardadas en el teléfono o las de fábrica. No consulta hasta que DO1 llama a [pedir].
class ListasDomicilioControl extends Notifier<ListasDomicilio> {
  bool _pedidas = false;

  @override
  ListasDomicilio build() {
    ref.watch(usuarioConPerfilProvider);
    _pedidas = false;
    return ListasDomicilio.fabrica;
  }

  /// Una vez por arranque basta; [otraVez] si el servidor dice que cambiaron. Sin red vale lo que hay.
  Future<void> pedir({bool otraVez = false}) async {
    final id = ref.read(usuarioConPerfilProvider);
    if (id == null || _pedidas && !otraVez) return;
    _pedidas = true;
    final r = ref;
    final copia = r.read(copiaLocalProvider);
    final guardadas = ListasDomicilio.leer(
      await copia.leer(id, ParteCopia.listasDomicilio),
    );
    if (!r.mounted) return;
    if (guardadas != null) state = guardadas;
    try {
      final datos = await r.read(pedirListasProvider)(guardadas?.version);
      final nuevas = ListasDomicilio.leer(datos);
      if (!r.mounted || nuevas == null) return;
      state = nuevas;
      await copia.guardar(
        id,
        ParteCopia.listasDomicilio,
        datos! as Map<String, dynamic>,
      );
    } on Exception catch (e) {
      if (!r.mounted) return;
      _pedidas = false;
      r.read(funcionesProvider.notifier).siSeApago(e);
    }
  }
}

final listasDomicilioProvider =
    NotifierProvider<ListasDomicilioControl, ListasDomicilio>(
      ListasDomicilioControl.new,
    );
