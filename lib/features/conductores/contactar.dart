import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_viaje.dart';
import 'package:soliciviajemoto/features/pedidos/telefono.dart';
import 'package:soliciviajemoto/features/uso/contactos.dart';

export 'package:soliciviajemoto/features/uso/contactos.dart' show Medio, Origen;

/// El único camino de todos los «Llamar» y «SMS»: abre el marcador o los mensajes, sin internet y sin esperar a nada.
///
/// [origen] solo cuando es un cliente tocando para hablar con un conductor: entonces el toque se apunta para contárselo.
/// null en lo demás (el conductor que llama a su cliente).
void contactar(
  BuildContext context,
  WidgetRef ref,
  Medio medio,
  String telefono, {
  required Origen? origen,
}) {
  final marcador = ref.read(telefonoProvider);
  final llamada = medio == Medio.llamada;
  abrirFuera(
    context,
    llamada ? marcador.llamar(telefono) : marcador.sms(telefono),
    siNo: 'No se pudo abrir. ${llamada ? 'Marca' : 'Escribe'} tú al $telefono.',
  ).ignore();
  if (origen != null) {
    unawaited(ref.read(contactosProvider).apuntar(medio, origen));
  }
}

/// Lo que se le dice al cliente junto a los botones: qué se cuenta y qué no.
class NotaToques extends StatelessWidget {
  const new({super.key});

  static const texto =
      'La app cuenta cuando tocas «Llamar» o «SMS». No sabe lo que hablan ni si contesta.';

  @override
  Widget build(BuildContext context) =>
      const Nota(texto: texto, icono: Icons.info_outline);
}
