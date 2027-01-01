import 'package:soliciviajemoto/core/reloj.dart';

/// Lo que hace falta al abrir la app.
enum ParteApertura {
  perfil,
  registro,
  licencia,

  /// Si hay una versión más nueva (docs/15).
  version,

  /// Del cliente: su pedido en curso.
  solicitud,

  /// Del cliente: los demás viajes acordados. Solo viene si hay más de uno.
  acordados,

  /// Del conductor.
  viajes,
  dia,
  solicitudes,

  /// Lo que el conductor NO puede hacer (docs/15). Solo viene si hay algo.
  permisos,

  /// Del conductor: comprobar su número (docs/15). Solo viene si hay algo que hacer.
  numero,
}

/// Junta en una sola llamada (`abrir_app`) lo que al abrir la app pedían cuatro (y siete, un conductor disponible): cada una gasta unos 3 KB solo en
/// cabeceras. Quien necesita su parte llama a [tomar]; la primera hace la llamada y las demás esperan la misma.
///
/// Cada parte se da una vez. Si no la hay (ya se dio, es vieja o el servidor no tiene la función), [tomar] devuelve null y
/// cada uno la pide por su cuenta, como siempre. Un fallo de red sale tal cual y la próxima vez se vuelve a intentar.
class Apertura {
  new({required this._pedir, this._ahora = DateTime.now});

  /// null si el servidor no puede contestar todo junto.
  final Future<Map<String, dynamic>?> Function() _pedir;
  final DateTime Function() _ahora;

  /// Pasado esto, lo que nadie recogió ya no cuenta como actual.
  static const vale = Duration(minutes: 1);

  String? _usuario;
  Future<({Map<String, dynamic>? datos, DateTime hora})>? _llamada;
  final _dadas = <ParteApertura>{};

  /// La parte de [usuario]. `datos` es null si no viene: no hay (p. ej. ningún pedido en curso) o el servidor no la manda.
  /// `hora`: cuándo se pidió.
  Future<({Object? datos, DateTime hora})?> tomar(
    ParteApertura parte,
    String usuario,
  ) async {
    if (usuario != _usuario) {
      _usuario = usuario;
      _llamada = null;
      _dadas.clear();
    }
    if (_dadas.contains(parte)) return null;
    final llamada = _llamada ??= _llamar();
    final ({Map<String, dynamic>? datos, DateTime hora}) r;
    try {
      r = await llamada;
    } on Object {
      if (identical(_llamada, llamada)) _llamada = null;
      rethrow;
    }
    // Pudo entrar otra cuenta, o guardarse algo más nuevo, mientras llegaba.
    if (!identical(_llamada, llamada) || !_dadas.add(parte)) return null;
    final datos = r.datos;
    if (datos == null || _ahora().difference(r.hora).abs() > vale) return null;
    // La propia respuesta pudo poner el reloj en hora.
    return (datos: datos[parte.name], hora: deVerdad(r.hora));
  }

  Future<({Map<String, dynamic>? datos, DateTime hora})> _llamar() async {
    // Contada desde que se pide: es cuando el servidor lo leyó, o antes.
    final hora = _ahora();
    return (datos: await _pedir(), hora: hora);
  }

  /// Se acaba de cambiar en el servidor: lo que venga en la llamada ya es viejo.
  void olvidar(ParteApertura parte) => _dadas.add(parte);
}
