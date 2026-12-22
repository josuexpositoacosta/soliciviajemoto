import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';

/// Qué es un lugar del índice; [nombre] es lo que lee el usuario.
enum TipoLugar {
  calle('Calle'),
  barrio('Barrio'),
  localidad('Localidad'),
  hospital('Hospital'),
  policlinico('Policlínico'),
  farmacia('Farmacia'),
  escuela('Escuela'),
  parada('Parada o terminal'),
  gasolinera('Gasolinera'),
  hotel('Hotel'),
  comida('Comida'),
  tienda('Tienda'),
  parque('Parque'),
  iglesia('Iglesia'),
  otro('Lugar');

  const new(this.nombre);

  final String nombre;
}

/// Un sitio con nombre: del mapa, de Mis lugares o escrito por el usuario.
class LugarMapa {
  const new({
    required this.nombre,
    required this.punto,
    this.tipo = TipoLugar.otro,
    this.zona,
  });

  final String nombre;
  final LatLng punto;
  final TipoLugar tipo;

  /// Barrio o localidad donde está, para distinguir nombres repetidos.
  final String? zona;
}

/// Busca en el índice que va dentro de la app: sin internet.
abstract class BuscadorLugares {
  /// Lo más parecido a [texto] primero, a igual parecido lo más próximo a [cerca].
  Future<List<LugarMapa>> buscar(String texto, {LatLng? cerca, int max = 8});

  /// La calle o el sitio con nombre más próximo a [punto], o null si no hay nada a menos de [metros].
  Future<LugarMapa?> masCercano(LatLng punto, {double metros = 150});
}

/// Mientras el índice no esté, no encuentra nada: las pantallas siguen sirviendo con lo escrito a mano.
class SinLugares implements BuscadorLugares {
  const new();

  @override
  Future<List<LugarMapa>> buscar(
    String texto, {
    LatLng? cerca,
    int max = 8,
  }) async => const [];

  @override
  Future<LugarMapa?> masCercano(LatLng punto, {double metros = 150}) async =>
      null;
}

final buscadorLugaresProvider = Provider<BuscadorLugares>(
  (ref) => const SinLugares(),
);
