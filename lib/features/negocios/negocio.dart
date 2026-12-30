/// Los negocios que se buscan y su ficha, tal como los manda el servidor. Lo vacío no viaja. «Mi negocio» y el catálogo
/// amplían estas clases.
library;

import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/core/hora_cuba.dart';
import 'package:soliciviajemoto/features/actualizar/textos.dart';
import 'package:soliciviajemoto/features/pedidos/formato.dart';

/// [pide], lo que hace falta además de nombre, sitio y teléfono; [serviciosPrimero], lo suyo es hacer cosas y no venderlas.
typedef CategoriaNegocio = ({
  int id,
  String nombre,
  String? icono,
  List<String> pide,
  bool serviciosPrimero,
});

/// Un motivo para «Denunciar»; [nombre] es lo que se manda.
typedef MotivoDenuncia = ({String nombre, String? dato, String? icono});

/// Lo que control decide de los negocios (`negocio_listas`).
class ListasNegocios {
  const new({
    this.categorias = const [],
    this.km = 5,
    this.kmLejos = 20,
    this.denuncias = const [],
    this.otras = 2,
    this.ofertas = 0,
    this.diasOferta = 30,
    this.unidades = const ['cada uno', 'la libra', 'el litro', 'el paquete'],
    this.unidadesServicio = const ['cada vez', 'cada uno', 'la hora', 'la hoja'],
    this.productos = 100,
    this.secciones = 12,
    this.version,
    this.diasPrecio = 15,
    this.listaMax = 20,
    this.serviciosPrimero = const {},
    this.foto = false,
  });

  final List<CategoriaNegocio> categorias;
  final int km;
  final int kmLejos;
  final List<MotivoDenuncia> denuncias;

  /// Cuántas categorías caben además de la principal.
  final int otras;

  /// Los días que se ve un precio.
  final int diasPrecio;

  /// Cuántas ofertas caben a la vez y cuántos días dura una como mucho. Con 0 no se ponen.
  final int ofertas;
  final int diasOferta;

  /// Por qué se vende o se cobra: se lee detrás del precio.
  final List<String> unidades;
  final List<String> unidadesServicio;

  /// Cuántos artículos y cuántas secciones caben.
  final int productos;
  final int secciones;
  final String? version;

  /// Cuántos caben en «Mi lista».
  final int listaMax;

  /// Las categorías en que se abren antes los servicios.
  final Set<int> serviciosPrimero;

  /// Se puede poner una foto.
  final bool foto;

  /// null si no trae categorías (ya se tiene esa versión).
  static ListasNegocios? leer(Object? f) {
    if (f is! Map || f['categorias'] is! List) return null;
    final km = f['km'];
    return ListasNegocios(
      categorias: [
        for (final c in f['categorias'] as List)
          if (c is Map)
            if (c case {'id': final int id, 'nombre': final String nombre})
              (
                id: id,
                nombre: nombre,
                icono: _texto(c['icono']),
                pide: [
                  if (c['pide'] case final List<dynamic> p)
                    ...p.whereType<String>(),
                ],
                serviciosPrimero: c['servicios_primero'] == true,
              ),
      ],
      km: km is List && km.length == 2 && km[0] is int ? km[0] as int : 5,
      kmLejos: km is List && km.length == 2 && km[1] is int ? km[1] as int : 20,
      denuncias: [
        if (f['denuncias'] case final List<dynamic> d)
          for (final m in d)
            if (m is Map)
              if (m case {'nombre': final String nombre})
                (
                  nombre: nombre,
                  dato: _texto(m['dato']),
                  icono: _texto(m['icono']),
                ),
      ],
      otras: f['otras'] is int ? f['otras'] as int : 2,
      ofertas: switch (f['ofertas']) {
        {'caben': final int n} => n,
        _ => 0,
      },
      diasOferta: switch (f['ofertas']) {
        {'dias': final int n} => n,
        _ => 30,
      },
      unidades: _textos(f['unidades'], 'producto') ?? const ListasNegocios().unidades,
      unidadesServicio:
          _textos(f['unidades'], 'servicio') ??
          const ListasNegocios().unidadesServicio,
      productos: f['productos'] is int ? f['productos'] as int : 100,
      secciones: f['secciones'] is int ? f['secciones'] as int : 12,
      version: _texto(f['v']),
      diasPrecio: f['dias_precio'] is int ? f['dias_precio'] as int : 15,
      listaMax: f['lista'] is int ? f['lista'] as int : 20,
      serviciosPrimero: {
        for (final c in f['categorias'] as List)
          if (c case {'id': final int id, 'servicios_primero': true}) id,
      },
      foto: f['foto'] == true,
    );
  }

