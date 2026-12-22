import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/features/lugares/buscar_lugar_pantalla.dart';
import 'package:soliciviajemoto/features/lugares/mis_lugares.dart';
import 'package:soliciviajemoto/features/pedidos/borrador.dart';
import 'package:soliciviajemoto/features/pedidos/pedido_en_curso.dart';

/// Con un pedido abierto lleva a él, avisando, y devuelve true: desde ningún acceso se empieza otro.
bool irAlAbierto(BuildContext context, WidgetRef ref) {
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
  rellenar(ref.read(borradorProvider));
  abrirPedido(context, ref);
}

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
  );
  if (elegido == null || !context.mounted) return;
  pedirA(context, ref, mios.destinoDe(elegido));
}
