/// «Mi nivel» del conductor. Se consulta al entrar en ella (o si nunca se vio) y en Perfil si lo guardado es viejo; sin red vale lo guardado. Las cuentas, los km
/// y los nombres los manda el servidor.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/core/copia_local.dart';
import 'package:soliciviajemoto/core/fallos.dart';
import 'package:soliciviajemoto/core/hora_cuba.dart';
import 'package:soliciviajemoto/core/red/aviso_red.dart';
import 'package:soliciviajemoto/core/red/espera_red.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/features/funciones/funciones.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

/// Días sin viajes, los que hacen bajar y el día en que se baja.
typedef AvisoNivel = ({int dias, int limite, DateTime baja});

/// Lo que contesta `mi_nivel`. Las listas van por nivel: la del suyo es `lista[nivel - 1]`.
@immutable
class MiNivel {
  const new({
    required this.nivel,
    required this.nombres,
    required this.viajes,
    required this.invitados,
    required this.metasViajes,
    required this.metasInvitados,
    required this.km,
    required this.kmBase,
    required this.descuento,
    required this.ensena,
    this.aviso,
    this.vuelve,
    this.topeCliente,
  });

  /// null si no se entiende.
  static MiNivel? leer(Object? f) {
    if (f
        case {
          'nivel': final int nivel,
          'nombres': final List<dynamic> nombres,
          'metas': {
            'viajes': final List<dynamic> viajes,
            'invitados': final List<dynamic> invitados,
          },
          'km': final List<dynamic> km,
          'descuento': final List<dynamic> descuento,
        }
        when nivel >= 1 &&
            nivel <= 3 &&
            [nombres, viajes, invitados, km, descuento].every(
              (l) => l.length == 3,
            )) {
      int n(Object? v) => v is int ? v : 0;
      final vuelve = f['vuelve'];
      return MiNivel(
        nivel: nivel,
        nombres: [for (final x in nombres) '$x'],
        viajes: n(f['viajes']),
        invitados: n(f['invitados']),
        metasViajes: [for (final x in viajes) n(x)],
        metasInvitados: [for (final x in invitados) n(x)],
        km: [for (final x in km) n(x)],
        kmBase: f['km_base'] is int ? f['km_base'] as int : 10,
        descuento: [for (final x in descuento) n(x)],
        ensena: f['ensena'] != false,
        vuelve: vuelve is int && vuelve > nivel && vuelve <= 3 ? vuelve : null,
        topeCliente: switch (f['tope_cliente']) {
          final int tope when tope > 0 => tope,
          _ => null,
        },
        aviso: switch (f['aviso']) {
          {
            'dias': final int dias,
            'limite': final int limite,
            'baja': final String baja,
          }
              when nivel > 1 && DateTime.tryParse(baja) != null =>
            (dias: dias, limite: limite, baja: diaDeCuba(baja)),
          _ => null,
        },
      );
    }
    return null;
  }

  final int nivel;
  final List<String> nombres;
  final int viajes;
  final int invitados;
  final List<int> metasViajes;
  final List<int> metasInvitados;
  final List<int> km;
  final int kmBase;
  final List<int> descuento;

  /// Si su insignia sale en su ficha y en sus ofertas.
  final bool ensena;
  final AvisoNivel? aviso;

  /// El nivel que recupera con un viaje.
  final int? vuelve;

  /// Cuántos viajes al mes suman con el mismo cliente. null: todos.
  final int? topeCliente;

  String get nombre => nombres[nivel - 1];
}

@immutable
class Nivel {
  const new({
    this.datos,
    this.visto,
    this.cargando = false,
    this.fallo,
    this.porOcultar = false,
    this.cambiando = false,
    this.falloInsignia,
  });

  final MiNivel? datos;

  /// Cuándo llegó [datos].
  final DateTime? visto;
  final bool cargando;

  /// Por qué [datos] no es de ahora.
  final String? fallo;

  /// Apagó la insignia y el servidor aún no lo sabe.
  final bool porOcultar;

  /// Encendiéndola.
  final bool cambiando;
  final String? falloInsignia;

  bool get ensena => !porOcultar && (datos?.ensena ?? false);

