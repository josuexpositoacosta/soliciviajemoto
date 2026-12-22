/// Rutas de la app. Cada función nueva añade aquí las suyas.
abstract final class Rutas {
  static const String entrada = '/entrada';
  static const String cargando = '/cargando';
  static const String registro = '/registro';
  static const String registroTransporte = '/registro/transporte';
  static const String conductor = '/conductor';
  static const String ubicacion = '/ubicacion';
  static const String licencia = '/licencia';
  static const String inicio = '/';
  static const String pedir = '/pedir';
  static const String ofertas = '/ofertas';
  static const String viaje = '/viaje';

  /// Conductor: ofrecer precio a una solicitud y ver un viaje conseguido.
  static String ofertar(String solicitudId) => '/ofertar/$solicitudId';
  static String viajeConductor(String solicitudId) =>
      '/viaje-conductor/$solicitudId';
}
