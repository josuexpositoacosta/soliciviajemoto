/// El aviso que guía paso a paso dentro de Transfermóvil.
abstract class AvisoDePasos {
  /// [copiar]: el nombre del dato que copia el botón («monto»), no su valor. false: no se pueden enseñar avisos.
  Future<bool> mostrar({
    required int paso,
    required int total,
    required String titulo,
    String? detalle,
    String? copiar,
    required bool ultimo,
  });

  Future<void> quitar();

  /// `siguiente`, `atras`, `copiar` (copia el dato del paso que viene y pasa a él), `ya_pague` o `datos`.
  Stream<String> get toques;
}

/// Salir del banco después de pagar por código.
abstract class SalirDelBanco {
  /// `hecho`, `sin_permiso` o `no_se_pudo`.
  Future<String> salir();
}
