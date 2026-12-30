import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/features/lugares/buscador_indice.dart';
import 'package:soliciviajemoto/features/ubicacion/geocodificador_cuba.dart';

/// Una lectura del GPS: dónde y con qué precisión (en metros).
class LecturaGps {
  const new(this.punto, this.precision, {this.hace = Duration.zero});

  final LatLng punto;
  final double precision;

  /// Cuánto hacía de ella cuando se leyó: bajo techo se usa la última que conocía el teléfono.
  final Duration hace;

  /// Lo que puede fallar pasados [despues]: metro y medio más por segundo, lo que se aleja quien anda.
  double error([Duration despues = Duration.zero]) =>
      precision + 1.5 * (hace + despues).inSeconds;

  /// Si vale más que [otra], leída hace [edad]. Una mala no sustituye a una buena y reciente.
  bool mejorQue(LecturaGps otra, Duration edad) =>
      !gpsFlojo(error()) || error() <= otra.error(edad);
}

/// Desde aquí hay que avisar de que el GPS puede fallar.
bool gpsFlojo(double precision) => precision > 50;

String textoGpsFlojo(double precision) =>
    'Tu ubicación puede fallar unos ${precision.round()} m';

/// El aviso entero, igual en el inicio que al pedir.
String avisoGpsFlojo(double precision) =>
    '${textoGpsFlojo(precision)}: explica bien cómo te encuentra.';

/// Por qué no hay GPS. [mensaje] se enseña tal cual; [ajustes] dice qué ajustes abrir para arreglarlo.
class GpsNoDisponible implements Exception {
  const new(
    this.mensaje, {
    required this.ajustes,
    bool sinPermiso = false,
    this.sinLectura = false,
  }) : sinPermiso = sinPermiso || ajustes == AjustesGps.app;

  final String mensaje;
  final AjustesGps ajustes;

  /// Lo que falta es el permiso: con [AjustesGps.ninguno] se puede pedir desde la app, si el usuario lo toca.
  final bool sinPermiso;

  /// Hay permiso y está encendida, pero no llega ninguna posición: `BusquedaGps` sigue escuchando.
  final bool sinLectura;

  /// Se arregla fuera de la app: al volver hay que mirar otra vez, sin pedir nada.
  bool get seArreglaFuera => sinPermiso || ajustes != AjustesGps.ninguno;

  /// La ubicación del teléfono está apagada.
  bool get apagada => ajustes == AjustesGps.ubicacion;

  /// Lo que dice el botón que lo arregla.
  String get textoArreglo => switch (ajustes) {
    AjustesGps.ubicacion => 'Encender la ubicación',
    AjustesGps.app => 'Dar permiso en los ajustes',
    AjustesGps.ninguno => sinPermiso ? 'Dar permiso' : 'Reintentar',
  };

  @override
  String toString() => mensaje;
}

/// Hay GPS, pero en el tiempo de una lectura no llegó ninguna posición.
const sinPosicion = GpsNoDisponible(
  'El GPS no encuentra tu posición. Sal a un sitio abierto y reintenta.',
  ajustes: AjustesGps.ninguno,
  sinLectura: true,
);

const gpsApagado = GpsNoDisponible(
  'La ubicación del teléfono está apagada.',
  ajustes: AjustesGps.ubicacion,
);

/// Lo que se sabe del GPS mientras busca.
enum SenalGps {
  apagada,
  encendida,

  /// No le llega ninguno.
  sinSatelites,

  /// Le llega alguno; para una posición hacen falta cuatro.
  conSatelites,
}

enum AjustesGps {
  /// El permiso se puede volver a pedir desde la app.
  ninguno,

  /// La ubicación del teléfono está apagada.
  ubicacion,

  /// El permiso se negó para siempre: solo desde los ajustes de la app.
  app,
}

/// El GPS del teléfono. En las pruebas se sustituye por uno falso.
abstract class Gps {
  /// Si ya hay permiso. No enseña ningún cuadro.
  Future<bool> conPermiso();

  /// Lee la posición. Lanza [GpsNoDisponible].
  ///
  /// Con [pedir], si falta el permiso lo pide: **solo por un toque del usuario**. La ventana de Android quita y devuelve el
  /// foco a la app aunque se cierre sola, y pedirlo al volver a primer plano no acabaría nunca.
  Future<LecturaGps> leer({bool pedir = false});

  /// Una posición cada [cada], también parado: con la pantalla apagada, cada lectura despierta a la app y así puede
  /// decir «sigo aquí». Leer el GPS no gasta datos: cuándo se envía lo decide `Turno`. No pide permiso nunca.
  Stream<LecturaGps> seguir({required Duration cada});

