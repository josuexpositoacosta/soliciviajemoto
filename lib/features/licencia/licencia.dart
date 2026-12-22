import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';
import 'package:soliciviajemoto/features/uso/uso.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

enum EstadoLicencia { activa, desactivada, caducada }

enum TipoLicencia { prueba, suscripcion }

/// Lo que devuelve `verificar_licencia()`: estado efectivo, días que quedan y si es este teléfono.
class Licencia {
  const new({
    required this.estado,
    required this.tipo,
    required this.dias,
    this.esteTelefono = true,
    this.motivo,
  });

  factory desde(Map<String, dynamic> f) => Licencia(
    estado: EstadoLicencia.values.byName(f['estado'] as String),
    tipo: TipoLicencia.values.byName(f['tipo'] as String),
    dias: (f['dias_restantes'] as num?)?.toInt() ?? 0,
    esteTelefono: (f['este_telefono'] as bool?) ?? false,
    motivo: f['motivo'] as String?,
  );

  final EstadoLicencia estado;
  final TipoLicencia tipo;
  final int dias;
  final bool esteTelefono;
  final String? motivo;

  /// Se puede usar la app en este teléfono.
  bool get valida => estado == EstadoLicencia.activa && esteTelefono;

  /// Avisar en el inicio de que se acaba (7 días o menos).
  bool get porAcabar => valida && dias <= 7;
}

abstract class LicenciaRepositorio {
  /// null si aún no tiene licencia (p. ej. el primer arranque falló sin red).
  Future<Licencia?> verificar();
}

class SupabaseLicenciaRepositorio implements LicenciaRepositorio {
  new(this._supabase);

  final SupabaseClient _supabase;

  @override
  Future<Licencia?> verificar() async {
    final filas = await _supabase
        .rpc<List<dynamic>>(
          'verificar_licencia',
          params: {'p_instalacion_id': await SupabaseUso.instalacionId()},
        )
        .timeout(SupabaseUso.espera);
    if (filas.isEmpty) return null;
    return Licencia.desde(Map<String, dynamic>.from(filas.first as Map));
  }
}

final licenciaRepositorioProvider = Provider<LicenciaRepositorio>(
  (ref) =>
      throw UnimplementedError('licenciaRepositorioProvider sin configurar'),
);

/// La licencia del usuario con sesión. Primero se registra el arranque (que da la prueba la primera vez).
/// Sin red no bloquea: el servidor ya impide lo que hace falta licencia.
final licenciaProvider = FutureProvider<Licencia?>((ref) async {
  final id = ref.watch(usuarioConPerfilProvider);
  if (id == null) return null;
  await ref.watch(inicioRegistradoProvider.future);
  return await ref.read(licenciaRepositorioProvider).verificar();
}, retry: (_, _) => null);

/// «Volver a comprobar» (P12). Si la licencia no está atada a este teléfono hay que registrarlo de nuevo:
/// es lo que la ata cuando el admin la soltó. Si no, basta con consultarla (menos datos).
void volverAComprobarLicencia(WidgetRef ref) {
  final l = ref.read(licenciaProvider).value;
  if (l == null || !l.esteTelefono) ref.invalidate(inicioRegistradoProvider);
  ref.invalidate(licenciaProvider);
}
