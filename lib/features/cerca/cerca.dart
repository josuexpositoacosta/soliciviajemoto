import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/features/cerca/buscar_guardados.dart';
import 'package:soliciviajemoto/features/cerca/ficha.dart';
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

  bool deja(TipoTransporte tipo, double distancia) =>
      distancia <= metros && (tipos.isEmpty || tipos.contains(tipo));
}

/// Un conductor de lo guardado, visto ahora y desde donde está el cliente.
class ConductorCerca {
  const new({required this.transporte, required this.edad, this.ficha});

  /// Con la distancia desde donde está el cliente ahora.
  final TransporteEnMapa transporte;

  /// Cuánto hace de su última posición.
  final Duration edad;

  /// null si no la activó, o si aún no se ha pedido.
  final Ficha? ficha;

  double get distancia => transporte.distancia;
  EdadPosicion get estado => EdadPosicion.de(edad);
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
    vistos(
      ahora: ahora,
      yo: yo,
      filtro: const FiltroCerca(metros: FiltroCerca.sinTope),
    ).where((c) => c.ficha != null),
    (c) => c.ficha!.nombre,
  );

  /// Como lo daba el servidor sin radio: a 2, 5 o 10 km según haya tres, y 20 como mucho.
  CercaniaVista comoSiempre({LatLng? yo}) {
    final todos = _medidos(yo);
    int hasta(int m) => todos.where((t) => t.distancia <= m).length;
    final m = hasta(2000) >= 3
        ? 2000
        : hasta(5000) >= 3
        ? 5000
        : radio;
    return CercaniaVista(
      transportes: todos.where((t) => t.distancia <= m).take(20).toList(),
      hora: hora,
      ciudad: ciudad,
    );
  }

  /// Las fichas que hay que pedir: las de estos conductores que no están en el teléfono o caducaron.
  List<String> fichasQueFaltan(DateTime ahora) => {
    for (final t in transportes)
      if (t.ficha case final id? when fichas[id]?.caducada(ahora) ?? true) id,
  }.take(maxFichas).toList();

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
