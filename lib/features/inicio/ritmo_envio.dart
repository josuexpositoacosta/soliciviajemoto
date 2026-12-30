import 'package:latlong2/latlong.dart';

/// Cada cuánto se manda la posición (docs/09-ahorro-de-datos.md).
class Cadencia {
  const new({
    required this.metros,
    required this.espera,
    this.latido = const Duration(minutes: 10),
  });

  /// Conductor disponible, esperando solicitudes.
  static const disponible = Cadencia(metros: 300, espera: Duration(minutes: 1));

  /// Con un viaje aceptado, yendo a recoger al cliente.
  static const recogida = Cadencia(metros: 150, espera: Duration(seconds: 30));

  /// Cuánto antes y después de la hora de recogida se considera que va a recoger. La app no sabe cuándo monta el cliente:
  /// así el ritmo rápido se acaba solo aunque nadie toque «Terminar».
  static const margenRecogida = Duration(minutes: 45);

  /// La que toca según las horas de recogida de los viajes aceptados.
  static Cadencia segun(Iterable<DateTime> recogidas, DateTime ahora) =>
      recogidas.any((r) => ahora.difference(r).abs() < margenRecogida)
      ? recogida
      : disponible;

  /// Lo que hay que alejarse del último envío para mandar otro.
  final double metros;

  /// Tiempo mínimo entre dos envíos.
  final Duration espera;

  /// Parado, cada cuánto se dice «sigo aquí».
  final Duration latido;
}

/// Decide si toca enviar la posición. Solo guarda la última lectura: nunca hay una cola.
///
/// No depende de widgets ni de Riverpod para poder usarla también desde un servicio en segundo plano.
/// Uso: [posicion] con cada lectura; cuando [faltan] sea cero, [empezar], enviar y luego [enviado] o [fallo].
class RitmoEnvio {
  new({this.cadencia = Cadencia.disponible, this._ahora = DateTime.now});

  /// Esperas tras cada fallo seguido; la última se repite.
  static const reintentos = [
    Duration(minutes: 1),
    Duration(minutes: 2),
    Duration(minutes: 5),
    Duration(minutes: 10),
  ];

  static const _distancia = Distance(calculator: Haversine());

  /// Se puede cambiar en marcha (al aceptar un viaje) sin perder la cuenta del último envío.
  Cadencia cadencia;
  final DateTime Function() _ahora;

  LatLng? _ultima;

  /// El que puso él en el mapa, hasta que el GPS dé uno bueno.
  LatLng? _aMano;
  LatLng? _enviando;
  LatLng? _enviada;
  DateTime? _enviadaEn;
  DateTime? _reintentarEn;
  int _fallos = 0;
  bool _pausado = false;
  bool _alVolver = false;

  /// Una lectura nueva del GPS: sustituye a la anterior.
  // Es un suceso, no una propiedad.
  // ignore: use_setters_to_change_properties
  void posicion(LatLng punto) {
    _ultima = punto;
    _aMano = null;
  }

  LatLng? get aMano => _aMano;

  /// Lo dijo él: no envejece como una lectura, y vale hasta la próxima del GPS.
  void ponerAMano(LatLng punto) => _ultima = _aMano = punto;

  /// El servidor no lo quiso.
  void quitarAMano() => _ultima = _aMano = null;

  /// Hay algo que enviar o que ya se envió desde que se encendió el GPS.
  bool get sabeDonde => _ultima != null;

  /// Cuánto falta para enviar: cero si toca ya, null si no hay nada que enviar (sin posición, enviando o en pausa).
  Duration? faltan() {
    final ultima = _ultima;
    if (ultima == null || _enviando != null || _pausado) return null;
    final ahora = _ahora();
    var toca = ahora;
    if ((_enviada, _enviadaEn) case (final enviada?, final en?)) {
      final lejos = _distancia(enviada, ultima) >= cadencia.metros;
      toca = en.add(lejos || _alVolver ? cadencia.espera : cadencia.latido);
    }
    if (_reintentarEn case final r? when r.isAfter(toca)) toca = r;
    final resto = toca.difference(ahora);
    // Más que un latido solo puede ser que hayan atrasado la hora del teléfono: se envía ya.
    return resto.isNegative || resto > cadencia.latido ? Duration.zero : resto;
  }

  /// Empieza un envío y da la posición más reciente.
  LatLng? empezar() => _enviando = _ultima;

  /// El envío llegó.
  void enviado() {
    _enviada = _enviando;
    _enviadaEn = _ahora();
    _enviando = null;
    _reintentarEn = null;
    _fallos = 0;
    _alVolver = false;
  }

  /// El envío no llegó: se reintentará más tarde con la posición que haya entonces.
  void fallo() {
    _enviando = null;
    _reintentarEn = _ahora().add(
      reintentos[_fallos.clamp(0, reintentos.length - 1)],
    );
    _fallos++;
  }

  /// Cuánto falta para reintentar un envío que falló: cero si toca ya, null si el último no falló.
  Duration? reintentarEn() {
    final en = _reintentarEn;
    if (en == null) return null;
    final resto = en.difference(_ahora());
    // Más que la mayor espera solo puede ser que hayan atrasado la hora.
    return resto.isNegative || resto > reintentos.last ? Duration.zero : resto;
  }

  /// Se espera una lectura del GPS o la respuesta de un envío.
  bool get ocupado => _ultima == null || _enviando != null;

  /// El GPS se apaga: la última lectura quedará vieja y no se debe enviar. El punto a mano sí.
  void olvidar() => _ultima = _aMano;

  /// Sin internet: no se intenta nada hasta [reanudar].
  void pausar() => _pausado = true;

  /// Vuelve internet: un envío con la última posición, sin esperar al reintento.
  void reanudar() {
    if (!_pausado) return;
    _pausado = false;
    _alVolver = true;
    _reintentarEn = null;
    _fallos = 0;
  }
}
