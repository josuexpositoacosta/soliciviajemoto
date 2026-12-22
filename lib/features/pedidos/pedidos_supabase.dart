import 'dart:async';

import 'package:soliciviajemoto/features/pedidos/pedido.dart';
import 'package:soliciviajemoto/features/pedidos/pedidos_repositorio.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// De un error de Supabase o de la red a un [PedidoFallido] con su mensaje para el usuario.
PedidoFallido falloDe(Object error) {
  if (error is PedidoFallido) return error;
  if (error is PostgrestException) {
    final mensaje = error.message;
    switch (error.code) {
      case 'PT404' || '404':
        return PedidoFallido(MotivoFallo.noExiste, mensaje);
      case 'PT409' || '409':
        return PedidoFallido(MotivoFallo.yaNoSePuede, mensaje);
      case '23514':
        // Los motivos de las funciones ya vienen para el usuario; los de una restricción de la tabla, no.
        return PedidoFallido(
          MotivoFallo.noValido,
          mensaje.contains('violates check')
              ? 'Revisa los datos: alguno no es correcto.'
              : mensaje,
        );
      case '42501' || 'PGRST301' || 'PGRST302' || 'PGRST303' || '401':
        return const PedidoFallido(
          MotivoFallo.sinSesion,
          'Tu sesión terminó. Sal y vuelve a entrar.',
        );
    }
    return const PedidoFallido(
      MotivoFallo.servidor,
      'El servidor no pudo responder. Inténtalo de nuevo en un momento.',
    );
  }
  return const PedidoFallido(
    MotivoFallo.sinRed,
    'Sin conexión. Revisa los datos o el Wi-Fi e inténtalo de nuevo.',
  );
}

class SupabasePedidos implements PedidosRepositorio {
  new(this._supabase);

  final SupabaseClient _supabase;

  /// Con mala conexión, mejor avisar y reintentar que esperar sin fin.
  static const espera = Duration(seconds: 20);

  Future<T> _hacer<T>(Future<T> Function() operacion) async {
    try {
      return await operacion().timeout(espera);
    } on Exception catch (e) {
      throw falloDe(e);
    }
  }

  Future<List<Map<String, dynamic>>> _filas(
    String funcion, [
    Map<String, dynamic>? datos,
  ]) => _hacer(() async {
    final filas = await _supabase.rpc<List<dynamic>>(funcion, params: datos);
    return filas.cast<Map<String, dynamic>>();
  });

  Future<void> _sinRespuesta(String funcion, Map<String, dynamic> datos) =>
      _hacer(() => _supabase.rpc<void>(funcion, params: datos));

  @override
  Future<PedidoCreado> pedirViaje(NuevoPedido p) async => PedidoCreado.desde(
    (await _filas('pedir_viaje', {
      'p_id': p.id,
      'p_lat': p.recogida.latitude,
      'p_lon': p.recogida.longitude,
      'p_ciudad': p.ciudad,
      'p_referencia': p.referencia,
      'p_destino': p.destino,
      'p_destino_lat': p.destinoPunto?.latitude,
      'p_destino_lon': p.destinoPunto?.longitude,
      'p_hora': p.hora?.toUtc().toIso8601String(),
      'p_tipo': p.tipo?.name,
      'p_nota': p.nota,
    })).first,
  );

  String get _yo {
    final id = _supabase.auth.currentUser?.id;
    if (id == null) {
      throw const PedidoFallido(
        MotivoFallo.sinSesion,
        'Tu sesión terminó. Sal y vuelve a entrar.',
      );
    }
    return id;
  }

  @override
  Future<Solicitud?> solicitudEnCurso() => _hacer(() async {
    // Un viaje asignado hace más de 12 h quedó olvidado: ya no se enseña.
    final hace12h = DateTime.now()
        .toUtc()
        .subtract(const Duration(hours: 12))
        .toIso8601String();
    final filas = await _supabase
        .from('solicitudes')
        .select(Solicitud.columnas)
        .eq('cliente_id', _yo)
        .or('estado.eq.abierta,and(estado.eq.asignada,recogida_en.gt.$hace12h)')
        // El enum va en orden: «abierta» antes que «asignada».
        .order('estado', ascending: true)
        .order('creada_en', ascending: false)
        .limit(1);
    return filas.isEmpty ? null : Solicitud.desde(filas.first);
  });

  @override
  Future<Solicitud?> solicitud(String id) => _hacer(() async {
    final fila = await _supabase
        .from('solicitudes')
        .select(Solicitud.columnas)
        .eq('id', id)
        .eq('cliente_id', _yo)
        .maybeSingle();
    return fila == null ? null : Solicitud.desde(fila);
  });

