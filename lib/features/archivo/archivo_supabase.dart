import 'package:soliciviajemoto/features/archivo/archivo_repositorio.dart';
import 'package:soliciviajemoto/features/pedidos/pedidos_repositorio.dart';
import 'package:soliciviajemoto/features/pedidos/pedidos_supabase.dart'
    show conFallo;
import 'package:supabase_flutter/supabase_flutter.dart';

class SupabaseArchivo implements ArchivoRepositorio {
  new(this._supabase);

  final SupabaseClient _supabase;

  /// El servidor puede no tener todavía la función: se dice así, no como un fallo cualquiera.
  Future<T> _rpc<T>(
    String funcion,
    Map<String, dynamic> datos,
  ) => conFallo(() async {
    try {
      return await _supabase.rpc<T>(funcion, params: datos);
    } on PostgrestException catch (e) {
      if (e.code != 'PGRST202') rethrow;
      throw const PedidoFallido(
        MotivoFallo.noExiste,
        'El archivo de viajes aún no está disponible. Inténtalo más adelante.',
      );
    }
  });

  @override
  Future<PaginaViajes> misViajes({
    ViajePasado? tras,
    String? desde,
    bool conductor = false,
  }) async {
    final r = await _rpc<Map<String, dynamic>>(
      conductor ? 'mis_viajes_conductor' : 'mis_viajes',
      {
        'p_antes': ?tras?.archivado,
        'p_antes_id': ?tras?.id,
        if (conductor && tras != null) 'p_antes_falta': tras.falta,
        'p_desde': ?desde,
        'p_cuantos': 20,
      },
    );
    return PaginaViajes([
      for (final f in r['viajes'] as List)
        ViajePasado.deFila(f as Map<String, dynamic>),
    ], mas: r['mas'] as bool);
  }

  @override
  Future<Contacto?> contacto(String id) async {
    final filas = await _rpc<List<dynamic>>('viaje_contacto', {'p_id': id});
    return filas.isEmpty
        ? null
        : Contacto.desde(filas.first as Map<String, dynamic>);
  }
}
