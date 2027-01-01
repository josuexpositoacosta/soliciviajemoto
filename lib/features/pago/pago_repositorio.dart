import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/features/uso/uso.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Las llamadas, tal como las entiende el servidor. Cuál toca lo decide `ServidorAvisos`.
abstract class PagoRepositorio {
  /// `mi_pago`, tal como llega. [adelantado]: quiere pagar antes de que le toque. [id]: el de este pago; un servidor sin 8B2
  /// no lo reconoce y contesta `PGRST202`. [pasos]: la versión de los pasos de cada banco que ya hay en el teléfono.
  Future<Map<String, dynamic>> miPago({
    required bool adelantado,
    String? id,
    String? pasos,
  });

  /// `avisar_pago` como lo mandaban las apps de antes: solo el número de transacción, o nada.
  Future<Map<String, dynamic>> avisarPago(String? numero);

  /// `avisar_pago` con el id de este pago y lo demás que se sepa.
  Future<Map<String, dynamic>> avisarConId(Map<String, dynamic> datos);

  /// `mis_avisos_pago`: todos los suyos, del último al primero y de 20 en 20. [desde]: el número corto del último que ya se
  /// tiene. Un servidor sin 8B2 no la conoce y contesta `PGRST202`.
  Future<Map<String, dynamic>> misAvisos({int? desde});
}

class SupabasePagoRepositorio implements PagoRepositorio {
  new(this._supabase);

  final SupabaseClient _supabase;

  Future<Map<String, dynamic>> _pedir(
    String funcion,
    Map<String, dynamic> datos,
  ) async {
    final r = await _supabase
        .rpc<dynamic>(funcion, params: datos.isEmpty ? null : datos)
        .timeout(SupabaseUso.espera);
    if (r is Map<String, dynamic>) return r;
    throw FormatException('$funcion contestó otra cosa');
  }

  @override
  Future<Map<String, dynamic>> miPago({
    required bool adelantado,
    String? id,
    String? pasos,
  }) => _pedir('mi_pago', {
    if (adelantado) 'p_pagar': true,
    'p_id': ?id,
    'p_pasos': ?pasos,
  });

  @override
  Future<Map<String, dynamic>> avisarPago(String? numero) =>
      _pedir('avisar_pago', {'p_numero': ?numero});

  @override
  Future<Map<String, dynamic>> avisarConId(Map<String, dynamic> datos) =>
      _pedir('avisar_pago', datos);

  @override
  Future<Map<String, dynamic>> misAvisos({int? desde}) =>
      _pedir('mis_avisos_pago', {'p_desde': ?desde});
}

final pagoRepositorioProvider = Provider<PagoRepositorio>(
  (ref) => throw UnimplementedError('pagoRepositorioProvider sin configurar'),
);
