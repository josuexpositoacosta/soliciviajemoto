import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/core/copia_local.dart';
import 'package:soliciviajemoto/core/red/apertura.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/features/licencia/licencia_copia.dart';
import 'package:soliciviajemoto/features/pago/en_espera.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';
import 'package:soliciviajemoto/features/uso/mi_uso.dart';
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
    this.causa,
    this.pagarAntes,
    this.cobroDesde,
    this.espera,
    this.horaMal = false,
  });

  /// Lo que no se conozca no rompe: un estado nuevo cuenta como pausa.
  factory desde(Map<String, dynamic> f) => Licencia(
    estado:
        EstadoLicencia.values.asNameMap()[f['estado']] ??
        EstadoLicencia.desactivada,
    tipo: TipoLicencia.values.asNameMap()[f['tipo']] ?? TipoLicencia.prueba,
    dias: (f['dias_restantes'] as num?)?.toInt() ?? 0,
    esteTelefono: (f['este_telefono'] as bool?) ?? false,
    motivo: f['motivo'] as String?,
    causa: f['causa'] as String?,
    pagarAntes: _fecha(f['pagar_antes']),
    cobroDesde: _fecha(f['cobro_desde']),
    espera: EnEspera.desde(f['espera']),
  );

  static DateTime? _fecha(Object? v) =>
      v is String ? DateTime.tryParse(v) : null;

  final EstadoLicencia estado;
  final TipoLicencia tipo;
  final int dias;
  final bool esteTelefono;
  final String? motivo;

  /// Por qué está en pausa, según el servidor.
  final String? causa;

  /// Hasta cuándo hay para pagar. Sin ella no hay cuenta atrás: es gratis, o aún falta.
  final DateTime? pagarAntes;

  /// Desde cuándo se empieza a cobrar, si se avisa.
  final DateTime? cobroDesde;

  /// En qué está su pago sin cerrar, si lo tiene. Por sí solo no deja trabajar: eso lo dicen [estado] y [pagarAntes].
  final EnEspera? espera;

  /// Solo en el teléfono, con [EstadoLicencia.sinComprobar]: su hora no cuadra con el tiempo que ha pasado.
  final bool horaMal;

  Map<String, dynamic> aMapa() => {
    'estado': estado.name,
    'tipo': tipo.name,
    'dias_restantes': dias,
    'este_telefono': esteTelefono,
    'motivo': motivo,
    'causa': ?causa,
    'pagar_antes': ?pagarAntes?.toIso8601String(),
    'cobro_desde': ?cobroDesde?.toIso8601String(),
    'espera': ?espera?.aMapa(),
  };

  /// La causa de la pausa; null si no está en pausa. Lo guardado por una versión anterior no la trae y se deduce.
  String? get enPausaPor => switch (estado) {
    EstadoLicencia.caducada => causa ?? 'sin_pagar',
    EstadoLicencia.desactivada => causa ?? 'bloqueado',
    EstadoLicencia.activa || EstadoLicencia.sinComprobar => null,
  };

  /// Se puede usar la app en este teléfono.
  bool get valida => estado == EstadoLicencia.activa && esteTelefono;

  /// El servidor busca su pago: trabaja mientras tanto y no se le pide que pague.
  bool get esperando =>
      valida && (espera?.loTiene ?? false) && !espera!.enPausa;

  /// Trabaja con los días que le quedan, y después ese pago lo deja en pausa si no se aclara.
  bool get porAclarar => esperando && espera!.pausa != null;

  /// El texto que manda el servidor para quien está en pausa por su pago. null: no manda ninguno.
  String? get porSuPago {
    final texto = motivo?.trim() ?? '';
    return texto.isEmpty ||
            !const {'sin_pagar', 'pago_en_revision'}.contains(enPausaPor)
        ? null
        : texto.endsWith('.')
        ? texto
        : '$texto.';
  }

  /// Ya puede pagar lo que le toca.
  bool sePaga(DateTime ahora) {
    final cobro = cobroDesde;
    return pagarAntes != null && (cobro == null || !ahora.isBefore(cobro));
  }

  /// Se sabe desde cuándo se cobra y aún no ha llegado el día: quien toca «Pagar mi plan» paga por adelantado.
  bool antesDelCobro(DateTime ahora) =>
      cobroDesde != null && ahora.isBefore(cobroDesde!);

  /// Hay algo de pago que avisar. Lo decide el servidor: mientras no manda fechas ni busca un pago, no se dice nada.
  bool get porAvisar =>
      valida && (pagarAntes != null || cobroDesde != null || esperando);
}

abstract class LicenciaRepositorio {
  /// null si aún no tiene licencia (p. ej. el primer arranque falló sin red).
  Future<Licencia?> verificar();

