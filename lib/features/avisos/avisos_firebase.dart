/// Los avisos con la app cerrada, por Firebase (7.1). Apagados desde control, o compilada sin los valores de Firebase, no se pide el
/// código del teléfono ni se usa la red. Los textos y la notificación, en `AvisosFirebase.kt`. Cómo quitarlo todo: docs/03-datos.md.
library;

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/core/copia_local.dart';
import 'package:soliciviajemoto/core/router/router.dart';
import 'package:soliciviajemoto/features/auxilio/avisos_ayuda.dart';
import 'package:soliciviajemoto/features/funciones/funciones.dart';
import 'package:soliciviajemoto/features/inicio/compartir_posicion.dart'
    show appALaVista;
import 'package:soliciviajemoto/features/inicio/servicio_turno.dart';
import 'package:soliciviajemoto/features/inicio/volver_al_inicio.dart';
import 'package:soliciviajemoto/features/licencia/licencia.dart';
import 'package:soliciviajemoto/features/pago/mis_pagos_pantalla.dart';
import 'package:soliciviajemoto/features/pedidos/conductor_control.dart';
import 'package:soliciviajemoto/features/pedidos/pedido_en_curso.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';

typedef ServidorAvisos = Future<Object?> Function(
  String funcion,
  Map<String, dynamic> datos,
);

/// main.dart pone el de verdad.
final servidorAvisosProvider = Provider<ServidorAvisos>(
  (ref) =>
      (_, _) async => null,
);

const canalAvisos = MethodChannel('soliciviajemoto/avisos');

/// La cuenta con sesión si la función está encendida; si no, null.
final _cuentaProvider = Provider<String?>(
  (ref) => ref.watch(funcionesProvider.select((f) => f.avisos))
      ? ref.watch(usuarioConPerfilProvider)
      : null,
);

