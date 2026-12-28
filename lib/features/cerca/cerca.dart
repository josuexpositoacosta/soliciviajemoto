import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/features/cerca/buscar_guardados.dart';
import 'package:soliciviajemoto/features/cerca/ficha.dart';
import 'package:soliciviajemoto/features/conductores/nombre_publico.dart';
import 'package:soliciviajemoto/features/inicio/cercania.dart';
import 'package:soliciviajemoto/features/pedidos/formato.dart';
import 'package:soliciviajemoto/features/perfil/transporte.dart';

/// Hasta esta edad, lo que se sabe se cuenta en presente (docs/09-ahorro-de-datos.md).
const cercaAhora = Duration(minutes: 12);

/// Cómo se trata una posición según cuánto hace de ella (docs/13-conductores-cerca.md).
enum EdadPosicion {
  /// Hasta 30 min: normal, con «visto hace N min».
  reciente,

  /// Hasta 2 h: atenuado y con «hace rato».
  haceRato,

  /// Más: ya no sale en ningún sitio.
  caducada;

  factory de(Duration edad) => edad <= hastaReciente
      ? reciente
      : edad <= hastaHaceRato
      ? haceRato
      : caducada;

  static const hastaReciente = Duration(minutes: 30);
  static const hastaHaceRato = Duration(hours: 2);
}

/// Hasta dónde y qué tipos se enseñan. Filtra lo ya guardado: cambiarlo no hace ninguna petición.
class FiltroCerca {
  const new({this.metros = Cerca.radio, this.tipos = const {}});

  /// Las paradas de la barra de distancia, en metros.
  static const paradas = [500, 1000, 2000, 3000, 5000, Cerca.radio];

  static const sinTope = 1 << 30;

  final int metros;

  /// Vacío = todos.
  final Set<TipoTransporte> tipos;

  /// Deja ver a todos los que manda el servidor.
  bool get todo => metros >= Cerca.radio && tipos.isEmpty;

  /// Con otra distancia o con el tipo puesto o quitado.
  FiltroCerca con({int? metros, TipoTransporte? alternar}) => FiltroCerca(
    metros: metros ?? this.metros,
    tipos: alternar == null
        ? tipos
        : tipos.contains(alternar)
        ? tipos.difference({alternar})
        : {...tipos, alternar},
  );

  /// Lo mínimo que hay que abrir este filtro para que salga alguno de [todos]: primero más lejos y, si no basta, cualquier
  /// tipo. null si ya sale alguien o no hay a quién enseñar.
  FiltroCerca? ampliado(List<ConductorCerca> todos) {
    bool sirve(FiltroCerca f) =>
        todos.any((c) => f.deja(c.transporte.tipo, c.distancia));
    if (sirve(this)) return null;
    for (final tipos in [this.tipos, const <TipoTransporte>{}]) {
      for (final m in paradas) {
        if (m < metros) continue;
        final f = FiltroCerca(metros: m, tipos: tipos);
        if (sirve(f)) return f;
      }
    }
    return null;
  }

  bool deja(TipoTransporte tipo, double distancia) =>
      distancia <= metros && (tipos.isEmpty || tipos.contains(tipo));
}

/// Un conductor de lo guardado, visto ahora y desde donde está el cliente.
class ConductorCerca {
  const new({
    required this.indice,
    required this.transporte,
    required this.edad,
    this.ficha,
  });

  /// Su sitio en [Cerca.transportes]. Dos sin ficha pueden estar en el mismo punto: solo esto los distingue.
  final int indice;

  /// Con la distancia desde donde está el cliente ahora.
  final TransporteEnMapa transporte;

  /// Cuánto hace de su última posición.
  final Duration edad;

  /// null si no la activó, o si aún no se ha pedido.
  final Ficha? ficha;

  double get distancia => transporte.distancia;
  EdadPosicion get estado => EdadPosicion.de(edad);
}

/// A quién eligió el cliente, para reconocerlo también después de otra consulta.
class ElegidoCerca {
  new de(ConductorCerca c, Cerca cerca)
    : indice = c.indice,
      hora = cerca.hora,
      punto = c.transporte.punto,
      tipo = c.transporte.tipo,
      ficha = c.transporte.ficha,
      datos = c.ficha;

  /// Uno que se encontró fuera del mapa (el buscador).
  new deFicha(Ficha this.datos)
    : indice = null,
      hora = null,
      punto = null,
      tipo = datos.tipo,
      ficha = datos.id;

  final int? indice;
  final DateTime? hora;
  final LatLng? punto;
  final TipoTransporte tipo;

  /// El identificador de su ficha.
  final String? ficha;

