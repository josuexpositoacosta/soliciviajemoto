import 'dart:async';

/// Una consulta que falló por la red se repite sola cuando Android avisa de que vuelve (`avisoRedProvider`). Sin aviso no se
/// insiste: gastaría batería para nada.
///
/// El aviso puede llegar antes de que la red sirva de verdad, así que se prueba hasta [intentos] veces.
class EsperaRed {
  new({required this.vuelve, required this.ahora, required this.intentar});

  /// Con una red que va y viene, lo que se deja entre un intento solo y otro.
  static const entreIntentos = Duration(seconds: 20);
  static const intentos = 3;

  final Stream<void> Function() vuelve;
  final DateTime Function() ahora;

  /// Repite la consulta. Si vuelve a fallar por la red hay que llamar a [falto], y si va bien, a [dejar].
  final void Function() intentar;

  StreamSubscription<void>? _aviso;
  Timer? _proximo;
  DateTime? _ultimo;
  int _quedan = 0;

  /// La última consulta falló por la red.
  void falto() {
    _aviso ??= vuelve().listen((_) {
      _quedan = intentos;
      _programar();
    });
    _programar();
  }

  void _programar() {
    if (_quedan == 0 || _proximo != null) return;
    final ultimo = _ultimo;
    // Solo cuentan los intentos solos: el primero tras el aviso sale ya.
    final hace = ultimo == null
        ? entreIntentos
        : ahora().difference(ultimo).abs();
    _proximo = Timer(
      hace >= entreIntentos ? Duration.zero : entreIntentos - hace,
      () {
        _proximo = null;
        _quedan--;
        _ultimo = ahora();
        intentar();
      },
    );
  }

  /// Ya hay red, o nadie lo está mirando.
  void dejar() {
    unawaited(_aviso?.cancel());
    _aviso = null;
    _proximo?.cancel();
    _proximo = null;
    _quedan = 0;
  }
}