  CategoriaNegocio? categoria(int? id) =>
      categorias.where((c) => c.id == id).firstOrNull;
}

/// [hasta], el último día que se ve. Sin [id] en la ficha de otro.
typedef Oferta = ({String? id, String texto, DateTime hasta});

List<Oferta> leerOfertas(Object? f) => [
  if (f is List)
    for (final o in f)
      if (o is Map)
        if ((_texto(o['texto']), diaSuelto(o['hasta'])) case (
          final texto?,
          final hasta?,
        ))
          (id: _texto(o['id']), texto: texto, hasta: hasta),
];

/// Un día suelto del servidor; null si no lo es.
DateTime? diaSuelto(Object? v) =>
    v is String && DateTime.tryParse(v) != null ? diaDeCuba(v) : null;

/// El día que es en Cuba, o [mas] días después.
DateTime diaEnCuba(DateTime ahora, [int mas = 0]) {
  final c = enCuba(ahora);
  return momentoEnCuba(c.ano, c.mes, c.dia + mas);
}

String? _texto(Object? v) => v is String && v.isNotEmpty ? v : null;

List<String>? _textos(Object? mapa, String clave) => switch (mapa) {
  final Map<dynamic, dynamic> m when m[clave] is List =>
    (m[clave] as List).whereType<String>().toList(),
  _ => null,
};

/// Algo que vende o que hace. [precio] en CUP; sin él no se ha dicho, es a acordar o ya caducó.
class Articulo {
  const new({
    required this.nombre,
    this.id,
    this.precio,
    this.de,
    this.servicio = false,
    this.desde = false,
    this.acordar = false,
    this.hay = true,
    this.unidad,
    this.seccion,
    this.detalle,
  });

  final String? id;
  final String nombre;
  final int? precio;

  /// El día del precio; sin [precio], de cuándo era el que caducó.
  final DateTime? de;
  final bool servicio;

  /// «desde» ese precio.
  final bool desde;

  /// Sin precio: «A acordar».
  final bool acordar;

  /// Un servicio no se agota.
  final bool hay;

  /// Se lee detrás del precio: «la libra».
  final String? unidad;
  final String? seccion;
  final String? detalle;

  static Articulo? leer(Object? f) {
    if (f is! Map) return null;
    final nombre = _texto(f['nombre']);
    if (nombre == null) return null;
    return Articulo(
      nombre: nombre,
      id: _texto(f['id']),
      precio: f['precio'] is int ? f['precio'] as int : null,
      de: diaSuelto(f['de'] ?? f['caducado']),
      servicio: f['clase'] == 'servicio',
      desde: f['tipo_precio'] == 'desde',
      acordar: f['tipo_precio'] == 'acordar',
      hay: f['hay'] != false,
      unidad: _texto(f['unidad']),
      seccion: _texto(f['seccion']),
      detalle: _texto(f['detalle']),
    );
  }

  /// Como lo manda el servidor, para guardarlo en «Mi lista».
  Map<String, dynamic> aMapa() => {
    'id': ?id,
    'nombre': nombre,
    'precio': ?precio,
    if (de case final de?)
      (precio == null ? 'caducado' : 'de'): _diaEscrito(de),
    if (servicio) 'clase': 'servicio',
    if (desde) 'tipo_precio': 'desde',
    if (acordar) 'tipo_precio': 'acordar',
    if (!hay) 'hay': false,
    'unidad': ?unidad,
    'seccion': ?seccion,
    'detalle': ?detalle,
  };

  /// El precio que todavía vale: lo guardado sin internet puede haber pasado de los [dias].
  int? precioAl(DateTime ahora, int dias) =>
      de != null && _diasDesde(de!, ahora) > dias ? null : precio;

  /// «1 250 CUP», «desde 10 CUP», «A acordar» o «Pregunta».
  String precioDicho(DateTime ahora, int dias) {
    if (acordar) return 'A acordar';
    final p = precioAl(ahora, dias);
    if (p == null) return 'Pregunta';
    return '${desde ? 'desde ' : ''}${precioTexto(p.toDouble())} CUP';
  }

  /// «de hoy», «hace 20 días» si caducó; null si no hay fecha que decir.
  String? fechaDicha(DateTime ahora, int dias) {
    final d = de;
    if (acordar || d == null) return null;
    return precioAl(ahora, dias) == null
        ? 'hace ${_diasDesde(d, ahora)} días'
        : edadDePrecio(d, ahora);
  }

