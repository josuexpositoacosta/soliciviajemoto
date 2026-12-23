import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/features/cerca/ficha.dart';
import 'package:soliciviajemoto/features/lugares/buscar_lugar_pantalla.dart';
import 'package:soliciviajemoto/features/lugares/mis_lugares.dart';
import 'package:soliciviajemoto/features/pedidos/borrador.dart';
import 'package:soliciviajemoto/features/pedidos/pedido_en_curso.dart';

/// Con un pedido abierto, o enviándose, lleva a él, avisando, y devuelve true: desde ningún acceso se empieza otro.
bool irAlAbierto(BuildContext context, WidgetRef ref) {
  if (ref.read(borradorProvider).enviando) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Todavía se está enviando tu pedido.')),
    );
    abrirPedido(context, ref);
    return true;
  }
  if (!(ref.read(pedidoEnCursoProvider).value?.abierta ?? false)) return false;
  ScaffoldMessenger.of(context).showSnackBar(
    const SnackBar(
      content: Text(
        'Ya tienes un pedido abierto. Cancélalo si quieres pedir otro.',
      ),
    ),
  );
  abrirPedido(context, ref);
  return true;
}

/// Abre Pedir con lo que ponga [rellenar]. Nunca envía nada: el usuario lo revisa y pide.
void pedirCon(
  BuildContext context,
  WidgetRef ref,
  void Function(Borrador borrador) rellenar,
) {
  if (irAlAbierto(context, ref)) return;
  final b = ref.read(borradorProvider)
    ..empezar()
    ..preferido = null;
  rellenar(b);
  b.anotar();
  abrirPedido(context, ref);
}

/// A todos, aunque antes se empezara un pedido para uno. Con un envío sin respuesta no se toca nada: el
/// reintento tiene que ser el mismo pedido.
void pedirATodos(BuildContext context, WidgetRef ref) {
  final b = ref.read(borradorProvider);
  if (!b.hayEnvioSinRespuesta && !b.enviando) {
    b
      ..preferido = null
      ..anotar();
  }
  abrirPedido(context, ref);
}

/// «Pedir a Yunior»: él lo ve primero y, un minuto después, todos.
void pedirAConductor(BuildContext context, WidgetRef ref, Ficha ficha) =>
    pedirCon(context, ref, (b) {
      b.preferido = ficha;
      // Pidiendo otro transporte no le llegaría.
      if (b.tipo != ficha.tipo) b.tipo = null;
    });

/// Pedir a un destino. [otraVez]: también en el mismo tipo de transporte.
void pedirA(
  BuildContext context,
  WidgetRef ref,
  DestinoViaje destino, {
  bool otraVez = false,
}) => pedirCon(context, ref, (b) {
  b.irA(destino.texto, punto: destino.punto);
  if (otraVez) b.tipo = destino.tipo;
});

/// «¿A dónde vas?»: el buscador y, con lo elegido, Pedir.
Future<void> buscarYPedir(
  BuildContext context,
  WidgetRef ref, {
  LatLng? cerca,
}) async {
  if (irAlAbierto(context, ref)) return;
  final mios = ref.read(misLugaresProvider).value ?? const MisLugares();
  final elegido = await BuscarLugarPantalla.abrir(
    context,
    titulo: '¿A dónde vas?',
    cerca: cerca,
    sugeridos: mios.sugeridos,
    paraViaje: true,
  );
  if (elegido == null || !context.mounted) return;
  // Pudo añadir o cambiar un lugar mientras buscaba.
  final ahora = ref.read(misLugaresProvider).value ?? mios;
  pedirA(context, ref, ahora.destinoDe(elegido));
}
