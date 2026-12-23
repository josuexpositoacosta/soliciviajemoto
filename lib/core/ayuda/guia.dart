/// Qué es una guía de la ayuda «?». Sin Flutter, para poder leerla desde donde se genere el PDF.
library;

/// Un paso: la parte que señala y lo que se dice de ella.
class PasoAyuda {
  const new(this.parte, this.titulo, this.texto);

  /// El texto de la `Key` del widget señalado. Si no está en pantalla, el paso se salta.
  final String parte;
  final String titulo;
  final String texto;
}

/// En qué guía escrita sale.
enum RolGuia { cliente, conductor, ambos }

/// El recorrido de una pantalla.
class GuiaAyuda {
  const new({
    required this.id,
    required this.pantalla,
    required this.pasos,
    this.rol = RolGuia.ambos,
    this.orden = 0,
    this.recuerda,
  });

  /// Con esto se recuerda en el teléfono que ya se vio: no cambiarlo.
  final String id;

  /// El nombre de la pantalla, para la guía escrita.
  final String pantalla;
  final List<PasoAyuda> pasos;
  final RolGuia rol;

  /// Su sitio en la guía escrita, de menor a mayor.
  final int orden;

  /// Otra vista de la misma pantalla: se da por vista con la de este id.
  final String? recuerda;

  String get memoria => recuerda ?? id;
}
