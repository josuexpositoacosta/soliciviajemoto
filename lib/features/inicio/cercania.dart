import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/features/cerca/ficha.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';
import 'package:soliciviajemoto/features/rutas/rutas.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Un transporte libre cerca del cliente: posición y distancia aproximadas (~100 m), tipo y cuándo se vio.
class TransporteEnMapa {
  const new(
    this.punto,
    this.distancia, {
    this.tipo = TipoTransporte.moto,
    this.haceMin = 0,
    this.ficha,
    this.lleva = false,
    this.aMano = false,
  });

  factory desde(Map<String, dynamic> fila) => TransporteEnMapa(
    LatLng((fila['lat'] as num).toDouble(), (fila['lon'] as num).toDouble()),
    (fila['distancia_m'] as num).toDouble(),
    tipo: TipoTransporte.desde(fila['tipo'] as String?),
    haceMin: (fila['hace_min'] as num?)?.toInt() ?? 0,
    ficha: fila['ficha'] as String?,
    lleva: fila['dom'] == true,
    aMano: fila['mano'] == true,
  );

  final LatLng punto;
  final double distancia;
  final TipoTransporte tipo;

  /// Minutos desde su última posición, cuando se consultó.
  final int haceMin;

  /// Identificador de su ficha pública; null si no la activó.
  final String? ficha;

  /// Puede recibir un domicilio ahora. Falso también si el servidor no lo dice.
  final bool lleva;

  /// Su posición la puso él en el mapa y el GPS aún no la confirma.
  final bool aMano;

  /// El mismo, a otra distancia: el cliente se movió.
  TransporteEnMapa a(double metros) => TransporteEnMapa(
    punto,
    metros,
    tipo: tipo,
    haceMin: haceMin,
    ficha: ficha,
    lleva: lleva,
    aMano: aMano,
  );

  TransporteEnMapa sinFicha() => TransporteEnMapa(
    punto,
    distancia,
    tipo: tipo,
    haceMin: haceMin,
    lleva: lleva,
    aMano: aMano,
  );

  Map<String, dynamic> aMapa() => {
    'lat': punto.latitude,
    'lon': punto.longitude,
    'distancia_m': distancia,
    'tipo': tipo.name,
    'hace_min': haceMin,
    'ficha': ?ficha,
    if (lleva) 'dom': true,
    if (aMano) 'mano': true,
  };

  /// Minutos aproximados en lo suyo, al menos 1. Los mismos en el resumen, la lista y su tarjeta.
  int get minutos => tipo.minutosEnRecta(distancia);
}

/// Transportes libres cerca de un punto. En las pruebas se sustituye por uno falso.
abstract class Cercania {
  /// Con [radio] (metros, hasta el límite del servidor), todos los que haya dentro, 60 como mucho. Sin él, los 20 más próximos.
  Future<List<TransporteEnMapa>> transportesEnMapa(
    LatLng punto,
    String ciudad, {
    int? radio,
  });

  /// Hasta 60 fichas. La que no viene ya no vale: hay que borrarla del teléfono.
  Future<List<Ficha>> fichas(List<String> ids);
}

class SupabaseCercania implements Cercania {
  new(this._supabase);

  final SupabaseClient _supabase;

  @override
  Future<List<TransporteEnMapa>> transportesEnMapa(
    LatLng punto,
    String ciudad, {
    int? radio,
  }) async {
    final filas = await _supabase.rpc<List<dynamic>>(
      'transportes_en_mapa',
      params: {
        'p_ubicacion': puntoPostgis(punto),
        'p_ciudad': ciudad,
        'p_radio': ?radio,
      },
    );
    return [
      for (final f in filas.cast<Map<String, dynamic>>())
        TransporteEnMapa.desde(f),
    ];
  }

  @override
  Future<List<Ficha>> fichas(List<String> ids) async {
    final filas = await _supabase.rpc<List<dynamic>>(
      'fichas',
      params: {'p_ids': ids},
    );
    return [for (final f in filas.cast<Map<String, dynamic>>()) Ficha.desde(f)];
  }
}

final cercaniaProvider = Provider<Cercania>(
  (ref) => throw UnimplementedError('cercaniaProvider sin configurar'),
);
