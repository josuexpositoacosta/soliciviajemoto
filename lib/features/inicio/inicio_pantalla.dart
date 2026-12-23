import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:soliciviajemoto/core/router/rutas.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/barra.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/features/conductores/mis_conductores.dart';
import 'package:soliciviajemoto/features/conductores/mis_conductores_vista.dart';
import 'package:soliciviajemoto/features/conductores/visibilidad.dart';
import 'package:soliciviajemoto/features/inicio/cliente_inicio.dart';
import 'package:soliciviajemoto/features/inicio/conductor_inicio.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';
import 'package:soliciviajemoto/features/perfil/perfil_pantalla.dart';
import 'package:soliciviajemoto/features/uso/uso.dart';

/// Inicio tras el alta: P05 (cliente) o P10 (conductor), Mis viajes y Perfil, con la barra inferior.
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
            const PerfilPantalla(),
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
            const Destino(Icons.history, 'Mis viajes'),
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
