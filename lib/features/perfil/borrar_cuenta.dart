import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/core/router/rutas.dart';
import 'package:soliciviajemoto/features/auxilio/auxilio.dart';
import 'package:soliciviajemoto/features/auxilio/auxilio_control.dart';
import 'package:soliciviajemoto/features/pedidos/conductor_control.dart';
import 'package:soliciviajemoto/features/pedidos/pedido.dart';
import 'package:soliciviajemoto/features/pedidos/pedido_en_curso.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

/// Borra en el servidor la cuenta de quien tiene la sesión. Repetirlo con ella ya borrada no falla. main.dart pone la de verdad.
final servidorBorrarCuentaProvider = Provider<Future<void> Function()>(
  (ref) =>
      throw UnimplementedError('servidorBorrarCuentaProvider sin configurar'),
);

/// Lo que hay que terminar antes de poder borrar la cuenta, con los nombres de `borrar_mi_cuenta()`.
enum EnMarcha {
  viaje(
    'Tienes un viaje en marcha. Termínalo o cancélalo antes.',
    'Ir a mi viaje',
  ),
  domicilio(
    'Tienes un domicilio en marcha. Termínalo o cancélalo antes.',
    'Ir a mi domicilio',
  ),
  dinero(
    'Llevas el dinero de un domicilio. Entrégalo a quien lo mandó y márcalo en la app antes.',
    'Ir a ese domicilio',
  ),
  ayuda('Tienes una ayuda en marcha. Ciérrala antes.', 'Ir a la ayuda'),
  admin(
    'Eres administrador. Otro administrador tiene que quitarte antes ese permiso.',
    null,
  );

  new(this.texto, this.boton);

  final String texto;

  /// null: no hay a dónde llevarle.
  final String? boton;
}

/// Qué lo impide. `viaje`, solo si es quien lo lleva.
typedef Impide = ({EnMarcha que, String? viaje});

extension IrA on Impide {
  String get ruta => switch ((que, viaje)) {
    (EnMarcha.ayuda, _) => Rutas.ayuda,
    (_, final id?) => Rutas.viajeConductor(id),
    _ => Rutas.viaje,
  };
}

/// Lo que contestó el servidor, si es que no se puede por algo en marcha.
Impide? impideDe(Object error) {
  if (error is! PostgrestException || error.code != 'PT409') return null;
  final que = EnMarcha.values.asNameMap()[error.details];
  final viaje = error.hint;
  return que == null
      ? null
      : (que: que, viaje: viaje == null || viaje.isEmpty ? null : viaje);
}

/// Lo que ya se sabe en el teléfono, para decirlo antes de preguntar. Quien decide es el servidor.
final enMarchaProvider = Provider.autoDispose<Impide?>((ref) {
  final ahora = ref.read(relojProvider)();
  final pedido = ref
      .watch(todoEnCursoProvider)
      .where((e) => e.viajeEnMarcha(ahora))
      .firstOrNull;
  if (pedido != null) {
    return (
      que: pedido.solicitud.domicilio == null
          ? EnMarcha.viaje
          : EnMarcha.domicilio,
      viaje: null,
    );
  }
  if (ref.watch(perfilProvider).value?.rol != Rol.conductor) return null;
  for (final v in ref.watch(conductorProvider).viajes ?? const <Viaje>[]) {
    if (!v.olvidado(ahora)) {
      return (
        que: v.domicilio == null ? EnMarcha.viaje : EnMarcha.domicilio,
        viaje: v.id,
      );
    }
  }
  return ref.watch(auxilioProvider).actual?.estado == EstadoAuxilio.enCamino
      ? (que: EnMarcha.ayuda, viaje: null)
      : null;
});
