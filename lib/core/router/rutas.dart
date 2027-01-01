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

  /// Cliente: su viaje acordado más urgente, o uno en concreto.
  static const String viaje = '/viaje';
  static String miViaje(String solicitudId) => '$viaje/$solicitudId';

  /// Cliente: buscar conductores por nombre, teléfono o chapa.
  static const String buscarConductor = '/buscar-conductor';

  /// «Invitar» y «¿Te invitó alguien?». Con `true` de `extra`, justo al registrarse.
  static const String invitar = '/invitar';
  static const String ponerCodigo = '/invitar/codigo';

  static const String borrarCuenta = '/borrar-cuenta';

  /// Conductor: su nivel.
  static const String miNivel = '/mi-nivel';

  /// Buscar negocios cerca.
  static const String negocios = '/negocios';

  /// El negocio propio, o ponerlo.
  static const String miNegocio = '/mi-negocio';

  /// Conductor: dónde hay gente hoy y esta semana.
  static const String actividades = '/actividades';

  /// Conductor: lo ganado hoy y esta semana.
  static const String miDia = '/mi-dia';

  /// Un viaje del archivo. Va con él de `extra`.
  static String viajePasado(String solicitudId) => '/viaje-pasado/$solicitudId';

  /// Conductor: ofrecer precio a una solicitud y ver un viaje conseguido.
  static String ofertar(String solicitudId) => '/ofertar/$solicitudId';
  static String viajeConductor(String solicitudId) =>
      '/viaje-conductor/$solicitudId';

  /// Conductor: pedir ayuda a otros y la que haya en marcha.
  static const String ayuda = '/ayuda';

  /// Conductor: la de otro que está cerca, para decir si va.
  static const String ayudar = '/ayudar';

  /// Los mismos, encima de la pantalla de licencia: se puede acabar el viaje acordado antes de que dejara de valer.
  static const String licenciaViaje = '$licencia$viaje';
  static String licenciaMiViaje(String solicitudId) =>
      '$licencia${miViaje(solicitudId)}';
  static const String licenciaAyuda = '$licencia$ayuda';
  static String licenciaViajeConductor(String solicitudId) =>
      '$licencia${viajeConductor(solicitudId)}';
}
