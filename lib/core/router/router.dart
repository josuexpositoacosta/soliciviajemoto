import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:soliciviajemoto/core/router/rutas.dart';
import 'package:soliciviajemoto/features/auth/auth_repositorio.dart';
import 'package:soliciviajemoto/features/auth/entrada_pantalla.dart';
import 'package:soliciviajemoto/features/inicio/cargando_pantalla.dart';
import 'package:soliciviajemoto/features/inicio/inicio_pantalla.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';
import 'package:soliciviajemoto/features/registro/moto_pantalla.dart';
import 'package:soliciviajemoto/features/registro/tipo_pantalla.dart';
import 'package:soliciviajemoto/features/ubicacion/ubicacion_pantalla.dart';

export 'package:soliciviajemoto/core/router/rutas.dart';

/// En qué punto está el usuario: decide a qué parte de la app puede ir.
enum Acceso {
  sinSesion,
  cargando,
  registroPendiente,
  ubicacionPendiente,
  listo,
}

final routerProvider = Provider<GoRouter>((ref) {
  Acceso calcular() {
    final usuario =
        ref.read(usuarioProvider).value ??
        ref.read(authRepositorioProvider).actual;
    if (usuario == null) return Acceso.sinSesion;
    final perfil = ref.read(perfilProvider).value;
    // Sin perfil (o el de otra cuenta mientras se recarga): esperar.
    if (perfil == null || perfil.id != usuario.id) return Acceso.cargando;
    if (!perfil.registroCompleto) return Acceso.registroPendiente;
    // Paso 3 del alta: sin ciudad no se puede buscar ni ofrecer viajes.
    return perfil.ciudad == null ? Acceso.ubicacionPendiente : Acceso.listo;
  }

  // El router se reevalúa (redirect) con cada entrada, salida o cambio del perfil.
  final acceso = ValueNotifier<Acceso>(calcular());
  void actualizar(_, _) => acceso.value = calcular();
  ref
    ..listen(usuarioProvider, actualizar)
    ..listen(perfilProvider, actualizar)
    ..onDispose(acceso.dispose);

  return GoRouter(
    initialLocation: Rutas.inicio,
    refreshListenable: acceso,
    redirect: (context, state) {
      final aqui = state.matchedLocation;
      final enRegistro = aqui.startsWith(Rutas.registro);
      return switch (acceso.value) {
        Acceso.sinSesion => aqui == Rutas.entrada ? null : Rutas.entrada,
        Acceso.cargando => aqui == Rutas.cargando ? null : Rutas.cargando,
        Acceso.registroPendiente => enRegistro ? null : Rutas.registro,
        Acceso.ubicacionPendiente =>
          aqui == Rutas.ubicacion ? null : Rutas.ubicacion,
        Acceso.listo =>
          aqui == Rutas.entrada || aqui == Rutas.cargando || enRegistro
              ? Rutas.inicio
              : null,
      };
    },
    routes: [
      GoRoute(
        path: Rutas.entrada,
        builder: (context, state) => const EntradaPantalla(),
      ),
      GoRoute(
        path: Rutas.cargando,
        builder: (context, state) => const CargandoPantalla(),
      ),
      GoRoute(
        path: Rutas.registro,
        builder: (context, state) => const TipoPantalla(),
        routes: [
          GoRoute(
            path: 'moto',
            builder: (context, state) => const MotoPantalla(),
          ),
        ],
      ),
      GoRoute(
        path: Rutas.ubicacion,
        builder: (context, state) => const UbicacionPantalla(),
      ),
      GoRoute(
        path: Rutas.inicio,
        builder: (context, state) => const InicioPantalla(),
      ),
    ],
  );
});
