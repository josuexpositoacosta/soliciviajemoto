import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:soliciviajemoto/core/router/rutas.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/barra.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/features/auth/auth_repositorio.dart';
import 'package:soliciviajemoto/features/auth/confirmar_salir.dart';
import 'package:soliciviajemoto/features/conductores/mis_conductores.dart';
import 'package:soliciviajemoto/features/conductores/mis_conductores_vista.dart';
import 'package:soliciviajemoto/features/conductores/visibilidad.dart';
import 'package:soliciviajemoto/features/conductores/visibilidad_vista.dart';
import 'package:soliciviajemoto/features/inicio/cliente_inicio.dart';
import 'package:soliciviajemoto/features/inicio/compartir_posicion.dart';
import 'package:soliciviajemoto/features/inicio/conductor_inicio.dart';
import 'package:soliciviajemoto/features/lugares/mis_lugares_pantalla.dart';
import 'package:soliciviajemoto/features/pedidos/pedido_en_curso.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';
import 'package:soliciviajemoto/features/uso/uso.dart';

/// Inicio tras el alta, con la barra inferior: P05, Conductores y Perfil (cliente) o P10, Mis viajes y Perfil (conductor).
class InicioPantalla extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<InicioPantalla> createState() => _InicioPantallaState();
}

class _InicioPantallaState extends ConsumerState<InicioPantalla> {
  int _pestana = 0;
  late final AppLifecycleListener _ciclo;

  @override
  void initState() {
    super.initState();
    _ciclo = AppLifecycleListener(
      onResume: () {
        if (ref.read(perfilProvider).value?.rol == Rol.conductor) {
          ref.read(visibilidadProvider.notifier).alVolver();
        }
        _ponerAlDia();
      },
    );
  }

  @override
  void dispose() {
    _ciclo.dispose();
    super.dispose();
  }

  void _ir(int pestana) {
    setState(() => _pestana = pestana);
    _ponerAlDia();
  }

  /// Lo que se ve en la pestaña abierta se consulta al abrirla, no en bucle.
  void _ponerAlDia() {
    final rol = ref.read(perfilProvider).value?.rol;
    if (_pestana == 1 && rol == Rol.cliente) {
      unawaited(ref.read(misConductoresProvider.notifier).abrir());
    } else if (_pestana == 2 && rol == Rol.conductor) {
      unawaited(ref.read(visibilidadProvider.notifier).abrir());
    }
  }

  @override
  Widget build(BuildContext context) {
    final rol = ref.watch(perfilProvider.select((p) => p.value?.rol));
    // Evento «inicio» para la app Admin, una vez por arranque.
    ref.watch(inicioRegistradoProvider);
    final conductor = rol == Rol.conductor;
    // Si apagó su ficha sin red, hay que mandarlo aunque no abra el perfil.
    if (conductor) ref.listen(visibilidadProvider, (_, _) {});
    ref.listen(
      perfilProvider.select((p) => p.value?.rol),
      (_, _) => _ponerAlDia(),
    );
    void abrirPerfil() => _ir(2);
    // «Atrás» vuelve a la primera pestaña; desde ella, sale de la app.
    return PopScope(
      canPop: _pestana == 0,
      onPopInvokedWithResult: (salio, _) {
        if (!salio) setState(() => _pestana = 0);
      },
      child: Scaffold(
        body: IndexedStack(
          index: _pestana,
          // Cada pestaña ocupa todo el cuerpo (si no, las que usan listas pueden quedarse en 0 de alto).
          sizing: StackFit.expand,
          children: [
            if (conductor)
              ConductorInicio(alAbrirPerfil: abrirPerfil)
            else
              ClienteInicio(
                alAbrirPerfil: abrirPerfil,
                alMostrar: () => setState(() => _pestana = 0),
              ),
            if (conductor) const _MisViajes() else const MisConductores(),
            const _Perfil(),
          ],
        ),
        bottomNavigationBar: BarraInferior(
          elegido: _pestana,
          alElegir: _ir,
          destinos: [
            if (conductor)
              const Destino(Icons.notifications, 'Solicitudes')
            else
              const Destino(Icons.home, 'Inicio'),
            if (conductor)
              const Destino(Icons.history, 'Mis viajes')
            else
              const Destino(Icons.group, 'Conductores'),
            const Destino(Icons.person, 'Perfil'),
          ],
        ),
      ),
    );
  }
}

