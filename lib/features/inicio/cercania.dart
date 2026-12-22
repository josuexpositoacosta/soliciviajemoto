import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/features/inicio/ritmo_envio.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';
import 'package:soliciviajemoto/features/ubicacion/ubicacion.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Una moto libre en el mapa del cliente: posición aproximada (~100 m) y distancia real.
class MotoEnMapa {
  const new(this.punto, this.distancia);

  factory desde(Map<String, dynamic> fila) => MotoEnMapa(
    LatLng((fila['lat'] as num).toDouble(), (fila['lon'] as num).toDouble()),
    (fila['distancia_m'] as num).toDouble(),
  );

  final LatLng punto;
  final double distancia;

  Map<String, dynamic> aMapa() => {
    'lat': punto.latitude,
    'lon': punto.longitude,
    'distancia_m': distancia,
  };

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
      for (final f in filas.cast<Map<String, dynamic>>()) MotoEnMapa.desde(f),
    ];
  }
}

final cercaniaProvider = Provider<Cercania>(
  (ref) => throw UnimplementedError('cercaniaProvider sin configurar'),
);

/// Con qué cadencia se comparte la posición. Al haber viajes, pasará a [Cadencia.recogida] mientras se va a recoger.
final cadenciaProvider = Provider<Cadencia>((ref) => Cadencia.disponible);

/// Mientras el motorista está disponible, manda su posición cuando lo dice [RitmoEnvio]: al alejarse 300 m (una vez
/// por minuto como mucho) o, parado, cada 10 minutos. El estado es la última lectura del GPS.
class CompartirPosicion extends Notifier<LecturaGps?> {
  static const _plazo = Duration(seconds: 30);

  StreamSubscription<LecturaGps>? _gps;
  Timer? _proximo;
  RitmoEnvio? _ritmoActual;

  RitmoEnvio get _ritmo =>
      _ritmoActual ??= RitmoEnvio(ahora: ref.read(relojProvider));

  static bool _disponible(Perfil? p) =>
      p != null && p.rol == Rol.conductor && p.disponible;

  @override
  LecturaGps? build() {
    final disponible = ref.watch(
      perfilProvider.select((p) => _disponible(p.value)),
    );
    final cadencia = ref.watch(cadenciaProvider);
    ref.onDispose(() {
      unawaited(_gps?.cancel());
      _proximo?.cancel();
    });
    if (!disponible) {
      _ritmoActual = null;
      return null;
    }
    _ritmo.cadencia = cadencia;
    _gps = ref.read(gpsProvider).seguir().listen(
      (l) {
        state = l;
        _ritmo.posicion(l.punto);
        _programar();
      },
      // Si el GPS se corta, se sigue diciendo «sigo aquí» con la última posición.
      onError: (Object _) {},
    );
    return null;
  }

  /// Justo antes de ponerse disponible: manda [punto] y lo cuenta como último envío, para no repetirlo.
  /// Lanza una excepción si no llega.
  Future<void> enviarAhora(LatLng punto) async {
    final ritmo = _ritmo..posicion(punto);
    await _enviar(ritmo);
  }

  Future<void> _enviar(RitmoEnvio ritmo) async {
    final punto = ritmo.empezar();
    if (punto == null) return;
    try {
      await ref
          .read(perfilRepositorioProvider)
          .actualizarPosicion(punto)
          .timeout(_plazo);
      ritmo.enviado();
    } on Object {
      ritmo.fallo();
      rethrow;
    }
  }

  /// Envía si toca; si no, deja un solo temporizador para cuando toque.
  void _programar() {
    _proximo?.cancel();
    // El perfil se mira aquí también: si el inicio no está montado, este proveedor queda en pausa y no se entera del cambio.
    if (!ref.mounted || !_disponible(ref.read(perfilProvider).value)) return;
    final faltan = _ritmo.faltan();
    if (faltan == null) return;
    if (faltan > Duration.zero) {
      _proximo = Timer(faltan, _programar);
    } else {
      unawaited(_enviarYSeguir());
    }
  }

  Future<void> _enviarYSeguir() async {
    try {
      await _enviar(_ritmo);
    } on Exception {
      // Sin red: el ritmo ya sabe cuándo reintentar, con la posición que haya entonces.
    }
    if (ref.mounted) _programar();
  }
}

final compartirPosicionProvider =
    NotifierProvider<CompartirPosicion, LecturaGps?>(CompartirPosicion.new);
