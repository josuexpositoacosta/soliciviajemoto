/// Las actividades: dónde va a haber gente hoy y en los seis días siguientes, y las que propone el conductor. Lo que el
/// servidor mande de más se ignora.
library;

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/core/hora_cuba.dart';
import 'package:soliciviajemoto/features/pedidos/formato.dart';

String? _texto(Object? v) => v is String && v.trim().isNotEmpty ? v : null;
DateTime? _momento(Object? v) => v is String ? DateTime.tryParse(v) : null;

LatLng? _punto(Object? lat, Object? lon) =>
    lat is num && lon is num && lat.abs() <= 90 && lon.abs() <= 180
    ? LatLng(lat.toDouble(), lon.toDouble())
    : null;

@immutable
class Actividad {
  const new({
    required this.id,
    required this.nombre,
    required this.sitio,
    required this.punto,
    required this.empieza,
    required this.acaba,
    this.tipo = '',
    this.icono,
    this.detalle,
  });

  /// null si le falta algo para enseñarla.
  static Actividad? leer(Object? f) {
    if (f is! Map) return null;
    final (id, nombre) = (_texto(f['id']), _texto(f['nombre']));
    final (empieza, acaba) = (_momento(f['empieza']), _momento(f['acaba']));
    final punto = _punto(f['lat'], f['lon']);
    if (id == null ||
        nombre == null ||
        empieza == null ||
        acaba == null ||
        punto == null) {
      return null;
    }
    return Actividad(
      id: id,
      nombre: nombre,
      tipo: _texto(f['tipo']) ?? '',
      icono: _texto(f['icono']),
      sitio: _texto(f['sitio']) ?? '',
      punto: punto,
      detalle: _texto(f['detalle']),
      empieza: empieza,
      acaba: acaba,
    );
  }

  static List<Actividad> lista(Object? filas) => [
    if (filas is List)
      for (final f in filas) ?leer(f),
  ];

  final String id;
  final String nombre;
  final String tipo;
  final String? icono;
  final String sitio;
  final LatLng punto;
  final String? detalle;
  final DateTime empieza;
  final DateTime acaba;

  /// La que se repite sale dos veces con el mismo [id].
  String get clave => claveDe(id, empieza);

  static String claveDe(String id, DateTime empieza) =>
      '$id|${empieza.millisecondsSinceEpoch}';

  bool pasada(DateTime ahora) => !acaba.isAfter(ahora);

  /// Hoy es lo que empieza hoy o empezó antes y no ha acabado, en Cuba.
  bool esDeHoy(DateTime ahora) =>
      !enCuba(empieza).fecha.isAfter(enCuba(ahora).fecha);

  /// Los metros, redondeados como en el resto de la app.
  int metrosDesde(LatLng punto) =>
      (const Distance()(punto, this.punto) / 100).round() * 100;

  /// «9:00 p. m. a 1:00 a. m.».
  String horario({required bool de24}) =>
      '${horaTexto(empieza, de24: de24)} a ${horaTexto(acaba, de24: de24)}';

  /// «Parque Vidal · a 1,2 km».
  String lugar(LatLng? desde) => [
    if (sitio.isNotEmpty) sitio,
    if (desde != null) distanciaTexto(metrosDesde(desde)),
  ].join(' · ');
}

typedef TipoActividad = ({String nombre, String? icono});

/// Lo que contestó `actividades`, con las páginas que se han ido trayendo detrás.
@immutable
class Cartelera {
  new(this.crudo)
    : filas = Actividad.lista(crudo['filas']),
      mias = Propuesta.lista(crudo['mias']),
      tipos = [
        if (crudo['tipos'] case final List<dynamic> tipos)
          for (final t in tipos)
            if (t case {'nombre': final String nombre})
              (nombre: nombre, icono: _texto(t['icono'])),
      ];

  /// Tal como llegó: es lo que se guarda.
  final Map<String, dynamic> crudo;
  final List<Actividad> filas;

  /// Las propias sin publicar: 20 como mucho.
  final List<Propuesta> mias;
  final List<TipoActividad> tipos;

  String? get version => _texto(crudo['v']);

  /// Con qué pedir las que siguen; null si no hay más.
  Object? get tras => crudo['tras'];

