import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/core/copia_local.dart';
import 'package:soliciviajemoto/core/fallos.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/barra.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/features/auth/auth_repositorio.dart';
import 'package:soliciviajemoto/features/inicio/compartir_posicion.dart';
import 'package:soliciviajemoto/features/inicio/servicio_turno.dart';
import 'package:soliciviajemoto/features/inicio/turno.dart';
import 'package:soliciviajemoto/features/licencia/licencia_pantalla.dart';
import 'package:soliciviajemoto/features/pedidos/mi_dia.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart'
    show Nota, confirmar;
import 'package:soliciviajemoto/features/pedidos/solicitudes_conductor.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';
import 'package:soliciviajemoto/features/ubicacion/ubicacion.dart';

/// P10 · Inicio del conductor: «Disponible», «Mi día» y las solicitudes cerca.
class ConductorInicio extends ConsumerStatefulWidget {
  const new({required this.alAbrirPerfil, super.key});

  final VoidCallback alAbrirPerfil;

  @override
  ConsumerState<ConductorInicio> createState() => _ConductorInicioState();
}

class _ConductorInicioState extends ConsumerState<ConductorInicio> {
  bool _cambiando = false;

  /// Desde el toque hasta el final, también mientras se le pregunta algo: un segundo toque no cuenta.
  bool _ocupado = false;

  /// Por qué no se pudo cambiar, y qué ajustes abrir si es el GPS.
  String? _error;
  AjustesGps _ajustes = AjustesGps.ninguno;
  late final AppLifecycleListener _ciclo;

  @override
  void initState() {
    super.initState();
    // Al volver de los ajustes el aviso del GPS ya no vale.
    _ciclo = AppLifecycleListener(
      onResume: () {
        if (_ajustes != AjustesGps.ninguno) _avisar(null);
      },
    );
  }

  @override
  void dispose() {
    _ciclo.dispose();
    super.dispose();
  }

  void _avisar(String? error, [AjustesGps ajustes = AjustesGps.ninguno]) {
    if (!mounted) return;
    setState(() {
      _error = error;
      _ajustes = ajustes;
    });
  }

  /// La primera vez explica para qué es la notificación fija y pide el permiso (Android 13 o más). Diga lo que diga, se
  /// sigue: el servicio funciona igual sin ella.
  Future<void> _pedirNotificaciones() async {
    final servicio = ref.read(servicioTurnoProvider);
    final copia = ref.read(copiaLocalProvider);
    final id = ref.read(perfilProvider).value?.id;
    if (id == null ||
        await servicio.notificaciones() ||
        await copia.marcado(id, Marca.notificacionExplicada) ||
        !mounted) {
      return;
    }
    final si = await confirmar(
      context,
      titulo: 'Un aviso mientras estés disponible',
      detalle:
          'Tu ubicación se envía aunque apagues la pantalla o cierres la app, solo si hay internet. Android te '
          'pedirá permiso para enseñar un aviso fijo: con él lo sabes y puedes pararlo.\n\n'
          'Cuando un cliente acepta tu precio, te ve venir en su mapa hasta que avisas de que llegaste.',
      si: 'Continuar',
      no: 'Seguir sin el aviso',
      peligro: false,
    );
    await copia.marcar(id, Marca.notificacionExplicada, puesta: true);
    if (si) await servicio.pedirNotificaciones();
  }

  Future<void> _cambiar({required bool disponible}) async {
    if (_ocupado) return;
    _ocupado = true;
    try {
      if (disponible) await _pedirNotificaciones();
      if (mounted) await _aplicar(disponible: disponible);
    } finally {
      _ocupado = false;
    }
  }

