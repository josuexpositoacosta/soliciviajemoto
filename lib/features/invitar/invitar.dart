/// «Invitar»: el código propio, los invitados y el código de quien me invitó. Solo se consulta al entrar; sin red vale lo
/// guardado. Lo que el servidor mande de más se ignora.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/core/copia_local.dart';
import 'package:soliciviajemoto/core/fallos.dart';
import 'package:soliciviajemoto/core/red/aviso_red.dart';
import 'package:soliciviajemoto/core/red/espera_red.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/features/funciones/funciones.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

/// De dónde se baja la app. Aún no hay sitio: al tenerlo, se pone aquí y sale en la invitación.
const enlaceApp = '';

/// Lo que le llega a quien se invita. La app no manda nada: lo manda la persona.
String textoInvitar(String nombre, String codigo, {String enlace = enlaceApp}) {
  final conseguir = enlace.isEmpty
      ? 'Pídeme la app y te la paso.'
      : 'Descarga la app: $enlace .';
  return 'Hola, soy $nombre. Trabajo con SoliciViajeMoto. $conseguir Al registrarte, pon mi código: $codigo';
}

/// Quién me invitó y cómo va lo mío.
typedef Invitacion = ({
  String estado,
  String? causa,
  String? nombre,
  int? viajes,
  int? faltan,
  DateTime? hasta,
});

typedef Invitado = ({String? nombre, String estado, String? causa, int? faltan});

/// La primera meta: días gratis. Sin [faltan] ya lo ganó y no se repite.
typedef Gana = ({int meta, int dias, int? faltan});

/// La segunda meta: descuento. Sin [faltan] ni [tiene], llegó pero le falta el mínimo de viajes del mes.
typedef Descuento = ({int meta, int porciento, int? faltan, bool tiene});

/// Un premio ganado. [estado]: `en_espera`, `guardado`, `sumado` o `quitado`.
typedef Premio = ({int dias, String estado, DateTime? desde, DateTime? hasta});

/// El código puesto sin internet. Con [error], el servidor no lo quiso y ya no se manda solo.
typedef Pendiente = ({String codigo, String? error});

String? _texto(Object? v) => v is String ? v : null;
int? _entero(Object? v) => v is int ? v : null;
DateTime? _fecha(Object? v) => v is String ? DateTime.tryParse(v) : null;

Invitacion? leerInvitacion(Object? f) => f is Map && f['estado'] is String
    ? (
        estado: f['estado'] as String,
        causa: _texto(f['causa']),
        nombre: _texto(f['nombre']),
        viajes: _entero(f['viajes']),
        faltan: _entero(f['faltan']),
        hasta: _fecha(f['hasta']),
      )
    : null;

List<Invitado> _invitados(Object? filas) => [
  if (filas is List)
    for (final f in filas)
      if (f is Map && f['estado'] is String)
        (
          nombre: _texto(f['nombre']),
          estado: f['estado'] as String,
          causa: _texto(f['causa']),
          faltan: _entero(f['faltan']),
        ),
];

Gana? _gana(Object? f) => switch (f) {
  {'meta': final int meta, 'dias': final int dias} => (
    meta: meta,
    dias: dias,
    faltan: _entero(f['faltan']),
  ),
  _ => null,
};

Descuento? _descuento(Object? f) => switch (f) {
  {'meta': final int meta, 'porciento': final int porciento} => (
    meta: meta,
    porciento: porciento,
    faltan: _entero(f['faltan']),
    tiene: f['tiene'] == true,
  ),
  _ => null,
};

List<Premio> _premios(Object? filas) => [
  if (filas is List)
    for (final f in filas)
      if (f is Map && f['dias'] is int && f['estado'] is String)
        (
          dias: f['dias'] as int,
          estado: f['estado'] as String,
          desde: _fecha(f['desde']),
          hasta: _fecha(f['hasta']),
        ),
];

/// Lo que contesta `mis_referidos`.
@immutable
class MiInvitar {
  const new({
    required this.codigo,
    required this.cuentan,
    required this.filas,
    this.meInvito,
    this.ponerHasta,
    this.tras,
    this.gana,
    this.descuento,
    this.premios = const [],
  });

  /// null si no trae el código.
  static MiInvitar? leer(Object? f) {
    if (f is! Map || f['codigo'] is! String) return null;
    return MiInvitar(
      codigo: f['codigo'] as String,
      cuentan: _entero(f['cuentan']) ?? 0,
      meInvito: leerInvitacion(f['me_invito']),
      ponerHasta: _fecha(f['poner_hasta']),
      filas: _invitados(f['filas']),
      tras: f['tras'],
      gana: _gana(f['gana']),
      descuento: _descuento(f['descuento']),
      premios: _premios(f['premios']),
    );
  }

  final String codigo;
  final int cuentan;
  final Invitacion? meInvito;
  final DateTime? ponerHasta;
  final List<Invitado> filas;

  /// Con qué pedir las que siguen; null si no hay más.
  final Object? tras;

  /// Lo de los premios llega solo a conductores; sin ello, se ve como antes.
  final Gana? gana;
  final Descuento? descuento;

