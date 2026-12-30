import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/core/ayuda/boton_ayuda.dart';
import 'package:soliciviajemoto/core/ayuda/pasos.dart';
import 'package:soliciviajemoto/core/copia_local.dart';
import 'package:soliciviajemoto/core/mapa/mapa_cuba.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/estado_viaje.dart' show horaEntera;
import 'package:soliciviajemoto/core/ui/iconos.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/core/ui/viaje.dart' show Hoja;
import 'package:soliciviajemoto/features/actividades/actividad.dart';
import 'package:soliciviajemoto/features/actividades/actividades.dart';
import 'package:soliciviajemoto/features/inicio/servicio_turno.dart';
import 'package:soliciviajemoto/features/pedidos/en_primer_plano.dart';
import 'package:soliciviajemoto/features/pedidos/formato.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_viaje.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';
import 'package:soliciviajemoto/features/rutas/camino.dart';
import 'package:soliciviajemoto/features/rutas/fila_camino.dart';
import 'package:soliciviajemoto/features/ubicacion/boton_ubicarse.dart';
import 'package:soliciviajemoto/features/ubicacion/busqueda_gps.dart';
import 'package:soliciviajemoto/features/ubicacion/ubicacion.dart';

/// El punto de una actividad en un mapa. Más pequeño que una solicitud: no compite con lo que se le ofrece.
MarcadorMapa marcadorActividad(Actividad a, {VoidCallback? alPulsar}) =>
    MarcadorMapa(
      punto: a.punto,
      tamano: const Size.square(Medidas.altoToque),
      hijo: _Marca(a, alPulsar: alPulsar),
    );

class _Marca extends StatelessWidget {
  const new(this.actividad, {this.alPulsar});

  final Actividad actividad;
  final VoidCallback? alPulsar;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    return Semantics(
      key: Key('punto-actividad-${actividad.clave}'),
      container: true,
      button: alPulsar != null,
      label: 'Actividad: ${actividad.nombre}',
      excludeSemantics: true,
      onTap: alPulsar,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: alPulsar,
        child: Center(
          child: Container(
            width: 34,
            height: 34,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: p.superficie,
              shape: BoxShape.circle,
              border: Border.all(color: p.primarioTexto, width: 2),
            ),
            child: Icon(
              iconoDeClave(actividad.icono),
              size: 18,
              color: p.primarioTexto,
            ),
          ),
        ),
      ),
    );
  }
}

/// AC2 · Una actividad: cómo llegar y «Avisarme antes». Todo sale del teléfono, sin internet.
class ActividadPantalla extends ConsumerStatefulWidget {
  const new(this.actividad, {super.key, this.yendo = false});

  final Actividad actividad;

  /// Se abre ya buscando el camino.
  final bool yendo;

  /// Con [yendo], como si ya hubiera tocado «Cómo llegar».
  static void abrir(BuildContext context, Actividad a, {bool yendo = false}) =>
      unawaited(
        Navigator.of(context).push<void>(
          MaterialPageRoute(builder: (_) => ActividadPantalla(a, yendo: yendo)),
        ),
      );

  @override
  ConsumerState<ActividadPantalla> createState() => _ActividadPantallaState();
}

