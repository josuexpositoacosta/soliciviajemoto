import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/core/router/router.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/features/actividades/actividades.dart';
import 'package:soliciviajemoto/features/actividades/avisos.dart';
import 'package:soliciviajemoto/features/auxilio/avisos_ayuda.dart';
import 'package:soliciviajemoto/features/avisos/avisos_firebase.dart';
import 'package:soliciviajemoto/features/inicio/compartir_posicion.dart';
import 'package:soliciviajemoto/features/inicio/servicio_turno.dart';
import 'package:soliciviajemoto/features/licencia/licencia.dart';
import 'package:soliciviajemoto/features/pago/aviso_pasos.dart';
import 'package:soliciviajemoto/features/pago/espera_sms.dart';
import 'package:soliciviajemoto/features/pago/pagar_pantalla.dart';
import 'package:soliciviajemoto/features/pago/pago_guardado.dart';
import 'package:soliciviajemoto/features/pago/recordatorios.dart';
import 'package:soliciviajemoto/features/pago/telefono_pago.dart';
import 'package:soliciviajemoto/features/pedidos/recordatorios_viaje.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';

/// Raíz de la app: tema (oscuro o claro según el teléfono) y navegación.
class SoliciViajeMotoApp extends ConsumerWidget {
  const new({super.key});

  /// Su pago, encima de donde esté. Con la app recién abierta espera a la licencia y a la pantalla que toque: al cambiar la de
  /// abajo se iría con ella.
  static Future<void> _abrirPago(
    BuildContext context,
    WidgetRef ref, {
    bool yaPago = false,
  }) async {
    final guardado = ref.read(pagoGuardadoProvider.notifier);
    // Mientras se abre por el SMS pudo tocar «Ya pagué»: no se pierde.
    guardado.yaPagoAlAbrir |= yaPago;
    if (guardado.abriendoPantalla) return;
    guardado.abriendoPantalla = true;
    final usuario = ref.read(usuarioConPerfilProvider);
    try {
      await ref.read(licenciaProvider.future);
    } on Object {
      // Sin saberla se abre igual.
    }
    // El router cambia de página en el fotograma siguiente.
    await WidgetsBinding.instance.endOfFrame;
    await WidgetsBinding.instance.endOfFrame;
    final conYaPago = guardado.yaPagoAlAbrir;
    guardado.abriendoPantalla = guardado.yaPagoAlAbrir = false;
    // Salió o entró otra cuenta mientras tanto: ese aviso no era suyo.
    if (!context.mounted ||
        guardado.pantallaAbierta ||
        ref.read(usuarioConPerfilProvider) != usuario) {
      return;
    }
    final contexto = ref
        .read(routerProvider)
        .routerDelegate
        .navigatorKey
        .currentContext;
    if (contexto != null && contexto.mounted) {
      PagarPantalla.abrir(contexto, yaPago: conYaPago);
    }
  }

  Future<void> _pedirAvisos(WidgetRef ref) async {
    final telefono = ref.read(servicioTurnoProvider);
    if (await telefono.notificaciones()) return;
    // Pudo cancelarse, o saberse que control no quiere avisar, mientras se miraba.
    final ahora = ref.read(relojProvider)();
    if (ref
            .read(recordatoriosViajeProvider)
            ?.any((a) => a.cuando.isAfter(ahora)) ??
        false) {
      await telefono.pedirNotificaciones();
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Aquí y no en el inicio: tapado por otra pantalla, el inicio pondría en pausa el envío de la posición.
    ref
      ..listen(compartirPosicionProvider, (_, _) {})
      ..listen(avisosFirebaseProvider, (_, _) {});
    // Tocó la notificación de una ayuda. Si ya estaba en esa pantalla, no se abre otra.
    ref.listen(avisosAyudaProvider, (_, _) {
      final router = ref.read(routerProvider);
      final a = ref.read(avisosAyudaProvider.notifier).destino;
      final delante = router.routerDelegate.currentConfiguration.lastOrNull;
      if (a != null && delante?.matchedLocation != a) {
        router.push(a).ignore();
      }
    });
    ref.listen(recordatoriosProvider, (antes, avisos) {
      if (avisos == null || listEquals(antes, avisos)) return;
      unawaited(ref.read(telefonoPagoProvider).recordar(avisos));
    });
    ref.listen(recordatorioPagoProvider, (antes, aviso) {
      if (aviso == null || listEquals(antes, aviso)) return;
      unawaited(ref.read(telefonoPagoProvider).recordarPago(aviso.firstOrNull));
    });
    ref.listen(avisosActividadesProvider, (antes, avisos) {
      if (avisos == null || listEquals(antes, avisos)) return;
      unawaited(ref.read(avisarActividadesProvider)(avisos));
    });
    ref.listen(recordatoriosViajeProvider, (antes, avisos) {
      if (avisos == null || listEquals(antes, avisos)) return;
      unawaited(ref.read(avisarViajesProvider)(avisos));
      // Sin el permiso no saldría. Lo pregunta Android, y no más de dos veces. Si ninguno va a salir ya, no se pide.
      if (avisos.isNotEmpty) unawaited(_pedirAvisos(ref));
    });
    // El SMS del pago puede llegar con otra pantalla abierta.
    ref.listen(esperaSmsProvider.select((e) => e.fase), (_, fase) {
      if (fase.abre) unawaited(_abrirPago(context, ref));
    });
    ref.listen(tocoUnAvisoProvider, (_, t) {
      if (t.veces > 0) unawaited(_abrirPago(context, ref, yaPago: t.yaPago));
    });
    return MaterialApp.router(
      title: 'SoliciViajeMoto',
      debugShowCheckedModeBanner: false,
      theme: Tema.claro,
      darkTheme: Tema.oscuro,
      routerConfig: ref.watch(routerProvider),
      // Lo del sistema («Pegar», «Copiar»), también en español.
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      supportedLocales: const [Locale('es')],
      builder: (context, hijo) => AnnotatedRegion<SystemUiOverlayStyle>(
        value: Tema.barras(Theme.of(context).brightness),
        child: hijo!,
      ),
    );
  }
}
