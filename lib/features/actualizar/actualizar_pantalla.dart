import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/core/ayuda/boton_ayuda.dart';
import 'package:soliciviajemoto/core/ayuda/pasos.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/cabecera.dart';
import 'package:soliciviajemoto/core/ui/fila.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/features/actualizar/actualizar_control.dart';
import 'package:soliciviajemoto/features/actualizar/textos.dart';
import 'package:soliciviajemoto/features/actualizar/version_app.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart'
    show Nota, TonoNota;
import 'package:url_launcher/url_launcher.dart';

/// Cuánto pesa la versión nueva, bajarla e instalarla. Un botón principal en cada momento.
class ActualizarPantalla extends ConsumerStatefulWidget {
  const new({super.key});

  static void abrir(BuildContext context) => Navigator.of(context)
      .push(MaterialPageRoute<void>(builder: (_) => const ActualizarPantalla()))
      .ignore();

  @override
  ConsumerState<ActualizarPantalla> createState() => _ActualizarPantallaState();
}

class _ActualizarPantallaState extends ConsumerState<ActualizarPantalla> {
  late final AppLifecycleListener _ciclo;

  ActualizarControl get _control => ref.read(actualizarProvider.notifier);

  @override
  void initState() {
    super.initState();
    _ciclo = AppLifecycleListener(onResume: () => _control.alVolver().ignore());
    // Después de pintar: cambia lo que se está pintando.
    unawaited(
      Future(() {
        if (mounted) _control.mirar().ignore();
      }),
    );
  }

  @override
  void dispose() {
    _ciclo.dispose();
    super.dispose();
  }

  bool _abriendo = false;

  /// Lo que se instale desde ahí tampoco trae el mapa: antes, a salvo.
  Future<void> _abrir(Uri pagina) async {
    if (_abriendo) return;
    setState(() => _abriendo = true);
    final aSalvo = await _control.asegurarMapa();
    if (!mounted) return;
    setState(() => _abriendo = false);
    if (!aSalvo) return;
    var bien = false;
    try {
      bien = await launchUrl(pagina, mode: LaunchMode.externalApplication);
    } on Exception {
      bien = false;
    }
    if (bien || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('No se pudo abrir la página.')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final e = ref.watch(actualizarProvider);
    final aviso = ref.watch(avisoVersionProvider).value;
    final nivel = ref.watch(nivelVersionProvider);
    final (titulo, detalle) = nivel == null || aviso == null
        ? ('Tienes la última versión', '')
        : textosAviso(nivel, aviso);
    final pagina = aviso?.paginas.firstOrNull;
    return PantallaConPie(
      cabecera: const Cabecera(
        titulo: 'Actualizar',
        accion: BotonAyuda(guia: guiaActualizar, vidrio: false),
      ),
      cuerpo: [
        MensajeCentrado(
          icono: Icons.system_update,
          tono: Tono.primario,
          titulo: e.paso == PasoActualizar.lista
              ? 'Lista para instalar'
              : titulo,
          claveTitulo: const Key('titulo-actualizar'),
          detalle: e.paso == PasoActualizar.lista
              ? 'Está comprobada. Android te preguntará si quieres actualizar; al terminar, ábrela otra vez.'
              : detalle,
        ),
        if (e.plan case final plan?) _Peso(e, plan),
        if (e.trabajando) ...[const SizedBox(height: Medidas.m), _Avance(e)],
        if (e.fallo != null) ...[
          const SizedBox(height: Medidas.m),
          Nota(
            key: const Key('fallo-actualizar'),
            texto: falloTexto(e),
            icono: switch (e.fallo!) {
              FalloActualizar.parada => Icons.pause_circle,
              FalloActualizar.permiso => Icons.lock_open,
              FalloActualizar.red => Icons.cloud_off,
              FalloActualizar.viaje ||
              FalloActualizar.viajeSinSaber => Icons.schedule,
              _ => Icons.error,
            },
            tono: switch (e.fallo!) {
              FalloActualizar.parada ||
              FalloActualizar.permiso ||
              FalloActualizar.viaje ||
              FalloActualizar.viajeSinSaber ||
              FalloActualizar.deCero => TonoNota.aviso,
              _ => TonoNota.error,
            },
          ),
        ],
      ],
      pie: [
        ..._botones(e),
        if (pagina != null &&
            e.fallo != FalloActualizar.android &&
            (e.paso == PasoActualizar.sinSaber ||
                e.fallo == FalloActualizar.danada ||
                e.fallo == FalloActualizar.enlaces)) ...[
          const SizedBox(height: Medidas.sm),
          Boton(
            key: const Key('abrir-pagina'),
            texto: 'Abrir la página de descarga',
            icono: Icons.open_in_new,
            tipo: TipoBoton.tonal,
            cargando: _abriendo,
            alPulsar: () => _abrir(pagina),
          ),
        ],
      ],
    );
  }

  List<Widget> _botones(EstadoActualizar e) => switch (e.paso) {
    PasoActualizar.mirando => [
      const Boton(
        key: Key('mirando-version'),
        texto: 'Mirando cuánto pesa…',
        cargando: true,
        alPulsar: null,
      ),
    ],
    PasoActualizar.sinSaber => [
      Boton(
        key: const Key('mirar-otra-vez'),
        texto: 'Intentar otra vez',
        icono: Icons.refresh,
        alPulsar: _control.mirar,
      ),
    ],
    PasoActualizar.elegir => [
      Boton(
        key: const Key('bajar-version'),
        texto: e.hecho > 0
            ? 'Seguir: faltan ${pesoTexto(e.plan!.total - e.hecho)}'
            : 'Bajar ${pesoTexto(e.plan!.total)}',
        icono: Icons.download,
        alPulsar: _control.bajar,
      ),
      const SizedBox(height: Medidas.sm),
      Boton(
        key: const Key('ahora-no'),
        texto: 'Ahora no',
        tipo: TipoBoton.tonal,
        alPulsar: () {
          ref.read(avisoCalladoProvider.notifier).callar();
          Navigator.of(context).maybePop();
        },
      ),
    ],
    PasoActualizar.bajando => [
      Boton(
        key: const Key('parar-version'),
        texto: 'Parar',
        icono: Icons.pause,
        tipo: TipoBoton.tonal,
        alPulsar: _control.parar,
      ),
    ],
    PasoActualizar.armando => const [
      Boton(texto: 'Preparando…', cargando: true, alPulsar: null),
    ],
    PasoActualizar.lista => [
      if (e.fallo == FalloActualizar.permiso)
        Boton(
          key: const Key('dar-permiso'),
          texto: 'Abrir los ajustes',
          icono: Icons.settings,
          alPulsar: _control.darPermiso,
        )
      else
        Boton(
          key: const Key('instalar-version'),
          texto: 'Instalar',
          icono: Icons.system_update,
          alPulsar: _control.instalar,
        ),
    ],
    PasoActualizar.tienda => [
      Boton(
        key: const Key('abrir-tienda'),
        texto: 'Abrir Google Play',
        icono: Icons.open_in_new,
        alPulsar: () => _abrir(
          Uri.https('play.google.com', '/store/apps/details', {
            'id': 'com.josuexpositoacosta.soliciviajemoto',
          }),
        ),
      ),
    ],
  };
}

/// Lo que cuesta, antes de gastar nada.
class _Peso extends StatelessWidget {
  const new(this.e, this.plan);

