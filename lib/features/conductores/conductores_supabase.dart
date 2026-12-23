import 'package:soliciviajemoto/features/cerca/ficha.dart';
import 'package:soliciviajemoto/features/conductores/conductores_repositorio.dart';
import 'package:soliciviajemoto/features/pedidos/pedidos_repositorio.dart';
import 'package:soliciviajemoto/features/pedidos/pedidos_supabase.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class SupabaseConductores implements ConductoresRepositorio {
  new(this._supabase);

  final SupabaseClient _supabase;

  @override
  Future<List<ConductorGuardado>> misConductores() => conFallo(() async {
    final filas = await _supabase.rpc<List<dynamic>>('mis_conductores');
    return [
      for (final f in filas.cast<Map<String, dynamic>>())
        ConductorGuardado.desde(f),
    ];
  });

  @override
  Future<String> guardar(String solicitudId) => conFallo(
    () => _supabase.rpc<String>(
      'guardar_conductor',
      params: {'p_solicitud': solicitudId},
    ),
  );

  @override
  Future<void> quitar(String id) => conFallo(
    () => _supabase.rpc<void>('quitar_conductor', params: {'p_id': id}),
  );

  @override
  Future<List<Ficha>> buscar(String texto) => conFallo(() async {
    final filas = await _supabase.rpc<List<dynamic>>(
      'buscar_conductor',
      params: {'p_texto': texto},
    );
    return [for (final f in filas.cast<Map<String, dynamic>>()) Ficha.desde(f)];
  });

  @override
  Future<Permisos> permisos() => conFallo(() async {
    final id = _supabase.auth.currentUser?.id;
    if (id == null) {
      throw const PedidoFallido(
        MotivoFallo.sinSesion,
        'Tu sesión terminó. Sal y vuelve a entrar.',
      );
    }
    final fila = await _supabase
        .from('perfiles')
        .select('guardable, fichas_publicas(id)')
        .eq('id', id)
        .single();
    return Permisos(
      // Tener fila es tenerla activa.
      ficha: fila['fichas_publicas'] != null,
      guardarme: fila['guardable'] as bool,
    );
  });

  @override
  Future<void> permitir(Permiso permiso, {required bool si}) => conFallo(
    () => switch (permiso) {
      Permiso.ficha => _supabase.rpc<dynamic>(
        'activar_ficha',
        params: {'p_activa': si},
      ),
      Permiso.guardarme => _supabase.rpc<dynamic>(
        'permitir_guardarme',
        params: {'p_permitir': si},
      ),
    },
  );
}
