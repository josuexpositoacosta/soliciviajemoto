import 'package:soliciviajemoto/features/cerca/ficha.dart';
import 'package:soliciviajemoto/features/conductores/conductores_repositorio.dart';
import 'package:soliciviajemoto/features/pedidos/pedidos_repositorio.dart';
import 'package:soliciviajemoto/features/pedidos/pedidos_supabase.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class SupabaseConductores implements ConductoresRepositorio {
  new(this._supabase);

  final SupabaseClient _supabase;

  @override
  Future<PaginaConductores> misConductores({
    String? antes,
    String? antesId,
  }) => conFallo(() async {
    final r = await _supabase.rpc<Map<String, dynamic>>(
      'mis_conductores_por_partes',
      params: {'p_antes': ?antes, 'p_antes_id': ?antesId},
    );
    return PaginaConductores([
      for (final f in r['conductores'] as List)
        ConductorGuardado.desde(f as Map<String, dynamic>),
    ], mas: r['mas'] as bool);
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
  Future<NumerosFicha> numeros(String ficha) => conFallo(() async {
    // La primera llamada solo la apunta en el tope; la segunda la enseña (docs/03-datos.md).
    for (var i = 0; i < 2; i++) {
      final numeros = await _supabase.rpc<Map<String, dynamic>>(
        'numeros_de_ficha',
        params: {'p_id': ficha},
      );
      if (numeros['contada'] == true) return NumerosFicha.desde(numeros);
    }
    throw const PedidoFallido(
      MotivoFallo.servidor,
      'El servidor no pudo responder. Inténtalo de nuevo en un momento.',
    );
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
        .select(
          'guardable, ficha_telefono, ficha_chapa, ficha_tarifa, tarifa, tarifa_moneda, tarifa_por, fichas_publicas(id)',
        )
        .eq('id', id)
        .single();
    return Permisos(
      // Tener fila es tenerla activa.
      ficha: fila['fichas_publicas'] != null,
      telefono: fila['ficha_telefono'] as bool,
      chapa: fila['ficha_chapa'] as bool,
      guardarme: fila['guardable'] as bool,
      verTarifa: fila['ficha_tarifa'] as bool,
      tarifa: Tarifa.desde({
        'importe': fila['tarifa'],
        'moneda': fila['tarifa_moneda'],
        'por': fila['tarifa_por'],
      }),
    );
  });

  @override
  Future<void> ponerTarifa(Tarifa? tarifa) => conFallo(
    () => _supabase.rpc<dynamic>(
      'poner_tarifa',
      params: {
        'p_importe': tarifa?.importe,
        'p_moneda': tarifa?.moneda,
        'p_por': tarifa?.por,
      },
    ),
  );

  @override
  Future<void> permitir(
    Permiso permiso, {
    required bool si,
    Permisos? viendo,
  }) => conFallo(
    () => switch (permiso) {
      Permiso.ficha => _supabase.rpc<dynamic>(
        'activar_ficha',
        params: {
          'p_activa': si,
          // Sin decirlo, los dos ocultos.
          if (si) ...{
            'p_telefono': viendo?.telefono ?? false,
            'p_chapa': viendo?.chapa ?? false,
          },
        },
      ),
      Permiso.telefono => _supabase.rpc<dynamic>(
        'ensenar_en_ficha',
        params: {'p_telefono': si},
      ),
      Permiso.chapa => _supabase.rpc<dynamic>(
        'ensenar_en_ficha',
        params: {'p_chapa': si},
      ),
      Permiso.tarifa => _supabase.rpc<dynamic>(
        'ensenar_en_ficha',
        params: {'p_tarifa': si},
      ),
      Permiso.guardarme => _supabase.rpc<dynamic>(
        'permitir_guardarme',
        params: {'p_permitir': si},
      ),
    },
  );
}