  /// Una posición al alejarse [metros], como mucho cada [cada]: para ver moverse a quien mira el mapa. No pide permiso nunca
  /// (solo se usa cuando ya se leyó una vez) ni choca con [seguir], que es del servicio del conductor.
  Stream<LecturaGps> moverse({required Duration cada, required int metros});

  /// Escucha sin parar hasta que se cancele: para un arranque en frío, que no cabe en [leer]. No pide permiso.
  Stream<LecturaGps> buscar();

  /// Lo que va pasando con el GPS del teléfono: solo mientras se busca. No lo enciende.
  Stream<SenalGps> senal();

  /// Si la ubicación del teléfono está encendida. No enseña nada.
  Future<bool> estaEncendida();

  /// Al encenderse la ubicación del teléfono, y puede que más de una vez. Es un aviso de Android: escucharlo no enciende el
  /// GPS.
  Stream<void> encendida();

  /// Al apagarse la ubicación del teléfono, y puede que más de una vez. Como [encendida], no enciende nada.
  Stream<void> apagada();

  Future<void> abrirAjustes(AjustesGps cuales);

  /// Si vale ofrecer la «Precisión de ubicación» de Google: hay servicios de Google e internet, y está apagada. No enseña nada.
  Future<bool> puedeAfinar();

  /// Abre el cuadro de Google para activarla, **solo por un toque**. false: dijo que no; null: no se pudo enseñar.
  Future<bool?> afinar();
}

/// Los permisos los lleva geolocator, pero la posición se lee con `CanalGps.kt` de los servicios de Google: geolocator
/// comprueba antes los ajustes del teléfono y, con el Wi-Fi apagado, Google tapa la app con un cuadro para activarlo.
/// La primera posición la da quien antes llegue, Google o el GPS solo ([_Fuentes]): tiene que funcionar sin internet, sin Wi-Fi
/// y sin Google.
class GeolocatorGps implements Gps {
  const new({this.plazo = const Duration(seconds: 20)});

  /// Lo que se espera una lectura nueva.
  final Duration plazo;

  @visibleForTesting
  static void olvidarFuentes() => _Fuentes.cerrarAbiertas();

  static const _canal = MethodChannel('soliciviajemoto/gps');
  static const _lecturas = EventChannel('soliciviajemoto/gps/lecturas');

  /// Aparte del anterior: en un canal, quien escucha el último calla al otro.
  static const _movimiento = EventChannel('soliciviajemoto/gps/movimiento');

  static const _senal = EventChannel('soliciviajemoto/gps/senal');

  /// Uno para toda la app: el inicio sigue escuchando debajo de «Mi ubicación».
  static final Stream<Object?> _ajuste = const EventChannel(
    'soliciviajemoto/gps/encendida',
  ).receiveBroadcastStream();

  /// Una posición guardada más vieja ya no dice dónde está (el mismo límite que en docs/09).
  static const _reciente = Duration(minutes: 30);

  @override
  Future<bool> conPermiso() async {
    try {
      return switch (await Geolocator.checkPermission()) {
        LocationPermission.always || LocationPermission.whileInUse => true,
        _ => false,
      };
    } on Exception {
      return false;
    }
  }

  /// La petición en marcha: nunca hay dos. Android cancela la segunda y geolocator deja sin contestar a quien la hizo.
  static Future<LocationPermission>? _peticion;

  /// Por si Android no contesta: con la petición cancelada, geolocator no avisa.
  static const _plazoPermiso = Duration(minutes: 1);

  /// Nadie contesta tan rápido: Android ya no enseña la ventana y se niega solo.
  static const _sinVentana = Duration(milliseconds: 400);

  static Future<LocationPermission> _pedirPermiso() =>
      _peticion ??= _preguntar().whenComplete(() => _peticion = null);

  static Future<LocationPermission> _preguntar() async {
    final reloj = Stopwatch()..start();
    try {
      final permiso = await Geolocator.requestPermission().timeout(
        _plazoPermiso,
      );
      // [Geolocator.checkPermission] no distingue «negado» de «negado para siempre»: solo se sabe al pedirlo. Quien tocó
      // «Dar permiso» y no vio nada, a los ajustes.
      if (permiso == LocationPermission.deniedForever &&
          reloj.elapsed < _sinVentana) {
        await Geolocator.openAppSettings();
      }
      return permiso;
    } on Exception {
      return await Geolocator.checkPermission();
    }
  }

