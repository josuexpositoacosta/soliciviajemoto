import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Un transporte libre cerca del cliente: posición y distancia aproximadas (~100 m), tipo y cuándo se vio.
class TransporteEnMapa {
  const new(
    this.punto,
    this.distancia, {
    this.tipo = TipoTransporte.moto,
    this.haceMin = 0,
  });

  factory desde(Map<String, dynamic> fila) => TransporteEnMapa(
    LatLng((fila['lat'] as num).toDouble(), (fila['lon'] as num).toDouble()),
    (fila['distancia_m'] as num).toDouble(),
    tipo: TipoTransporte.desde(fila['tipo'] as String?),
    haceMin: (fila['hace_min'] as num?)?.toInt() ?? 0,
  );

  final LatLng punto;
  final double distancia;
  final TipoTransporte tipo;

  /// Minutos desde su última posición, cuando se consultó.
  final int haceMin;

  Map<String, dynamic> aMapa() => {
    'lat': punto.latitude,
    'lon': punto.longitude,
    'distancia_m': distancia,
    'tipo': tipo.name,
    'hace_min': haceMin,
  };

  /// Minutos aproximados por ciudad (~20 km/h), al menos 1.
  int get minutos => (distancia / 333).ceil().clamp(1, 999);
}

/// Transportes libres cerca de un punto. En las pruebas se sustituye por uno falso.
abstract class Cercania {
  Future<List<TransporteEnMapa>> transportesEnMapa(LatLng punto, String ciudad);
}

class SupabaseCercania implements Cercania {
  new(this._supabase);

  final SupabaseClient _supabase;

  @override
  Future<List<TransporteEnMapa>> transportesEnMapa(
    LatLng punto,
    String ciudad,
  ) async {
    final filas = await _supabase.rpc<List<dynamic>>(
      'transportes_en_mapa',
      params: {'p_ubicacion': puntoPostgis(punto), 'p_ciudad': ciudad},
    );
    return [
      for (final f in filas.cast<Map<String, dynamic>>())
        TransporteEnMapa.desde(f),
    ];
  }
}

final cercaniaProvider = Provider<Cercania>(
  (ref) => throw UnimplementedError('cercaniaProvider sin configurar'),
);
