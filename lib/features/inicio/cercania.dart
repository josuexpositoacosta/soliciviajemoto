import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';
import 'package:soliciviajemoto/features/ubicacion/ubicacion.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Una moto libre en el mapa del cliente: posición aproximada (~100 m) y distancia real.
class MotoEnMapa {
  const new(this.punto, this.distancia);

  final LatLng punto;
  final double distancia;

  /// Minutos aproximados en moto por ciudad (~20 km/h), al menos 1.
  int get minutos => (distancia / 333).ceil().clamp(1, 999);
}

/// Motos libres cerca de un punto. En las pruebas se sustituye por uno falso.
abstract class Cercania {
  Future<List<MotoEnMapa>> motosEnMapa(LatLng punto, String ciudad);
}

class SupabaseCercania implements Cercania {
  new(this._supabase);

  final SupabaseClient _supabase;

  @override
  Future<List<MotoEnMapa>> motosEnMapa(LatLng punto, String ciudad) async {
    final filas = await _supabase.rpc<List<dynamic>>(
      'transportes_en_mapa',
      params: {'p_ubicacion': puntoPostgis(punto), 'p_ciudad': ciudad},
    );
    return [
      for (final f in filas.cast<Map<String, dynamic>>())
        MotoEnMapa(
          LatLng((f['lat'] as num).toDouble(), (f['lon'] as num).toDouble()),
          (f['distancia_m'] as num).toDouble(),
        ),
    ];
  }
}

final cercaniaProvider = Provider<Cercania>(
  (ref) => throw UnimplementedError('cercaniaProvider sin configurar'),
);

/// Mientras el motorista está disponible, manda su posición: al moverse ~50 m y, aunque esté parado, cada
/// minuto (los clientes solo ven posiciones de los últimos 5 minutos). El estado es la última lectura.
class CompartirPosicion extends Notifier<LecturaGps?> {
  StreamSubscription<LecturaGps>? _gps;
  Timer? _latido;

  @override
  LecturaGps? build() {
    final disponible = ref.watch(
      perfilProvider.select(
        (p) => p.value?.rol == Rol.conductor && (p.value?.disponible ?? false),
      ),
    );
    ref.onDispose(() {
      unawaited(_gps?.cancel());
      _latido?.cancel();
    });
    if (disponible) {
      _gps = ref.read(gpsProvider).seguir().listen(
        (l) {
          state = l;
          unawaited(_enviar(l.punto));
        },
        // Si el GPS se corta, el latido sigue mandando la última posición.
        onError: (Object _) {},
      );
      _latido = Timer.periodic(const Duration(minutes: 1), (_) {
        final ultima = state;
        if (ultima != null) unawaited(_enviar(ultima.punto));
      });
    }
    return null;
  }

  Future<void> _enviar(LatLng punto) async {
    try {
      await ref.read(perfilRepositorioProvider).actualizarPosicion(punto);
    } on Exception {
      // Sin red: lo intentará con la siguiente posición o el siguiente latido.
    }
  }
}

final compartirPosicionProvider =
    NotifierProvider<CompartirPosicion, LecturaGps?>(CompartirPosicion.new);
