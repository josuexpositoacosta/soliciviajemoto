import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/features/inicio/turno.dart';

/// Lo que Android cuenta mientras el conductor está disponible.
enum SucesoTurno {
  /// Hay una red nueva, o la que había ya llega a internet.
  hayRed,
  sinRed,

  /// Es la hora pedida con [ServicioTurno.despertarEn].
  desperto,

  /// «Dejar de estar disponible» en la notificación.
  dejar,

  /// «Sigo trabajando» o «Sigo aquí» en la notificación.
  seguir,

  /// Tocó la notificación de [ServicioTurno.ayuda]: la app se está abriendo.
  ayuda,

  /// El servicio no pudo empezar o Android lo paró.
  cerrado,
}

const tituloDejado = 'Ya no estás disponible';
const textoDejado =
    'No contestaste si seguías ahí y los clientes dejaron de verte.';

/// Con la app escondida, uno de sus viajes ya no sigue: el servidor no dice si lo canceló el cliente o lo terminó.
const tituloCerrado = 'Un viaje tuyo ya no sigue';
const textoCerrado =
    'El cliente lo canceló o lo dio por terminado. Toca para verlo.';

/// La notificación de la ayuda entre conductores. Se lee con la pantalla bloqueada: ni teléfono, ni nota, ni sitio.
typedef AvisoAyuda = ({String clave, String titulo, String texto});

/// Lo que mantiene viva la app con la pantalla apagada: un servicio de Android con su notificación fija.
/// No decide nada. En las pruebas se sustituye por uno falso.
abstract class ServicioTurno {
  Stream<SucesoTurno> get sucesos;

  /// Solo con la app a la vista: Android no deja empezar uno de ubicación desde segundo plano. false = no pudo.
  Future<bool> empezar(AvisoTurno aviso);

  /// Cambia lo que dice la notificación.
  Future<void> avisar(AvisoTurno aviso);

  /// Una notificación aparte, que sustituye a la anterior; null la quita. Con [suena] false solo cambia lo que dice.
  /// Solo con el servicio en marcha.
  Future<void> ayuda(AvisoAyuda? aviso, {bool suena = true});

  /// Una notificación que se queda al parar: dejó de estar disponible porque no contestó. Se quita al volver a empezar.
  Future<void> despedir();

  /// Una notificación: uno de sus viajes ya no sigue. Si ya salió la de Firebase, no se repite.
  Future<void> viajeCerrado();

  /// Una sola alarma: la nueva sustituye a la anterior. Con el teléfono dormido los relojes de Dart no corren.
  Future<void> despertarEn(Duration espera);

  /// Que el teléfono no se duerma a mitad de una lectura o un envío. Caduca solo al minuto.
  Future<void> despierto({required bool si});

  Future<void> parar();

  /// Si la app puede enseñar notificaciones.
  Future<bool> notificaciones();

  /// Pide el permiso (Android 13 o más); devuelve cómo quedó.
  Future<bool> pedirNotificaciones();
}

/// Sin servicio: la posición solo se comparte con la app abierta (web y pruebas que no van de esto).
class SinServicioTurno implements ServicioTurno {
  const new();

  @override
  Stream<SucesoTurno> get sucesos => const Stream.empty();

  @override
  Future<bool> empezar(AvisoTurno aviso) async => false;

  @override
  Future<void> avisar(AvisoTurno aviso) async {}

  @override
  Future<void> ayuda(AvisoAyuda? aviso, {bool suena = true}) async {}

  @override
  Future<void> despedir() async {}

  @override
  Future<void> viajeCerrado() async {}

  @override
  Future<void> despertarEn(Duration espera) async {}

  @override
  Future<void> despierto({required bool si}) async {}

  @override
  Future<void> parar() async {}

  @override
  Future<bool> notificaciones() async => true;

  @override
  Future<bool> pedirNotificaciones() async => true;
}

/// El servicio propio en Kotlin (`ServicioTurno.kt`).
class ServicioTurnoAndroid implements ServicioTurno {
  new() {
    _canal.setMethodCallHandler((llamada) async {
      final suceso = SucesoTurno.values.asNameMap()[llamada.arguments];
      if (llamada.method == 'suceso' && suceso != null) _sucesos.add(suceso);
    });
  }

  static const _canal = MethodChannel('soliciviajemoto/turno');
  final _sucesos = StreamController<SucesoTurno>.broadcast();

  @override
  Stream<SucesoTurno> get sucesos => _sucesos.stream;

  static Map<String, Object?> _textos(AvisoTurno aviso) => {
    'titulo': aviso.titulo,
    'texto': aviso.texto,
    'pregunta': aviso.pregunta,
    'duda': aviso.duda,
    'seguir': aviso.seguir,
    'dejar': aviso.dejar,
  };

  /// Un fallo aquí deja la app como si no hubiera servicio; nunca la rompe.
  static Future<T?> _llamar<T>(String metodo, [Object? datos]) async {
    try {
      return await _canal.invokeMethod<T>(metodo, datos);
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  @override
  Future<bool> empezar(AvisoTurno aviso) async =>
      await _llamar<bool>('empezar', _textos(aviso)) ?? false;

  @override
  Future<void> avisar(AvisoTurno aviso) =>
      _llamar<void>('avisar', _textos(aviso));

  @override
  Future<void> ayuda(AvisoAyuda? aviso, {bool suena = true}) => _llamar<void>(
    'ayuda',
    {'titulo': aviso?.titulo, 'texto': aviso?.texto, 'suena': suena},
  );

  @override
  Future<void> despedir() =>
      _llamar<void>('despedir', {'titulo': tituloDejado, 'texto': textoDejado});

  @override
  Future<void> viajeCerrado() => _llamar<void>('viajeCerrado', {
    'titulo': tituloCerrado,
    'texto': textoCerrado,
  });

  @override
  Future<void> despertarEn(Duration espera) =>
      _llamar<void>('despertarEn', {'ms': espera.inMilliseconds});

  @override
  Future<void> despierto({required bool si}) =>
      _llamar<void>('despierto', {'si': si});

  @override
  Future<void> parar() => _llamar<void>('parar');

  @override
  Future<bool> notificaciones() async =>
      await _llamar<bool>('notificaciones') ?? true;

  @override
  Future<bool> pedirNotificaciones() async =>
      await _llamar<bool>('pedirNotificaciones') ?? false;
}

/// main.dart pone el de Android.
final servicioTurnoProvider = Provider<ServicioTurno>(
  (ref) => const SinServicioTurno(),
);
