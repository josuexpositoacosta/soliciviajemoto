import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/core/red/aviso_red.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/features/ubicacion/busqueda_gps.dart';
import 'package:soliciviajemoto/features/ubicacion/tira_ubicacion.dart';
import 'package:soliciviajemoto/features/ubicacion/ubicacion.dart';

/// Si se ofrece «Ubicarme bajo techo»: mientras se busca sin satélites y `Gps.puedeAfinar`. Si dice que no, no se ofrece más
/// hasta que la app se cierre. El cuadro de Google solo lo abre [activar], desde un toque.
///
/// true: se ofrece. false: aún no, pero puede salir en esta búsqueda, y se le puede guardar el sitio. null: no saldrá.
class BajoTecho extends Notifier<bool?> {
  bool _negado = false;
  bool _abierto = false;
  StreamSubscription<void>? _red;

  @override
  bool? build() {
    // Pudo cambiarlo en los ajustes.
    final ciclo = AppLifecycleListener(onResume: () => unawaited(mirar()));
    ref
      ..onDispose(() {
        ciclo.dispose();
        _soltarRed();
      })
      ..listen(busquedaGpsProvider.select((b) => (_sinSenal(b), b.fase)), (
        _,
        ahora,
      ) {
        if (ahora.$1 && !_negado) {
          _red ??= ref
              .read(avisoRedProvider)
              .vuelve
              .listen((_) => unawaited(mirar()));
        } else {
          _soltarRed();
        }
        unawaited(mirar());
      }, fireImmediately: true);
    return null;
  }

  static bool _sinSenal(EstadoBusqueda b) =>
      b.buscando && !b.apagada && b.conSatelites == false;

  void _soltarRed() {
    unawaited(_red?.cancel());
    _red = null;
  }

  bool get _puedeSalir => !_negado && ref.read(busquedaGpsProvider).ocupada;

  /// Vuelve a mirar si se ofrece, sin enseñar nada.
  Future<bool> mirar() async {
    await null;
    if (!ref.mounted) return false;
    final puede = _puedeSalir && await ref.read(gpsProvider).puedeAfinar();
    if (!ref.mounted) return false;
    state = puede && _puedeSalir
        ? !_abierto && _sinSenal(ref.read(busquedaGpsProvider))
        : null;
    return state ?? false;
  }

  /// Solo por un toque. La búsqueda en marcha recibe la posición: no hay que reiniciarla.
  Future<void> activar() async {
    if (_abierto || _negado) return;
    _abierto = true;
    state = false;
    try {
      if (await ref.read(gpsProvider).afinar() == false) _negado = true;
    } finally {
      _abierto = false;
    }
    if (ref.mounted) await mirar();
  }
}

final bajoTechoProvider = NotifierProvider<BajoTecho, bool?>(BajoTecho.new);

const textoBajoTecho =
    'Usa internet: Google recibe las redes cercanas. Puede que aquí no alcance.';

/// El botón y lo que cuesta. Sin ofrecerse no ocupa nada, salvo con [guardarSitio]. En el inicio, solo si no está la tira, que
/// hace lo mismo.
class BotonBajoTecho extends ConsumerWidget {
  const new({
    super.key,
    this.alto = Medidas.altoControl,
    this.guardarSitio = false,
  });

  final double alto;

  /// Fuera del inicio, con cosas que tocar debajo: su hueco está desde el principio y al salir no las empuja.
  final bool guardarSitio;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ofrece = ref.watch(bajoTechoProvider);
    if (ofrece == null ||
        !guardarSitio &&
            (!ofrece ||
                ref.watch(tiraUbicacionProvider) == MejoraUbicacion.afinar)) {
      return const SizedBox.shrink();
    }
    final boton = Padding(
      padding: const EdgeInsets.only(top: Medidas.sm),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Boton(
            key: ofrece ? const Key('bajo-techo') : null,
            texto: 'Ubicarme bajo techo',
            icono: Icons.wifi,
            tipo: TipoBoton.tonal,
            alto: alto,
            alPulsar: () =>
                unawaited(ref.read(bajoTechoProvider.notifier).activar()),
          ),
          const SizedBox(height: Medidas.xxs),
          Text(
            textoBajoTecho,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: Letra.pequeno,
              color: Paleta.de(context).tenue,
            ),
          ),
        ],
      ),
    );
    return Visibility(
      visible: ofrece,
      maintainSize: true,
      maintainAnimation: true,
      maintainState: true,
      child: boton,
    );
  }
}
