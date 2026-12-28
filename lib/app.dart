import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/core/router/router.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/features/inicio/compartir_posicion.dart';
import 'package:soliciviajemoto/features/pago/recordatorios.dart';
import 'package:soliciviajemoto/features/pago/telefono_pago.dart';

/// Raíz de la app: tema (oscuro o claro según el teléfono) y navegación.
class SoliciViajeMotoApp extends ConsumerWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Aquí y no en el inicio: tapado por otra pantalla, el inicio pondría en pausa el envío de la posición.
    ref.listen(compartirPosicionProvider, (_, _) {});
    ref.listen(recordatoriosProvider, (antes, avisos) {
      if (avisos == null || listEquals(antes, avisos)) return;
      unawaited(ref.read(telefonoPagoProvider).recordar(avisos));
    });
    return MaterialApp.router(
      title: 'SoliciViajeMoto',
      debugShowCheckedModeBanner: false,
      theme: Tema.claro,
      darkTheme: Tema.oscuro,
      routerConfig: ref.watch(routerProvider),
      builder: (context, hijo) => AnnotatedRegion<SystemUiOverlayStyle>(
        value: Tema.barras(Theme.of(context).brightness),
        child: hijo!,
      ),
    );
  }
}
