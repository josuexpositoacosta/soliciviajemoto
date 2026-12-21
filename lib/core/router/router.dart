import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:soliciviajemoto/features/inicio/inicio_pantalla.dart';

/// Rutas de la app. Cada función nueva añade aquí las suyas.
abstract final class Rutas {
  static const String inicio = '/';
}

final routerProvider = Provider<GoRouter>((ref) {
  return GoRouter(
    initialLocation: Rutas.inicio,
    routes: [
      GoRoute(
        path: Rutas.inicio,
        builder: (context, state) => const InicioPantalla(),
      ),
    ],
  );
});