  /// «Hay · precio de hoy», para la ficha y la búsqueda.
  String resumen(DateTime ahora, int dias) {
    final fecha = fechaDicha(ahora, dias);
    final precio = acordar
        ? 'Precio a acordar'
        : precioAl(ahora, dias) == null || fecha == null
        ? 'Pregunta el precio'
        : 'Precio $fecha';
    if (servicio) return precio;
    return '${hay ? 'Hay' : 'Agotado'} · ${precio[0].toLowerCase()}${precio.substring(1)}';
  }
}

/// Como lo manda el servidor: el día de Cuba, «2026-12-30».
String _diaEscrito(DateTime momento) =>
    enCuba(momento).fecha.toIso8601String().substring(0, 10);

int _diasDesde(DateTime de, DateTime ahora) =>
    enCuba(ahora).fecha.difference(enCuba(de).fecha).inDays;

/// «de hoy», «de ayer», «de hace 3 días».
String edadDePrecio(DateTime de, DateTime ahora) {
  final dias = _diasDesde(de, ahora);
  return dias <= 0
      ? 'de hoy'
      : dias == 1
      ? 'de ayer'
      : 'de hace $dias días';
}

/// «de hoy a las 6:40 p. m.», «de ayer a las…», «del 3 de enero»: de cuándo es lo que se enseña sin internet.
String deCuandoTexto(DateTime visto, DateTime ahora, {required bool de24}) {
  final dias = enCuba(ahora).fecha.difference(enCuba(visto).fecha).inDays;
  if (dias > 1) return 'del ${fechaTexto(visto)}';
  return 'de ${dias <= 0 ? 'hoy' : 'ayer'} a las ${horaTexto(visto, de24: de24)}';
}

const _nombresDia = [
  'lunes',
  'martes',
  'miércoles',
  'jueves',
  'viernes',
  'sábado',
  'domingo',
];

/// Un tramo de horario: días (lunes = 1) y minutos del día. Si [a] no es mayor que [de], cierra al día siguiente.
typedef Tramo = ({List<int> dias, int de, int a});

int? _minutos(Object? v) {
  if (v is! String) return null;
  final p = v.split(':');
  if (p.length != 2) return null;
  final h = int.tryParse(p[0]);
  final m = int.tryParse(p[1]);
  return h == null || m == null ? null : h * 60 + m;
}

class Horario {
  const new(this.tramos);

  factory leer(Object? f) => Horario([
    if (f is List)
      for (final t in f)
        if (t is Map && t['dias'] is List)
          if ((_minutos(t['de']), _minutos(t['a'])) case (final de?, final a?))
            (dias: (t['dias'] as List).whereType<int>().toList(), de: de, a: a),
  ]);

  final List<Tramo> tramos;

  bool get vacio => tramos.isEmpty;

  static String _reloj(int min) =>
      '${'${min ~/ 60}'.padLeft(2, '0')}:${'${min % 60}'.padLeft(2, '0')}';

  /// Como lo guarda el servidor, con las claves en su mismo orden: lo igual se compara igual.
  List<Map<String, dynamic>> get crudo => [
    for (final t in tramos)
      {'a': _reloj(t.a), 'de': _reloj(t.de), 'dias': t.dias},
  ];

  bool abierto(DateTime ahora) {
    final c = enCuba(ahora);
    final min = c.hora * 60 + c.minuto;
    final hoy = c.diaSemana;
    final ayer = hoy == 1 ? 7 : hoy - 1;
    return tramos.any((t) {
      final pasaDeDia = t.a <= t.de;
      return t.dias.contains(hoy) && min >= t.de && (pasaDeDia || min < t.a) ||
          pasaDeDia && t.dias.contains(ayer) && min < t.a;
    });
  }

  /// «Abre hoy a las…», «Abre mañana a las…», «Abre el lunes a las…»; null si no tiene horario.
  String? proximaApertura(DateTime ahora, {required bool de24}) {
    final c = enCuba(ahora);
    final min = c.hora * 60 + c.minuto;
    for (var faltan = 0; faltan <= 7; faltan++) {
      final dia = (c.diaSemana - 1 + faltan) % 7 + 1;
      int? primera;
      for (final t in tramos) {
        if (!t.dias.contains(dia) || faltan == 0 && t.de <= min) continue;
        if (primera == null || t.de < primera) primera = t.de;
      }
      if (primera == null) continue;
      final cuando = switch (faltan) {
        0 => 'hoy',
        1 => 'mañana',
        _ => 'el ${_nombresDia[dia - 1]}',
      };
      return 'Abre $cuando a las ${hora(primera, de24: de24)}';
    }
    return null;
  }

