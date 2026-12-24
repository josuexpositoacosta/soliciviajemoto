/// «Comprobar mi número» por SMS (docs/15). Apagado en el servidor, `abrir_app` no trae `numero`: no se enseña ni se pide
/// nada.
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/core/copia_local.dart';
import 'package:soliciviajemoto/core/red/apertura.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';
import 'package:soliciviajemoto/features/uso/uso.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

enum EstadoNumero {
  sinComprobar('sin_comprobar'),
  esperando('esperando'),
  otroNumero('otro_numero'),
  comprobado('comprobado'),
  enRevision('en_revision'),
  deOtraCuenta('de_otra_cuenta'),
  apagado('apagado'),

  /// Uno que esta versión aún no conoce.
  desconocido('');

  const new(this.clave);

  /// Como lo dice el servidor.
  final String clave;

  /// Hay que mandar el SMS, o se puede volver a mandar.
  bool get porMandar =>
      this == sinComprobar || this == esperando || this == otroNumero;

  /// Ya no hay nada que recordar.
  bool get resuelto => this == comprobado || this == apagado;
}

/// Lo que contestan `mi_numero` y `pedir_codigo_numero`, y `numero` dentro de `abrir_app`.
class Numero {
  const new({
    required this.estado,
    this.antes,
    this.texto,
    this.enviarA,
    this.sinLeer = false,
  });

  /// null si no dice nada.
  static Numero? desde(Object? dato) {
    if (dato is! Map<String, dynamic>) return null;
    final estado = dato['estado'];
    if (estado is! String) return null;
    final antes = dato['antes'];
    final texto = dato['texto'];
    final enviarA = dato['enviar_a'];
    return Numero(
      estado: EstadoNumero.values.firstWhere(
        (e) => e.clave == estado,
        orElse: () => EstadoNumero.desconocido,
      ),
      antes: antes is String ? DateTime.tryParse(antes) : null,
      texto: texto is String ? texto : null,
      enviarA: enviarA is String ? enviarA : null,
      sinLeer: dato['sin_leer'] == true,
    );
  }

  final EstadoNumero estado;

  /// Hasta cuándo puede trabajar sin hacerlo. Sin ella no se le pide.
  final DateTime? antes;

  /// El mensaje y a quién. Solo en memoria.
  final String? texto;
  final String? enviarA;

  /// El teléfono del administrador aún no ha leído sus mensajes.
  final bool sinLeer;

  /// Lo que se guarda para abrir sin red.
  Map<String, dynamic> aMapa() => {
    'estado': estado.clave,
    'antes': ?antes?.toIso8601String(),
  };
}

abstract class NumeroRepositorio {
  /// Lo que vino al abrir la app. `datos` null: no hay nada que decir. Todo null: esta vez no se sabe.
  Future<({Object? datos})?> alAbrir(String usuario);

  /// `mi_numero()`.
  Future<Map<String, dynamic>> miNumero();

  /// `pedir_codigo_numero()`: además, crea el código si hace falta.
  Future<Map<String, dynamic>> pedirCodigo();
}

class SupabaseNumeroRepositorio implements NumeroRepositorio {
  new(this._supabase, this._apertura);

  final SupabaseClient _supabase;
  final Apertura _apertura;

  @override
  Future<({Object? datos})?> alAbrir(String usuario) async {
    final parte = await _apertura.tomar(ParteApertura.numero, usuario);
    return parte == null ? null : (datos: parte.datos);
  }

  @override
  Future<Map<String, dynamic>> miNumero() => _llamar('mi_numero');

  @override
  Future<Map<String, dynamic>> pedirCodigo() => _llamar('pedir_codigo_numero');

  Future<Map<String, dynamic>> _llamar(String funcion) =>
      _supabase.rpc<Map<String, dynamic>>(funcion).timeout(SupabaseUso.espera);
}

class _SinNumero implements NumeroRepositorio {
  const new();

  @override
  Future<({Object? datos})?> alAbrir(String usuario) async => null;

  @override
  Future<Map<String, dynamic>> miNumero() async => const {'estado': 'apagado'};

  @override
  Future<Map<String, dynamic>> pedirCodigo() => miNumero();
}

final numeroRepositorioProvider = Provider<NumeroRepositorio>(
  (ref) => const _SinNumero(),
);

/// Lo que queda por hacer con el número del conductor, también sin red; null si nada.
class NumeroControl extends AsyncNotifier<Numero?> {
  /// La pantalla preguntó: lo de `abrir_app` ya es viejo.
  bool _preguntado = false;

  @override
  Future<Numero?> build() async {
    _preguntado = false;
    final id = ref.watch(usuarioConPerfilProvider);
    final rol = ref.watch(perfilProvider.select((p) => p.value?.rol));
    final registrado = ref.watch(inicioRegistradoProvider.future);
    // Los clientes no ven nada.
    if (id == null || rol != Rol.conductor) return null;
    final guardado = await ref
        .read(copiaLocalProvider)
        .leer(id, ParteCopia.numero);
    if (ref.mounted) unawaited(_abrir(id, registrado));
    return Numero.desde(guardado);
  }

  Future<void> _abrir(String id, Future<void> registrado) async {
    final ({Object? datos})? r;
    try {
      // Que lo guardado no pise lo que se sepa aquí.
      await future;
      await registrado;
      if (!ref.mounted) return;
      r = await ref.read(numeroRepositorioProvider).alAbrir(id);
    } on Exception {
      return;
    }
    if (r == null || !ref.mounted || _preguntado) return;
    _guardar(id, Numero.desde(r.datos));
  }

  /// Lo que acaba de contestar el servidor a la pantalla.
  void poner(Numero? numero) {
    final id = ref.read(usuarioConPerfilProvider);
    if (id == null) return;
    _preguntado = true;
    _guardar(id, numero);
  }

  void _guardar(String id, Numero? numero) {
    final copia = ref.read(copiaLocalProvider);
    final queda = numero == null || numero.estado.resuelto ? null : numero;
    if (queda == null) {
      unawaited(copia.quitar(ParteCopia.numero));
    } else {
      unawaited(copia.guardar(id, ParteCopia.numero, queda.aMapa()));
    }
    state = AsyncData(queda);
  }
}

final numeroProvider = AsyncNotifierProvider<NumeroControl, Numero?>(
  NumeroControl.new,
  retry: (_, _) => null,
);
