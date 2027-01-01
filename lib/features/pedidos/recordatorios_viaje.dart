import 'dart:ui';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/features/actividades/avisos.dart';
import 'package:soliciviajemoto/features/auth/auth_repositorio.dart';
import 'package:soliciviajemoto/features/funciones/funciones.dart';
import 'package:soliciviajemoto/features/inicio/compartir_posicion.dart';
import 'package:soliciviajemoto/features/pedidos/formato.dart';
import 'package:soliciviajemoto/features/pedidos/pedido_en_curso.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';

/// Lo que el teléfono tiene que recordar de los viajes acordados; null, aún no se sabe y lo puesto se queda. Se lee con la
/// pantalla bloqueada: sin nombres ni sitios. El de una hora que ya pasó no lo pone `AvisoActividad.kt`.
final recordatoriosViajeProvider = Provider<List<AvisoTelefono>?>((ref) {
  final sesion = ref.watch(usuarioProvider);
  // Salió de la cuenta.
  if (sesion.hasValue && sesion.value == null) return const [];
  // Cuánto antes, al cliente y al conductor: se cambia en control.
  final antes = ref.watch(funcionesProvider.select((f) => f.recordarViajeMin));
  if (antes == 0) return const [];
  final Iterable<(String, DateTime)> viajes;
  switch (ref.watch(perfilProvider.select((p) => p.value?.rol))) {
    case null:
      return null;
    case Rol.cliente:
      final pedido = ref.watch(pedidoEnCursoProvider);
      if (pedido.isLoading || pedido.hasError) return null;
      viajes = [
        for (final e in ref.watch(todoEnCursoProvider))
          if (e.asignada && e.solicitud.hora != null)
            (e.solicitud.id, e.cuando),
      ];
    case Rol.conductor:
      final lleva = ref.watch(viajesQueLlevaProvider);
      if (lleva == null) return null;
      viajes = [for (final v in lleva) (v.id, v.recogidaEn)];
  }
  final de24 = PlatformDispatcher.instance.alwaysUse24HourFormat;
  return [
    for (final (id, hora) in viajes)
      (
        clave: id,
        cuando: hora.subtract(Duration(minutes: antes)),
        hasta: hora,
        titulo: 'Tienes un viaje ${aLasTexto(hora, de24: de24)}',
        texto: 'Falta poco. Toca para verlo o llamar.',
      ),
  ];
});