  @override
  Future<List<Oferta>> ofertasRecibidas(String solicitudId) async => [
    for (final f in await _filas('ofertas_recibidas', {
      'p_solicitud': solicitudId,
    }))
      Oferta.desde(f),
  ];

  @override
  Future<Viaje> aceptarOferta(String ofertaId) async {
    final filas = await _filas('aceptar_oferta', {'p_id': ofertaId});
    if (filas.isEmpty) {
      throw const PedidoFallido(
        MotivoFallo.servidor,
        'El servidor no pudo responder. Inténtalo de nuevo en un momento.',
      );
    }
    return Viaje.desde(filas.first);
  }

  @override
  Future<void> rechazarOfertas(String solicitudId) =>
      _sinRespuesta('rechazar_ofertas', {'p_solicitud': solicitudId});

  @override
  Future<void> cancelarSolicitud(String solicitudId) =>
      _sinRespuesta('cancelar_solicitud', {'p_id': solicitudId});

  @override
  Future<List<SolicitudCercana>> solicitudesCercanas() async => [
    for (final f in await _filas('solicitudes_cercanas'))
      SolicitudCercana.desde(f),
  ];

  @override
  Future<EstadoOferta> enviarOferta(NuevaOferta o) async {
    final filas = await _filas('enviar_oferta', {
      'p_id': o.id,
      'p_solicitud': o.solicitudId,
      'p_precio': o.precio,
      'p_moneda': o.moneda,
      'p_llega_min': o.llegaMin,
    });
    return EstadoOferta.values.byName(filas.first['estado'] as String);
  }

  @override
  Future<void> retirarOferta(String ofertaId) =>
      _sinRespuesta('retirar_oferta', {'p_id': ofertaId});

  @override
  Future<void> cancelarViaje(String solicitudId) =>
      _sinRespuesta('cancelar_viaje', {'p_id': solicitudId});

  @override
  Future<List<Viaje>> viajesActuales() async => [
    for (final f in await _filas('viaje_actual')) Viaje.desde(f),
  ];

  @override
  Future<void> terminarViaje(String solicitudId) =>
      _sinRespuesta('terminar_viaje', {'p_id': solicitudId});
}

/// Canales privados de Realtime: cada usuario solo puede escuchar el suyo.
class SupabaseAvisosPedidos implements AvisosPedidos {
  new(this._supabase);

  final SupabaseClient _supabase;

  @override
  Stream<Aviso> deCliente() =>
      _escuchar('cliente', const [TipoAviso.ofertas, TipoAviso.viaje]);

  @override
  Stream<Aviso> deConductor() =>
      _escuchar('conductor', const [TipoAviso.viaje]);

  Stream<Aviso> _escuchar(String parte, List<TipoAviso> eventos) {
    RealtimeChannel? canal;
    late final StreamController<Aviso> salida;
    void emitir(Aviso a) {
      if (!salida.isClosed) salida.add(a);
    }

    void abrir() {
      final id = _supabase.auth.currentUser?.id;
      if (id == null) return emitir(const Aviso(TipoAviso.caido));
      final nuevo = canal = _supabase.channel(
        '$parte:$id',
        opts: const RealtimeChannelConfig(private: true),
      );
      for (final evento in eventos) {
        nuevo.onBroadcast(
          event: evento.name,
          callback: (mensaje) => emitir(Aviso(evento, solicitudDe(mensaje))),
        );
      }
      // Tras un corte, el cliente de Supabase reconecta solo y vuelve a avisar con «subscribed».
      nuevo.subscribe(
        (estado, _) => emitir(
          Aviso(
            estado == RealtimeSubscribeStatus.subscribed
                ? TipoAviso.conectado
                : TipoAviso.caido,
          ),
        ),
      );
    }

    Future<void> cerrar() async {
      final abierto = canal;
      canal = null;
      unawaited(salida.close());
      if (abierto != null) await _supabase.removeChannel(abierto);
    }

    salida = StreamController<Aviso>(onListen: abrir, onCancel: cerrar);
    return salida.stream;
  }
}

/// El id de la solicitud en un mensaje de Realtime: `{event, type, payload: {solicitud}}`.
String? solicitudDe(Map<String, dynamic> mensaje) {
  final dentro = mensaje['payload'];
  final datos = dentro is Map ? dentro : mensaje;
  return datos['solicitud'] as String?;
}