/// Vive mientras la app: le da al servidor el código de este teléfono y abre lo que diga el aviso que tocaron.
final avisosFirebaseProvider = Provider<void>((ref) {
  ProviderSubscription<bool>? pedido;

  /// «Mis pagos», con lo que se decidió y qué hacer.
  Future<void> abrirPago(String tipo) async {
    // Era de otra cuenta de este teléfono: un cliente no tiene pagos.
    if (ref.read(perfilProvider).value?.rol != Rol.conductor) return;
    final vale = (await ref.read(licenciaProvider.future))?.valida ?? true;
    if (!ref.mounted) return;
    final comprobada = ref.read(licenciaProvider.notifier).volverAComprobar();
    // Si va a entrar o salir de la pausa, cambia la pantalla de debajo y se llevaría esta. Lo mismo mientras se abre la app.
    if (!vale || tipo != 'pago') await comprobada;
    await WidgetsBinding.instance.endOfFrame;
    if (!ref.mounted || ref.read(_cuentaProvider) == null) return;
    final navegador = ref
        .read(routerProvider)
        .routerDelegate
        .navigatorKey
        .currentState;
    if (navegador == null || !navegador.mounted) return;
    // Si ya estaba abierta, otra con lo de ahora.
    navegador.popUntil((r) => r.settings is Page);
    MisPagosPantalla.abrir(navegador.context);
  }

  /// Cambió algo de un viaje. El conductor ya lo sabe por su canal; el cliente en el inicio no tiene ninguno abierto.
  void mirarViajes() {
    if (ref.read(perfilProvider).value?.rol != Rol.cliente) return;
    final control = ref.read(pedidoEnCursoProvider.notifier);
    appALaVista ? control.comprobarAhora() : control.comprobarAlVolver();
  }

  /// El aviso no dice cuál: con varios acordados se ven en el inicio, el del que llegó delante.
  Future<bool> hayVariosViajes() async {
    try {
      await ref.read(pedidoEnCursoProvider.future);
    } on Exception {
      // Sin red y sin copia: la pantalla del viaje lo dirá.
    }
    return ref.mounted &&
        ref.read(todoEnCursoProvider).where((e) => e.asignada).length > 1;
  }

  Future<void> abrir() async {
    if (ref.read(_cuentaProvider) == null) return;
    final tipo = await canalAvisos.invokeMethod<String>('tocado');
    if (tipo == null || !ref.mounted) return;
    if (const {'pago', 'pago_parte', 'pago_mal'}.contains(tipo)) {
      return await abrirPago(tipo);
    }
    final varios = tipo == 'llego' && await hayVariosViajes();
    if (!ref.mounted) return;
    final ruta = switch (tipo) {
      'precio' => Rutas.ofertas,
      'llego' when !varios => Rutas.viaje,
      // Si aún no se sabe de ella, el inicio la enseña en cuanto llegue.
      'ayuda' => ref.read(avisosAyudaProvider.notifier).destino,
      // Quien lo eligió y su viaje están en el inicio del conductor; los del cliente, en el suyo.
      _ => null,
    };
    if (tipo == 'cancelado' || varios) mirarViajes();
    final router = ref.read(routerProvider);
    if (ruta == null) {
      if (tipo == 'pedido') {
        ref.read(solicitudTocadaProvider.notifier).buscar();
      }
      // Lo que se abrió encima sin ruta propia (el mapa, su ficha) lo dejaría tapado.
      router.routerDelegate.navigatorKey.currentState?.popUntil(
        (r) => r.settings is Page,
      );
      ref.read(volverAlInicioProvider.notifier).pestana();
      return router.go(Rutas.inicio);
    }
    final delante =
        router.routerDelegate.currentConfiguration.lastOrNull?.matchedLocation;
    // Ya lo estaba mirando, aunque entrara por su tarjeta.
    if (delante == ruta || (delante?.startsWith('$ruta/') ?? false)) return;
    router.push(ruta).ignore();
  }

  Future<void> alDia() async {
    final cuenta = ref.read(_cuentaProvider);
    if (cuenta == null) return;
    bool sigue() => ref.mounted && ref.read(_cuentaProvider) == cuenta;
    try {
      await abrir();
      // Sin permiso no se verían: ni código ni datos gastados.
      if (!sigue() || !await ref.read(servicioTurnoProvider).notificaciones()) {
        return;
      }
      if (!sigue()) return;
      final codigo = await canalAvisos.invokeMethod<String>('empezar');
      if (codigo == null || !sigue()) return;
      final copia = ref.read(copiaLocalProvider);
      final puesto = await copia.leer(cuenta, ParteCopia.avisos);
      if (puesto?['codigo'] == codigo || !sigue()) return;
      await ref.read(servidorAvisosProvider)('apuntar_codigo_aviso', {
        'p_codigo': codigo,
      });
      if (sigue()) {
        await copia.guardar(cuenta, ParteCopia.avisos, {'codigo': codigo});
      }
    } on Exception catch (e) {
      // Sin red, o apagada mientras tanto. Se repite al volver a la app.
      debugPrint('Avisos con la app cerrada: $e');
      if (ref.mounted) ref.read(funcionesProvider.notifier).siSeApago(e);
    }
  }

  Future<void> parar() async {
    try {
      await canalAvisos.invokeMethod<void>('parar');
      // Si salió de la cuenta, el servidor lo olvida con la sesión.
      if (!ref.mounted || ref.read(usuarioConPerfilProvider) == null) return;
      await ref.read(copiaLocalProvider).quitar(ParteCopia.avisos);
      await ref.read(servidorAvisosProvider)('quitar_codigo_aviso', const {});
    } on Exception catch (e) {
      debugPrint('Avisos con la app cerrada: $e');
    }
  }

  // El conductor da el permiso al ponerse disponible; al cliente se le pide al tener un pedido abierto, que es cuando le sirve.
  Future<void> pedirPermiso() async {
    final telefono = ref.read(servicioTurnoProvider);
    if (await telefono.notificaciones()) return;
    if (await telefono.pedirNotificaciones()) await alDia();
  }

  final ciclo = AppLifecycleListener(onResume: () => unawaited(alDia()));
  ref
    ..onDispose(ciclo.dispose)
    ..listen(_cuentaProvider, (antes, ahora) {
      pedido?.close();
      pedido = null;
      if (ahora == null) {
        unawaited(parar());
        return;
      }
      canalAvisos.setMethodCallHandler(
        // Cancelaron o llegó, con la app abierta o escondida.
        (l) async => l.method == 'llegado' ? mirarViajes() : await abrir(),
      );
      unawaited(alDia());
      if (ref.read(perfilProvider).value?.rol != Rol.cliente) return;
      pedido = ref.listen(
        pedidoEnCursoProvider.select((p) => p.value?.abierta ?? false),
        (_, abierta) {
          if (abierta) unawaited(pedirPermiso());
        },
        fireImmediately: true,
      );
    });
});