  /// La ficha, si ya se conocía al elegirlo.
  final Ficha? datos;
}

/// Los transportes cerca tal como los enseña el inicio, y cuándo se consultaron.
class CercaniaVista {
  const new({
    required this.transportes,
    required this.hora,
    required this.ciudad,
  });

  final List<TransporteEnMapa> transportes;
  final DateTime hora;
  final String ciudad;
}

/// Lo último que se supo de los conductores cerca: sirve con red y sin ella. No pide nada; lo pone al día `CercaControl`.
class Cerca {
  const new({
    required this.transportes,
    required this.hora,
    required this.ciudad,
    required this.desdePunto,
    this.fichas = const {},
  });

  factory desde(Map<String, dynamic> f) => Cerca(
    transportes: [
      for (final t in f['transportes'] as List)
        TransporteEnMapa.desde(t as Map<String, dynamic>),
    ],
    hora: DateTime.fromMillisecondsSinceEpoch(f['hora'] as int),
    ciudad: f['ciudad'] as String,
    desdePunto: LatLng(
      (f['lat'] as num).toDouble(),
      (f['lon'] as num).toDouble(),
    ),
    fichas: {
      for (final g in f['fichas'] as List)
        (g as Map<String, dynamic>)['id'] as String: FichaGuardada.desde(g),
    },
  );

  /// Lo que se pide al servidor: todo hasta aquí, para poder filtrar en el teléfono.
  static const radio = 10000;

  /// Fichas por petición (lo limita el servidor).
  static const maxFichas = 60;

  /// Moverse menos no cambia unas distancias redondeadas a 100 m: valen las del servidor.
  static const _sinMoverse = 50;
  static const _enMetros = Distance();

  final List<TransporteEnMapa> transportes;

  /// Cuándo se consultó.
  final DateTime hora;
  final String ciudad;

  /// Dónde estaba el cliente al consultar.
  final LatLng desdePunto;

  /// Por su identificador.
  final Map<String, FichaGuardada> fichas;

  Map<String, dynamic> aMapa() => {
    'transportes': [for (final t in transportes) t.aMapa()],
    'hora': hora.millisecondsSinceEpoch,
    'ciudad': ciudad,
    'lat': desdePunto.latitude,
    'lon': desdePunto.longitude,
    'fichas': [for (final g in fichas.values) g.aMapa()],
  };

  /// Cuánto hace de la consulta. Un reloj atrasado después no da edades negativas.
  Duration edad(DateTime ahora) {
    final e = ahora.difference(hora);
    return e.isNegative ? Duration.zero : e;
  }

  /// [transportes] con la distancia desde [yo], sin red. Sin GPS, desde donde se consultó.
  List<TransporteEnMapa> _medidos(LatLng? yo) =>
      yo == null || _enMetros(yo, desdePunto) <= _sinMoverse
      ? transportes
      : [
          for (final t in transportes)
            t.a((_enMetros(yo, t.punto) / 100).round() * 100.0),
        ];

  /// A quién se enseña, en el orden del servidor: primero los vistos hace poco y, entre ellos, el más próximo.
  List<ConductorCerca> vistos({
    required DateTime ahora,
    LatLng? yo,
    FiltroCerca filtro = const FiltroCerca(),
  }) {
    final hace = edad(ahora);
    int grupo(ConductorCerca c) =>
        c.edad <= cercaAhora ? 0 : 1 + c.estado.index;
    final lista = [
      for (final (i, t) in _medidos(yo).indexed)
        if (filtro.deja(t.tipo, t.distancia))
          (
            orden: i,
            c: ConductorCerca(
              indice: i,
              transporte: t,
              edad: hace + Duration(minutes: t.haceMin),
              ficha: fichas[t.ficha]?.ficha,
            ),
          ),
    ]..removeWhere((x) => x.c.estado == EdadPosicion.caducada);
    lista.sort((a, b) {
      final g = grupo(a.c) - grupo(b.c);
      if (g != 0) return g;
      final d = a.c.distancia.compareTo(b.c.distancia);
      return d != 0 ? d : a.orden - b.orden;
    });
    return [for (final x in lista) x.c];
  }

  /// Por nombre y con faltas, entre los que tienen ficha en el teléfono; a cualquier distancia. Sin red.
  List<ConductorCerca> buscar(
    String texto, {
    required DateTime ahora,
    LatLng? yo,
  }) => buscarPorNombre(
    texto,
    todos(ahora: ahora, yo: yo).where((c) => c.ficha != null),
    (c) => c.ficha!.nombre,
  );

