import 'dart:async';

import 'package:soliciviajemoto/core/hora_cuba.dart';

/// En las pruebas la hora de Cuba es la de la máquina, para que `DateTime(2026, 12, 22, 15)` se lea «15:00». Las que van de la
/// hora ponen otra. Actions va en UTC; en una máquina con cambio de hora: `TZ=UTC flutter test`.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  cambiosDeHora = [DateTime.now().timeZoneOffset.inMinutes];
  await testMain();
}
