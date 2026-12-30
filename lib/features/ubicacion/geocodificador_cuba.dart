import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/features/lugares/buscador_indice.dart';
import 'package:soliciviajemoto/features/ubicacion/ubicacion.dart';

/// Ciudad y calle con internet o sin él.
///
/// Buscar un conductor por su nombre compara el nombre exacto de la ciudad, y el que está guardado es el de Nominatim. El
/// índice del teléfono no siempre da el mismo: en el campo Nominatim dice el municipio y el índice, el caserío. Por eso
/// **Nominatim va primero** y, si no contesta, el índice solo responde dentro de las ciudades comprobadas una a una
/// ([ciudadesComprobadas]). Para dejar Nominatim del todo hacen falta los límites de los municipios.
class GeocodificadorCuba implements Geocodificador {
  new(this._primero, this._situacion);

  final Geocodificador _primero;
  final Future<Situacion?> Function(LatLng punto) _situacion;

  @override
  Future<Lugar?> inverso(LatLng punto) async {
    try {
      return await _primero.inverso(punto);
    } on Exception {
      final aqui = lugarSinRed(await _situacion(punto));
      if (aqui == null) rethrow;
      return aqui;
    }
  }

  @override
  Future<String?> ciudadSinRed(LatLng punto) async =>
      lugarSinRed(await _situacion(punto))?.ciudad;
}

/// Lo que dice el índice, o null si su ciudad no es seguro que se llame igual en Nominatim.
Lugar? lugarSinRed(Situacion? s) {
  // Un caserío puede llamarse como una ciudad de la lista.
  if (s == null || !s.dentro || s.importancia < 6) return null;
  final ciudad = ciudadesComprobadas[s.ciudad];
  if (ciudad == null) return null;
  final calle = s.calle;
  final barrio = s.zona == s.ciudad ? null : s.zona;
  final direccion = [?calle, ?barrio].join(', ');
  return Lugar(
    ciudad: ciudad,
    direccion: direccion.isEmpty ? ciudad : direccion,
  );
}

/// Localidad del mapa → la ciudad que da Nominatim en su centro, preguntado una por una el 22-12-2026.
///
/// No todas se llaman igual: Pinar del Río es allí «Ciudad de Pinar del Río» y Varadero, «Cárdenas». Falta San
/// Cristóbal, que allí sale mal escrita («Ciudad de»).
final Map<String, String> ciudadesComprobadas = {
  for (final c in _iguales) c: c,
  'Baire': 'Contramaestre',
  'Boyeros': 'La Habana',
  'Campo Florido': 'La Habana',
  'Cayo Coco': 'Morón',
  'Cayo Guillermo': 'Morón',
  'Cayo Paredón Grande': 'Morón',
  'Cayo Santa María': 'Caibarién',
  'Cotorro': 'La Habana',
  'El Caney': 'Santiago de Cuba',
  'El Cobre': 'Santiago de Cuba',
  'Esperanza': 'Ranchuelo',
  'Guanabacoa': 'La Habana',
  'Guanabo': 'La Habana',
  'Managua': 'La Habana',
  'Pinar del Río': 'Ciudad de Pinar del Río',
  'Punta Brava': 'La Habana',
  'Regla': 'La Habana',
  'Sagua La Grande': 'Sagua la Grande',
  'Santa Marta': 'Cárdenas',
  'Santiago de las Vegas': 'La Habana',
  'Turiguanó': 'Morón',
  'Varadero': 'Cárdenas',
  'Vueltas': 'Camajuaní',
  'Vázquez': 'Puerto Padre',
};

const _iguales = [
  'Aguada de Pasajeros',
  'Alquízar',
  'Amancio',
  'Artemisa',
  'Bahía Honda',
  'Banes',
  'Baracoa',
  'Bartolomé Masó',
  'Bauta',
  'Bayamo',
  'Bejucal',
  'Buenaventura',
  'Buey Arriba',
  'Cabaiguán',
  'Cacocum',
  'Caibarién',
  'Caimito',
  'Camagüey',
  'Camajuaní',
  'Campechuela',
  'Candelaria',
  'Cayo Cruz',
  'Cayo Largo del Sur',
  'Cayo Mambí',
  'Chambas',
  'Ciego de Ávila',
  'Cienfuegos',
  'Ciro Redondo',
  'Colombia',
  'Colón',
  'Consolación del Sur',
  'Contramaestre',
  'Cruces',
  'Cueto',
  'Cumanayagua',
  'Cárdenas',
  'Céspedes',
  'Dos Caminos',
  'Esmeralda',
  'Florida',
  'Fomento',
  'Gibara',
  'Guanajay',
  'Guane',
  'Guantánamo',
  'Guisa',
  'Guáimaro',
  'Güines',
  'Güira de Melena',
  'Herradura',
  'Holguín',
  'Jagüey Grande',
  'Jaruco',
  'Jatibonico',
  'Jesús Menéndez',
  'Jiguaní',
  'Jobabo',
  'Jovellanos',
  'La Fe',
  'La Habana',
  'La Maya',
  'Lajas',
  'Las Tunas',
  'Los Arabos',
  'Los Palacios',
  'Lugareño',
  'Mabay',
  'Madruga',
  'Manatí',
  'Manicaragua',
  'Manzanillo',
  'Mariel',
  'Matanzas',
  'Mayarí',
  'Mayarí Arriba',
  'Media Luna',
  'Mella',
  'Minas',
  'Moa',
  'Morón',
  'Nicaro - Levisa',
  'Niquero',
  'Nueva Gerona',
  'Nuevitas',
  'Palma Soriano',
  'Palmira',
  'Pedro Betancourt',
  'Perico',
  'Pilón',
  'Placetas',
  'Playa Larga',
  'Primero de Enero',
  'Puerto Padre',
  'Quemado de Güines',
  'Rafael Freyre',
  'Ranchuelo',
  'Remedios',
  'Rodas',
  'Río Cauto',
  'Sagua de Tánamo',
  'San Antonio de los Baños',
  'San Germán',
  'San José de las Lajas',
  'San Juan y Martínez',
  'San Luis',
  'San Nicolás',
  'Sancti Spíritus',
  'Sandino',
  'Santa Clara',
  'Santa Cruz del Norte',
  'Santa Cruz del Sur',
  'Santiago de Cuba',
  'Santo Domingo',
  'Sibanicú',
  'Tamarindo',
  'Trinidad',
  'Velasco',
  'Venezuela',
  'Vertientes',
  'Viñales',
  'Yaguajay',
  'Yara',
];
