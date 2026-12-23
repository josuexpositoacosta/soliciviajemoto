import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Avisa de que ha vuelto internet. No gasta datos: lo cuenta Android. Solo mientras se escucha, y solo si CAMBIA algo desde
/// que se empezó: con red desde el principio no dice nada.
///
/// El conductor no lo usa: su servicio (`ServicioTurno`) ya vigila la red con la pantalla apagada.
abstract class AvisoRed {
  Stream<void> get vuelve;
}

/// En la web y en las pruebas que no van de esto.
class SinAvisoRed implements AvisoRed {
  const new();

  @override
  Stream<void> get vuelve => const Stream.empty();
}

/// `CanalRed.kt`. De una en una: escuchar otra vez sustituye a la anterior.
class AvisoRedAndroid implements AvisoRed {
  const new();

  static const _canal = EventChannel('soliciviajemoto/red');

  @override
  Stream<void> get vuelve => _canal.receiveBroadcastStream();
}

/// main.dart pone el de Android.
final avisoRedProvider = Provider<AvisoRed>((ref) => const SinAvisoRed());