  /// Lo mismo que [vistos] sin mirar la distancia ni el tipo.
  List<ConductorCerca> todos({required DateTime ahora, LatLng? yo}) => vistos(
    ahora: ahora,
    yo: yo,
    filtro: const FiltroCerca(metros: FiltroCerca.sinTope),
  );

  /// Lo más que se separan la distancia de una oferta y la de la lista por el redondeo: la oferta mide desde la recogida
  /// movida a una cuadrícula de unos 150 m.
  static const _margenOferta = 200;

  /// A cuánto está de [recogida] quien mandó una oferta, medido como en la lista. La oferta no dice quién es: se le reconoce
  /// por su ficha, si está en el teléfono. null si no se sabe seguro, o si [segunOferta] no cuadra: se movió.
  int? distanciaDeOferta({
    required String nombre,
    required TipoTransporte? tipo,
    required String? marca,
    required String? color,
    required LatLng recogida,
    required int segunOferta,
  }) {
    // La ficha lleva un solo apellido; la oferta, el nombre entero.
    final publico = nombrePublico(nombre);
    final suyos = [
      for (final t in _medidos(recogida))
        if (fichas[t.ficha]?.ficha case final f?
            when f.nombre == publico &&
                f.tipo == tipo &&
                f.marca == marca &&
                f.color == color)
          t.distancia,
    ];
    return suyos.length == 1 &&
            (suyos.single - segunOferta).abs() <= _margenOferta
        ? suyos.single.round()
        : null;
  }

  /// Dónde está ahora el [elegido] entre los [transportes]; null si ya no sale.
  int? donde(ElegidoCerca elegido) {
    // La misma consulta: es él, aunque haya otro igual en el mismo sitio.
    if (elegido.hora == hora) return elegido.indice;
    final i = elegido.ficha != null
        ? transportes.indexWhere((t) => t.ficha == elegido.ficha)
        : transportes.indexWhere(
            (t) => t.punto == elegido.punto && t.tipo == elegido.tipo,
          );
    return i < 0 ? null : i;
  }

  /// Las fichas que hay que pedir: las de estos conductores que no están en el teléfono o caducaron.
  List<String> fichasQueFaltan(DateTime ahora) => {
    for (final t in transportes)
      if (t.ficha case final id? when faltaFicha(id, ahora)) id,
  }.take(maxFichas).toList();

  bool faltaFicha(String id, DateTime ahora) =>
      fichas[id]?.caducada(ahora) ?? true;

  /// Una consulta nueva. De las fichas de antes solo quedan las de quien sale en ella: de las demás no se sabe si siguen
  /// activas, y quien la apagó tiene que desaparecer del teléfono en cuanto hay conexión.
  Cerca con({
    required List<TransporteEnMapa> transportes,
    required DateTime hora,
    required LatLng desdePunto,
  }) => Cerca(
    transportes: transportes,
    hora: hora,
    ciudad: ciudad,
    desdePunto: desdePunto,
    fichas: {
      for (final t in transportes)
        if (fichas[t.ficha] case final g?) g.ficha.id: g,
    },
  );

  /// Lo que contestó el servidor sobre las fichas [pedidas]. La que no viene ya no vale: se borra.
  Cerca conFichas(List<String> pedidas, List<Ficha> llegadas, DateTime ahora) {
    final activas = {for (final f in llegadas) f.id};
    bool fuera(String? id) => pedidas.contains(id) && !activas.contains(id);
    return Cerca(
      transportes: [
        for (final t in transportes) fuera(t.ficha) ? t.sinFicha() : t,
      ],
      hora: hora,
      ciudad: ciudad,
      desdePunto: desdePunto,
      fichas: {
        for (final MapEntry(:key, :value) in fichas.entries)
          if (!fuera(key)) key: value,
        for (final f in llegadas) f.id: FichaGuardada(f, ahora),
      },
    );
  }
}

/// «Sin conexión desde las 18:40»; con el día, si no es de hoy. [de24]: el ajuste del teléfono.
String sinConexionTexto(DateTime desde, DateTime ahora, {required bool de24}) {
  final d = desde.toLocal();
  final a = ahora.toLocal();
  final esLaUna = d.hour == 1 || (!de24 && d.hour == 13);
  final hora = '${esLaUna ? 'la' : 'las'} ${horaTexto(d, de24: de24)}';
  final dias = DateTime.utc(
    a.year,
    a.month,
    a.day,
  ).difference(DateTime.utc(d.year, d.month, d.day)).inDays;
  return switch (dias) {
    <= 0 => 'Sin conexión desde $hora',
    1 => 'Sin conexión desde ayer a $hora',
    _ => 'Sin conexión desde el ${d.day}/${d.month} a $hora',
  };
}
