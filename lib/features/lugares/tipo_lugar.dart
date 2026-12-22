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