  /// `mi_uso()`: lo que se le cuenta al conductor.
  Future<MiUso> miUso();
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

  @override
  Future<MiUso> miUso() async => MiUso.desde(
    await _supabase
        .rpc<Map<String, dynamic>>('mi_uso')
        .timeout(SupabaseUso.espera),
  );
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

  /// La del teléfono, sin corregir: es la que [CopiaLicencia] compara con el contador.
  DateTime get _ahora => delTelefono(ref.read(relojProvider)());

  Future<Arranque?> _arranque() => ref.read(arranqueProvider)();

  @override
  Future<Licencia?> build() async {
    final r = ref;
    final id = r.watch(usuarioConPerfilProvider);
    // Primero se registra el arranque: es lo que da la prueba la primera vez. Si se repite, se vuelve a comprobar.
    final registrado = r.watch(inicioRegistradoProvider.future);
    _copia = null;
    _fallo = false;
    if (id == null) return null;
    final reloj = Timer.periodic(
      cadaCuanto,
      (_) => unawaited(_alPasarElTiempo(r, id)),
    );
    r.onDispose(reloj.cancel);

    final guardada = await _leer(id);
    if (!r.mounted) return null;
    if (guardada != null) {
      final arranque = await _arranque();
      if (!r.mounted) return null;
      final copia = guardada.a(_ahora, arranque);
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
      final arranque = await _arranque();
      if (!r.mounted) return null;
      _apuntar(id, CopiaLicencia.nueva(l, _ahora, arranque));
    } on Exception {
      if (!r.mounted) return null;
      _fallo = true;
      // Nunca se ha podido comprobar: la gracia empieza ahora.
      if (_copia == null) {
        final arranque = await _arranque();
        if (!r.mounted) return null;
        _apuntar(id, CopiaLicencia.nueva(null, _ahora, arranque));
      }
    }
    return _copia?.licencia;
  }

  /// «Volver a comprobar» (P12): contesta en [espera] como mucho.
  Future<Comprobacion> volverAComprobar() async {
    final r = ref;
    // La pantalla de pago lo pide al cerrarse, quizá cuando la app ya se está cerrando.
    if (!r.mounted) return Comprobacion.sinRed;
    final id = r.read(usuarioConPerfilProvider);
    if (id == null) return Comprobacion.sinRed;
    Future<Comprobacion> comprobar() async {
      // Si no está atada a este teléfono hay que registrarlo: es lo que la ata cuando el admin la soltó.
      final antes = _copia?.servidor;
      // Tras actualizar, el registro es lo que le dice al servidor la versión nueva.
      if (antes == null || !antes.esteTelefono || antes.causa == 'version') {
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

  /// El servidor acaba de contestar que busca el pago de [usuario]. Se apunta en la copia por si la red se va antes de volver a
  /// comprobar: sin esto, al llegar la fecha el teléfono lo pondría en pausa solo. No cambia lo que se ve ahora, no alarga la
  /// gracia y no levanta ninguna pausa: eso lo dice el servidor.
  void apuntarEspera(String usuario, EnEspera espera) {
    if (!ref.mounted || ref.read(usuarioConPerfilProvider) != usuario) return;
    final copia = _copia;
    if (copia != null) _apuntar(usuario, copia.conEspera(espera));
  }

  Future<Comprobacion> _comprobar(Ref r, String id) async {
    try {
      final l = await r.read(licenciaRepositorioProvider).verificar();
      if (!r.mounted) return Comprobacion.bien;
      final arranque = await _arranque();
      if (!r.mounted) return Comprobacion.bien;
      _fallo = false;
      _apuntar(id, CopiaLicencia.nueva(l, _ahora, arranque));
      state = AsyncData(_copia?.licencia);
      return Comprobacion.bien;
    } on Exception catch (e) {
      if (r.mounted) {
        _fallo = true;
        final arranque = await _arranque();
        if (!r.mounted) return _motivo(e);
        final copia = _copia?.a(_ahora, arranque);
        if (copia != null) _apuntar(id, copia);
        state = AsyncData(copia?.licencia);
      }
      return _motivo(e);
    }
  }

  static Comprobacion _motivo(Exception e) =>
      e is PostgrestException ? Comprobacion.servidor : Comprobacion.sinRed;

  Future<void> _alPasarElTiempo(Ref r, String id) async {
    if (!r.mounted) return;
    final arranque = await _arranque();
    if (!r.mounted) return;
    final copia = _copia?.a(_ahora, arranque);
    if (copia == null) return;
    _apuntar(id, copia);
    // Si la hora no cuadra se aclara cuanto antes con el servidor, sin parar a nadie.
    if (_fallo ||
        copia.agotada ||
        !copia.horaCuadra ||
        copia.sinComprobar >= _cadaDia) {
      await _comprobar(r, id);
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
