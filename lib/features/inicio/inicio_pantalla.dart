import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:soliciviajemoto/core/router/rutas.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/barra.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/features/auth/auth_repositorio.dart';
import 'package:soliciviajemoto/features/inicio/cliente_inicio.dart';
import 'package:soliciviajemoto/features/inicio/motorista_inicio.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';
import 'package:soliciviajemoto/features/uso/uso.dart';

/// Inicio tras el alta: P05 (cliente) o P10 (motorista), Mis viajes y Perfil, con la barra inferior.
class InicioPantalla extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<InicioPantalla> createState() => _InicioPantallaState();
}

class _InicioPantallaState extends ConsumerState<InicioPantalla> {
  int _pestana = 0;

  @override
  Widget build(BuildContext context) {
    final rol = ref.watch(perfilProvider.select((p) => p.value?.rol));
    // Evento «inicio» para la app Admin, una vez por arranque.
    ref.watch(inicioRegistradoProvider);
    final motorista = rol == Rol.conductor;
    void abrirPerfil() => setState(() => _pestana = 2);
    return Scaffold(
      body: IndexedStack(
        index: _pestana,
        // Cada pestaña ocupa todo el cuerpo (si no, las que usan listas pueden quedarse en 0 de alto).
        sizing: StackFit.expand,
        children: [
          if (motorista)
            MotoristaInicio(alAbrirPerfil: abrirPerfil)
          else
            ClienteInicio(alAbrirPerfil: abrirPerfil),
          const _MisViajes(),
          const _Perfil(),
        ],
      ),
      bottomNavigationBar: BarraInferior(
        elegido: _pestana,
        alElegir: (i) => setState(() => _pestana = i),
        destinos: [
          if (motorista)
            const Destino(Icons.notifications, 'Solicitudes')
          else
            const Destino(Icons.home, 'Inicio'),
          const Destino(Icons.history, 'Mis viajes'),
          const Destino(Icons.person, 'Perfil'),
        ],
      ),
    );
  }
}

/// Mis viajes (se rellena en la fase 4 con el archivo y «Mis motoristas»).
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
                  'Aún no tienes viajes',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: Medidas.s),
                Text(
                  'Aquí verás tus viajes y podrás volver a llamar a los motoristas con los que viajaste.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: Letra.cuerpo, color: p.tenue),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Perfil: quién eres, tu ciudad y salir.
class _Perfil extends ConsumerWidget {
  const new();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = Paleta.de(context);
    final usuario = ref.watch(usuarioProvider).value;
    final perfil = ref.watch(perfilProvider).value;
    if (usuario == null) return const SizedBox.shrink();
    return SafeArea(
      bottom: false,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: Medidas.anchoMaximo),
          child: ListView(
            padding: const EdgeInsets.all(Medidas.m),
            children: [
              Center(
                child: Avatar(
                  iniciales: usuario.iniciales,
                  fotoUrl: usuario.fotoUrl,
                  grande: true,
                ),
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
                  texto: perfil?.rol == Rol.conductor
                      ? 'Registrado como motorista'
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
              Boton(
                key: const Key('boton-salir'),
                texto: 'Salir',
                tipo: TipoBoton.tonal,
                icono: Icons.logout,
                alPulsar: () async {
                  // Al salir deja de estar disponible: nadie debe encontrar a quien no tiene la app abierta.
                  if (perfil?.disponible ?? false) {
                    try {
                      await ref
                          .read(perfilProvider.notifier)
                          .cambiarDisponible(disponible: false);
                    } on Exception {
                      // Sin red: igualmente deja de verse a los 5 minutos.
                    }
                  }
                  await ref.read(authRepositorioProvider).salir();
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}
