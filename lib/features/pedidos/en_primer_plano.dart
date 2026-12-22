import 'package:flutter/widgets.dart';

/// Avisa a una pantalla de cuándo está a la vista con la app en primer plano, para que solo entonces gaste datos.
/// Al cerrarse la pantalla no avisa: lo que haya abierto se cierra en su `dispose`.
mixin EnPrimerPlano<T extends StatefulWidget> on State<T> {
  late final AppLifecycleListener _ciclo;

  void alCambiarPlano({required bool visible});

  // «inactive» es, p. ej., con la barra de avisos bajada: la pantalla se sigue viendo.
  static bool _seVe(AppLifecycleState? estado) =>
      estado == null ||
      estado == AppLifecycleState.resumed ||
      estado == AppLifecycleState.inactive;

  @override
  void initState() {
    super.initState();
    _ciclo = AppLifecycleListener(
      onStateChange: (estado) => alCambiarPlano(visible: _seVe(estado)),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _seVe(WidgetsBinding.instance.lifecycleState)) {
        alCambiarPlano(visible: true);
      }
    });
  }

  @override
  void dispose() {
    _ciclo.dispose();
    super.dispose();
  }
}
