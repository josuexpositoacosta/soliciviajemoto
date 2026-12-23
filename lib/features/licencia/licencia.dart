import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/core/copia_local.dart';
import 'package:soliciviajemoto/core/red/apertura.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/features/licencia/licencia_copia.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';
import 'package:soliciviajemoto/features/uso/uso.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

enum EstadoLicencia {
  activa,
  desactivada,
  caducada,

  /// Solo en el teléfono: demasiado tiempo sin poder comprobarla.
  sinComprobar,
}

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

  Map<String, dynamic> aMapa() => {
    'estado': estado.name,
    'tipo': tipo.name,
    'dias_restantes': dias,
    'este_telefono': esteTelefono,
    'motivo': motivo,
  };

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
  new(this._supabase, [this._apertura]);

  final SupabaseClient _supabase;
  final Apertura? _apertura;

  @override
  Future<Licencia?> verificar() async {
    final id = _supabase.auth.currentUser?.id;
    if (id != null) {
      final junta = await _apertura?.tomar(ParteApertura.licencia, id);
      if (junta != null) {
        final datos = junta.datos as Map<String, dynamic>?;
        return datos == null ? null : Licencia.desde(datos);
      }
    }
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

/// Cómo acabó «Volver a comprobar».
enum Comprobacion { bien, sinRed, servidor }

/// La licencia del usuario con sesión: al momento la guardada en el teléfono, y después la del servidor.
///
/// Sin red vale la copia durante [CopiaLicencia.gracia]. El servidor sigue mandando: impide lo que necesita licencia
/// aunque la app no lo sepa.
class LicenciaControl extends AsyncNotifier<Licencia?> {
  /// Con la app abierta: apunta el paso del tiempo y repite la comprobación si la última falló.
  static const cadaCuanto = Duration(minutes: 5);

  /// Un conductor puede tener la app abierta días: se comprueba al menos una vez al día.
  static const _cadaDia = Duration(hours: 24);

  /// Lo que espera quien está mirando la pantalla.
  static const espera = Duration(seconds: 8);

  CopiaLicencia? _copia;
  bool _fallo = false;

  DateTime get _ahora => ref.read(relojProvider)();

  @override
  Future<Licencia?> build() async {
    final r = ref;
    final id = r.watch(usuarioConPerfilProvider);
    // Primero se registra el arranque: es lo que da la prueba la primera vez. Si se repite, se vuelve a comprobar.
    final registrado = r.watch(inicioRegistradoProvider.future);
    _copia = null;
    _fallo = false;
    if (id == null) return null;
    final reloj = Timer.periodic(cadaCuanto, (_) => _alPasarElTiempo(r, id));
    r.onDispose(reloj.cancel);

    final guardada = await _leer(id);
    if (!r.mounted) return null;
    if (guardada != null) {
      final copia = guardada.a(_ahora);
      _apuntar(id, copia);
      // Con la gracia agotada se intenta comprobar antes de cerrar el paso.
      if (!copia.agotada || !(copia.servidor?.valida ?? true)) {
        unawaited(
          Future(() async {
            await registrado;
            if (r.mounted) await _comprobar(r, id);
          }),
        );
        return copia.licencia;
      }
    }
    try {
      final l = await registrado
          .then((_) => ref.read(licenciaRepositorioProvider).verificar())
          .timeout(guardada == null ? SupabaseUso.espera * 2 : espera);
      if (!r.mounted) return null;
      _apuntar(id, CopiaLicencia.nueva(l, _ahora));
    } on Exception {
      if (!r.mounted) return null;
      _fallo = true;
      // Nunca se ha podido comprobar: la gracia empieza ahora.
      if (_copia == null) _apuntar(id, CopiaLicencia.nueva(null, _ahora));
    }
    return _copia?.licencia;
  }

  /// «Volver a comprobar» (P12): contesta en [espera] como mucho.
  Future<Comprobacion> volverAComprobar() async {
    final r = ref;
    final id = r.read(usuarioConPerfilProvider);
    if (id == null) return Comprobacion.sinRed;
    Future<Comprobacion> comprobar() async {
      // Si no está atada a este teléfono hay que registrarlo: es lo que la ata cuando el admin la soltó.
      final antes = _copia?.servidor;
      if (antes == null || !antes.esteTelefono) {
        try {
          await r.read(usoProvider).registrarInicio();
        } on Exception catch (e) {
          return _motivo(e);
        }
        if (!r.mounted) return Comprobacion.sinRed;
      }
      return await _comprobar(r, id);
    }

    return await comprobar().timeout(
      espera,
      onTimeout: () => Comprobacion.sinRed,
    );
  }

  Future<Comprobacion> _comprobar(Ref r, String id) async {
    try {
      final l = await r.read(licenciaRepositorioProvider).verificar();
      if (!r.mounted) return Comprobacion.bien;
      _fallo = false;
      _apuntar(id, CopiaLicencia.nueva(l, _ahora));
      state = AsyncData(_copia?.licencia);
      return Comprobacion.bien;
    } on Exception catch (e) {
      if (r.mounted) {
        _fallo = true;
        final copia = _copia?.a(_ahora);
        if (copia != null) _apuntar(id, copia);
        state = AsyncData(copia?.licencia);
      }
      return _motivo(e);
    }
  }

  static Comprobacion _motivo(Exception e) =>
      e is PostgrestException ? Comprobacion.servidor : Comprobacion.sinRed;

  void _alPasarElTiempo(Ref r, String id) {
    final copia = _copia?.a(_ahora);
    if (!r.mounted || copia == null) return;
    _apuntar(id, copia);
    if (_fallo || copia.agotada || copia.sinComprobar >= _cadaDia) {
      unawaited(_comprobar(r, id));
    }
  }

  Future<CopiaLicencia?> _leer(String id) async {
    final datos = await ref
        .read(copiaLocalProvider)
        .leer(id, ParteCopia.licencia);
    if (datos == null) return null;
    try {
      return CopiaLicencia.desde(datos);
    } on Object {
      // Guardada por otra versión de la app.
      return null;
    }
  }

  void _apuntar(String id, CopiaLicencia copia) {
    _copia = copia;
    unawaited(
      ref
          .read(copiaLocalProvider)
          .guardar(id, ParteCopia.licencia, copia.aMapa()),
    );
  }
}

/// Lo que deja hacer la licencia, según lo último que se sabe de ella.
extension LicenciaSabida on AsyncValue<Licencia?> {
  /// Se puede empezar algo nuevo. Sin respuesta (cargando o sin red) no se bloquea: el servidor ya lo impide.
  bool get vale => value?.valida ?? true;
}

final licenciaProvider = AsyncNotifierProvider<LicenciaControl, Licencia?>(
  LicenciaControl.new,
  retry: (_, _) => null,
);
