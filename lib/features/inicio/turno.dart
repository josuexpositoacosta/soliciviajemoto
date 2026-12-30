import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/features/funciones/funciones.dart';
import 'package:soliciviajemoto/features/inicio/ritmo_envio.dart';
import 'package:soliciviajemoto/features/ubicacion/correccion.dart';
import 'package:soliciviajemoto/features/ubicacion/ubicacion.dart';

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
    duda: '¿Sigues trabajando?',
    seguir: 'Sigo trabajando',
  ),

  /// Hace rato que puso su punto a mano y el GPS no lo confirma.
  sigues(
    'Estás disponible',
    'Di si sigues en el mismo sitio.',
    pregunta: 'Los clientes te ven donde tú dijiste. Si no contestas, dejarás de estar disponible.',
    duda: '¿Sigues aquí?',
    seguir: 'Sigo aquí',
  ),

  /// El GPS calla hace rato: pronto dejarían de verle.
  sinGps(
    'No nos llega tu ubicación',
    'Pronto los clientes dejarán de verte.',
    pregunta: 'No nos llega tu ubicación. ¿Sigues donde estabas? Si no contestas, dejarás de estar disponible.',
    duda: '¿Sigues aquí?',
    seguir: 'Sigo aquí',
  ),

  /// Lo mismo sin saber dónde estaba: no hay a qué decir que sí.
  sinSitio(
    'No nos llega tu ubicación',
    'Los clientes no te ven. Abre la app y di dónde estás.',
    pregunta: 'No nos llega tu ubicación y los clientes no te ven. Abre la app y di dónde estás.',
    duda: '¿Dónde estás?',
  );

  new(
    this.titulo,
    this.texto, {
    this.pregunta,
    this.duda,
    this.seguir,
    this.dejar = true,
  });

  final String titulo;
  final String texto;

  /// Para un aviso aparte, con sonido.
  final String? pregunta;

  /// Su título.
  final String? duda;

  /// Lo que dice el botón que contesta que sí; sin él, hay que abrir la app.
  final String? seguir;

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

  /// Nadie contestó a la pregunta.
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

  /// Lo que se le está preguntando y desde cuándo.
  AvisoTurno? _pregunta;
  DateTime? _preguntadoEn;

  /// Los plazos de «¿Sigues aquí?», desde control.
  AjustesUbicacion ajustes = Funciones.ubicacionInicial;

  /// En mitad de un viaje no se le pregunta si sigue ahí.
  bool enViaje = false;

  /// Cuándo dijo que está en su punto a mano.
  DateTime? _aManoEn;

  /// Desde cuándo se espera al GPS, con red.
  DateTime? _sinGpsDesde;

  /// Dónde estaba la última vez que se supo: a lo que contesta «Sigo aquí».
  LatLng? sitio;
  bool _hayRed = true;

  /// Sin internet no se envía, y esperando solicitudes con la app escondida el GPS se apaga. Con la app a la vista o en un viaje
  /// sigue: el conductor ve dónde está y avanza por su ruta.
  bool gpsSinRed = false;

  Cadencia get cadencia => _ritmo.cadencia;
  set cadencia(Cadencia valor) => _ritmo.cadencia = valor;

  LatLng? get aMano => _ritmo.aMano;
  DateTime? get aManoEn => aMano == null ? null : _aManoEn;

  /// Aún no hay ninguna posición, ni del GPS ni suya.
  bool get sinPosicion => !_ritmo.sabeDonde;

  /// Una lectura que puede fallar [error] metros. false: no vale más que el punto que puso él, que se queda. Como en
  /// `CorreccionUbicacion`: lo cambia una buena, o una que diga seguro que está lejos.
  bool posicion(LatLng punto, {double error = 0}) {
    if (aMano case final suyo?
        when gpsFlojo(error) &&
            const Distance()(suyo, punto) - error <
                CorreccionUbicacion.alcance) {
      return false;
    }
    _sinGpsDesde = null;
    sitio = punto;
    _ritmo.posicion(punto);
    return true;
  }

  /// Lo puso él en el mapa, [en] ese momento o ahora.
  void ponerAMano(LatLng punto, {DateTime? en}) {
    _sinGpsDesde = null;
    _aManoEn = en ?? _ahora();
    sitio = punto;
    _ritmo.ponerAMano(punto);
  }

  /// El servidor no quiso el punto: no se le insiste y, si el GPS sigue callado, se pregunta dónde está.
  void quitarAMano() {
    _ritmo.quitarAMano();
    sitio = null;
  }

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

  /// «Sigo trabajando» o «Sigo aquí»: se cuenta otra vez desde ahora. Si el GPS calla, está donde estaba porque lo dice él.
  void seguir() {
    if (_pregunta == AvisoTurno.sinGps) {
      if (sitio case final aqui?) ponerAMano(aqui);
    }
    sinPreguntas();
  }

  void sinPreguntas() {
    _desde = _ahora();
    if (aMano != null) _aManoEn = _ahora();
    _sinGpsDesde = null;
    _pregunta = null;
    _preguntadoEn = null;
  }

  /// Qué toca preguntar, o null y cuánto falta para la siguiente.
  (AvisoTurno?, Duration) _toca(DateTime ahora) {
    final horas = largo - ahora.difference(_desde);
    if (horas <= Duration.zero) return (AvisoTurno.preguntando, horas);
    if (enViaje) return (null, horas);
    final (aviso, desde, plazo) = aMano != null
        ? (AvisoTurno.sigues, _aManoEn, Duration(hours: ajustes.horas))
        : (
            sitio == null ? AvisoTurno.sinSitio : AvisoTurno.sinGps,
            _sinGpsDesde,
            Duration(minutes: ajustes.sinGpsMin),
          );
    if (desde == null) return (null, horas);
    final falta = plazo - ahora.difference(desde);
    return falta <= Duration.zero
        ? (aviso, falta)
        : (null, falta < horas ? falta : horas);
  }

  Paso paso() {
    final ahora = _ahora();
    // Si atrasan la hora del teléfono, la cuenta sigue desde ahora.
    if (_desde.isAfter(ahora)) _desde = ahora;
    if (_aManoEn?.isAfter(ahora) ?? false) _aManoEn = ahora;
    if (_sinGpsDesde?.isAfter(ahora) ?? false) _sinGpsDesde = ahora;
    // Sin red el GPS puede estar apagado: no se cuenta como que calla.
    final conRed =
        _hayRed && (_ritmo.reintentarEn() ?? Duration.zero) <= Duration.zero;
    if (!conRed || !sinPosicion) {
      _sinGpsDesde = null;
    } else {
      _sinGpsDesde ??= ahora;
    }
    final (pregunta, falta) = _toca(ahora);
    if (pregunta != _pregunta) {
      _pregunta = pregunta;
      // El plazo empieza cuando se pregunta de verdad, aunque el teléfono se despierte tarde.
      _preguntadoEn = pregunta == null ? null : ahora;
    }
    var limite = falta;
    if (_preguntadoEn case final en?) {
      final plazo = pregunta == AvisoTurno.preguntando
          ? plazoRespuesta
          : Duration(minutes: ajustes.esperaMin);
      limite = plazo - ahora.difference(en);
      if (limite <= Duration.zero) return const Paso.fin();
    }
    Duration antes(Duration? otro) =>
        otro == null || otro > limite ? limite : otro;
    AvisoTurno aviso(AvisoTurno normal) => pregunta ?? normal;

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