  /// La hora de un tramo, escrita.
  static String hora(int min, {required bool de24}) => horaTexto(
    momentoEnCuba(2027, 5, 5, min ~/ 60 % 24, min % 60),
    de24: de24,
  );

  static String _dias(List<int> dias) {
    final d = [...dias]..sort();
    if (d.length == 7) return 'Todos los días';
    final seguidos = d.length > 2 && d.last - d.first == d.length - 1;
    final texto = seguidos
        ? '${_nombresDia[d.first - 1]} a ${_nombresDia[d.last - 1]}'
        : d.map((i) => _nombresDia[i - 1]).join(', ');
    return texto.isEmpty
        ? ''
        : '${texto[0].toUpperCase()}${texto.substring(1)}';
  }

  /// Un renglón por tramo: «Lunes a sábado, de 8:00 a. m. a 6:00 p. m.».
  String resumen({required bool de24}) => tramos
      .map((t) {
        final horas = t.de == 0 && t.a == 24 * 60
            ? 'todo el día'
            : 'de ${hora(t.de, de24: de24)} a ${hora(t.a, de24: de24)}';
        return '${_dias(t.dias)}, $horas';
      })
      .join('\n');
}

/// Uno de la búsqueda o su ficha: la ficha trae además lo que no cabe en la lista.
class Negocio {
  const new({
    required this.id,
    required this.nombre,
    required this.punto,
    this.categoria,
    this.otras = const [],
    this.horario = const Horario([]),
    this.direccion,
    this.ciudad,
    this.telefono,
    this.whatsapp,
    this.descripcion,
    this.domicilios = false,
    this.articulo,
    this.articulos = const [],
    this.cuantosArticulos = 0,
    this.ofertas = const [],
    this.cuantosServicios = 0,
    this.foto,
  });

  final String id;
  final String nombre;
  final LatLng punto;
  final int? categoria;
  final List<int> otras;
  final Horario horario;
  final String? direccion;
  final String? ciudad;
  final String? telefono;
  final String? whatsapp;
  final String? descripcion;
  final bool domicilios;

  /// En la lista, el que mejor cuadra con lo buscado o el primero con precio.
  final Articulo? articulo;

  /// En la ficha, los primeros; [cuantosArticulos], todos los que tiene.
  final List<Articulo> articulos;
  final int cuantosArticulos;
  final List<Oferta> ofertas;
  final int cuantosServicios;

  /// Cuál es su foto, que se baja aparte. Solo en la ficha.
  final String? foto;

  static Negocio? leer(Object? f) {
    if (f is! Map) return null;
    final id = _texto(f['id']);
    final nombre = _texto(f['nombre']);
    final lat = f['lat'];
    final lon = f['lon'];
    if (id == null || nombre == null || lat is! num || lon is! num) return null;
    final articulos = f['articulos'];
    return Negocio(
      id: id,
      nombre: nombre,
      punto: LatLng(lat.toDouble(), lon.toDouble()),
      categoria: f['categoria'] is int ? f['categoria'] as int : null,
      otras: [if (f['otras'] case final List<dynamic> o) ...o.whereType<int>()],
      horario: Horario.leer(f['horario']),
      direccion: _texto(f['direccion']),
      ciudad: _texto(f['ciudad']),
      telefono: _texto(f['telefono']),
      whatsapp: _texto(f['whatsapp']),
      descripcion: _texto(f['descripcion']),
      domicilios: f['domicilios'] == true,
      articulo: Articulo.leer(f['articulo']),
      articulos: [
        if (articulos case {'filas': final List<dynamic> filas})
          for (final a in filas) ?Articulo.leer(a),
      ],
      cuantosArticulos: switch (articulos) {
        {'cuantos': final int n} => n,
        _ => 0,
      },
      ofertas: leerOfertas(f['ofertas']),
      cuantosServicios: switch (articulos) {
        {'servicios': final int n} => n,
        _ => 0,
      },
      foto: _texto(f['foto']),
    );
  }

  static List<Negocio> lista(Object? filas) => [
    if (filas is List)
      for (final f in filas) ?Negocio.leer(f),
  ];
}