class _ActividadPantallaState extends ConsumerState<ActividadPantalla>
    with EnPrimerPlano<ActividadPantalla> {
  LecturaGps? _yo;
  StreamSubscription<LecturaGps>? _escucha;

  /// Tocó «Cómo llegar»: solo desde entonces se usa el GPS.
  bool _yendo = false;
  bool _buscando = false;
  bool _visible = false;

  /// Si el teléfono deja enseñar notificaciones. null: aún no se ha mirado.
  bool? _permiso;

  Actividad get _a => widget.actividad;

  @override
  void alCambiarPlano({required bool visible}) {
    _visible = visible;
    _seguir();
    // Puede volver de los ajustes.
    if (visible) unawaited(_mirarPermiso());
  }

  @override
  void initState() {
    super.initState();
    if (widget.yendo) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_comoLlegar());
      });
    }
  }

  void _seguir() {
    unawaited(_escucha?.cancel());
    _escucha = !_visible || !_yendo
        ? null
        : ref
              .read(gpsProvider)
              .moverse(cada: const Duration(seconds: 5), metros: 10)
              .listen(
                (l) => setState(() => _yo = l),
                // Sin permiso queda el camino desde donde estaba.
                onError: (Object _) {},
              );
  }

  @override
  void dispose() {
    unawaited(_escucha?.cancel());
    super.dispose();
  }

  Future<void> _mirarPermiso() async {
    final si = await ref.read(servicioTurnoProvider).notificaciones();
    if (mounted && si != _permiso) setState(() => _permiso = si);
  }

  Future<void> _comoLlegar() async {
    setState(() => _buscando = true);
    try {
      final l = await ref.read(busquedaGpsProvider.notifier).leer(pedir: true);
      if (!mounted) return;
      setState(() {
        _yo = l;
        _yendo = true;
      });
      _seguir();
    } on GpsNoDisponible catch (e) {
      if (mounted) avisarSinGps(context, ref, e);
    } finally {
      if (mounted) setState(() => _buscando = false);
    }
  }

  Future<void> _avisar({required bool si}) async {
    final control = ref.read(actividadesProvider.notifier);
    await control.avisar(_a, si: si);
    if (!si || !mounted) return;
    final telefono = ref.read(servicioTurnoProvider);
    if (await telefono.notificaciones()) return;
    final id = ref.read(usuarioConPerfilProvider);
    final copia = ref.read(copiaLocalProvider);
    // Se explica una vez; después queda el enlace a los ajustes debajo del interruptor.
    if (id != null && !await copia.marcado(id, Marca.avisarAntesExplicado)) {
      await copia.marcar(id, Marca.avisarAntesExplicado, puesta: true);
      if (!mounted) return;
      final sigue = await confirmar(
        context,
        titulo: 'Para avisarte hace falta un permiso',
        detalle: 'Android te va a preguntar si la app puede enseñar notificaciones. Sin ese permiso el aviso no sale.',
        si: 'Continuar',
        no: 'Ahora no',
        peligro: false,
        icono: Icons.notifications,
      );
      if (sigue) await telefono.pedirNotificaciones();
    }
    await _mirarPermiso();
  }

  @override
  Widget build(BuildContext context) {
    final a = _a;
    final yo = _yo?.punto ?? ref.watch(aquiProvider);
    return ConCamino(
      desde: yo,
      hasta: a.punto,
      precision: _yo?.precision ?? 15,
      tipo:
          ref.watch(vehiculoGuardadoProvider).value?.tipo ??
          TipoTransporte.moto,
      builder: (context, camino) {
        final llegar = _yendo
            ? null
            : Boton(
                key: const Key('como-llegar'),
                texto: 'Cómo llegar',
                icono: Icons.directions,
                cargando: _buscando,
                alPulsar: _comoLlegar,
              );
        final fila = FilaCamino(
          camino.resumen,
          key: const Key('camino-actividad'),
          alLlegar: 'estás en la actividad',
          sinCamino: _yendo ? 'Buscando dónde estás…' : null,
        );
        final aviso = _aviso();
        final apretada = hojaApretada(context);
        final aLaVista = apretada
            ? [_titulo(), ?llegar, if (_yendo) fila]
            : [_titulo(), fila, ...aviso, ?llegar];
        return Scaffold(
          body: MapaViaje(
            puntos: [?yo, a.punto],
            seguir: yo,
            trazo: camino.trazo,
            marcadores: [marcadorActividad(a), if (yo != null) marcadorTu(yo)],
            alVolver: () => Navigator.of(context).maybePop(),
            ayuda: const BotonAyuda(guia: guiaActividad),
            hoja: Hoja(
              separacion: Medidas.sm,
              recogidos: aLaVista.length,
              children: [
                ...aLaVista,
                if (apretada) ...[...aviso, if (!_yendo) fila],
                if (a.detalle case final detalle?)
                  Text(detalle, style: const TextStyle(fontSize: Letra.cuerpo)),
                EnlaceMapas(
                  texto: 'Abrir en mi app de mapas',
                  punto: a.punto,
                  nombre: a.nombre,
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _titulo() {
    final p = Paleta.de(context);
    final ahora = ref.read(relojProvider)();
    final de24 = MediaQuery.alwaysUse24HourFormatOf(context);
    final a = _a;
    // Sin saber dónde está ahora, a cuánto quedaba de donde se pidió la lista.
    final desde =
        _yo?.punto ??
        ref.watch(aquiProvider) ??
        ref.watch(actividadesProvider.select((e) => e.desde));
    final dia = a.pasada(ahora)
        ? 'Ya acabó'
        : a.empieza.isAfter(ahora)
        ? diaTexto(a.empieza, ahora)
        : 'Ahora';
    return Column(
      key: const Key('titulo-actividad'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text(a.nombre, style: Theme.of(context).textTheme.titleLarge),
        ),
        const SizedBox(height: Medidas.xs),
        Text(
          horaEntera(a.horario(de24: de24)),
          style: Letra.titular(Letra.subtitulo, color: p.primarioTexto),
        ),
        const SizedBox(height: Medidas.xs),
        Text(
          [dia, a.lugar(desde)].where((t) => t.isNotEmpty).join(' · '),
          style: TextStyle(fontSize: Letra.cuerpo, color: p.tenue),
        ),
      ],
    );
  }

  /// «Avisarme antes». Vacío si ya empezó.
  List<Widget> _aviso() {
    final ahora = ref.read(relojProvider)();
    if (!_a.empieza.isAfter(ahora)) return const [];
    final de24 = MediaQuery.alwaysUse24HourFormatOf(context);
    final (puesto, minutos) = ref.watch(
      actividadesProvider.select((e) => (e.aviso(_a), e.lista?.avisoMin ?? 60)),
    );
    final cuando =
        puesto?.cuando ?? _a.empieza.subtract(Duration(minutes: minutos));
    if (puesto == null && !cuando.isAfter(ahora)) {
      return [
        Nota(
          key: const Key('sin-tiempo-aviso'),
          texto:
              'Empieza en menos de ${cuantoAntes(minutos)}: ya no da tiempo a avisarte antes.',
          icono: Icons.notifications_off,
        ),
      ];
    }
    return [
      FilaInterruptor(
        key: const Key('avisarme-antes'),
        titulo: 'Avisarme antes',
        detalle: puesto == null
            ? '${cuantoAntes(minutos)} antes de que empiece'
            : cuando.isAfter(ahora)
            ? 'Te avisamos ${diaTexto(cuando, ahora).toLowerCase()} ${horaEntera(aLasTexto(cuando, de24: de24))}'
            : 'Ya te avisamos',
        valor: puesto != null,
        relleno: EdgeInsets.zero,
        alCambiar: (si) => unawaited(_avisar(si: si)),
      ),
      if (puesto != null && _permiso == false)
        EnlaceAccion(
          key: const Key('ajustes-notificaciones'),
          texto: 'El teléfono no deja avisarte. Permitirlo en los ajustes',
          icono: Icons.notifications_off,
          alPulsar: () =>
              unawaited(ref.read(gpsProvider).abrirAjustes(AjustesGps.app)),
        ),
    ];
  }
}
