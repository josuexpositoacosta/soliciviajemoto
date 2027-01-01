/// Lo que acompaña a quien paga fuera de la app: el aviso con cada paso mientras está en Transfermóvil, y salir de su banco al
/// terminar por código. Los pone Android; sin ellos se paga igual.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

/// El aviso de la barra del teléfono con el paso que toca. Solo hay uno: el siguiente lo cambia.
abstract class AvisoDePasos {
  /// [paso] va de 1 a [total]. [copiar]: lo que dice el botón que copia el dato del paso siguiente («Copiar monto»); sin él, el
  /// botón es «Siguiente». [ultimo]: el botón es «Ya pagué». false si no se pudo enseñar.
  Future<bool> mostrar({
    required int paso,
    required int total,
    required String titulo,
    String? detalle,
    String? copiar,
    required bool ultimo,
  });

  Future<void> quitar();

  /// Lo que tocó en el aviso: `siguiente`, `atras`, `copiar`, `ya_pague` o `datos` («Ir a los datos»).
  Stream<String> get toques;
}

/// Marca el código de salir del banco sin que la persona toque nada, y le avisa al terminar.
abstract class SalirDelBanco {
  /// [hecho], [sinPermiso] o [noSePudo].
  Future<String> salir();

  static const hecho = 'hecho';
  static const sinPermiso = 'sin_permiso';
  static const noSePudo = 'no_se_pudo';
}

/// No hay aviso: la app enseña los pasos dentro.
class SinAvisoDePasos implements AvisoDePasos {
  const new();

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
  Future<void> quitar() async {}

  @override
  Stream<String> get toques => const Stream.empty();
}

/// La persona sale de su banco con el botón.
class SinSalirDelBanco implements SalirDelBanco {
  const new();

  @override
  Future<String> salir() async => SalirDelBanco.noSePudo;
}

final avisoDePasosProvider = Provider<AvisoDePasos>(
  (ref) => const SinAvisoDePasos(),
);

final salirDelBancoProvider = Provider<SalirDelBanco>(
  (ref) => const SinSalirDelBanco(),
);
