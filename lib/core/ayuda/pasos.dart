/// Los textos de la ayuda «?», todos aquí: de estos mismos datos saldrá la guía en PDF. Sin Flutter, para poder leerlos
/// desde donde se genere el PDF.
///
/// Para dar ayuda a otra pantalla: se añade aquí su [GuiaAyuda] y se pone en ella un `BotonAyuda`.
library;

/// Un paso: la parte que señala y lo que se dice de ella.
class PasoAyuda {
  const new(this.parte, this.titulo, this.texto);

  /// El texto de la `Key` del widget señalado. Si no está en pantalla, el paso se salta.
  final String parte;
  final String titulo;
  final String texto;
}

/// El recorrido de una pantalla.
class GuiaAyuda {
  const new({required this.id, required this.pantalla, required this.pasos});

  /// Con esto se recuerda en el teléfono que ya se vio: no cambiarlo.
  final String id;

  /// El nombre de la pantalla, para la guía escrita.
  final String pantalla;
  final List<PasoAyuda> pasos;
}

const guiaInicioCliente = GuiaAyuda(
  id: 'inicio_cliente',
  pantalla: 'Inicio del cliente',
  pasos: [
    PasoAyuda(
      'buscar-inicio',
      '¿A dónde vas?',
      'Toca aquí y di a qué sitio quieres ir.',
    ),
    PasoAyuda(
      'boton-pedir',
      'Pide tu viaje',
      'Los conductores cercanos te mandan su precio y tú eliges.',
    ),
    PasoAyuda(
      'ver-lista',
      'Quién hay cerca',
      'Aquí ves la lista de conductores libres cerca de ti.',
    ),
    PasoAyuda(
      'abrir-filtros',
      'Filtrar',
      'Elige el tipo de transporte y hasta qué distancia buscar.',
    ),
    PasoAyuda(
      'destino-1',
      'Tus conductores',
      'Guarda a los de confianza para llamarlos cuando quieras.',
    ),
  ],
);

const guiaInicioConductor = GuiaAyuda(
  id: 'inicio_conductor',
  pantalla: 'Inicio del conductor',
  pasos: [
    PasoAyuda(
      'titulo-disponible',
      'Tu estado',
      'Aquí ves si los clientes te pueden ver.',
    ),
    PasoAyuda(
      'interruptor-disponible',
      'Disponible o no',
      'Toca aquí para empezar o dejar de recibir pedidos.',
    ),
    PasoAyuda(
      'ofrecer-en-mapa',
      'Di tu precio',
      'Si te interesa el viaje, manda tu precio desde aquí.',
    ),
    PasoAyuda('destino-1', 'Mi día', 'Aquí ves tus viajes del día.'),
    PasoAyuda(
      'destino-2',
      'Tu perfil',
      'Tus datos, tu transporte y tu licencia.',
    ),
  ],
);

/// Todas, en el orden de la guía escrita.
const guiasAyuda = [guiaInicioCliente, guiaInicioConductor];
