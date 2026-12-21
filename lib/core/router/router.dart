import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:soliciviajemoto/features/auth/auth_repositorio.dart';
import 'package:soliciviajemoto/features/auth/entrada_pantalla.dart';
import 'package:soliciviajemoto/features/inicio/inicio_pantalla.dart';

/// Rutas de la app. Cada función nueva añade aquí las suyas.
abstract final class Rutas {
  static const String entrada = '/entrada';
  static const String inicio = '/';
}

final routerProvider = Provider<GoRouter>((ref) {
  // El router se reevalúa (redirect) cada vez que se entra o se sale.
  final sesion = ValueNotifier<bool>(
    ref.read(authRepositorioProvider).actual != null,
  );
  ref
    ..listen(usuarioProvider, (_, siguiente) {
      sesion.value = siguiente.value != null;
    })
    ..onDispose(sesion.dispose);

  return GoRouter(
    initialLocation: Rutas.inicio,
    refreshListenable: sesion,
    redirect: (context, state) {
      final enEntrada = state.matchedLocation == Rutas.entrada;
      if (!sesion.value) return enEntrada ? null : Rutas.entrada;
      if (enEntrada) return Rutas.inicio;
      return null;
    },
    routes: [
      GoRoute(
        path: Rutas.entrada,
        builder: (context, state) => const EntradaPantalla(),
      ),
      GoRoute(
        path: Rutas.inicio,
        builder: (context, state) => const InicioPantalla(),
      ),
    ],
  );
});
