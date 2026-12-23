import 'dart:async';

/// Cuándo se vuelve a preguntar quién hay cerca con el mapa delante (docs/13, «Posiciones que se mueven»): una vez por minuto
/// desde la última consulta, sea de quien sea, y a los 5 min sin tocar la pantalla se para. Tocarla lo reanuda.
///
/// Sin red no pregunta: de eso avisa Android (`avisoRedProvider`), y la consulta que entonces sale bien lo pone en marcha.
class RefrescoMapa {
  new({required this.ahora, required this.consultar, required this.alCambiar});

  static const cada = Duration(minutes: 1);
  static const sinTocar = Duration(minutes: 5);

  final DateTime Function() ahora;

  /// false si ya hay otra consulta en marcha: quien la hizo llama a [programar] al acabar.
  final Future<bool> Function() consultar;

  /// Se paró o se reanudó.
  final void Function() alCambiar;

  Timer? _proximo;
  bool _mirando = false;
  bool _sinRed = false;
  bool _preguntando = false;
  bool _pausado = false;
  DateTime? _ultima;
  late DateTime _toque = ahora();

  /// Nadie toca la pantalla desde hace [sinTocar].
  bool get pausado => _pausado;

  /// Si el mapa está a la vista. Volver a él cuenta como tocar.
  void mirar({required bool si}) {
    if (si == _mirando) return;
    _mirando = si;
    _pausado = false;
    _toque = ahora();
    programar();
  }

  /// Acaba de terminar una consulta, de aquí o de la pantalla.
  void consultado({required bool sinRed}) {
    _ultima = ahora();
    _sinRed = sinRed;
    programar();
  }

  void tocar() {
    _toque = ahora();
    if (!_pausado) return;
    _pausado = false;
    alCambiar();
    programar();
  }

  void programar() {
    _proximo?.cancel();
    _proximo = null;
    final ultima = _ultima;
    if (!_mirando || _pausado || _sinRed || _preguntando || ultima == null) {
      return;
    }
    final consulta = cada - _hace(ultima);
    final pausa = sinTocar - _hace(_toque);
    final falta = consulta < pausa ? consulta : pausa;
    _proximo = Timer(falta.isNegative ? Duration.zero : falta, _toca);
  }

  /// Un cambio de hora del teléfono no puede dejarlo parado.
  Duration _hace(DateTime cuando) => ahora().difference(cuando).abs();

  Future<void> _toca() async {
    if (_hace(_toque) >= sinTocar) {
      _pausado = true;
      alCambiar();
      return;
    }
    if (_hace(_ultima!) < cada) return programar();
    _preguntando = true;
    var hecha = false;
    try {
      hecha = await consultar();
    } finally {
      _preguntando = false;
    }
    if (hecha) programar();
  }

  void cerrar() {
    _mirando = false;
    _proximo?.cancel();
  }
}
