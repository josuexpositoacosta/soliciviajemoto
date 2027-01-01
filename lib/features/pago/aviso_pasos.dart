/// Lo que acompaña a quien paga fuera de la app: el aviso con cada paso mientras está en Transfermóvil, y salir de su banco al
/// terminar por código. Los pone Android (`aviso_pasos_android.dart`); sin ellos se paga igual.
library;

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/features/pago/aviso_pasos_android.dart';
import 'package:soliciviajemoto/features/pago/pago_guardado.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';

/// Un paso tal como lo dice el aviso (`pasosDelAviso`). Con [valor] es un dato que se pega, y lleva los dos textos: Android solo
/// enseña «ya va copiado» si lo comprobó.
class PasoDelAviso {
  const new(
    this.titulo, [
    this.detalle,
    this.copiar,
    this.valor,
    this.tituloSinCopiar,
    this.detalleSinCopiar,
  ]);

  final String titulo;
  final String? detalle;

  /// El nombre del dato en el botón («monto»), no su valor.
  final String? copiar;
  final String? valor;
  final String? tituloSinCopiar;
  final String? detalleSinCopiar;
}

/// El aviso de la barra del teléfono con el paso que toca. Solo hay uno: el siguiente lo cambia. Antes de salir a Transfermóvil:
/// [cargar], [copiar] y [mostrar]. Desde ahí lo mueve Android, también con la app cerrada, y [pasoActual] manda sobre lo que
/// recuerde la pantalla.
abstract class AvisoDePasos {
  Future<void> cargar(List<PasoDelAviso> pasos);

  /// Al portapapeles. true solo si consta que está: no decir «copiado» sin esto.
  Future<bool> copiar(String valor);

  /// [paso] va de 1 a [total]. [copiar]: el nombre del dato que copia el botón («monto»), no su valor; sin él, el botón es
  /// «Siguiente». [ultimo]: el botón es «Ya pagué», que abre la app y pregunta. false si no se pudo enseñar.
  Future<bool> mostrar({
    required int paso,
    required int total,
    required String titulo,
    String? detalle,
    String? copiar,
    required bool ultimo,
  });

  /// Desde 1. null si no hay ningún pago a medias en el aviso.
  Future<int?> pasoActual();

  /// Lo quita y olvida los pasos.
  Future<void> quitar();

  /// Lo que tocó en el aviso: `siguiente`, `atras`, `copiar`, `datos` («Ir a los datos») o `ya_pague`. Los cuatro primeros ya
  /// cambiaron el paso. Y `abrir_pago`, el recordatorio de un pago a medias.
  Stream<String> get toques;
}

/// Marca el código de salir del banco sin que la persona toque nada, y le avisa al terminar.
abstract class SalirDelBanco {
  /// [hecho], [sinPermiso] o [noSePudo]. [explicar]: para qué se pide el permiso de llamar, justo antes de la pregunta de Android;
  /// true si quiere seguir. Sale una sola vez: si dice que no, no se vuelve a preguntar.
  Future<String> salir({required Future<bool> Function() explicar});

  static const hecho = 'hecho';
  static const sinPermiso = 'sin_permiso';
  static const noSePudo = 'no_se_pudo';
}

/// No hay aviso: la app enseña los pasos dentro.
class SinAvisoDePasos implements AvisoDePasos {
  const new();

  @override
  Future<void> cargar(List<PasoDelAviso> pasos) async {}

  @override
  Future<bool> copiar(String valor) async {
    try {
      await Clipboard.setData(ClipboardData(text: valor));
      return true;
    } on PlatformException {
      return false;
    }
  }

  @override
  Future<bool> mostrar({
    required int paso,
    required int total,
    required String titulo,
    String? detalle,
    String? copiar,
    required bool ultimo,
  }) async => false;

  @override
  Future<int?> pasoActual() async => null;

  @override
  Future<void> quitar() async {}

  @override
  Stream<String> get toques => const Stream.empty();
}

/// La persona sale de su banco con el botón.
class SinSalirDelBanco implements SalirDelBanco {
  const new();

  @override
  Future<String> salir({required Future<bool> Function() explicar}) async =>
      SalirDelBanco.noSePudo;
}

final avisoDePasosProvider = Provider<AvisoDePasos>(
  (ref) => AvisoDePasosAndroid(),
);

final salirDelBancoProvider = Provider<SalirDelBanco>(
  (ref) => SalirDelBancoAndroid(),
);

/// Cuántas veces tocó un aviso que lleva a su pago, y si el último fue «Ya pagué» o el recordatorio, que solo lo abre
/// (`RecordatorioPago.kt`). Abre la app, quizá desde cerrada: lo escucha `app.dart`. Se empieza a escuchar con la cuenta ya
/// leída, que hasta entonces Android lo guarda.
class TocoUnAviso extends Notifier<({int veces, bool yaPago})> {
  String? _usuario;

  @override
  ({int veces, bool yaPago}) build() {
    final aviso = ref.watch(avisoDePasosProvider);
    final id = ref.watch(usuarioConPerfilProvider);
    // Salió o entró otra cuenta: esos pasos eran de la anterior.
    if (_usuario != null && _usuario != id) unawaited(aviso.quitar());
    _usuario = id;
    if (id != null) {
      // Ya no hay pago a medias, lo cerrara quien lo cerrara.
      ref.listen(pagoGuardadoProvider.select((g) => g.cargado && !g.aMedias), (
        _,
        sinPago,
      ) {
        if (sinPago) unawaited(aviso.quitar());
      });
      final oye = aviso.toques
          .where((t) => t == 'ya_pague' || t == 'abrir_pago')
          .listen(
            (t) => state = (veces: state.veces + 1, yaPago: t == 'ya_pague'),
          );
      ref.onDispose(() => unawaited(oye.cancel()));
    }
    return (veces: 0, yaPago: false);
  }
}

final tocoUnAvisoProvider =
    NotifierProvider<TocoUnAviso, ({int veces, bool yaPago})>(TocoUnAviso.new);
