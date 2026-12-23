/// Segundos nombres corrientes, sin tildes: con tres partes, dicen si la segunda es un nombre o ya es el apellido.
const segundosNombres = {
  'carlos',
  'luis',
  'jose',
  'maria',
  'antonio',
  'miguel',
  'manuel',
  'alberto',
  'alejandro',
  'andres',
  'angel',
  'armando',
  'daniel',
  'david',
  'eduardo',
  'enrique',
  'ernesto',
  'felipe',
  'fernando',
  'francisco',
  'gabriel',
  'guillermo',
  'ignacio',
  'javier',
  'jesus',
  'joaquin',
  'jorge',
  'juan',
  'julio',
  'lazaro',
  'leonardo',
  'mario',
  'michel',
  'orlando',
  'osvaldo',
  'pablo',
  'pedro',
  'rafael',
  'ramon',
  'raul',
  'ricardo',
  'roberto',
  'rolando',
  'ruben',
  'santiago',
  'sergio',
  'victor',
  'yoel',
  'ana',
  'amelia',
  'angeles',
  'barbara',
  'beatriz',
  'caridad',
  'carmen',
  'cristina',
  'elena',
  'esther',
  'eugenia',
  'ines',
  'isabel',
  'julia',
  'laura',
  'leticia',
  'lucia',
  'luisa',
  'margarita',
  'marta',
  'mercedes',
  'milagros',
  'patricia',
  'regla',
  'rosa',
  'rosario',
  'sofia',
  'susana',
  'teresa',
  'victoria',
};

const _unidas = {'de', 'del', 'la', 'las', 'los', 'y', 'san', 'santa'};

/// El nombre como sale en la ficha pública: con un solo apellido. El que ven los demás lo recorta el servidor
/// (`nombre_publico`); este es para la vista previa, y tiene que dar lo mismo.
String nombrePublico(String nombre) {
  final partes = <String>[];
  var suelta = '';
  for (final palabra in nombre.trim().split(RegExp(r'\s+'))) {
    suelta = '$suelta $palabra'.trim();
    if (_unidas.contains(_llano(palabra))) continue;
    partes.add(suelta);
    suelta = '';
  }
  if (suelta.isNotEmpty) partes.add(suelta);
  final cuantas = partes.length >= 4
      ? 3
      : partes.length == 3 &&
            segundosNombres.contains(_llano(partes[1].split(' ').last))
      ? 3
      : 2;
  return partes.take(cuantas).join(' ');
}

String _llano(String p) {
  const con = 'áéíóúüñ';
  const sin = 'aeiouun';
  return p.toLowerCase().split('').map((c) {
    final i = con.indexOf(c);
    return i < 0 ? c : sin[i];
  }).join();
}