  /// Con [pedir] en false no enseña ningún cuadro: sin permiso, falla.
  Future<void> _permiso({required bool pedir}) async {
    if (!await estaEncendida()) throw gpsApagado;
    await _soloPermiso(pedir: pedir);
  }

  /// Lo dice Android, igual que [encendida]. Geolocator se lo pregunta a Google, que recién encendida puede decir aún que no.
  @override
  Future<bool> estaEncendida() async {
    try {
      final si = await _canal
          .invokeMethod<bool>('encendida')
          .timeout(const Duration(seconds: 2));
      if (si != null) return si;
    } on Exception {
      // Queda geolocator.
    }
    return await Geolocator.isLocationServiceEnabled();
  }

  Future<void> _soloPermiso({required bool pedir}) async {
    var permiso = await Geolocator.checkPermission();
    if (pedir && permiso == LocationPermission.denied) {
      permiso = await _pedirPermiso();
    }
    if (permiso == LocationPermission.deniedForever) {
      throw const GpsNoDisponible(
        'Diste «No permitir» a la ubicación. Actívala en los ajustes de la app.',
        ajustes: AjustesGps.app,
      );
    }
    if (permiso == LocationPermission.denied) {
      throw const GpsNoDisponible(
        'Falta el permiso de ubicación.',
        ajustes: AjustesGps.ninguno,
        sinPermiso: true,
      );
    }
  }

  static LecturaGps _lectura(Position p) =>
      LecturaGps(LatLng(p.latitude, p.longitude), p.accuracy);

  static LecturaGps _deCanal(Object? datos) {
    final d = datos! as Map<Object?, Object?>;
    return LecturaGps(
      LatLng(d['lat']! as double, d['lon']! as double),
      d['precision']! as double,
    );
  }

  static Future<bool> _conGoogle() => _si('conGoogle');

  /// Una pregunta de sí o no a `CanalGps.kt`; sin respuesta, no.
  static Future<bool> _si(String pregunta) async {
    try {
      return await _canal
              .invokeMethod<bool>(pregunta)
              .timeout(const Duration(seconds: 2)) ??
          false;
    } on Exception {
      return false;
    }
  }

  @override
  Future<bool> puedeAfinar() async =>
      await _conGoogle() &&
      await _si('conInternet') &&
      await _si('puedeAfinar');

  @override
  Future<bool?> afinar() async {
    try {
      return await _canal.invokeMethod<bool>('afinar');
    } on Exception {
      return null;
    }
  }

  /// La más nueva de las que ya tenía el teléfono, si es reciente: la de Google y la del GPS pueden no ser la misma.
  static Future<LecturaGps?> _ultimaConocida() async {
    Position? mejor;
    for (final gpsDeAndroid in [false, true]) {
      try {
        final p = await Geolocator.getLastKnownPosition(
          forceAndroidLocationManager: gpsDeAndroid,
        ).timeout(const Duration(seconds: 2));
        if (p != null &&
            (mejor == null || p.timestamp.isAfter(mejor.timestamp))) {
          mejor = p;
        }
      } on Exception {
        // Queda la otra.
      }
    }
    if (mejor == null) return null;
    final hace = DateTime.now().difference(mejor.timestamp);
    if (hace > _reciente) return null;
    return LecturaGps(
      LatLng(mejor.latitude, mejor.longitude),
      mejor.accuracy,
      hace: hace.isNegative ? Duration.zero : hace,
    );
  }

  @override
  Future<LecturaGps> leer({bool pedir = false}) async {
    await _permiso(pedir: pedir);
    final fuentes = _Fuentes.abrir();
    final ahora = await fuentes.primera(plazo);
    if (ahora != null) return ahora;
    // Bajo techo el GPS puede no llegar: sirve la última posición conocida.
    final ultima = await _ultimaConocida();
    if (ultima == null) throw sinPosicion;
    fuentes.cerrar();
    return ultima;
  }

  @override
  Stream<LecturaGps> seguir({required Duration cada}) async* {
    await _permiso(pedir: false);
    // El GPS descansa entre lecturas.
    if (await _conGoogle()) {
      yield* _lecturas
          .receiveBroadcastStream(cada.inMilliseconds)
          .map(_deCanal);
    } else {
      // Sin la notificación de geolocator: el servicio es el de la app.
      yield* Geolocator.getPositionStream(
        locationSettings: AndroidSettings(
          forceLocationManager: true,
          intervalDuration: cada,
        ),
      ).map(_lectura);
    }
  }

