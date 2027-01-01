import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/core/ayuda/boton_ayuda.dart';
import 'package:soliciviajemoto/core/ayuda/pasos.dart';
import 'package:soliciviajemoto/core/fallos.dart';
import 'package:soliciviajemoto/core/red/aviso_red.dart';
import 'package:soliciviajemoto/core/red/espera_red.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/cabecera.dart';
import 'package:soliciviajemoto/core/ui/fila.dart';
import 'package:soliciviajemoto/features/auth/auth_repositorio.dart';
import 'package:soliciviajemoto/features/auth/confirmar_salir.dart';
import 'package:soliciviajemoto/features/conductores/mis_conductores.dart';
import 'package:soliciviajemoto/features/conductores/mis_conductores_vista.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';

/// Mientras se lee el perfil tras entrar. Si falla dice por qué: se reintenta solo al volver la red, y mientras se puede
/// llamar a un conductor guardado.
class CargandoPantalla extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<CargandoPantalla> createState() => _CargandoPantallaState();
}

class _CargandoPantallaState extends ConsumerState<CargandoPantalla> {
  late final _espera = EsperaRed(
    vuelve: () => ref.read(avisoRedProvider).vuelve,
    ahora: ref.read(relojProvider),
    intentar: _reintentar,
  );

  @override
  void initState() {
    super.initState();
    ref.listenManual(perfilProvider, (_, perfil) {
      if (perfil.isLoading) return;
      final sinRed = perfil.hasError && Fallo.de(perfil.error!) == Fallo.red;
      sinRed ? _espera.falto() : _espera.dejar();
    }, fireImmediately: true);
  }

  @override
  void dispose() {
    _espera.dejar();
    super.dispose();
  }

  void _reintentar() {
    if (mounted) ref.invalidate(perfilProvider);
  }

  Future<void> _salir() async {
    final auth = ref.read(authRepositorioProvider);
    if (await confirmarSalir(context, ref)) await auth.salir();
  }

  @override
  Widget build(BuildContext context) {
    final perfil = ref.watch(perfilProvider);
    if (perfil.error case final error?) {
      return _fallo(context, error, cargando: perfil.isLoading);
    }
    return Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                gradient: Colores.degradado,
                borderRadius: BorderRadius.circular(Medidas.radioTarjeta),
              ),
              child: const Icon(
                Icons.two_wheeler,
                color: Colores.sobrePrimario,
                size: 36,
              ),
            ),
            const SizedBox(height: Medidas.l),
            const CircularProgressIndicator(semanticsLabel: 'Cargando'),
          ],
        ),
      ),
    );
  }

  Widget _fallo(BuildContext context, Object error, {required bool cargando}) {
    final fallo = Fallo.de(error);
    final red = fallo == Fallo.red;
    final fecha = fallo == Fallo.fecha;
    final guardados =
        ref.watch(conductoresDelTelefonoProvider).value ?? const [];
    return PantallaConPie(
      cuerpo: [
        const Align(
          alignment: Alignment.centerRight,
          child: BotonAyuda(guia: guiaSinConexion, vidrio: false),
        ),
        Semantics(
          liveRegion: true,
          child: MensajeCentrado(
            icono: red
                ? Icons.cloud_off
                : fecha
                ? Icons.schedule
                : Icons.error,
            titulo: red
                ? 'Sin conexión'
                : fecha
                ? 'Mira la fecha y la hora'
                : 'El servidor no responde bien',
            detalle: red
                ? 'No pudimos cargar tu perfil. Activa los datos o el Wi-Fi: lo intentamos solo al volver.'
                : fecha
                ? 'Las de tu teléfono están mal. Ponlas en automático en sus ajustes y toca «Reintentar».'
                : 'No pudimos cargar tu perfil. No es tu conexión: inténtalo dentro de un rato.',
          ),
        ),
      ],
      pie: [
        Boton(
          key: const Key('boton-reintentar'),
          texto: 'Reintentar',
          icono: Icons.refresh,
          cargando: cargando,
          alPulsar: _reintentar,
        ),
        if (guardados.isNotEmpty) ...[
          const SizedBox(height: Medidas.sm),
          Boton(
            key: const Key('llamar-a-un-conductor'),
            texto: 'Llamar a un conductor',
            tipo: TipoBoton.tonal,
            icono: Icons.call,
            alPulsar: () => ConductoresSoloVer.abrir(context, guardados),
          ),
        ],
        const SizedBox(height: Medidas.sm),
        Boton(
          key: const Key('salir-cargando'),
          texto: 'Salir',
          tipo: TipoBoton.tonal,
          alPulsar: _salir,
        ),
      ],
    );
  }
}
