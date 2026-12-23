import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/core/copia_local.dart';
import 'package:soliciviajemoto/features/pedidos/pedido.dart';
import 'package:soliciviajemoto/features/pedidos/pedidos_repositorio.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';

/// Lo que el servidor deja hacer al conductor. Llega con `abrir_app` y se guarda para cuando no hay red: nunca pide nada
/// aparte. Sin saberlo, todo se puede; el servidor lo exige igualmente.
class OpcionesControl extends Notifier<OpcionesConductor> {
  @override
  OpcionesConductor build() {
    final id = ref.watch(usuarioConPerfilProvider);
    final rol = ref.watch(perfilProvider.select((p) => p.value?.rol));
    if (id != null && rol == Rol.conductor) unawaited(_leer(ref, id));
    return const OpcionesConductor();
  }

  Future<void> _leer(Ref r, String usuario) async {
    final copia = r.read(copiaLocalProvider);
    final repo = r.read(pedidosRepositorioProvider);
    final guardada = await copia.leer(usuario, ParteCopia.opciones);
    if (!r.mounted) return;
    if (guardada != null) state = OpcionesConductor.desde(guardada);
    final llegadas = await repo.opcionesAlAbrir();
    if (llegadas == null || !r.mounted) return;
    state = llegadas;
    unawaited(copia.guardar(usuario, ParteCopia.opciones, llegadas.aMapa()));
  }
}

final opcionesProvider = NotifierProvider<OpcionesControl, OpcionesConductor>(
  OpcionesControl.new,
);