  @override
  Stream<LecturaGps> moverse({
    required Duration cada,
    required int metros,
  }) async* {
    await _permiso(pedir: false);
    if (await _conGoogle()) {
      yield* _movimiento
          .receiveBroadcastStream([cada.inMilliseconds, metros])
          .map(_deCanal);
    } else {
      yield* Geolocator.getPositionStream(
        locationSettings: AndroidSettings(
          forceLocationManager: true,
          intervalDuration: cada,
          distanceFilter: metros,
        ),
      ).map(_lectura);
    }
  }

  @override
  Stream<LecturaGps> buscar() async* {
    // Con la ubicación apagada también se escucha: Android da la posición en cuanto se enciende.
    await _soloPermiso(pedir: false);
    final fuentes = _Fuentes.abrir();
    try {
      yield* fuentes.insistir();
    } finally {
      fuentes.cerrar();
    }
  }

  @override
  Stream<SenalGps> senal() => _senal.receiveBroadcastStream().map(
    (d) => SenalGps.values.byName(d! as String),
  );

  @override
  Stream<void> encendida() => _ajuste.where((si) => si == true);

  @override
  Stream<void> apagada() => _ajuste.where((si) => si == false);

  @override
  Future<void> abrirAjustes(AjustesGps cuales) async {
    switch (cuales) {
      case AjustesGps.ubicacion:
        await Geolocator.openLocationSettings();
      case AjustesGps.app:
        await Geolocator.openAppSettings();
      case AjustesGps.ninguno:
        break;
    }
  }
}

/// De dónde sale la primera posición: Google y, a la vez, el GPS directo de Android, que no necesita internet, antenas ni los
/// servicios de Google. Vale la primera que llegue y se apagan las dos.
///
/// Son las mismas para la lectura normal y para seguir buscando después: apagar el GPS a mitad pierde lo que ya bajó de los
/// satélites.
class _Fuentes {
  new _() {
    _oir(_satelites);
    unawaited(_preguntarAGoogle());
  }

  /// Las que hay, o las abre.
  factory abrir() => _abiertas ??= _Fuentes._();

  static _Fuentes? _abiertas;

  /// Las que quedaron abiertas en otra prueba.
  static void cerrarAbiertas() => _abiertas?.cerrar();

  static const _satelites = EventChannel('soliciviajemoto/gps/satelites');
  static const _google = EventChannel('soliciviajemoto/gps/busca');

  /// Cada cuánto, en ms: es para la primera, cuanto antes.
  static const _cada = 1000;

  /// Lo que siguen encendidas tras una lectura sin suerte, por si [insistir] viene detrás.
  static const _margen = Duration(seconds: 5);

  final _salida = StreamController<LecturaGps>.broadcast();
  final _escuchas = <StreamSubscription<Object?>>[];
  Timer? _cierre;
  bool _cerrada = false;
  bool _insistiendo = false;

  void _oir(EventChannel canal) => _escuchas.add(
    canal
        .receiveBroadcastStream(_cada)
        .listen(
          (d) => _llega(GeolocatorGps._deCanal(d)),
          onError: (Object e) {
            // Sin GPS o sin Google queda la otra; con la ubicación apagada, ninguna.
            if (!_cerrada && e is PlatformException && e.code == 'apagada') {
              _salida.addError(e);
            }
          },
        ),
  );

  /// Una lectura de Google espera un poco a que afine; las seguidas dan la primera que haya.
  Future<void> _preguntarAGoogle() async {
    if (!await GeolocatorGps._conGoogle() || _cerrada) return;
    try {
      final d = await GeolocatorGps._canal.invokeMethod<Object>('leer', {
        'ms': 25000,
      });
      if (d != null) _llega(GeolocatorGps._deCanal(d));
    } on Exception {
      // Queda el GPS directo.
    }
  }

  void _llega(LecturaGps l) {
    if (!_cerrada) _salida.add(l);
  }

  /// La primera que llegue en [plazo], o null. Si llega, se apaga todo.
  Future<LecturaGps?> primera(Duration plazo) async {
    _cierre?.cancel();
    final llega = Completer<LecturaGps?>();
    void acaba(LecturaGps? l) {
      if (!llega.isCompleted) llega.complete(l);
    }

    final oye = _salida.stream.listen(
      acaba,
      onError: (Object _) => acaba(null),
      onDone: () => acaba(null),
    );
    final reloj = Timer(plazo, () => acaba(null));
    final l = await llega.future;
    reloj.cancel();
    await oye.cancel();
    if (l != null) {
      cerrar();
    } else {
      _cierre = Timer(_margen, () {
        if (!_salida.hasListener) cerrar();
      });
    }
    return l;
  }

