import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:soliciviajemoto/features/ubicacion/ubicacion.dart';

/// Con la ubicación del teléfono apagada, avisa en cuanto se enciende: también si se hizo desde la cortina de ajustes, sin salir
/// de la app. Lo dice Android; no se pregunta nada ni se enciende el GPS.
class VigiaUbicacion {
  new({required this.gps, required this.alEncender, this.escondida = false});

  final Gps Function() gps;
  final VoidCallback alEncender;

  /// Avisa también con la app escondida. Si no, quien vigila ya lo mira al volver.
  final bool escondida;

  StreamSubscription<void>? _oye;

  /// Hay que llamarlo cada vez que cambie si falta encenderla.
  void mirar({required bool si}) {
    if (si == (_oye != null)) return;
    if (!si) {
      unawaited(_oye?.cancel());
      _oye = null;
      return;
    }
    _oye = gps().encendida().listen(
      (_) {
        if (escondida || _aLaVista) alEncender();
      },
      // Sin aviso queda como siempre: al volver a la app o al tocar el botón.
      onError: (Object _) {},
    );
  }

  bool get _aLaVista => switch (WidgetsBinding.instance.lifecycleState) {
    AppLifecycleState.hidden ||
    AppLifecycleState.paused ||
    AppLifecycleState.detached => false,
    _ => true,
  };
}