  int get avisoMin => switch (crudo['aviso_min']) {
    final int n when n > 0 => n,
    _ => 60,
  };

  /// Cuántas puede proponer todavía hoy; null si no se puede proponer.
  int? get quedan => switch (crudo['quedan']) {
    final int n => n,
    _ => null,
  };

  Cartelera mas(Map<dynamic, dynamic> pagina) => Cartelera({
    ...crudo,
    'filas': [
      if (crudo['filas'] case final List<dynamic> filas) ...filas,
      if (pagina['filas'] case final List<dynamic> filas) ...filas,
    ],
    'tras': pagina['tras'],
  });

  /// [mia] sustituye a la que hubiera con su id; sin ella, se quita.
  Cartelera conMia(String id, Propuesta? mia, {bool gasta = false}) =>
      Cartelera({
        ...crudo,
        'mias': [
          if (mia != null) mia.json,
          for (final m in mias)
            if (m.id != id) m.json,
        ],
        if (quedan case final n? when gasta && n > 0) 'quedan': n - 1,
      });
}

/// En qué está una propuesta. Las dos primeras solo las sabe el teléfono.
enum EstadoPropuesta {
  borrador('borrador'),

  /// Escrita entera, y falta mandarla.
  porMandar('por_mandar'),
  porRevisar('por_revisar'),
  rechazada('rechazada'),
  pasada('pasada'),
  publicada('publicada'),
  quitada('quitada');

  new(this.clave);

  final String clave;
}

/// Una actividad propuesta, a medio escribir o ya mandada. Las horas van como se dicen en Cuba.
@immutable
class Propuesta {
  const new({
    required this.id,
    this.estado = EstadoPropuesta.borrador,
    this.motivo,
    this.fallo,
    this.nombre = '',
    this.tipo,
    this.icono,
    this.sitio = '',
    this.punto,
    this.dia,
    this.de,
    this.a,
    this.detalle = '',
    this.corrige = false,
  });

  static Propuesta? leer(Object? f) {
    if (f is! Map) return null;
    final id = _texto(f['id']);
    final estado = EstadoPropuesta.values
        .where((e) => e.clave == f['estado'])
        .firstOrNull;
    if (id == null || estado == null) return null;
    return Propuesta(
      id: id,
      estado: estado,
      motivo: _texto(f['motivo']),
      fallo: _texto(f['fallo']),
      nombre: _texto(f['nombre']) ?? '',
      tipo: _texto(f['tipo']),
      icono: _texto(f['icono']),
      sitio: _texto(f['sitio']) ?? '',
      punto: _punto(f['lat'], f['lon']),
      dia: _momento(f['dia']) == null ? null : f['dia'] as String,
      de: _hora(f['de']),
      a: _hora(f['a']),
      detalle: _texto(f['detalle']) ?? '',
      corrige: f['corrige'] == true,
    );
  }

  static String? _hora(Object? v) =>
      v is String && RegExp(r'^\d\d:\d\d$').hasMatch(v) ? v : null;

  static List<Propuesta> lista(Object? filas) => [
    if (filas is List)
      for (final f in filas) ?leer(f),
  ];

  /// Lo crea el teléfono. Al corregirla sigue siendo el mismo.
  final String id;
  final EstadoPropuesta estado;

  /// Por qué no se publicó.
  final String? motivo;

  /// Por qué el servidor no la aceptó al mandarla.
  final String? fallo;
  final String nombre;
  final String? tipo;
  final String? icono;
  final String sitio;
  final LatLng? punto;

  /// «2027-01-02».
  final String? dia;

  /// «20:00». Si [a] va antes que [de], acaba al día siguiente.
  final String? de;
  final String? a;
  final String detalle;

  /// Es una que ya se mandó y no se publicó.
  final bool corrige;

  /// Falta por escribir o por elegir, en el orden de la pantalla.
  String? get falta {
    int largo(String t) => t.trim().runes.length;
    if (largo(nombre) < 2) return 'Escribe qué es.';
    if (largo(nombre) > 60) return 'El nombre, con 60 letras como mucho.';
    if (tipo == null) return 'Elige de qué tipo es.';
    if (punto == null) return 'Pon el punto en el mapa.';
    if (largo(sitio) < 2) return 'Escribe cómo se llama el sitio.';
    if (largo(sitio) > 80) return 'El sitio, con 80 letras como mucho.';
    if (dia == null) return 'Elige el día.';
    if (de == null) return 'Elige a qué hora empieza.';
    if (a == null) return 'Elige a qué hora acaba.';
    if (de == a) return 'Empieza y acaba a la misma hora.';
    if (largo(detalle) case final n when n > 0 && (n < 3 || n > 200)) {
      return 'El detalle, entre 3 y 200 letras.';
    }
    return null;
  }

