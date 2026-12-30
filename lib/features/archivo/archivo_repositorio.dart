import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/features/pedidos/domicilio.dart';
import 'package:soliciviajemoto/features/pedidos/pedido.dart';
import 'package:soliciviajemoto/features/perfil/transporte.dart';

/// Un viaje del archivo (`mis_viajes`). Sin teléfono ni chapa: se piden al abrirlo.
@immutable
class ViajePasado {
  const new({
    required this.id,
    required this.archivado,
    required this.estado,
    required this.fecha,
    required this.soyConductor,
    this.nombre,
    this.desde,
    this.destino,
    this.destinoPunto,
    this.tipo,
    this.precio,
    this.moneda,
    this.aAcordar = false,
    this.canceladaPor,
    this.domicilio,
    this.falta = false,
  });

  factory deFila(Map<String, dynamic> f) => ViajePasado(
    id: f['id'] as String,
    archivado: f['archivado'] as String,
    estado: EstadoSolicitud.values.byName(f['estado'] as String),
    fecha: DateTime.parse(f['fecha'] as String).toLocal(),
    soyConductor: f['conductor'] as bool? ?? false,
    nombre: f['nombre'] as String?,
    desde: f['desde'] as String?,
    // Del conductor no se guarda la dirección de quien recibió: el archivo dura meses.
    destino: f['domicilio'] != null && f['conductor'] == true
        ? null
        : f['destino'] as String?,
    destinoPunto: f['lat'] == null || f['lon'] == null
        ? null
        : LatLng((f['lat'] as num).toDouble(), (f['lon'] as num).toDouble()),
    tipo: f['tipo'] == null ? null : TipoTransporte.desde(f['tipo'] as String),
    precio: precioLeido(f['precio']),
    moneda: monedaLeida(f['moneda']),
    aAcordar: f['a_acordar'] == true || f['moneda'] == 'A ACORDAR',
    canceladaPor: ParteViaje.values.asNameMap()[f['cancelada_por']],
    domicilio: Domicilio.leer(f['domicilio']),
    falta: f['falta'] == true,
  );

  final String id;

  /// Cuándo entró en el archivo, tal como lo dice el servidor: es el orden y la marca para pedir más.
  final String archivado;
  final EstadoSolicitud estado;

  /// Cuándo era la recogida.
  final DateTime fecha;
  final bool soyConductor;

  /// El de la otra parte; null si borró su cuenta.
  final String? nombre;
  final String? desde;
  final String? destino;

  /// Solo para el cliente, igual que [tipo]: con ellos se vuelve a pedir.
  final LatLng? destinoPunto;
  final TipoTransporte? tipo;
  final double? precio;
  final String? moneda;

  /// No se fijó precio. Entonces [precio], si está, es lo que apuntó el conductor, y solo le llega a él.
  final bool aAcordar;
  final ParteViaje? canceladaPor;

  /// Si no fue un viaje. Sin los datos de quien recibió.
  final Domicilio? domicilio;

  /// En «Mi día», si le faltaba apuntarlo cuando lo mandó el servidor. Va en la marca para pedir más; si aún falta lo dice
  /// [sePuedeApuntar].
  final bool falta;

  /// El orden de «Mi día»: los que cumplen [primero], y en cada parte el último primero.
  static Comparator<ViajePasado> orden(bool Function(ViajePasado) primero) =>
      (a, b) {
        if (primero(a) != primero(b)) return primero(a) ? -1 : 1;
        final fecha = b.archivadoEn.compareTo(a.archivadoEn);
        return fecha != 0 ? fecha : b.id.compareTo(a.id);
      };

  /// Plazo para apuntar lo cobrado, desde que se cerró.
  static const plazoApuntar = Duration(days: 7);

  /// El conductor aún puede apuntar lo que cobró.
  bool sePuedeApuntar(DateTime ahora) =>
      soyConductor &&
      aAcordar &&
      precio == null &&
      estado == EstadoSolicitud.completada &&
      ahora.difference(archivadoEn) < plazoApuntar;

  ViajePasado cobrado(double importe, String moneda) => ViajePasado.deFila({
    ...aMapa(),
    'precio': importe,
    'moneda': moneda,
    'a_acordar': true,
  });

  DateTime get archivadoEn => DateTime.parse(archivado);

  /// Con los nombres de la base: sirve para [ViajePasado.deFila].
  Map<String, dynamic> aMapa() => {
    'id': id,
    'archivado': archivado,
    'estado': estado.name,
    'fecha': fecha.toUtc().toIso8601String(),
    'conductor': soyConductor,
    'nombre': ?nombre,
    'desde': ?desde,
    'destino': ?destino,
    'lat': ?destinoPunto?.latitude,
    'lon': ?destinoPunto?.longitude,
    'tipo': ?tipo?.name,
    'precio': ?precio,
    'moneda': ?moneda,
    if (aAcordar) 'a_acordar': true,
    'cancelada_por': ?canceladaPor?.name,
    'domicilio': ?domicilio?.aMapa(),
    if (falta) 'falta': true,
  };
}

@immutable
class PaginaViajes {
  const new(this.viajes, {this.mas = false});

  final List<ViajePasado> viajes;

  /// Quedan otros más viejos (o, pidiendo solo lo nuevo, no cupo todo).
  final bool mas;
}

/// Cómo encontrar a la otra parte de un viaje (`viaje_contacto`), con lo que hoy enseña.
@immutable
class Contacto {
  const new({
    this.telefono,
    this.tipo,
    this.marca,
    this.color,
    this.chapa,
    this.guardable = false,
    this.guardado = false,
  });

  factory desde(Map<String, dynamic> f) => Contacto(
    telefono: f['telefono'] as String?,
    tipo: f['tipo'] == null ? null : TipoTransporte.desde(f['tipo'] as String),
    marca: f['marca'] as String?,
    color: f['color'] as String?,
    chapa: f['chapa'] as String?,
    guardable: f['guardable'] as bool? ?? false,
    guardado: f['guardado'] as bool? ?? false,
  );

  final String? telefono;
  final TipoTransporte? tipo;
  final String? marca;
  final String? color;
  final String? chapa;
  final bool guardable;
  final bool guardado;
}

/// El archivo de viajes propios. Todo lanza `PedidoFallido`.
abstract class ArchivoRepositorio {
  /// Veinte, el último primero. Detrás de [tras], los siguientes; con [desde], solo los archivados después. Con [conductor],
  /// solo los que hizo como conductor, y delante los que le falta apuntar.
  Future<PaginaViajes> misViajes({
    ViajePasado? tras,
    String? desde,
    bool conductor = false,
  });

  /// null si ese viaje no da contacto.
  Future<Contacto?> contacto(String id);
}

final archivoRepositorioProvider = Provider<ArchivoRepositorio>(
  (ref) =>
      throw UnimplementedError('archivoRepositorioProvider sin configurar'),
);