  Nivel con({
    MiNivel? datos,
    DateTime? visto,
    bool? cargando,
    String? Function()? fallo,
    bool? porOcultar,
    bool? cambiando,
    String? Function()? falloInsignia,
  }) => Nivel(
    datos: datos ?? this.datos,
    visto: visto ?? this.visto,
    cargando: cargando ?? this.cargando,
    fallo: fallo == null ? this.fallo : fallo(),
    porOcultar: porOcultar ?? this.porOcultar,
    cambiando: cambiando ?? this.cambiando,
    falloInsignia: falloInsignia == null ? this.falloInsignia : falloInsignia(),
  );
}

/// Llama a una función de la base. main.dart pone la de verdad.
typedef ServidorNivel =
    Future<Object?> Function(String funcion, Map<String, dynamic> datos);

final servidorNivelProvider = Provider<ServidorNivel>(
  (ref) =>
      (_, _) async => null,
);

class NivelControl extends Notifier<Nivel> {
  Future<void> _leido = Future.value();

  /// Los cambios de la insignia van de uno en uno: apagar y encender seguidos no pueden llegar al revés.
  Future<void> _fila = Future.value();
  int _cambios = 0;
  EsperaRed? _espera;

  /// La respuesta de `mi_nivel` tal cual, para guardarla.
  Map<dynamic, dynamic>? _crudo;

  @override
  Nivel build() {
    final id = ref.watch(usuarioConPerfilProvider);
    final r = ref;
    r.onDispose(() => _espera?.dejar());
    _crudo = null;
    _leido = id == null ? Future.value() : _leer(r, id);
    return const Nivel();
  }

  /// Solo lo del teléfono, y manda lo que quedó por ocultar.
  Future<void> _leer(Ref r, String id) async {
    final copia = r.read(copiaLocalProvider);
    final guardado = await copia.leer(id, ParteCopia.nivel);
    final porOcultar = await copia.marcado(id, Marca.nivelPorOcultar);
    if (!r.mounted) return;
    final datos = guardado?['datos'];
    if (datos is Map) _crudo = datos;
    final visto = guardado?['visto'];
    state = state.con(
      datos: MiNivel.leer(datos),
      visto: visto is String ? DateTime.tryParse(visto) : null,
      porOcultar: porOcultar,
    );
    if (porOcultar) unawaited(_ocultar(id));
  }

  String? get _usuario => ref.read(usuarioConPerfilProvider);

  /// Con la función apagada no se gasta ni una consulta.
  Future<bool> _encendida(String id) async => Funciones.desde(
    await ref.read(almacenFuncionesProvider).funciones(id),
  ).niveles;

  String _porQue(Object e) =>
      ref.read(funcionesProvider.notifier).siSeApago(e) ??
      switch (e) {
        PostgrestException(code: '23514', :final message) => message,
        _ => Fallo.de(e).mensaje,
      };

  Future<void> _guardar(String id) async {
    final crudo = _crudo;
    final visto = state.visto;
    if (crudo == null || visto == null) return;
    await ref.read(copiaLocalProvider).guardar(id, ParteCopia.nivel, {
      'visto': visto.toIso8601String(),
      'datos': {...crudo, 'ensena': state.ensena},
    });
  }

  /// Al pintar el interruptor de la insignia: solo pregunta si nunca se vio.
  Future<void> alVer() async {
    await _leido;
    if (ref.mounted && state.datos == null) await abrir();
  }

  /// Lo que vale lo guardado para el cuadro del perfil.
  static const _vale = Duration(hours: 6);

  /// Al entrar en Perfil: solo pregunta si lo guardado tiene ya [_vale].
  Future<void> alEntrar() async {
    await _leido;
    if (!ref.mounted) return;
    final visto = state.visto;
    // En valor absoluto: un reloj atrasado no lo deja viejo para siempre.
    if (visto == null || ref.read(relojProvider)().difference(visto).abs() > _vale) {
      await abrir();
    }
  }

