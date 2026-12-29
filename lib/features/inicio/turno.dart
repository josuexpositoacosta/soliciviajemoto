import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/features/inicio/ritmo_envio.dart';

/// Cómo va el turno del conductor: lo que dicen la notificación fija y el inicio.
enum AvisoTurno {
  disponible(
    'Estás disponible',
    'Los clientes cercanos te ven. Tu ubicación se envía aunque apagues la pantalla.',
  ),

  /// La licencia ya no vale: los demás clientes no le ven, solo el del viaje que va a recoger.
  viaje(
    'Tienes un viaje en curso',
    'Tu cliente te ve venir aunque apagues la pantalla.',
  ),

  /// Va a ayudar a otro conductor sin estar disponible: solo le ve quien le espera.
  ayuda(
    'Vas a ayudar a un conductor',
    'Mientras haya internet te ve venir, aunque apagues la pantalla.',
    dejar: false,
  ),
  sinConexion(
    'Sin conexión',
    'Los clientes pueden dejar de verte. Tu ubicación se enviará cuando vuelva internet.',
  ),
  preguntando(
    'Estás disponible',
    'Llevas 12 horas. Si no contestas, dejarás de estar disponible.',
    pregunta: 'Llevas 12 horas disponible. Si no contestas en 15 minutos, dejarás de estarlo.',
  );

  new(this.titulo, this.texto, {this.pregunta, this.dejar = true});

  final String titulo;
  final String texto;

  /// Para un aviso aparte, con sonido.
  final String? pregunta;

  /// Lleva el botón «Dejar de estar disponible».
  final bool dejar;
}

/// Qué toca hacer ahora mismo.
class Paso {
  const new({
    required this.aviso,
    required this.revisarEn,
    this.gps = false,
    this.ocupado = false,
    this.enviar = false,
  }) : parar = false;

  /// Nadie contestó a «¿Sigues trabajando?».
  const new fin()
    : aviso = AvisoTurno.preguntando,
      revisarEn = Duration.zero,
      gps = false,
      ocupado = false,
      enviar = false,
      parar = true;

  final AvisoTurno aviso;

  /// Cuándo volver a preguntar si antes no pasa nada.
  final Duration revisarEn;

  /// El GPS debe estar encendido.
  final bool gps;

  /// Se espera una lectura nueva o la respuesta de un envío: el teléfono no debe dormirse aún.
  final bool ocupado;
  final bool enviar;
  final bool parar;
}

/// Un rato de «Disponible»: decide cuándo leer el GPS, cuándo enviar y cuándo parar (docs/09-ahorro-de-datos.md).
///
/// Sin Flutter ni plugins: se le cuenta lo que pasa y [paso] dice qué toca. La posición la lleva [RitmoEnvio].
class Turno {
  new({this._ahora = DateTime.now}) {
    _desde = _ahora();
  }

  /// Tras este rato seguido se pregunta «¿Sigues trabajando?».
  static const largo = Duration(hours: 12);

  /// Lo que se espera la respuesta.
  static const plazoRespuesta = Duration(minutes: 15);

  final DateTime Function() _ahora;
  late final RitmoEnvio _ritmo = RitmoEnvio(ahora: _ahora);
  late DateTime _desde;
  DateTime? _preguntadoEn;
  bool _hayRed = true;

  /// Sin internet no se envía, y esperando solicitudes con la app escondida el GPS se apaga. Con la app a la vista o en un viaje
  /// sigue: el conductor ve dónde está y avanza por su ruta.
  bool gpsSinRed = false;

  Cadencia get cadencia => _ritmo.cadencia;
  set cadencia(Cadencia valor) => _ritmo.cadencia = valor;

  void posicion(LatLng punto) => _ritmo.posicion(punto);

  LatLng? empezarEnvio() => _ritmo.empezar();

  void enviado() => _ritmo.enviado();

  /// No llegó: quizá hay datos activados pero no internet. Para el siguiente intento se leerá el GPS otra vez.
  void fallo() => _ritmo
    ..fallo()
    ..olvidar();

  /// Android dice si hay red. Repetir que la hay adelanta el reintento de un envío que falló.
  void red({required bool hay}) {
    if (!hay) {
      _hayRed = false;
      _ritmo
        ..pausar()
        ..olvidar();
    } else if (!_hayRed || _ritmo.reintentarEn() != null) {
      _hayRed = true;
      _ritmo
        ..pausar()
        ..reanudar();
    }
  }

  /// «Sigo trabajando»: otras 12 h.
  void seguir() {
    _desde = _ahora();
    _preguntadoEn = null;
  }

  Paso paso() {
    final ahora = _ahora();
    // Si atrasan la hora del teléfono, la cuenta sigue desde ahora.
    if (_desde.isAfter(ahora)) _desde = ahora;
    final llevado = ahora.difference(_desde);
    // El plazo empieza cuando se pregunta de verdad, aunque el teléfono se despierte tarde.
    if (llevado >= largo) _preguntadoEn ??= ahora;
    final Duration limite;
    if (_preguntadoEn case final en?) {
      limite = plazoRespuesta - ahora.difference(en);
      if (limite <= Duration.zero) return const Paso.fin();
    } else {
      limite = largo - llevado;
    }
    Duration antes(Duration? otro) =>
        otro == null || otro > limite ? limite : otro;
    AvisoTurno aviso(AvisoTurno normal) =>
        _preguntadoEn == null ? normal : AvisoTurno.preguntando;

    if (!_hayRed) {
      // Apagado, la última quedará vieja y al volver la red no se debe enviar.
      if (!gpsSinRed) _ritmo.olvidar();
      return Paso(
        aviso: aviso(AvisoTurno.sinConexion),
        revisarEn: limite,
        gps: gpsSinRed,
      );
    }
    final reintento = _ritmo.reintentarEn();
    if (reintento != null && reintento > Duration.zero) {
      if (!gpsSinRed) _ritmo.olvidar();
      return Paso(
        aviso: aviso(AvisoTurno.sinConexion),
        revisarEn: antes(reintento),
        gps: gpsSinRed,
      );
    }
    final faltan = _ritmo.faltan();
    return Paso(
      // Mientras se reintenta aún no se sabe si ha vuelto internet.
      aviso: aviso(
        reintento == null ? AvisoTurno.disponible : AvisoTurno.sinConexion,
      ),
      revisarEn: antes(faltan),
      gps: true,
      ocupado: _ritmo.ocupado,
      enviar: faltan == Duration.zero,
    );
  }
}
