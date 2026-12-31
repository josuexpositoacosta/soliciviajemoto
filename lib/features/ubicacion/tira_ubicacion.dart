import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/core/copia_local.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/features/actualizar/version_app.dart';
import 'package:soliciviajemoto/features/funciones/funciones.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';
import 'package:soliciviajemoto/features/ubicacion/busqueda_gps.dart';
import 'package:soliciviajemoto/features/ubicacion/ubicacion.dart';

enum MejoraUbicacion {
  encender('Tu ubicación está apagada', 'Toca para encenderla.'),
  afinar(
    'Mejora tu ubicación',
    'Te encuentra también bajo techo. Usa un poco de datos.',
  );

  new(this.titulo, this.texto);

  final String titulo;
  final String texto;
}

/// Qué se puede mejorar en la ubicación del teléfono; null si nada. Solo se mira al abrir la app y al volver a ella.
class AvisoUbicacion extends Notifier<MejoraUbicacion?> {
  @override
  MejoraUbicacion? build() {
    final quien = ref.watch(
      perfilProvider.select((p) => (p.value?.id, p.value?.rol)),
    );
    final ciclo = AppLifecycleListener(onResume: () => unawaited(_mirar()));
    ref.onDispose(ciclo.dispose);
    if (quien.$1 != null) unawaited(_mirar());
    return null;
  }

  Future<void> _mirar() async {
    final id = ref.read(perfilProvider).value?.id;
    if (id == null) return;
    final que = await _que(id);
    if (ref.mounted && ref.read(perfilProvider).value?.id == id) state = que;
  }

  Future<MejoraUbicacion?> _que(String id) async {
    final copia = ref.read(copiaLocalProvider);
    final gps = ref.read(gpsProvider);
    final dias = ref.read(funcionesProvider).ubicacion.avisoDias;
    final ahora = ref.read(relojProvider)();
    final conductor = ref.read(perfilProvider).value?.rol == Rol.conductor;
    final cerrado = await copia.leer(id, ParteCopia.avisoUbicacion);
    if (cerrado case {'en': final int en}
        when ahora.difference(DateTime.fromMillisecondsSinceEpoch(en)).abs() <
            Duration(days: dias)) {
      return null;
    }
    // El permiso se pide en su sitio, no aquí.
    if (!await gps.conPermiso()) return null;
    if (!await gps.estaEncendida()) {
      // Al cliente ya se lo dice el mapa.
      return conductor ? MejoraUbicacion.encender : null;
    }
    return await gps.puedeAfinar() ? MejoraUbicacion.afinar : null;
  }

  /// Solo por un toque: abre el cuadro de Google o, si este teléfono no lo tiene, los ajustes.
  Future<void> activar() async {
    final que = state;
    if (que == null) return;
    state = null;
    final gps = ref.read(gpsProvider);
    final dijo = await gps.afinar();
    if (dijo ?? false) return;
    if (dijo == null && que == MejoraUbicacion.encender) {
      return await gps.abrirAjustes(AjustesGps.ubicacion);
    }
    await cerrar();
  }

  /// No vuelve en unos días.
  Future<void> cerrar() async {
    if (!ref.mounted) return;
    state = null;
    if (ref.read(perfilProvider).value?.id case final id?) {
      await ref.read(copiaLocalProvider).guardar(
        id,
        ParteCopia.avisoUbicacion,
        {'en': ref.read(relojProvider)().millisecondsSinceEpoch},
      );
    }
  }
}

final avisoUbicacionProvider =
    NotifierProvider<AvisoUbicacion, MejoraUbicacion?>(AvisoUbicacion.new);

/// Si la tira ya puede salir: enseguida o, con una búsqueda en marcha, cuando lleva un rato sin dar con él, como bajo techo. Una
/// vez fuera, otra búsqueda no la quita: parpadearía.
class EsperaTira extends Notifier<bool> {
  static const cuanto = Duration(seconds: 8);

  @override
  bool build() {
    if (ref.read(busquedaGpsProvider).fase == FaseBusqueda.parada) return true;
    final reloj = Timer(cuanto, () => state = true);
    ref
      ..onDispose(reloj.cancel)
      ..listen(busquedaGpsProvider.select((b) => b.fase), (_, fase) {
        if (fase != FaseBusqueda.parada) return;
        reloj.cancel();
        state = true;
      });
    return false;
  }
}

final esperaTiraProvider = NotifierProvider<EsperaTira, bool>(EsperaTira.new);

/// Lo que dice la tira del inicio ahora mismo; null si no sale. Solo sin novedades, que van en el mismo sitio: nunca dos tiras a
/// la vez. Ni en un viaje, ni para decir que está apagada mientras se busca, que ya se dice.
final tiraUbicacionProvider = Provider.autoDispose<MejoraUbicacion?>((ref) {
  final que = ref.watch(avisoUbicacionProvider);
  if (que == null ||
      ref.watch(novedadesProvider).isNotEmpty ||
      (ref.watch(enViajeProvider) ?? true)) {
    return null;
  }
  final fase = ref.watch(busquedaGpsProvider.select((b) => b.fase));
  if (fase == FaseBusqueda.apagada ||
      fase != FaseBusqueda.parada && que == MejoraUbicacion.encender) {
    return null;
  }
  return ref.watch(esperaTiraProvider) ? que : null;
});

class TiraUbicacion extends ConsumerWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final que = ref.watch(tiraUbicacionProvider);
    if (que == null) return const SizedBox.shrink();
    final p = Paleta.de(context);
    final control = ref.read(avisoUbicacionProvider.notifier);
    return Material(
      color: p.superficieAlta,
      child: Row(
        children: [
          Expanded(
            child: MergeSemantics(
              child: Semantics(
                button: true,
                child: InkWell(
                  key: const Key('mejorar-ubicacion'),
                  onTap: () => unawaited(control.activar()),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(
                      Medidas.m,
                      Medidas.s,
                      0,
                      Medidas.s,
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.my_location,
                          size: 20,
                          color: p.primarioTexto,
                        ),
                        const SizedBox(width: Medidas.s),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                que.titulo,
                                style: const TextStyle(
                                  fontSize: Letra.cuerpo,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Text(
                                que.texto,
                                style: TextStyle(
                                  fontSize: Letra.pequeno,
                                  color: p.tenue,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          IconButton(
            key: const Key('cerrar-mejorar-ubicacion'),
            tooltip: 'Cerrar',
            constraints: const BoxConstraints(
              minWidth: Medidas.altoToque,
              minHeight: Medidas.altoToque,
            ),
            icon: Icon(Icons.close, color: p.tenue),
            onPressed: () => unawaited(control.cerrar()),
          ),
        ],
      ),
    );
  }
}