  final EstadoActualizar e;
  final PlanActualizar plan;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Tarjeta(
      child: Column(
        children: [
          Text(
            pesoTexto(plan.total),
            key: const Key('peso-version'),
            textAlign: TextAlign.center,
            style: Letra.titular(
              Letra.titulo,
              color: Paleta.de(context).texto,
              espaciado: 0,
            ),
          ),
          const SizedBox(height: Medidas.xs),
          Text(
            plan.esParche
                ? 'Versión ${plan.version}. Solo lo que cambió: el resto y el mapa ya los tienes.'
                : 'Versión ${plan.version}. Para la que tienes no hay una más pequeña: es la app entera, sin el mapa, que '
                      'se queda en el teléfono.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: Letra.cuerpo,
              color: Paleta.de(context).tenue,
            ),
          ),
        ],
      ),
    ),
  );
}

class _Avance extends StatelessWidget {
  const new(this.e);

  final EstadoActualizar e;

  @override
  Widget build(BuildContext context) {
    final bajando = e.paso == PasoActualizar.bajando;
    final total = bajando ? e.plan!.total : e.plan!.apk.tamano;
    final parte = (e.hecho / total).clamp(0.0, 1.0);
    final texto = bajando
        ? 'Llevas ${pesoTexto(e.hecho)} de ${pesoTexto(total)}'
        : 'Preparando la app en el teléfono, sin gastar datos';
    return Semantics(
      container: true,
      label: '$texto, ${(parte * 100).round()} por ciento',
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(Medidas.radioPildora),
            child: LinearProgressIndicator(
              key: const Key('avance-version'),
              value: parte,
              minHeight: 8,
              color: Colores.primario,
              backgroundColor: Paleta.de(context).superficieAlta,
            ),
          ),
          const SizedBox(height: Medidas.s),
          Text(
            texto,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: Letra.cuerpo),
          ),
        ],
      ),
    );
  }
}
