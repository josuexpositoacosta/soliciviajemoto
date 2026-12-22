/// Las búsquedas que el índice de lugares tiene que resolver. Las usan `lugares_test.dart` y `tool/lugares/medir.dart`,
/// así que aquí no puede haber nada de Flutter.
library;

typedef Referencia = ({String busca, String da, int puesto});

const santiago = (lat: 20.0215, lon: -75.8295);
const laHabana = (lat: 23.137, lon: -82.382);

/// Escritas como las escribiría la gente, desde el parque Céspedes de Santiago: [Referencia.da] sale entre los
/// [Referencia.puesto] primeros. Las veinte primeras son las que se midieron en docs/12.
const List<Referencia> desdeSantiago = [
  (
    busca: 'ospital provinsial',
    da: 'Hospital Provincial Saturnino Lora',
    puesto: 1,
  ),
  (
    busca: 'saturnino lora',
    da: 'Hospital Provincial Saturnino Lora',
    puesto: 2,
  ),
  (
    busca: 'hospital saturnino lola',
    da: 'Hospital Provincial Saturnino Lora',
    puesto: 1,
  ),
  (busca: 'garson', da: 'Avenida Victoriano Garzón', puesto: 1),
  (busca: 'avenida garzon', da: 'Avenida Victoriano Garzón', puesto: 1),
  (busca: 'plasa de marte', da: 'Plaza de Marte', puesto: 1),
  (busca: 'parque cespede', da: 'Parque Céspedes', puesto: 1),
  (busca: 'moncada', da: 'Avenida Moncada', puesto: 3),
  (busca: 'terminal de omnibus', da: 'Terminal de Ómnibus', puesto: 1),
  (busca: 'trocha', da: 'Avenida 24 de Febrero (Trocha)', puesto: 3),
  (busca: 'policlinico', da: 'Policlínico Camilo Torres', puesto: 3),
  (busca: 'farmasia', da: 'Farmacia Botino', puesto: 3),
  (busca: 'vista alegre', da: 'Vista Alegre', puesto: 1),
  (busca: 'reparto sueño', da: 'Sueño', puesto: 1),
  (busca: 'teatro eredia', da: 'Teatro Heredia', puesto: 1),
  (busca: 'calle enramada', da: 'José Antonio Saco (Enramadas)', puesto: 1),
  (
    busca: 'santa ifigenia',
    da: 'Cementerio Patrimonial Santa Ifigenia',
    puesto: 3,
  ),
  (busca: 'aeropuerto', da: 'Aeropuerto', puesto: 3),
  (busca: 'heladeria copelia', da: 'Coppelia La Arboleda', puesto: 3),
  (busca: 'el cobre', da: 'El Cobre', puesto: 1),
  // Más faltas y maneras de escribir.
  (busca: 'enrramadas', da: 'José Antonio Saco (Enramadas)', puesto: 3),
  (busca: 'fereiro', da: 'Parque Ferreiro', puesto: 3),
  (busca: 'garz', da: 'Avenida Victoriano Garzón', puesto: 3),
  (busca: 'plaza de mar', da: 'Plaza de Marte', puesto: 1),
  (busca: 'santyago de cuva', da: 'Santiago de Cuba', puesto: 1),
  (busca: 'palma soriano', da: 'Palma Soriano', puesto: 1),
  (busca: 'santa clara', da: 'Santa Clara', puesto: 1),
  (busca: 'la avana', da: 'La Habana', puesto: 2),
  (busca: 'olguin', da: 'Holguín', puesto: 1),
  (busca: 'guantanamo', da: 'Guantánamo', puesto: 1),
];

const List<Referencia> desdeLaHabana = [
  (busca: 'copelia', da: 'Coppelia', puesto: 2),
  (busca: 'capitolio', da: 'Capitolio', puesto: 3),
  (busca: 'ospital ameijeira', da: 'Hospital Hermanos Ameijeiras', puesto: 1),
  (busca: 'calle 23', da: 'Calle 23', puesto: 1),
  (busca: 'malecon', da: 'Malecón', puesto: 3),
  (busca: 'vedado', da: 'Vedado', puesto: 1),
  (busca: 'santiago de cuba', da: 'Santiago de Cuba', puesto: 1),
];
