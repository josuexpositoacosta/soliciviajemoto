import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Avisa de que ha vuelto internet. No gasta datos: lo cuenta Android, solo mientras se escucha. Si al empezar ya hay
/// internet lo dice una vez: pudo volver mientras la consulta se quedaba esperando. Para usarlo, `EsperaRed`.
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

/// `CanalRed.kt`. Todos los que escuchan comparten el mismo flujo: en un canal, el último calla a los demás.
class AvisoRedAndroid implements AvisoRed {
  new({required this.alVolver});

  /// Antes de avisar a nadie: lo que haya que preparar para la red nueva.
  final void Function() alVolver;

  static const _canal = EventChannel('soliciviajemoto/red');

  @override
  late final Stream<void> vuelve = _canal.receiveBroadcastStream().map<void>(
    (_) => alVolver(),
  );
}

/// main.dart pone el de Android.
final avisoRedProvider = Provider<AvisoRed>((ref) => const SinAvisoRed());
