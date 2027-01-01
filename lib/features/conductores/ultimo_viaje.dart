import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/core/copia_local.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/features/pedidos/pedido.dart';
import 'package:soliciviajemoto/features/pedidos/pedido_en_curso.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';

/// Con quién fue el último viaje terminado. Sin su teléfono ni su chapa: guardarlos aquí se saltaría lo que él decide.
@immutable
class UltimoViaje {
  const new({
    required this.solicitud,
    required this.nombre,
    required this.cuando,
    this.tipo,
    this.marca,
    this.color,
  });

  factory desde(Map<String, dynamic> f) => UltimoViaje(
    solicitud: f['solicitud'] as String,
    nombre: f['nombre'] as String,
    cuando: DateTime.fromMillisecondsSinceEpoch(f['cuando'] as int),
    tipo: f['tipo'] == null ? null : TipoTransporte.desde(f['tipo'] as String),
    marca: f['marca'] as String?,
    color: f['color'] as String?,
  );

  /// Después ya no se propone guardarlo.
  static const vale = Duration(days: 7);

  final String solicitud;
  final String nombre;
  final DateTime cuando;
  final TipoTransporte? tipo;
  final String? marca;
  final String? color;

  bool caducado(DateTime ahora) => ahora.difference(cuando).abs() > vale;

  Map<String, dynamic> aMapa() => {
    'solicitud': solicitud,
    'nombre': nombre,
    'cuando': cuando.millisecondsSinceEpoch,
    'tipo': ?tipo?.name,
    'marca': ?marca,
    'color': ?color,
  };
}

/// Recuerda en el teléfono al conductor del último viaje, por si se quiere guardar más tarde. No pide nada: lo aprende del
/// viaje en curso cuando termina. Se olvida al guardarlo o al decir que no.
class UltimoViajeControl extends Notifier<UltimoViaje?> {
  /// El último que se guardó o se descartó: su viaje puede seguir en pantalla.
  String? _olvidado;

  @override
  UltimoViaje? build() {
    _olvidado = null;
    final id = ref.watch(usuarioConPerfilProvider);
    if (id == null) return null;
    unawaited(_leer(ref, id));
    ref.listen(todoEnCursoProvider, (_, todo) => _mirar(id, todo));
    return null;
  }

  Future<void> _leer(Ref r, String usuario) async {
    final datos = await r
        .read(copiaLocalProvider)
        .leer(usuario, ParteCopia.ultimoViaje);
    if (!r.mounted) return;
    if (datos != null && state == null) {
      try {
        final leido = UltimoViaje.desde(datos);
        if (leido.solicitud != _olvidado &&
            !leido.caducado(r.read(relojProvider)())) {
          state = leido;
        }
      } on Object {
        // Guardado por otra versión de la app.
      }
    }
    _mirar(usuario, r.read(todoEnCursoProvider));
  }

  void _mirar(String usuario, List<EnCurso> todo) {
    final e = todo
        .where((e) => e.solicitud.estado == EstadoSolicitud.completada)
        .firstOrNull;
    final viaje = e?.viaje;
    if (e == null || viaje == null) return;
    final id = e.solicitud.id;
    if (id == _olvidado || id == state?.solicitud) return;
    final nuevo = UltimoViaje(
      solicitud: id,
      nombre: viaje.nombre,
      cuando: ref.read(relojProvider)(),
      tipo: viaje.tipo,
      marca: viaje.marca,
      color: viaje.color,
    );
    state = nuevo;
    unawaited(
      ref
          .read(copiaLocalProvider)
          .guardar(usuario, ParteCopia.ultimoViaje, nuevo.aMapa()),
    );
  }

  /// Ya está guardado, o no lo quiere.
  void olvidar(String solicitud) {
    _olvidado = solicitud;
    if (state != null && state!.solicitud != solicitud) return;
    state = null;
    unawaited(ref.read(copiaLocalProvider).quitar(ParteCopia.ultimoViaje));
  }
}

final ultimoViajeProvider = NotifierProvider<UltimoViajeControl, UltimoViaje?>(
  UltimoViajeControl.new,
);
