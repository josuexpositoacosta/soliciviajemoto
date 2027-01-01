import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/core/router/rutas.dart';
import 'package:soliciviajemoto/features/actividades/actividades_pantalla.dart';
import 'package:soliciviajemoto/features/archivo/archivo_repositorio.dart';
import 'package:soliciviajemoto/features/archivo/viaje_pasado_pantalla.dart';
import 'package:soliciviajemoto/features/auth/auth_repositorio.dart';
import 'package:soliciviajemoto/features/auth/entrada_pantalla.dart';
import 'package:soliciviajemoto/features/auxilio/ayuda_pantalla.dart';
import 'package:soliciviajemoto/features/auxilio/ayudar_pantalla.dart';
import 'package:soliciviajemoto/features/conductores/buscar_conductor_pantalla.dart';
import 'package:soliciviajemoto/features/inicio/cargando_pantalla.dart';
import 'package:soliciviajemoto/features/inicio/inicio_pantalla.dart';
import 'package:soliciviajemoto/features/invitar/invitar_pantalla.dart';
import 'package:soliciviajemoto/features/invitar/poner_codigo_pantalla.dart';
import 'package:soliciviajemoto/features/licencia/licencia.dart';
import 'package:soliciviajemoto/features/licencia/licencia_pantalla.dart';
import 'package:soliciviajemoto/features/negocios/mi_negocio_pantalla.dart';
import 'package:soliciviajemoto/features/negocios/negocios_pantalla.dart';
import 'package:soliciviajemoto/features/niveles/nivel_pantalla.dart';
import 'package:soliciviajemoto/features/pedidos/conductor_control.dart';
import 'package:soliciviajemoto/features/pedidos/entregas.dart';
import 'package:soliciviajemoto/features/pedidos/mi_dia.dart';
import 'package:soliciviajemoto/features/pedidos/ofertar_pantalla.dart';
import 'package:soliciviajemoto/features/pedidos/ofertas_pantalla.dart';
import 'package:soliciviajemoto/features/pedidos/pedido.dart';
import 'package:soliciviajemoto/features/pedidos/pedido_en_curso.dart';
import 'package:soliciviajemoto/features/pedidos/pedir_pantalla.dart';
import 'package:soliciviajemoto/features/pedidos/viaje_conductor_pantalla.dart';
import 'package:soliciviajemoto/features/pedidos/viaje_pantalla.dart';
import 'package:soliciviajemoto/features/perfil/borrar_cuenta_pantalla.dart';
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
    return ref.read(licenciaProvider).vale
        ? Acceso.listo
        : Acceso.licenciaNoValida;
  }

  /// Sin licencia solo se abre un viaje ya acordado y en marcha, para acabarlo, y la ayuda en el camino. Si [aqui] lo es,
  /// su ruta encima de la pantalla de licencia; si no, null.
  String? viajePorAcabar(String aqui) {
    final ahora = ref.read(relojProvider)();
    final suyos = ref
        .read(todoEnCursoProvider)
        .where((e) => e.viajeEnMarcha(ahora));
    if (aqui == Rutas.viaje || aqui == Rutas.licenciaViaje) {
      return suyos.isEmpty ? null : Rutas.licenciaViaje;
    }
    for (final e in suyos) {
      final encima = Rutas.licenciaMiViaje(e.solicitud.id);
      if (aqui == Rutas.miViaje(e.solicitud.id) || aqui == encima) {
        return encima;
      }
    }
    // En pausa también se puede quedar tirado: si no puede pedirla, lo dice el servidor.
    if (aqui == Rutas.ayuda || aqui == Rutas.licenciaAyuda) {
      return ref.read(perfilProvider).value?.rol == Rol.conductor
          ? Rutas.licenciaAyuda
          : null;
    }
    // Lo mantiene vivo el inicio del conductor o la pantalla de licencia.
    if (!ref.exists(conductorProvider)) return null;
    for (final v in ref.read(conductorProvider).viajes ?? const <Viaje>[]) {
      final encima = Rutas.licenciaViajeConductor(v.id);
      if ((aqui == Rutas.viajeConductor(v.id) || aqui == encima) &&
          !v.olvidado(ahora)) {
        return encima;
      }
    }
    // Uno entregado del que falta llevar el dinero.
    for (final id in ref.read(entregasProvider).keys) {
      final encima = Rutas.licenciaViajeConductor(id);
      if (aqui == Rutas.viajeConductor(id) || aqui == encima) return encima;
    }
    return null;
  }

  late final GoRouter router;

  /// El viaje que estaba delante justo cuando la licencia dejó de valer: se sigue en él.
  String? seguirEn;

  // El router se reevalúa (redirect) con cada entrada, salida o cambio del perfil.
  final acceso = ValueNotifier<Acceso>(calcular());
  void actualizar(_, _) {
    final nuevo = calcular();
    if (nuevo == Acceso.licenciaNoValida && acceso.value != nuevo) {
      // Suele estar encima del inicio, y «redirect» solo recibe lo de abajo.
      final delante = router.routerDelegate.currentConfiguration.lastOrNull;
      seguirEn = delante == null
          ? null
          : viajePorAcabar(delante.matchedLocation);
    }
    acceso.value = nuevo;
  }

  String? sinLicencia(String aqui) {
    final seguir = seguirEn;
    seguirEn = null;
    if (seguir != null) return seguir == aqui ? null : seguir;
    return aqui == Rutas.licencia ||
            // En pausa también se puede borrar la cuenta.
            aqui == Rutas.borrarCuenta ||
            viajePorAcabar(aqui) != null
        ? null
        : Rutas.licencia;
  }

  ref
    ..listen(usuarioProvider, actualizar)
    ..listen(perfilProvider, actualizar)
    ..listen(licenciaProvider, actualizar)
    ..onDispose(acceso.dispose);

  return router = GoRouter(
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
        Acceso.licenciaNoValida => sinLicencia(aqui),
        Acceso.listo =>
          aqui == Rutas.entrada ||
                  aqui == Rutas.cargando ||
                  aqui.startsWith(Rutas.licencia) ||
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
        routes: [
          GoRoute(
            path: 'ayuda',
            builder: (context, state) => const AyudaPantalla(),
          ),
          GoRoute(
            path: 'viaje',
            builder: (context, state) => const ViajePantalla(),
          ),
          GoRoute(
            path: 'viaje/:id',
            builder: (context, state) =>
                ViajePantalla(id: state.pathParameters['id']),
          ),
          GoRoute(
            path: 'viaje-conductor/:id',
            builder: (context, state) => ViajeConductorPantalla(
              solicitudId: state.pathParameters['id']!,
            ),
          ),
        ],
      ),
      GoRoute(
        path: Rutas.ubicacion,
        builder: (context, state) => UbicacionPantalla(
          modo: switch (state.extra) {
            final ModoUbicacion m => m,
            _ => ModoUbicacion.gps,
          },
        ),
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
        path: Rutas.miViaje(':id'),
        builder: (context, state) =>
            ViajePantalla(id: state.pathParameters['id']),
      ),
      GoRoute(
        path: Rutas.buscarConductor,
        builder: (context, state) => const BuscarConductorPantalla(),
      ),
      GoRoute(
        path: Rutas.ayuda,
        builder: (context, state) => const AyudaPantalla(),
      ),
      GoRoute(
        path: Rutas.ayudar,
        builder: (context, state) => const AyudarPantalla(),
      ),
      GoRoute(
        path: Rutas.invitar,
        builder: (context, state) => const InvitarPantalla(),
      ),
      GoRoute(
        path: Rutas.ponerCodigo,
        builder: (context, state) =>
            PonerCodigoPantalla(enAlta: state.extra == true),
      ),
      GoRoute(
        path: Rutas.borrarCuenta,
        builder: (context, state) => const BorrarCuentaPantalla(),
      ),
      GoRoute(
        path: Rutas.miNivel,
        builder: (context, state) => const NivelPantalla(),
      ),
      GoRoute(
        path: Rutas.negocios,
        builder: (context, state) => NegociosPantalla(
          categoria: switch (state.extra) {
            final int id => id,
            _ => null,
          },
        ),
      ),
      GoRoute(
        path: Rutas.miNegocio,
        builder: (context, state) => const MiNegocioPantalla(),
      ),
      GoRoute(
        path: Rutas.actividades,
        builder: (context, state) => const ActividadesPantalla(),
      ),
      GoRoute(
        path: Rutas.miDia,
        builder: (context, state) => const MiDiaPantalla(),
      ),
      GoRoute(
        path: Rutas.viajePasado(':id'),
        // Sin el viaje (la app se rehízo) no hay qué enseñar.
        redirect: (context, state) =>
            state.extra is ViajePasado ? null : Rutas.inicio,
        builder: (context, state) =>
            ViajePasadoPantalla(viaje: state.extra! as ViajePasado),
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