  /// Con el día y las horas puestos, ya habría acabado.
  bool pasada(DateTime ahora) {
    final (dia, de, a) = (this.dia, this.de, this.a);
    if (dia == null || de == null || a == null) return false;
    final d = enCuba(diaDeCuba(dia));
    final [h, m] = a.split(':');
    // «20:00» y «09:30» se ordenan igual escritas que contadas.
    final otroDia = a.compareTo(de) < 0 ? 1 : 0;
    return !momentoEnCuba(
      d.ano,
      d.mes,
      d.dia + otroDia,
      int.parse(h),
      int.parse(m),
    ).isAfter(ahora);
  }

  bool get vacia =>
      nombre.trim().isEmpty &&
      tipo == null &&
      punto == null &&
      sitio.trim().isEmpty &&
      dia == null &&
      de == null &&
      a == null &&
      detalle.trim().isEmpty;

  /// Lo que se manda.
  Map<String, dynamic> get datos => {
    'nombre': nombre.trim(),
    'tipo': ?tipo,
    'sitio': sitio.trim(),
    'lat': ?punto?.latitude,
    'lon': ?punto?.longitude,
    'dia': ?dia,
    'de': ?de,
    'a': ?a,
    if (detalle.trim().isNotEmpty) 'detalle': detalle.trim(),
  };

  Map<String, dynamic> get json => {
    ...datos,
    'id': id,
    'estado': estado.clave,
    'motivo': ?motivo,
    'fallo': ?fallo,
    'icono': ?icono,
    if (corrige) 'corrige': true,
  };

  /// Se mandaría lo mismo.
  bool igualQue(Propuesta otra) => jsonEncode(datos) == jsonEncode(otra.datos);

  Propuesta con({
    String? id,
    EstadoPropuesta? estado,
    String? Function()? fallo,
    String? nombre,
    TipoActividad? tipo,
    String? sitio,
    LatLng? punto,
    String? dia,
    String? de,
    String? a,
    String? detalle,
    bool? corrige,
  }) => Propuesta(
    id: id ?? this.id,
    estado: estado ?? this.estado,
    motivo: motivo,
    fallo: fallo == null ? this.fallo : fallo(),
    nombre: nombre ?? this.nombre,
    tipo: tipo == null ? this.tipo : tipo.nombre,
    icono: tipo == null ? icono : tipo.icono,
    sitio: sitio ?? this.sitio,
    punto: punto ?? this.punto,
    dia: dia ?? this.dia,
    de: de ?? this.de,
    a: a ?? this.a,
    detalle: detalle ?? this.detalle,
    corrige: corrige ?? this.corrige,
  );

  /// «Sábado 2, 8:00 p. m. a 12:00 a. m.»; lo que falte no sale.
  String cuando(DateTime ahora, {required bool de24}) => [
    if (dia case final dia?) diaTexto(diaDeCuba(dia), ahora),
    if (de case final de?)
      [
        horaDicha(de, de24: de24),
        if (a case final a?) 'a ${horaDicha(a, de24: de24)}',
      ].join(' '),
  ].join(', ');
}

/// «20:00» como se lee en el teléfono. El día da igual.
String horaDicha(String hora, {required bool de24}) {
  final [h, m] = hora.split(':');
  return horaTexto(
    momentoEnCuba(2027, 5, 5, int.parse(h), int.parse(m)),
    de24: de24,
  );
}

/// «1 hora», «90 minutos», «1 día».
String cuantoAntes(int minutos) {
  String cuantos(int n, String uno) => '$n $uno${n == 1 ? '' : 's'}';
  if (minutos % 1440 == 0) return cuantos(minutos ~/ 1440, 'día');
  if (minutos % 60 == 0) return cuantos(minutos ~/ 60, 'hora');
  return cuantos(minutos, 'minuto');
}
