import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

enum InicioEspera {
  esperando,

  /// Ya hay un SMS por preguntar.
  llego,

  /// Sin servicios de Google, o no contestan bien.
  noPuede,
}

/// Lo que sabe el teléfono de la espera guardada. `clave`: de qué cuenta y pago es; null si no hay ninguna.
typedef EstadoEspera = ({String? clave, bool llego, bool viva});

enum RespuestaSms { permitido, no, tarde }

/// `texto`: solo si lo permitió. Se lee una vez y se olvida: ni se guarda ni se apunta en ningún registro.
typedef PreguntaSms = ({RespuestaSms como, String texto});

/// La espera de un solo SMS, el del pago, con la pregunta de Android. Nada de esto usa internet de la app.
abstract class LectorSms {
  /// Se llama cuando llega un SMS y falta preguntar.
  // Un solo interesado: la espera del pago.
  // ignore: avoid_setters_without_getters
  set alLlegar(VoidCallback? avisar);

  /// Empieza a esperar o alarga la que hay. Se renueva sola. [deNuevo]: los 5 minutos de Google empiezan otra vez aunque quede
  /// tiempo; si no se puede, sigue la que había.
  Future<InicioEspera> esperar(String clave, {bool deNuevo = false});

  Future<EstadoEspera> estado();

  /// Android enseña el mensaje y la persona decide. Solo con la app delante. Lo que llegue entre la respuesta y el siguiente
  /// [esperar] se guarda sin avisar.
  Future<PreguntaSms> preguntar();

  Future<void> dejar();
}

/// `CanalSms.kt`.
class LectorSmsAndroid implements LectorSms {
  const new();

  static const _canal = MethodChannel('soliciviajemoto/sms');

  /// Más que esto no se espera: pagar no se impide.
  static const plazo = Duration(seconds: 3);

  static Future<T> _pedir<T>(Future<T> Function() hacer, T siFalla) async {
    try {
      return await hacer();
    } on PlatformException {
      return siFalla;
    } on MissingPluginException {
      return siFalla;
    }
  }

  @override
  set alLlegar(VoidCallback? avisar) => _canal.setMethodCallHandler(
    avisar == null
        ? null
        : (llamada) async {
            if (llamada.method == 'llego') avisar();
          },
  );

  @override
  Future<InicioEspera> esperar(String clave, {bool deNuevo = false}) => _pedir(
    () => _canal
        .invokeMethod<String>(deNuevo ? 'renovar' : 'esperar', clave)
        .then(
          (r) => switch (r) {
            'esperando' => InicioEspera.esperando,
            'llego' => InicioEspera.llego,
            _ => InicioEspera.noPuede,
          },
        )
        .timeout(plazo, onTimeout: () => InicioEspera.esperando),
    InicioEspera.noPuede,
  );

  @override
  Future<EstadoEspera> estado() => _pedir(() async {
    final r = await _canal.invokeMapMethod<String, Object?>('estado');
    return (
      clave: r?['clave'] as String?,
      llego: r?['llego'] == true,
      viva: r?['viva'] == true,
    );
  }, (clave: null, llego: false, viva: false));

  @override
  Future<PreguntaSms> preguntar() => _pedir(() async {
    final r = await _canal.invokeMapMethod<String, Object?>('preguntar');
    return (
      como: switch (r?['como']) {
        'permitido' => RespuestaSms.permitido,
        'no' => RespuestaSms.no,
        _ => RespuestaSms.tarde,
      },
      texto: r?['texto'] as String? ?? '',
    );
  }, (como: RespuestaSms.tarde, texto: ''));

  @override
  Future<void> dejar() =>
      _pedir(() => _canal.invokeMethod<void>('dejar'), null);
}

final lectorSmsProvider = Provider<LectorSms>(
  (ref) => const LectorSmsAndroid(),
);
