import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/core/copia_local.dart';
import 'package:soliciviajemoto/core/mapa/mapa_cuba.dart';
import 'package:soliciviajemoto/features/lugares/lugar.dart';
import 'package:soliciviajemoto/features/lugares/texto_lugares.dart';
import 'package:soliciviajemoto/features/lugares/tipo_lugar.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';
import 'package:soliciviajemoto/features/ubicacion/correccion.dart';
import 'package:soliciviajemoto/features/ubicacion/geocodificador_cuba.dart';

/// Lo que se sabe de dónde anda el usuario sin GPS ni red: el punto que confirmó, dónde estaba la última vez, su
/// ciudad o, al menos, Cuba.
class SitioSabido {
  const new({required this.centro, required this.zoom, this.confirmado});

  final LatLng centro;
  final double zoom;

  /// null si no confirmó ninguno: el mapa se abre ahí, pero no se dice que esté.
  final PuntoConfirmado? confirmado;

  static const cuba = SitioSabido(
    centro: MapaCuba.cuba,
    zoom: MapaCuba.zoomCuba,
  );

  /// Una ciudad con sus calles.
  static const zoomCiudad = 14.0;
}

final sitioSabidoProvider = FutureProvider<SitioSabido>((ref) async {
  ref
    ..watch(correccionProvider)
    ..watch(puntoRenovadoProvider);
  final (usuario, ciudad) = ref.watch(
    perfilProvider.select((p) => (p.value?.id, p.value?.ciudad)),
  );
  final buscador = ref.watch(buscadorLugaresProvider);
  final copia = ref.watch(copiaLocalProvider);
  if (usuario == null || ciudad == null) return SitioSabido.cuba;
  final punto = await ref
      .read(correccionProvider.notifier)
      .confirmado(usuario, ciudad);
  if (punto != null) {
    return SitioSabido(
      centro: punto.punto,
      zoom: MapaCuba.zoomInicial,
      confirmado: punto,
    );
  }
  final ultima = await copia.leer(usuario, ParteCopia.ultimaLectura);
  if (ultima?['punto'] case [final num lat, final num lon]) {
    return SitioSabido(
      centro: LatLng(lat.toDouble(), lon.toDouble()),
      zoom: MapaCuba.zoomInicial,
    );
  }
  final centro = await centroDeCiudad(buscador, ciudad);
  return centro == null
      ? SitioSabido.cuba
      : SitioSabido(centro: centro, zoom: SitioSabido.zoomCiudad);
});

/// El centro de [ciudad] (como la llama Nominatim) según el mapa del teléfono; null si no es seguro cuál es.
Future<LatLng?> centroDeCiudad(BuscadorLugares buscador, String ciudad) async {
  // Hay dos municipios con este nombre, en provincias distintas.
  if (ciudad == 'San Luis') return null;
  final conocida = ciudadesComprobadas[ciudad] == ciudad;
  final enElMapa = conocida
      ? ciudad
      : ciudadesComprobadas.entries
                .where((c) => c.value == ciudad)
                .firstOrNull
                ?.key ??
            ciudad;
  final suena = comoSuena(enElMapa).join(' ');
  try {
    final iguales = [
      for (final l in await buscador.buscar(enElMapa))
        // El municipio entero no es el pueblo.
        if (l.ambito == null &&
            l.tipo == TipoLugar.localidad &&
            comoSuena(l.nombre).join(' ') == suena)
          ?l.puntoConocido,
    ];
    // De las conocidas, la primera es la grande. Un nombre que no está en la lista puede ser de varios caseríos.
    return conocida || iguales.length == 1 ? iguales.firstOrNull : null;
  } on Object {
    return null;
  }
}
