import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/core/fallos.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/barra.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/features/auth/auth_repositorio.dart';
import 'package:soliciviajemoto/features/inicio/cercania.dart';
import 'package:soliciviajemoto/features/licencia/licencia_pantalla.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart' show Nota;
import 'package:soliciviajemoto/features/perfil/perfil.dart';
import 'package:soliciviajemoto/features/ubicacion/ubicacion.dart';

/// P10 · Inicio del conductor: «Disponible» y las solicitudes cerca (estas llegan en la fase 3).
class ConductorInicio extends ConsumerStatefulWidget {
  const new({required this.alAbrirPerfil, super.key});

  final VoidCallback alAbrirPerfil;

  @override
  ConsumerState<ConductorInicio> createState() => _ConductorInicioState();
}

class _ConductorInicioState extends ConsumerState<ConductorInicio> {
  bool _cambiando = false;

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

  Future<void> _cambiar({required bool disponible}) async {
    setState(() => _cambiando = true);
    _avisar(null);
    try {
      if (disponible) {
        // Antes de aparecer: permiso de GPS y una posición fresca, para que los clientes lo encuentren ya.
        final l = await ref.read(gpsProvider).leer();
        await ref.read(compartirPosicionProvider.notifier).enviarAhora(l.punto);
      }
      await ref
          .read(perfilProvider.notifier)
          .cambiarDisponible(disponible: disponible);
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
    final lectura = ref.watch(compartirPosicionProvider);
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
              const SizedBox(height: Medidas.s),
              _Estado(
                disponible: disponible,
                cambiando: _cambiando,
                precision: lectura?.precision,
                alCambiar: (v) => _cambiar(disponible: v),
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
              Row(
                children: [
                  const Expanded(
                    child: Indicador(valor: '0', etiqueta: 'viajes hoy'),
                  ),
                  const SizedBox(width: Medidas.sm),
                  Expanded(
                    child: Indicador(
                      valor: perfil?.ciudad ?? '—',
                      etiqueta: 'tu ciudad',
                    ),
                  ),
                ],
              ),
              const SizedBox(height: Medidas.l),
              Text(
                'Solicitudes cerca',
                style: Letra.titular(
                  Letra.grande,
                  color: p.texto,
                  espaciado: 0,
                ),
              ),
              const SizedBox(height: Medidas.sm),
              Tarjeta(
                child: Row(
                  children: [
                    const IconoCirculo(
                      icono: Icons.notifications_none,
                      tono: Tono.neutro,
                    ),
                    const SizedBox(width: Medidas.sm),
                    Expanded(
                      child: Text(
                        disponible
                            ? 'Aún no hay solicitudes cerca. Cuando un cliente de tu ciudad pida un viaje, aparecerá aquí.'
                            : 'Activa «Disponible» para recibir solicitudes de clientes cerca.',
                        style: TextStyle(
                          fontSize: Letra.cuerpo,
                          color: p.tenue,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Estado extends StatelessWidget {
  const new({
    required this.disponible,
    required this.cambiando,
    required this.precision,
    required this.alCambiar,
  });

  final bool disponible;
  final bool cambiando;
  final double? precision;
  final ValueChanged<bool> alCambiar;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    final radio = BorderRadius.circular(Medidas.radioTarjeta);
    final subtitulo = !disponible
        ? 'Actívalo para que los clientes cercanos te vean.'
        : precision == null
        ? 'Los clientes cercanos te ven en el mapa.'
        : 'Los clientes cercanos te ven en el mapa · GPS ±${precision!.round()} m';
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