  /// Al entrar en «Mi nivel».
  Future<void> abrir() async {
    final id = _usuario;
    if (id == null || state.cargando) return;
    state = state.con(cargando: true, fallo: () => null);
    await _leido;
    if (!await _encendida(id)) {
      state = state.con(cargando: false);
      return;
    }
    if (state.porOcultar) await _ocultar(id);
    try {
      final respuesta = await ref.read(servidorNivelProvider)(
        'mi_nivel',
        const {},
      );
      if (!ref.mounted || _usuario != id) return;
      final datos = MiNivel.leer(respuesta);
      if (datos == null) {
        state = state.con(
          cargando: false,
          fallo: () => Fallo.servidor.mensaje,
        );
        return;
      }
      _crudo = respuesta! as Map;
      state = state.con(
        datos: datos,
        visto: ref.read(relojProvider)(),
        cargando: false,
      );
      await _guardar(id);
    } on Exception catch (e) {
      if (!ref.mounted) return;
      final fallo = _porQue(e);
      state = state.con(cargando: false, fallo: () => fallo);
    }
  }

  Future<void> _enFila(Future<void> Function() cambio) =>
      _fila = _fila.then((_) => cambio()).catchError((Object e) {
        debugPrint('No se pudo cambiar la insignia: $e');
      });

  Future<Object?> _mandar({required bool si}) => ref.read(
    servidorNivelProvider,
  )('ensenar_en_ficha', {'p_nivel': si});

  /// Apagar vale al momento, también sin red; encender necesita al servidor.
  Future<void> ensenar({required bool si}) async {
    final id = _usuario;
    if (id == null || state.cambiando) return;
    final copia = ref.read(copiaLocalProvider);
    final yaPendiente = state.porOcultar;
    final turno = ++_cambios;
    if (!si) {
      state = state.con(porOcultar: true, falloInsignia: () => null);
      // Antes de mandarlo: si la app se cierra, acaba apagada, que es lo que se vio.
      await copia.marcar(id, Marca.nivelPorOcultar, puesta: true);
      await _guardar(id);
      return await _ocultar(id);
    }
    state = state.con(cambiando: true, falloInsignia: () => null);
    await _enFila(() async {
      await copia.marcar(id, Marca.nivelPorOcultar, puesta: true);
      try {
        await _mandar(si: true);
        if (turno != _cambios) return;
        await copia.desmarcar(Marca.nivelPorOcultar);
        if (!ref.mounted) return;
        _crudo = {...?_crudo, 'ensena': true};
        state = state.con(
          datos: MiNivel.leer(_crudo),
          porOcultar: false,
          cambiando: false,
        );
        await _guardar(id);
      } on Exception catch (e) {
        // Rechazado: sigue como estaba. Sin respuesta, puede haber llegado: se manda apagar.
        final dudoso = e is! PostgrestException;
        if (!dudoso && !yaPendiente) {
          await copia.desmarcar(Marca.nivelPorOcultar);
        }
        if (!ref.mounted) return;
        final fallo = _porQue(e);
        state = state.con(
          cambiando: false,
          porOcultar: dudoso || yaPendiente,
          falloInsignia: () => fallo,
        );
        if (dudoso) _faltaRed(id);
      }
    });
  }

  Future<void> _ocultar(String id) => _enFila(() async {
    if (!ref.mounted || !state.porOcultar || _usuario != id) return;
    if (!await _encendida(id)) return;
    final turno = _cambios;
    try {
      await _mandar(si: false);
    } on Exception catch (e) {
      if (!ref.mounted) return;
      if (e is PostgrestException) {
        ref.read(funcionesProvider.notifier).siSeApago(e);
      } else {
        _faltaRed(id);
      }
      return;
    }
    if (!ref.mounted || turno != _cambios) return;
    _espera?.dejar();
    await ref.read(copiaLocalProvider).desmarcar(Marca.nivelPorOcultar);
    _crudo = _crudo == null ? null : {..._crudo!, 'ensena': false};
    state = state.con(datos: MiNivel.leer(_crudo), porOcultar: false);
    await _guardar(id);
  });

  void _faltaRed(String id) => (_espera ??= EsperaRed(
    vuelve: () => ref.read(avisoRedProvider).vuelve,
    ahora: ref.read(relojProvider),
    intentar: () {
      final ahora = _usuario;
      if (ahora != null) unawaited(_ocultar(ahora));
    },
  )).falto();
}

final nivelProvider = NotifierProvider<NivelControl, Nivel>(NivelControl.new);