  /// El más nuevo primero.
  final List<Premio> premios;

  /// Con la página siguiente detrás.
  MiInvitar mas(Map<dynamic, dynamic> pagina) => MiInvitar(
    codigo: codigo,
    cuentan: cuentan,
    meInvito: meInvito,
    ponerHasta: ponerHasta,
    filas: [...filas, ..._invitados(pagina['filas'])],
    tras: pagina['tras'],
    gana: gana,
    descuento: descuento,
    premios: premios,
  );

  MiInvitar sinInvitacion() => MiInvitar(
    codigo: codigo,
    cuentan: cuentan,
    filas: filas,
    tras: tras,
    gana: gana,
    descuento: descuento,
    premios: premios,
  );
}

@immutable
class Invitar {
  const new({
    this.datos,
    this.visto,
    this.puesta,
    this.pendiente,
    this.cargando = false,
    this.fallo,
    this.pidiendoMas = false,
    this.falloMas,
  });

  final MiInvitar? datos;

  /// Cuándo llegó [datos].
  final DateTime? visto;

  /// Lo que contestó `poner_codigo`, antes de volver a pedir [datos].
  final Invitacion? puesta;
  final Pendiente? pendiente;
  final bool cargando;

  /// Por qué [datos] no es de ahora.
  final String? fallo;
  final bool pidiendoMas;
  final String? falloMas;

  Invitacion? get meInvito => puesta ?? datos?.meInvito;

  Invitar con({
    MiInvitar? datos,
    DateTime? visto,
    Invitacion? Function()? puesta,
    Pendiente? Function()? pendiente,
    bool? cargando,
    String? Function()? fallo,
    bool? pidiendoMas,
    String? Function()? falloMas,
  }) => Invitar(
    datos: datos ?? this.datos,
    visto: visto ?? this.visto,
    puesta: puesta == null ? this.puesta : puesta(),
    pendiente: pendiente == null ? this.pendiente : pendiente(),
    cargando: cargando ?? this.cargando,
    fallo: fallo == null ? this.fallo : fallo(),
    pidiendoMas: pidiendoMas ?? this.pidiendoMas,
    falloMas: falloMas == null ? this.falloMas : falloMas(),
  );
}

/// Llama a una función de la base. main.dart pone la de verdad.
typedef ServidorInvitar =
    Future<Object?> Function(String funcion, Map<String, dynamic> datos);

final servidorInvitarProvider = Provider<ServidorInvitar>(
  (ref) =>
      (_, _) async => null,
);

class InvitarControl extends Notifier<Invitar> {
  Future<void> _leido = Future.value();
  EsperaRed? _espera;

  @override
  Invitar build() {
    final id = ref.watch(usuarioConPerfilProvider);
    final r = ref;
    r.onDispose(() => _espera?.dejar());
    _leido = id == null ? Future.value() : _leer(r, id);
    return const Invitar();
  }

  /// Solo lo del teléfono: no gasta nada.
  Future<void> _leer(Ref r, String id) async {
    final copia = r.read(copiaLocalProvider);
    final guardado = await copia.leer(id, ParteCopia.invitar);
    final pendiente = await copia.leer(id, ParteCopia.invitarPendiente);
    if (!r.mounted) return;
    // Sin pisar lo que ya esté en marcha.
    state = state.con(
      datos: MiInvitar.leer(guardado?['datos']),
      visto: _fecha(guardado?['visto']),
      pendiente: () => switch (pendiente) {
        {'codigo': final String codigo} => (
          codigo: codigo,
          error: _texto(pendiente['error']),
        ),
        _ => null,
      },
    );
  }

  String? get _usuario => ref.read(usuarioConPerfilProvider);

  Future<Object?> _pedir(String funcion, [Map<String, dynamic>? datos]) =>
      ref.read(servidorInvitarProvider)(funcion, datos ?? const {});

  /// Con la función apagada no se gasta ni una consulta.
  Future<bool> _encendida(String id) async => Funciones.desde(
        await ref.read(almacenFuncionesProvider).funciones(id),
      ).referidos !=
      null;

  String _porQue(Object e) =>
      ref.read(funcionesProvider.notifier).siSeApago(e) ??
      switch (e) {
        // Los rechazos propios ya vienen escritos para la persona.
        PostgrestException(code: '23514' || 'PT409', :final message) => message,
        _ => Fallo.de(e).mensaje,
      };

  /// Al alta de un conductor: que al llegar al inicio se le pregunte una vez quién le invitó.
  Future<void> preguntarDespues() async {
    final id = _usuario;
    if (id == null || !await _encendida(id)) return;
    await ref
        .read(copiaLocalProvider)
        .marcar(id, Marca.preguntarInvito, puesta: true);
  }

  /// Al llegar al inicio. true: hay que preguntar quién le invitó. Si no, manda lo que quedó sin mandar.
  Future<bool> alEntrar() async {
    final id = _usuario;
    if (id == null) return false;
    final copia = ref.read(copiaLocalProvider);
    if (await copia.marcado(id, Marca.preguntarInvito)) {
      await copia.desmarcar(Marca.preguntarInvito);
      return await _encendida(id);
    }
    await enviarPendiente();
    return false;
  }

