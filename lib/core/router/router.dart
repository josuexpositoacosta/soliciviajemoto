import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:soliciviajemoto/core/router/rutas.dart';
import 'package:soliciviajemoto/features/auth/auth_repositorio.dart';
import 'package:soliciviajemoto/features/auth/entrada_pantalla.dart';
import 'package:soliciviajemoto/features/conductores/buscar_conductor_pantalla.dart';
import 'package:soliciviajemoto/features/inicio/cargando_pantalla.dart';
import 'package:soliciviajemoto/features/inicio/inicio_pantalla.dart';
import 'package:soliciviajemoto/features/licencia/licencia.dart';
import 'package:soliciviajemoto/features/licencia/licencia_pantalla.dart';
import 'package:soliciviajemoto/features/pedidos/mi_dia.dart';
import 'package:soliciviajemoto/features/pedidos/ofertar_pantalla.dart';
import 'package:soliciviajemoto/features/pedidos/ofertas_pantalla.dart';
import 'package:soliciviajemoto/features/pedidos/pedir_pantalla.dart';
import 'package:soliciviajemoto/features/pedidos/solicitudes_mapa_pantalla.dart';
import 'package:soliciviajemoto/features/pedidos/viaje_conductor_pantalla.dart';
import 'package:soliciviajemoto/features/pedidos/viaje_pantalla.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';
import 'package:soliciviajemoto/features/registro/tipo_pantalla.dart';
import 'package:soliciviajemoto/features/registro/transporte_pantalla.dart';
import 'package:soliciviajemoto/features/ubicacion/ubicacion_pantalla.dart';

export 'package:soliciviajemoto/core/router/rutas.dart';

/// En qué punto está el usuario: decide a qué parte de la app puede ir.
enum Acceso {
  sinSesion,
  cargando,
  registroPendiente,
  ubicacionPendiente,
  licenciaNoValida,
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
    if (perfil.ciudad == null) return Acceso.ubicacionPendiente;
    // Sin respuesta (cargando o sin red) no se bloquea: el servidor ya impide lo que necesita licencia.
    final licencia = ref.read(licenciaProvider).value;
    return licencia != null && !licencia.valida
        ? Acceso.licenciaNoValida
        : Acceso.listo;
  }

  // El router se reevalúa (redirect) con cada entrada, salida o cambio del perfil.
  final acceso = ValueNotifier<Acceso>(calcular());
  void actualizar(_, _) => acceso.value = calcular();
  ref
    ..listen(usuarioProvider, actualizar)
    ..listen(perfilProvider, actualizar)
    ..listen(licenciaProvider, actualizar)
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
        Acceso.licenciaNoValida =>
          aqui == Rutas.licencia ? null : Rutas.licencia,
        Acceso.listo =>
          aqui == Rutas.entrada ||
                  aqui == Rutas.cargando ||
                  aqui == Rutas.licencia ||
                  enRegistro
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
            path: 'transporte',
            builder: (context, state) => const TransportePantalla(),
          ),
        ],
      ),
      // Desde el perfil: pasar a conductor o corregir sus datos.
      GoRoute(
        path: Rutas.conductor,
        builder: (context, state) => const TransportePantalla(enAlta: false),
      ),
      GoRoute(
        path: Rutas.licencia,
        builder: (context, state) => const LicenciaPantalla(),
      ),
      GoRoute(
        path: Rutas.ubicacion,
        builder: (context, state) => const UbicacionPantalla(),
      ),
      GoRoute(
        path: Rutas.inicio,
        builder: (context, state) => const InicioPantalla(),
      ),
      GoRoute(
        path: Rutas.pedir,
        builder: (context, state) => const PedirPantalla(),
      ),
      GoRoute(
        path: Rutas.ofertas,
        builder: (context, state) => const OfertasPantalla(),
      ),
      GoRoute(
        path: Rutas.viaje,
        builder: (context, state) => const ViajePantalla(),
      ),
      GoRoute(
        path: Rutas.buscarConductor,
        builder: (context, state) => const BuscarConductorPantalla(),
      ),
      GoRoute(
        path: Rutas.solicitudesMapa,
        builder: (context, state) => const SolicitudesMapaPantalla(),
      ),
      GoRoute(
        path: Rutas.miDia,
        builder: (context, state) => const MiDiaPantalla(),
      ),
      GoRoute(
        path: Rutas.ofertar(':id'),
        builder: (context, state) =>
            OfertarPantalla(solicitudId: state.pathParameters['id']!),
      ),
      GoRoute(
        path: Rutas.viajeConductor(':id'),
        builder: (context, state) =>
            ViajeConductorPantalla(solicitudId: state.pathParameters['id']!),
      ),
    ],
  );
});
