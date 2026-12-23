import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/features/lugares/lugar.dart';

/// Dónde está un punto según el mapa del teléfono. Los lugares guardados no lo llevan: se calcula al enseñarlos.
final sitioDePuntoProvider = FutureProvider.autoDispose.family<Donde?, LatLng>(
  (ref, punto) => ref.watch(buscadorLugaresProvider).donde(punto),
);

/// «Sueño, Santiago de Cuba» bajo un lugar ya elegido. Sin lo que ya diga [ya]; nada, si no hay qué añadir.
class LineaSitio extends ConsumerWidget {
  const new(this.punto, {super.key, this.ya});

  final LatLng? punto;
  final String? ya;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = punto;
    final texto = p == null
        ? ''
        : ref.watch(sitioDePuntoProvider(p)).value?.texto(ya: ya) ?? '';
    if (texto.isEmpty) return const SizedBox.shrink();
    return Text(
      texto,
      style: TextStyle(
        fontSize: Letra.pequeno,
        color: Paleta.de(context).tenue,
      ),
    );
  }
}
