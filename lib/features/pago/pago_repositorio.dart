import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/features/uso/uso.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

abstract class PagoRepositorio {
  /// `mi_pago`, tal como llega. [adelantado]: quiere pagar antes de que le toque.
  Future<Map<String, dynamic>> miPago({required bool adelantado});

  /// `avisar_pago`: «Ya pagué», con el número de transacción o sin él.
  Future<Map<String, dynamic>> avisarPago(String? numero);
}

class SupabasePagoRepositorio implements PagoRepositorio {
  new(this._supabase);

  final SupabaseClient _supabase;

  @override
  Future<Map<String, dynamic>> miPago({required bool adelantado}) => _supabase
      .rpc<Map<String, dynamic>>(
        'mi_pago',
        params: adelantado ? {'p_pagar': true} : null,
      )
      .timeout(SupabaseUso.espera);

  @override
  Future<Map<String, dynamic>> avisarPago(String? numero) => _supabase
      .rpc<Map<String, dynamic>>('avisar_pago', params: {'p_numero': ?numero})
      .timeout(SupabaseUso.espera);
}

final pagoRepositorioProvider = Provider<PagoRepositorio>(
  (ref) => throw UnimplementedError('pagoRepositorioProvider sin configurar'),
);