  Future<void> leido() => _leido;

  /// Al entrar en «Invitar».
  Future<void> abrir() async {
    final id = _usuario;
    if (id == null || state.cargando) return;
    state = state.con(cargando: true, fallo: () => null);
    await _leido;
    if (!await _encendida(id)) {
      state = state.con(cargando: false);
      return;
    }
    await enviarPendiente();
    try {
      final respuesta = await _pedir('mis_referidos');
      final datos = MiInvitar.leer(respuesta);
      if (!ref.mounted || _usuario != id) return;
      if (datos == null) {
        state = state.con(
          cargando: false,
          fallo: () => Fallo.servidor.mensaje,
        );
        return;
      }
      final visto = ref.read(relojProvider)();
      state = state.con(
        datos: datos,
        visto: visto,
        puesta: () => null,
        cargando: false,
        falloMas: () => null,
      );
      await ref.read(copiaLocalProvider).guardar(id, ParteCopia.invitar, {
        'visto': visto.toIso8601String(),
        'datos': respuesta,
      });
    } on Exception catch (e) {
      if (!ref.mounted) return;
      final fallo = _porQue(e);
      state = state.con(cargando: false, fallo: () => fallo);
    }
  }

  Future<void> mas() async {
    final antes = state.datos;
    if (antes == null || antes.tras == null || state.pidiendoMas) return;
    state = state.con(pidiendoMas: true, falloMas: () => null);
    try {
      final pagina = await _pedir('mis_referidos', {'p_tras': antes.tras});
      if (!ref.mounted) return;
      // Si entretanto se volvió a pedir todo, esta página ya no sigue a nada.
      state = state.con(
        datos: identical(state.datos, antes) && pagina is Map
            ? antes.mas(pagina)
            : null,
        pidiendoMas: false,
      );
    } on Exception catch (e) {
      if (!ref.mounted) return;
      final fallo = _porQue(e);
      state = state.con(pidiendoMas: false, falloMas: () => fallo);
    }
  }

  /// null = puesto, o guardado para cuando haya internet. Si no, lo que hay que decir.
  Future<String?> poner(String codigo) async {
    final id = _usuario;
    if (id == null) return null;
    final copia = ref.read(copiaLocalProvider);
    try {
      final respuesta = await _pedir('poner_codigo', {'p_codigo': codigo});
      if (respuesta is Map && respuesta['estado'] == 'no_existe') {
        final quedan = switch (respuesta['quedan']) {
          0 => ' Por hoy no quedan intentos: prueba mañana.',
          1 => ' Te queda 1 intento.',
          final int n => ' Te quedan $n intentos.',
          _ => '',
        };
        return 'No conocemos ese código. Míralo otra vez con quien te lo dio.$quedan';
      }
      final puesta = leerInvitacion(respuesta);
      if (puesta == null) return Fallo.servidor.mensaje;
      await copia.quitar(ParteCopia.invitarPendiente);
      _espera?.dejar();
      if (ref.mounted) {
        state = state.con(puesta: () => puesta, pendiente: () => null);
      }
      return null;
    } on Exception catch (e) {
      if (!ref.mounted) return null;
      if (e is PostgrestException || Fallo.de(e) != Fallo.red) return _porQue(e);
      await _dejarPendiente((codigo: codigo, error: null));
      (_espera ??= EsperaRed(
        vuelve: () => ref.read(avisoRedProvider).vuelve,
        ahora: ref.read(relojProvider),
        intentar: () => unawaited(enviarPendiente()),
      )).falto();
      return null;
    }
  }

  Future<void> _dejarPendiente(Pendiente pendiente) async {
    final id = _usuario;
    if (id == null) return;
    state = state.con(pendiente: () => pendiente);
    await ref.read(copiaLocalProvider).guardar(id, ParteCopia.invitarPendiente, {
      'codigo': pendiente.codigo,
      'error': ?pendiente.error,
    });
  }

  Future<void> enviarPendiente() async {
    await _leido;
    final id = _usuario;
    final pendiente = state.pendiente;
    if (id == null || pendiente == null || pendiente.error != null) return;
    if (!await _encendida(id)) return;
    final error = await poner(pendiente.codigo);
    if (error != null && ref.mounted) {
      await _dejarPendiente((codigo: pendiente.codigo, error: error));
    }
  }

  /// null = quitado. Si no, lo que hay que decir.
  Future<String?> quitar() async {
    try {
      await _pedir('quitar_codigo');
    } on Exception catch (e) {
      return _porQue(e);
    }
    if (!ref.mounted) return null;
    state = Invitar(
      datos: state.datos?.sinInvitacion(),
      visto: state.visto,
    );
    // Vuelve a saberse si aún puede poner otro.
    await abrir();
    return null;
  }
}

final invitarProvider = NotifierProvider<InvitarControl, Invitar>(
  InvitarControl.new,
);