  Future<void> _aplicar({required bool disponible}) async {
    setState(() => _cambiando = true);
    _avisar(null);
    final compartir = ref.read(compartirPosicionProvider.notifier);
    try {
      if (!disponible) return await compartir.dejar();
      // Antes de aparecer: permiso de GPS y una posición fresca, para que los clientes lo encuentren ya.
      final l = await ref.read(gpsProvider).leer();
      await compartir.enviarAhora(l.punto);
      await ref
          .read(perfilProvider.notifier)
          .cambiarDisponible(disponible: true);
    } on GpsNoDisponible catch (e) {
      _avisar(e.mensaje, e.ajustes);
    } on RegistroFallido catch (e) {
      _avisar(e.mensaje);
    } on Exception catch (e) {
      _avisar(Fallo.de(e).mensaje);
    } finally {
      if (mounted) setState(() => _cambiando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    final usuario = ref.watch(usuarioProvider).value;
    final perfil = ref.watch(perfilProvider).value;
    final disponible = perfil?.disponible ?? false;
    // Mientras está disponible, su posición se manda sola (y se para al salir o desactivarlo).
    // Solo lo que se enseña: con cada lectura del GPS cambia lo demás.
    final turno = ref.watch(
      compartirPosicionProvider.select(
        (e) => (
          aviso: e.aviso,
          cortado: e.cortado,
          precision: e.lectura?.precision.round(),
        ),
      ),
    );
    final nombre = usuario?.nombre.trim().split(RegExp(r'\s+')).first ?? '';
    return SafeArea(
      bottom: false,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: Medidas.anchoMaximo),
          child: ListView(
            padding: const EdgeInsets.all(Medidas.m),
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          saludo(),
                          style: TextStyle(
                            fontSize: Letra.pequeno,
                            fontWeight: FontWeight.w600,
                            color: p.tenue,
                          ),
                        ),
                        Semantics(
                          header: true,
                          child: Text(
                            nombre,
                            style: Theme.of(context).textTheme.headlineSmall,
                          ),
                        ),
                        if (perfil?.ciudad case final ciudad?)
                          Row(
                            children: [
                              Icon(Icons.place, size: 16, color: p.tenue),
                              const SizedBox(width: Medidas.xs),
                              Flexible(
                                child: Text(
                                  ciudad,
                                  style: TextStyle(
                                    fontSize: Letra.pequeno,
                                    color: p.tenue,
                                  ),
                                ),
                              ),
                            ],
                          ),
                      ],
                    ),
                  ),
                  Semantics(
                    button: true,
                    label: 'Tu perfil',
                    child: GestureDetector(
                      onTap: widget.alAbrirPerfil,
                      child: Avatar(iniciales: usuario?.iniciales ?? '?'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: Medidas.m),
              const AvisoLicencia(),
              const ViajesConductor(),
              const SizedBox(height: Medidas.s),
              _Estado(
                disponible: disponible,
                cambiando: _cambiando,
                sinConexion: turno.aviso == AvisoTurno.sinConexion,
                precision: turno.precision,
                alCambiar: (v) => _cambiar(disponible: v),
              ),
              if (disponible && turno.aviso.pregunta != null)
                _Aviso(
                  key: const Key('aviso-sigues'),
                  texto: '¿Sigues trabajando? ${turno.aviso.pregunta}',
                  icono: Icons.schedule,
                  accion: 'Sigo trabajando',
                  alPulsar: ref.read(compartirPosicionProvider.notifier).seguir,
                ),
              if (disponible && turno.cortado)
                _Aviso(
                  key: const Key('aviso-cortado'),
                  texto:
                      'El teléfono cerró la app mientras estabas disponible y los clientes dejaron de verte. Para evitarlo, '
                      'pon la batería «Sin restricciones» en los ajustes de la app.',
                  icono: Icons.battery_alert,
                  accion: 'Abrir ajustes',
                  alPulsar: () {
                    ref.read(compartirPosicionProvider.notifier).olvidarCorte();
                    ref.read(gpsProvider).abrirAjustes(AjustesGps.app).ignore();
                  },
                ),
              if (_error case final error?) ...[
                const SizedBox(height: Medidas.sm),
                Nota(
                  key: const Key('error-disponible'),
                  texto: error,
                  icono: Icons.error,
                  error: true,
                ),
                if (_ajustes != AjustesGps.ninguno) ...[
                  const SizedBox(height: Medidas.s),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: ChipOpcion(
                      texto: 'Abrir ajustes',
                      icono: Icons.settings,
                      seleccionado: false,
                      alPulsar: () =>
                          ref.read(gpsProvider).abrirAjustes(_ajustes),
                    ),
                  ),
                ],
              ],
              const SizedBox(height: Medidas.sm),
              const TarjetaMiDia(),
              const SizedBox(height: Medidas.l),
              const SolicitudesConductor(),
            ],
          ),
        ),
      ),
    );
  }
}

/// Algo que decirle al conductor debajo del interruptor, con lo que puede hacer.
class _Aviso extends StatelessWidget {
  const new({
    required this.texto,
    required this.icono,
    required this.accion,
    required this.alPulsar,
    super.key,
  });

  final String texto;
  final IconData icono;
  final String accion;
  final VoidCallback alPulsar;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: Medidas.sm),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Nota(texto: texto, icono: icono, error: true),
        const SizedBox(height: Medidas.s),
        ChipOpcion(texto: accion, seleccionado: false, alPulsar: alPulsar),
      ],
    ),
  );
}

class _Estado extends StatelessWidget {
  const new({
    required this.disponible,
    required this.cambiando,
    required this.sinConexion,
    required this.precision,
    required this.alCambiar,
  });

  final bool disponible;
  final bool cambiando;
  final bool sinConexion;
  final int? precision;
  final ValueChanged<bool> alCambiar;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    final radio = BorderRadius.circular(Medidas.radioTarjeta);
    final subtitulo = !disponible
        ? 'Actívalo para que los clientes cercanos te vean.'
        : sinConexion
        ? 'Sin conexión: los clientes pueden dejar de verte.'
        : precision == null
        ? 'Los clientes cercanos te ven en el mapa.'
        : 'Los clientes cercanos te ven en el mapa · GPS ±$precision m';
    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      decoration: BoxDecoration(
        color: disponible ? p.exitoSuave : p.superficie,
        borderRadius: radio,
        border: Border.all(color: disponible ? p.exito : p.borde),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: radio,
          onTap: cambiando ? null : () => alCambiar(!disponible),
          child: Padding(
            padding: const EdgeInsets.all(Medidas.m),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        disponible ? 'Estás disponible' : 'No disponible',
                        key: const Key('titulo-disponible'),
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: Medidas.xs),
                      Text(
                        subtitulo,
                        style: TextStyle(fontSize: Letra.mini, color: p.tenue),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: Medidas.sm),
                if (cambiando)
                  const SizedBox(
                    width: 48,
                    height: 48,
                    child: Padding(
                      padding: EdgeInsets.all(Medidas.sm),
                      child: CircularProgressIndicator(strokeWidth: 3),
                    ),
                  )
                else
                  Switch(
                    key: const Key('interruptor-disponible'),
                    value: disponible,
                    onChanged: alCambiar,
                    activeThumbColor: Colores.blanco,
                    activeTrackColor: p.exito,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