/// Mis viajes del conductor (se rellena en la fase 4 con el archivo).
class _MisViajes extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    return SafeArea(
      bottom: false,
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(Medidas.l),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: Medidas.anchoMaximo),
            child: Column(
              children: [
                const IconoCirculo(
                  icono: Icons.history,
                  tono: Tono.neutro,
                  grande: true,
                ),
                const SizedBox(height: Medidas.m),
                Text(
                  'Tus viajes hechos',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: Medidas.s),
                Text(
                  'Los de hoy y los de esta semana, con lo que ganaste, están en «Mi día». Pronto verás aquí la lista completa.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: Letra.cuerpo, color: p.tenue),
                ),
                const SizedBox(height: Medidas.l),
                Boton(
                  key: const Key('ir-a-mi-dia'),
                  texto: 'Ver «Mi día»',
                  icono: Icons.today,
                  tipo: TipoBoton.tonal,
                  alPulsar: () => context.push(Rutas.miDia).ignore(),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Perfil: quién eres, tu ciudad, cambiar entre cliente y conductor, y salir.
class _Perfil extends ConsumerStatefulWidget {
  const new();

  @override
  ConsumerState<_Perfil> createState() => _PerfilState();
}

class _PerfilState extends ConsumerState<_Perfil> {
  bool _cambiando = false;
  String? _error;

  void _aConductor() {
    final enCurso = ref.read(pedidoEnCursoProvider).value;
    final ocupado = enCurso != null && (enCurso.abierta || enCurso.asignada);
    setState(
      () => _error = ocupado
          ? 'Tienes un pedido en curso. Termínalo o cancélalo antes de pasar a conductor.'
          : null,
    );
    if (!ocupado) context.push(Rutas.conductor).ignore();
  }

  Future<void> _aCliente() async {
    final si = await confirmar(
      context,
      titulo: '¿Pasar a cliente?',
      detalle: 'Dejas de recibir solicitudes. Tu transporte queda guardado por si vuelves.',
      si: 'Pasar a cliente',
      no: 'Seguir de conductor',
    );
    if (!si || !mounted) return;
    setState(() {
      _cambiando = true;
      _error = null;
    });
    try {
      await ref.read(perfilProvider.notifier).completar(rol: Rol.cliente);
    } on RegistroFallido catch (e) {
      if (mounted) setState(() => _error = e.mensaje);
    } finally {
      if (mounted) setState(() => _cambiando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    final usuario = ref.watch(usuarioProvider).value;
    final perfil = ref.watch(perfilProvider).value;
    if (usuario == null) return const SizedBox.shrink();
    final conductor = perfil?.rol == Rol.conductor;
    return SafeArea(
      bottom: false,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: Medidas.anchoMaximo),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(Medidas.m),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Avatar(iniciales: usuario.iniciales, grande: true),
                ),
                const SizedBox(height: Medidas.sm),
                Text(
                  'Hola, ${usuario.nombre.split(' ').first}',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: Medidas.xs),
                // El correo no tiene espacios donde partirse: se encoge si no cabe.
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    usuario.email,
                    style: TextStyle(fontSize: Letra.mini, color: p.tenue),
                  ),
                ),
                const SizedBox(height: Medidas.sm),
                Center(
                  child: Etiqueta(
                    texto: conductor
                        ? 'Registrado como conductor'
                        : 'Registrado como cliente',
                    icono: Icons.check_circle,
                  ),
                ),
                const SizedBox(height: Medidas.l),
                Boton(
                  key: const Key('boton-cambiar-ubicacion'),
                  texto: 'En ${perfil?.ciudad ?? '…'} · cambiar',
                  tipo: TipoBoton.tonal,
                  icono: Icons.location_on,
                  alPulsar: () => context.push(Rutas.ubicacion),
                ),
                const SizedBox(height: Medidas.s),
                if (!conductor) ...[
                  Boton(
                    key: const Key('boton-mis-lugares'),
                    texto: 'Mis lugares',
                    tipo: TipoBoton.tonal,
                    icono: Icons.bookmarks,
                    alPulsar: () => MisLugaresPantalla.abrir(context, ref),
                  ),
                  const SizedBox(height: Medidas.s),
                ],
                if (conductor) ...[
                  Boton(
                    key: const Key('boton-datos-conductor'),
                    texto: 'Mi transporte y mi teléfono',
                    tipo: TipoBoton.tonal,
                    icono: Icons.edit,
                    alPulsar: () => context.push(Rutas.conductor),
                  ),
                  const SizedBox(height: Medidas.l),
                  const VisibilidadConductor(),
                  const SizedBox(height: Medidas.l),
                ],
                Boton(
                  key: const Key('boton-cambiar-tipo'),
                  texto: conductor ? 'Pasar a cliente' : 'Pasar a conductor',
                  tipo: TipoBoton.tonal,
                  icono: conductor ? Icons.hail : Icons.commute,
                  cargando: _cambiando,
                  alPulsar: conductor ? _aCliente : _aConductor,
                ),
                if (_error case final error?) ...[
                  const SizedBox(height: Medidas.s),
                  Nota(
                    key: const Key('error-cambiar-tipo'),
                    texto: error,
                    icono: Icons.error,
                    error: true,
                  ),
                ],
                const SizedBox(height: Medidas.s),
                Boton(
                  key: const Key('boton-salir'),
                  texto: 'Salir',
                  tipo: TipoBoton.tonal,
                  icono: Icons.logout,
                  alPulsar: () async {
                    if (!await confirmarSalir(context, ref) || !mounted) {
                      return;
                    }
                    // Al salir deja de estar disponible: nadie debe encontrar a quien no tiene la app abierta.
                    // Sin red, el servidor se entera la próxima vez que entre; mientras, su posición se queda vieja (docs/09).
                    final auth = ref.read(authRepositorioProvider);
                    if (perfil?.disponible ?? false) {
                      await ref
                          .read(compartirPosicionProvider.notifier)
                          .dejar();
                    }
                    await auth.salir();
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
