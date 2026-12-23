import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';

/// Antes de cualquier «Salir»: al hacerlo se borra lo que solo está en el teléfono (`CopiaLocal.borrar`).
Future<bool> confirmarSalir(BuildContext context, WidgetRef ref) => confirmar(
  context,
  titulo: '¿Salir de tu cuenta?',
  detalle: ref.read(perfilProvider).value?.rol == Rol.conductor
      ? 'Dejas de recibir solicitudes, y lo que solo está guardado en este teléfono se borra.'
      : 'Tu casa, tu trabajo y tus destinos solo están en este teléfono: al salir se borran y no se pueden recuperar.',
  si: 'Salir',
  no: 'Quedarme',
);
