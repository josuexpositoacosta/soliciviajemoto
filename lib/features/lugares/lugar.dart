import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/features/lugares/buscador_indice.dart';
import 'package:soliciviajemoto/features/lugares/donde.dart';
import 'package:soliciviajemoto/features/lugares/tipo_lugar.dart';

export 'package:soliciviajemoto/features/lugares/donde.dart';
export 'package:soliciviajemoto/features/lugares/tipo_lugar.dart';

/// Un sitio con nombre: del mapa, de Mis lugares o escrito por el usuario.
class LugarMapa {
  const new({
    required this.nombre,
    required this.punto,
    this.tipo = TipoLugar.otro,
    this.zona,
    this.donde,
    this.grupo,
    this.ambito,
  });

  final String nombre;
  final LatLng punto;
  final TipoLugar tipo;

  /// Barrio o localidad donde está, para distinguir nombres repetidos.
  final String? zona;

  /// Lo que dijo el buscador de dónde está. Solo para enseñarlo: no se guarda ni se envía.
  final Donde? donde;

  /// Su grupo en los resultados.
  final GrupoLugar? grupo;

  /// No es un sitio sino un municipio o una provincia: su punto es el de la cabecera, no un destino exacto.
  final ClaseAmbito? ambito;

  /// [punto], o null en un [LugarEscrito]. Es lo que hay que usar con lo que devuelve `BuscarLugarPantalla`.
  LatLng? get puntoConocido => punto;
}

/// «Usar lo que escribí»: un destino solo con texto, que nadie ha situado en el mapa.
///
/// No tiene punto. Pedir [punto] lanza un error a propósito: inventarse uno mandaría al conductor a otro sitio.
class LugarEscrito implements LugarMapa {
  const new(this.nombre);

  @override
  final String nombre;

  @override
  TipoLugar get tipo => TipoLugar.otro;

  @override
  String? get zona => null;

  @override
  Donde? get donde => null;

  @override
  GrupoLugar? get grupo => null;

  @override
  ClaseAmbito? get ambito => null;

  @override
  LatLng? get puntoConocido => null;

  @override
  LatLng get punto =>
      throw UnsupportedError('«$nombre» se escribió a mano y no tiene punto');
}

/// Busca en el índice que va dentro de la app: sin internet.
abstract class BuscadorLugares {
  /// Lo más parecido a [texto] primero, a igual parecido lo más próximo a [cerca].
  Future<List<LugarMapa>> buscar(String texto, {LatLng? cerca, int max = 8});

  /// La calle o el sitio con nombre más próximo a [punto], o null si no hay nada a menos de [metros].
  Future<LugarMapa?> masCercano(LatLng punto, {double metros = 150});

  /// Barrio, ciudad, municipio, provincia y calle de [punto]; null si no se sabe.
  Future<Donde?> donde(LatLng punto);
}

/// No encuentra nada: para las pruebas y para donde no haya índice.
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

  @override
  Future<Donde?> donde(LatLng punto) async => null;
}

/// El del mapa. En las pruebas se sustituye por uno falso.
final buscadorLugaresProvider = Provider<BuscadorLugares>(
  (ref) => ref.watch(buscadorIndiceProvider),
);

/// Tan juntos que no hay viaje entre ellos.
bool mismoSitio(LatLng? a, LatLng? b) =>
    a != null && b != null && const Distance()(a, b) < 30;
