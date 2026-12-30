import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/features/auth/auth_repositorio.dart';
import 'package:soliciviajemoto/features/pedidos/formato.dart';
import 'package:soliciviajemoto/features/pedidos/pedido.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_viaje.dart';
import 'package:soliciviajemoto/features/pedidos/telefono.dart';
import 'package:soliciviajemoto/features/uso/contactos.dart';

export 'package:soliciviajemoto/features/uso/contactos.dart' show Medio, Origen;

/// El único camino de todos los «Llamar» y «SMS»: abre el marcador o los mensajes, sin internet y sin esperar a nada.
///
/// [origen] solo cuando es un cliente tocando para hablar con un conductor: entonces el toque se apunta para contárselo.
/// null en lo demás (el conductor que llama a su cliente).
///
/// [asunto] es lo que sigue a «Hola, soy (nombre),» en el SMS; sin él, según [origen].
void contactar(
  BuildContext context,
  WidgetRef ref,
  Medio medio,
  String telefono, {
  required Origen? origen,
  String? asunto,
}) {
  final marcador = ref.read(telefonoProvider);
  final llamada = medio == Medio.llamada;
  abrirFuera(
    context,
    llamada
        ? marcador.llamar(telefono)
        : marcador.sms(
            telefono,
            textoContacto(
              ref.read(usuarioProvider).value?.nombre,
              asunto ?? (origen == null ? asuntoCualquiera : asuntoElegir),
            ),
          ),
    siNo: 'No se pudo abrir. ${llamada ? 'Marca' : 'Escribe'} tú al $telefono.',
  ).ignore();
  if (origen != null) {
    unawaited(ref.read(contactosProvider).apuntar(medio, origen));
  }
}

const asuntoCualquiera = 'te escribo por SoliciViajeMoto.';
const asuntoElegir = 'vi tu contacto en SoliciViajeMoto. ¿Puedes llevarme?';
const asuntoViajePasado =
    'te escribo por el viaje que hicimos con SoliciViajeMoto.';
const asuntoAyuda = 'te escribo por la ayuda en SoliciViajeMoto.';
const asuntoConductor = 'tu conductor de SoliciViajeMoto.';
const asuntoEntrega = 'te llevo un domicilio por SoliciViajeMoto.';

/// El mensaje ya escrito: solo el nombre de pila de quien lo manda.
String textoContacto(String? nombre, String asunto) {
  final yo = primerNombre(nombre ?? '');
  return yo.isEmpty ? 'Hola, $asunto' : 'Hola, soy $yo, $asunto';
}

/// Sobre el viaje en marcha: el cliente a su conductor, o el conductor a su cliente.
String asuntoViaje(Viaje viaje) {
  if (viaje.soyConductor) return asuntoConductor;
  if (viaje.domicilio != null) {
    return 'te escribo por mi domicilio en SoliciViajeMoto.';
  }
  final destino = viaje.destino;
  // Con uno largo serían dos SMS, y se cobran.
  return destino == null || destino.length > 80
      ? 'te elegí en SoliciViajeMoto para mi viaje.'
      : 'te elegí en SoliciViajeMoto para el viaje a $destino.';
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
