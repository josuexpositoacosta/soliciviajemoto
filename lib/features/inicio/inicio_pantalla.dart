import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:soliciviajemoto/core/router/rutas.dart';
import 'package:soliciviajemoto/core/ui/barra.dart';
import 'package:soliciviajemoto/features/actualizar/aviso_version.dart';
import 'package:soliciviajemoto/features/conductores/mis_conductores.dart';
import 'package:soliciviajemoto/features/archivo/pestana_conductores.dart';
import 'package:soliciviajemoto/features/conductores/opciones.dart';
import 'package:soliciviajemoto/features/conductores/visibilidad.dart';
import 'package:soliciviajemoto/features/funciones/tira_novedades.dart';
import 'package:soliciviajemoto/features/inicio/cliente_inicio.dart';
import 'package:soliciviajemoto/features/inicio/conductor_inicio.dart';
import 'package:soliciviajemoto/features/inicio/volver_al_inicio.dart';
import 'package:soliciviajemoto/features/invitar/invitar.dart';
import 'package:soliciviajemoto/features/pedidos/mi_dia.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';
import 'package:soliciviajemoto/features/perfil/perfil_pantalla.dart';
import 'package:soliciviajemoto/features/ubicacion/boton_ubicarse.dart';
import 'package:soliciviajemoto/features/ubicacion/ciudad_gps.dart';
import 'package:soliciviajemoto/features/ubicacion/tira_ubicacion.dart';
import 'package:soliciviajemoto/features/uso/uso.dart';

/// Inicio tras el alta, con la barra inferior: P05, Conductores y Perfil (cliente) o P10, Mi día y Perfil (conductor).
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
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_invitar()));
  }

  /// Solo mira el teléfono; consulta únicamente si quedó un código sin mandar.
  Future<void> _invitar() async {
    if (!mounted || ref.read(perfilProvider).value?.rol != Rol.conductor)
      return;
    final preguntar = await ref.read(invitarProvider.notifier).alEntrar();
    if (preguntar && mounted) {
      context.push(Rutas.ponerCodigo, extra: true).ignore();
    }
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
    // Un código puesto sin internet sale solo: se dice cómo quedó.
    if (conductor) {
      ref.listen(invitarProvider, (antes, ahora) {
        if (antes?.pendiente == null || antes?.pendiente?.error != null) return;
        // Con otra pantalla delante, lo dice ella.
        if (!(ModalRoute.of(context)?.isCurrent ?? false)) return;
        final texto = ahora.pendiente?.error != null
            ? 'Tu código de invitación no valió: míralo en Perfil, «Invitar».'
            : ahora.pendiente == null && ahora.puesta != null
            ? 'Código puesto. Te invitó ${ahora.puesta!.nombre ?? 'un conductor'}.'
            : null;
        if (texto == null) return;
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(texto)));
      });
    }
    // Si apagó su ficha sin red, hay que mandarlo aunque no abra el perfil.
    if (conductor) {
      ref
        ..listen(visibilidadProvider, (_, _) {})
        // Lo que puede hacer llegó al abrir: se recoge antes de que caduque.
        ..listen(opcionesProvider, (_, _) {});
    }
    ref.listen(
      perfilProvider.select((p) => p.value?.rol),
      (_, _) => _ponerAlDia(),
    );
    ref.listen(volverAlInicioProvider, (_, _) => _ir(0));
    // Aquí y no en el inicio de cada uno: puede llegar con otra pestaña o el pedido delante.
    ref.listen(ciudadGpsProvider, (_, nueva) {
      if (nueva != null) avisarGps(context, 'Estás en ${nueva.ciudad}.');
    });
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
              const ConductorInicio()
            else
              ClienteInicio(alMostrar: () => setState(() => _pestana = 0)),
            if (conductor)
              const MiDiaPantalla()
            else
              const PestanaConductores(),
            const PerfilPantalla(),
          ],
        ),
        bottomNavigationBar: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_pestana == 0) ...const [TiraNovedades(), TiraUbicacion()],
            const AvisoVersionTira(),
            BarraInferior(
              elegido: _pestana,
              alElegir: _ir,
              destinos: [
                if (conductor)
                  const Destino(Icons.notifications, 'Solicitudes')
                else
                  const Destino(Icons.home, 'Inicio'),
                if (conductor)
                  const Destino(Icons.today, 'Mi día')
                else
                  const Destino(Icons.group, 'Conductores'),
                const Destino(Icons.person, 'Perfil'),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
