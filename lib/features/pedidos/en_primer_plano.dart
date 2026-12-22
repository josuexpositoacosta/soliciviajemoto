import 'package:flutter/widgets.dart';

/// Avisa a una pantalla de cuándo está a la vista con la app en primer plano, para que solo entonces gaste datos.
/// Al cerrarse la pantalla no avisa: lo que haya abierto se cierra en su `dispose`.
mixin EnPrimerPlano<T extends StatefulWidget> on State<T> {
  late final AppLifecycleListener _ciclo;
  bool _visible = false;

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
      onStateChange: (estado) => _poner(visible: _seVe(estado)),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _seVe(WidgetsBinding.instance.lifecycleState)) {
        _poner(visible: true);
      }
    });
  }

  /// Bajar y subir la barra de avisos no puede cerrar y abrir el canal.
  void _poner({required bool visible}) {
    if (visible == _visible) return;
    _visible = visible;
    alCambiarPlano(visible: visible);
  }

  @override
  void dispose() {
    _ciclo.dispose();
    super.dispose();
  }
}