  /// Todas las que lleguen, hasta [cerrar]. Que apaguen la ubicación no la acaba: Android guarda la petición y sigue al
  /// encenderla.
  Stream<LecturaGps> insistir() {
    _cierre?.cancel();
    if (!_insistiendo) {
      _insistiendo = true;
      unawaited(
        GeolocatorGps._conGoogle().then((si) {
          if (si && !_cerrada) _oir(_google);
        }),
      );
    }
    return _salida.stream.handleError((Object _) {});
  }

  void cerrar() {
    if (_cerrada) return;
    _cerrada = true;
    _cierre?.cancel();
    if (_abiertas == this) _abiertas = null;
    for (final e in _escuchas) {
      unawaited(e.cancel());
    }
    // La de Google pudo quedar a medias.
    unawaited(
      GeolocatorGps._canal
          .invokeMethod<void>('dejarDeLeer')
          .catchError((Object _) {}),
    );
    unawaited(_salida.close());
  }
}

/// Ciudad y dirección legible de un punto.
class Lugar {
  const new({required this.ciudad, required this.direccion});

  final String ciudad;
  final String direccion;
}

/// De coordenadas a ciudad y calle. En las pruebas se sustituye por uno falso.
abstract class Geocodificador {
  /// null si en ese punto no hay ciudad (en el mar…). Lanza una excepción sin red o si el servicio no contesta.
  Future<Lugar?> inverso(LatLng punto);

  /// La ciudad según el teléfono, sin gastar datos; null si no la sabe seguro.
  Future<String?> ciudadSinRed(LatLng punto);
}

/// El servicio de direcciones contestó con un error: no es la conexión del teléfono.
class ServicioNoResponde implements Exception {
  const new(this.detalle);

  final String detalle;

  @override
  String toString() => detalle;
}

/// Nominatim de OpenStreetMap: gratis, sin clave; pide identificarse y como mucho 1 petición por segundo
/// (la pantalla espera a que el mapa se quede quieto antes de preguntar).
class NominatimGeocodificador implements Geocodificador {
  new(this._cliente);

  final http.Client _cliente;
  DateTime _ultima = DateTime.fromMillisecondsSinceEpoch(0);

  @override
  Future<String?> ciudadSinRed(LatLng punto) async => null;

  @override
  Future<Lugar?> inverso(LatLng punto) async {
    final espera =
        const Duration(milliseconds: 1100) - DateTime.now().difference(_ultima);
    if (!espera.isNegative) await Future<void>.delayed(espera);
    _ultima = DateTime.now();
    final uri = Uri.https('nominatim.openstreetmap.org', '/reverse', {
      'format': 'jsonv2',
      'lat': punto.latitude.toStringAsFixed(6),
      'lon': punto.longitude.toStringAsFixed(6),
      'zoom': '18',
      'addressdetails': '1',
      'accept-language': 'es',
    });
    final r = await _cliente
        .get(uri, headers: {'User-Agent': 'SoliciViajeMoto/0.1 (app Android)'})
        .timeout(const Duration(seconds: 10));
    if (r.statusCode != 200) {
      throw ServicioNoResponde('Nominatim respondió ${r.statusCode}');
    }
    final datos = jsonDecode(utf8.decode(r.bodyBytes));
    if (datos is! Map<String, dynamic>) return null;
    return lugarDeNominatim(datos);
  }
}

/// Saca ciudad y dirección de una respuesta de Nominatim (aparte para poder probarlo sin red).
Lugar? lugarDeNominatim(Map<String, dynamic> datos) {
  final d = datos['address'];
  if (d is! Map) return null;
  String? campo(String k) {
    final v = d[k];
    return v is String && v.trim().isNotEmpty ? v.trim() : null;
  }

  final ciudad =
      campo('city') ??
      campo('town') ??
      campo('village') ??
      campo('municipality') ??
      campo('county');
  if (ciudad == null) return null;
  final calle = [campo('road'), campo('house_number')].nonNulls.join(' ');
  final barrio = campo('neighbourhood') ?? campo('suburb') ?? campo('quarter');
  final direccion = [if (calle.isNotEmpty) calle, ?barrio].join(', ');
  return Lugar(
    ciudad: ciudad,
    direccion: direccion.isEmpty ? ciudad : direccion,
  );
}

final gpsProvider = Provider<Gps>((ref) => const GeolocatorGps());

final geocodificadorProvider = Provider<Geocodificador>((ref) {
  final cliente = http.Client();
  ref.onDispose(cliente.close);
  return GeocodificadorCuba(
    NominatimGeocodificador(cliente),
    ref.watch(buscadorIndiceProvider).situacion,
  );
});
