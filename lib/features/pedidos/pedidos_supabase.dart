import 'dart:async';

import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/core/fallos.dart';
import 'package:soliciviajemoto/core/red/apertura.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/features/funciones/funciones.dart';
import 'package:soliciviajemoto/features/pedidos/canal_persistente.dart';
import 'package:soliciviajemoto/features/pedidos/domicilio.dart';
import 'package:soliciviajemoto/features/pedidos/pedido.dart';
import 'package:soliciviajemoto/features/pedidos/pedidos_repositorio.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// De un error de Supabase o de la red a un [PedidoFallido] con su mensaje para el usuario.
PedidoFallido falloDe(Object error) {
  if (error is PedidoFallido) return error;
  if (error is PostgrestException) {
    final mensaje = error.message;
    final campo = switch (error.details) {
      final String campo => campo,
      _ => null,
    };
    switch (error.code) {
      case 'PT404' || '404':
        return PedidoFallido(MotivoFallo.noExiste, mensaje);
      case 'PT409' || '409':
        return PedidoFallido(
          MotivoFallo.yaNoSePuede,
          mensaje,
          campo: campo,
          minutos: int.tryParse(error.hint ?? ''),
        );
      case '23514':
        // Los motivos de las funciones ya vienen para el usuario; los de una restricción de la tabla, no.
        return PedidoFallido(
          MotivoFallo.noValido,
          mensaje.contains('violates check')
              ? 'Revisa los datos: alguno no es correcto.'
              : mensaje,
          faltaPrecio: error.details == 'falta_precio',
          campo: campo,
        );
      case codigoApagada:
        return const PedidoFallido(MotivoFallo.apagada, yaNoEsta);
      case 'PGRST303':
        return PedidoFallido(MotivoFallo.sinSesion, Fallo.fecha.mensaje);
      case '42501' || 'PGRST301' || 'PGRST302' || '401':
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
  return PedidoFallido(
    MotivoFallo.sinRed,
    Fallo.de(error) == Fallo.fecha
        ? Fallo.fecha.mensaje
        : 'Sin conexión. Revisa los datos o el Wi-Fi e inténtalo de nuevo.',
  );
}

/// Con mala conexión, mejor avisar y reintentar que esperar sin fin.
const esperaServidor = Duration(seconds: 20);

/// [operacion] con el tope de espera; lo que falle sale como [PedidoFallido].
Future<T> conFallo<T>(Future<T> Function() operacion) async {
  try {
    return await operacion().timeout(esperaServidor);
  } on Exception catch (e) {
    throw falloDe(e);
  }
}

RespuestaEntrega leerEntrega(Map<String, dynamic> r) => switch (r['estado']) {
  'codigo_mal' => (
    entrega: null,
    en: null,
    quedan: (r['quedan'] as num?)?.toInt() ?? 0,
  ),
  final estado => (
    // Algo que esta app no conozca está cerrado igual, pero no se da por comprobado.
    entrega: estado == Entrega.entregado.clave
        ? Entrega.entregado
        : Entrega.porAclarar,
    en: DateTime.tryParse('${r['en']}')?.toLocal(),
    quedan: 0,
  ),
};

class SupabasePedidos implements PedidosRepositorio {
  new(this._supabase, [this._apertura]);

  final SupabaseClient _supabase;
  final Apertura? _apertura;

  /// El servidor aún no sabe avisar de un conductor sin señal: en lo que dure la app, se acepta como antes.
  bool _sinPregunta = false;

  Future<List<Map<String, dynamic>>> _filas(
    String funcion, [
    Map<String, dynamic>? datos,
  ]) => conFallo(() async {
    _alLlamar(funcion);
    final filas = await _supabase.rpc<List<dynamic>>(funcion, params: datos);
    return filas.cast<Map<String, dynamic>>();
  });

  Future<void> _sinRespuesta(String funcion, Map<String, dynamic> datos) =>
      conFallo(() {
        _alLlamar(funcion);
        return _supabase.rpc<void>(funcion, params: datos);
      });

  /// Lo que se cambia deja viejo lo que llegó al abrir la app.
  void _alLlamar(String funcion) {
    final viejas = switch (funcion) {
      'pedir_viaje' ||
      'pedir_domicilio' ||
      'aceptar_oferta' ||
      'cancelar_solicitud' => const [
        ParteApertura.solicitud,
        ParteApertura.acordados,
      ],
      'cancelar_viaje' ||
      'terminar_viaje' ||
      'recogido' ||
      'entregar' => const [
        ParteApertura.solicitud,
        ParteApertura.acordados,
        ParteApertura.viajes,
        ParteApertura.dia,
      ],
      'enviar_oferta' => const [
        ParteApertura.viajes,
        ParteApertura.solicitudes,
      ],
      'retirar_oferta' => const [ParteApertura.solicitudes],
      'apuntar_cobrado' => const [ParteApertura.dia],
      _ => const <ParteApertura>[],
    };
    for (final p in viejas) {
      _apertura?.olvidar(p);
    }
  }

  /// Lo del conductor que llegó al abrir la app. null = hay que pedirlo aparte: ya se dio, no venía o la apertura falló.
  Future<({Object datos, DateTime hora})?> _alAbrir(ParteApertura parte) async {
    final apertura = _apertura;
    if (apertura == null) return null;
    try {
      final r = await apertura.tomar(parte, _yo).timeout(esperaServidor);
      if (r?.datos case final datos?) return (datos: datos, hora: r!.hora);
    } on TimeoutException catch (e) {
      // Colgada: no se le suma otra espera igual.
      throw falloDe(e);
    } on Exception {
      apertura.olvidar(parte);
    }
    return null;
  }

  static Iterable<Map<String, dynamic>> _lista(Object? filas) =>
      (filas! as List).cast<Map<String, dynamic>>();

  @override
  Future<PedidoCreado> pedirViaje(NuevoPedido p) async => PedidoCreado.desde(
    (await _filas(p.domicilio == null ? 'pedir_viaje' : 'pedir_domicilio', {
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
      'p_ficha': ?p.ficha,
      'p_domicilio': ?p.domicilio?.aMapa(),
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
  Future<List<Solicitud>> solicitudesEnCurso() => conFallo(() async {
    final junta = await _apertura?.tomar(ParteApertura.solicitud, _yo);
    if (junta != null) {
      final otras = await _apertura?.tomar(ParteApertura.acordados, _yo);
      final todas = [
        for (final f in [?junta.datos, ..._lista(otras?.datos ?? const [])])
          Solicitud.desde(f as Map<String, dynamic>),
      ];
      // Solo el pedido abierto: o no hay acordados, o es un servidor que no los cuenta. Se pregunta.
      if (todas.length != 1 || todas.single.estado != EstadoSolicitud.abierta) {
        return todas;
      }
    }
    // Un viaje asignado hace más de 12 h quedó olvidado: ya no se enseña.
    final hace12h = ahoraDeVerdad()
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
        // shortcut: sin el tope de acordados del servidor nuevo podría haber más, paginar si alguien pasa de 20.
        .limit(20);
    return [for (final f in filas) Solicitud.desde(f)];
  });

  @override
  Future<Solicitud?> solicitud(String id) => conFallo(() async {
    final fila = await _supabase
        .from('solicitudes')
        .select(Solicitud.columnasConConductor)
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
  Future<Viaje> aceptarOferta(
    String ofertaId, {
    bool aunqueNoSeVea = false,
  }) async {
    final filas = await conFallo(() async {
      _alLlamar('aceptar_oferta');
      Future<List<dynamic>> llamar(Map<String, dynamic> mas) =>
          _supabase.rpc<List<dynamic>>(
            'aceptar_oferta',
            params: {'p_id': ofertaId, ...mas},
          );
      if (_sinPregunta) return await llamar(const {});
      try {
        return await llamar({'p_sin_senal': aunqueNoSeVea});
      } on PostgrestException catch (e) {
        if (e.code != 'PGRST202') rethrow;
        _sinPregunta = true;
        return await llamar(const {});
      }
    });
    if (filas.isEmpty) {
      throw const PedidoFallido(
        MotivoFallo.servidor,
        'El servidor no pudo responder. Inténtalo de nuevo en un momento.',
      );
    }
    return Viaje.desde(filas.first as Map<String, dynamic>);
  }

  @override
  Future<void> rechazarOfertas(String solicitudId, Iterable<String> ofertas) =>
      _sinRespuesta('rechazar_ofertas', {
        'p_solicitud': solicitudId,
        'p_ofertas': ofertas.toList(),
      });

  @override
  Future<void> cancelarSolicitud(String solicitudId) =>
      _sinRespuesta('cancelar_solicitud', {'p_id': solicitudId});

  @override
  Future<SolicitudesAlAbrir?> solicitudesAlAbrir() async {
    final junta = await _alAbrir(ParteApertura.solicitudes);
    if (junta == null) return null;
    return switch (junta.datos) {
      {
        'desde': [final num lat, final num lon],
        'filas': final List<dynamic> f,
      } =>
        (
          lista: [
            for (final s in _lista(f))
              SolicitudCercana.desde(s, pedida: junta.hora),
          ],
          desde: LatLng(lat.toDouble(), lon.toDouble()),
        ),
      _ => (lista: null, desde: null),
    };
  }

  @override
  Future<List<SolicitudCercana>> solicitudesCercanas({String? tras}) async {
    final pedida = DateTime.now();
    return [
      for (final f in await _filas('solicitudes_cercanas', {'p_tras': ?tras}))
        // La propia respuesta pudo poner el reloj en hora.
        SolicitudCercana.desde(f, pedida: deVerdad(pedida)),
    ];
  }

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
  Future<void> cancelarViaje(String solicitudId, {MotivoNoLlevar? motivo}) =>
      _sinRespuesta('cancelar_viaje', {
        'p_id': solicitudId,
        'p_motivo': ?motivo?.clave,
      });

  @override
  Future<DateTime?> recogido(String solicitudId, {required Duration hace}) =>
      conFallo(() async {
        _alLlamar('recogido');
        final hora = await _supabase.rpc<String?>(
          'recogido',
          params: {'p_id': solicitudId, 'p_hace_s': hace.inSeconds},
        );
        return hora == null ? null : DateTime.parse(hora).toLocal();
      });

  @override
  Future<RespuestaEntrega> entregar(
    String solicitudId, {
    String? codigo,
    MotivoSinCodigo? motivo,
    Duration? hace,
  }) => conFallo(() async {
    _alLlamar('entregar');
    final r = await _supabase.rpc<Map<String, dynamic>>(
      'entregar',
      params: {
        'p_id': solicitudId,
        'p_codigo': ?codigo,
        'p_motivo': ?motivo?.clave,
        'p_hace_s': ?hace?.inSeconds,
      },
    );
    return leerEntrega(r);
  });

  @override
  Future<void> dineroDevuelto(
    String solicitudId, {
    required bool devuelto,
    required Duration hace,
  }) => _sinRespuesta('dinero_devuelto', {
    'p_id': solicitudId,
    'p_devuelto': devuelto,
    'p_hace_s': hace.inSeconds,
  });

  @override
  Future<DateTime> yaLlegue(String solicitudId) => conFallo(() async {
    final hora = await _supabase.rpc<String>(
      'ya_llegue',
      params: {'p_id': solicitudId},
    );
    return DateTime.parse(hora).toLocal();
  });

  @override
  Future<List<Ganado>> miDia() async {
    final junto = await _alAbrir(ParteApertura.dia);
    return [
      for (final f
          in junto == null ? await _filas('mi_dia') : _lista(junto.datos))
        Ganado.desde(f),
    ];
  }

  @override
  Future<void> apuntarCobrado(
    String solicitudId,
    double importe,
    String moneda,
  ) => _sinRespuesta('apuntar_cobrado', {
    'p_id': solicitudId,
    'p_importe': importe,
    'p_moneda': moneda,
  });

  @override
  Future<OpcionesConductor?> opcionesAlAbrir() async {
    try {
      final r = await _apertura
          ?.tomar(ParteApertura.permisos, _yo)
          .timeout(esperaServidor);
      // Sin nada dentro: puede todo.
      return r == null
          ? null
          : OpcionesConductor.desde(r.datos as Map<String, dynamic>?);
    } on Exception {
      // Vale lo guardado; el servidor manda igualmente.
      return null;
    }
  }

  @override
  Future<List<Viaje>> viajesActuales() async {
    final junto = await _alAbrir(ParteApertura.viajes);
    return [
      for (final f
          in junto == null ? await _filas('viaje_actual') : _lista(junto.datos))
        Viaje.desde(f),
    ];
  }

  @override
  Future<void> terminarViaje(String solicitudId) =>
      _sinRespuesta('terminar_viaje', {'p_id': solicitudId});
}

/// Canales privados de Realtime: cada usuario solo puede escuchar el suyo.
class SupabaseAvisosPedidos implements AvisosPedidos {
  new(this._supabase);

  final SupabaseClient _supabase;

  @override
  Stream<Aviso> deCliente() => _escuchar('cliente', const [
    TipoAviso.ofertas,
    TipoAviso.viaje,
    TipoAviso.posicion,
  ]);

  @override
  Stream<Aviso> deConductor() => _escuchar('conductor', const [
    TipoAviso.viaje,
    TipoAviso.pedido,
    TipoAviso.auxilio,
    TipoAviso.auxilioPosicion,
  ]);

  Stream<Aviso> _escuchar(String parte, List<TipoAviso> eventos) {
    late final StreamController<Aviso> salida;
    void emitir(Aviso a) {
      if (!salida.isClosed) salida.add(a);
    }

    CanalAbierto? abrir(
      void Function(RealtimeSubscribeStatus, Object?) alCambiar,
    ) {
      final sesion = _supabase.auth.currentSession;
      if (sesion == null) return null;
      // El canal es privado: que entre con la sesión de ahora, no con una de antes de renovarla. No usa la red.
      unawaited(_supabase.realtime.setAuth(sesion.accessToken));
      final canal = _supabase.channel(
        '$parte:${sesion.user.id}',
        opts: const RealtimeChannelConfig(private: true),
      );
      for (final evento in eventos) {
        canal.onBroadcast(
          event: evento.evento,
          callback: (mensaje) => emitir(avisoDe(evento, mensaje)),
        );
      }
      canal.subscribe(alCambiar);
      return _CanalSupabase(_supabase.realtime, canal);
    }

    final canal = CanalPersistente(
      abrir: abrir,
      emitir: (tipo) => emitir(Aviso(tipo)),
    );
    salida = StreamController<Aviso>(
      onListen: canal.empezar,
      onCancel: () {
        unawaited(salida.close());
        return canal.terminar();
      },
    );
    return salida.stream;
  }
}

class _CanalSupabase implements CanalAbierto {
  const new(this._realtime, this._canal);

  final RealtimeClient _realtime;
  final RealtimeChannel _canal;

  @override
  bool get conexionAbierta => _realtime.isConnected;

  @override
  Future<void> cerrar() => _realtime.removeChannel(_canal);

  @override
  Future<void> cortarConexion() => _realtime.disconnect();
}

Aviso avisoDe(TipoAviso tipo, Map<String, dynamic> mensaje) => Aviso(
  tipo,
  solicitudDe(mensaje),
  puntoDe(mensaje),
  _datosDe(mensaje)['mano'] == true,
);

/// El id de la solicitud en un mensaje de Realtime: `{event, type, payload: {solicitud}}`. La posición de quien va a ayudar
/// lo trae en `auxilio`.
String? solicitudDe(Map<String, dynamic> mensaje) {
  final datos = _datosDe(mensaje);
  return (datos['solicitud'] ?? datos['auxilio']) as String?;
}

/// Dónde está el conductor, en los avisos que lo dicen.
LatLng? puntoDe(Map<String, dynamic> mensaje) => switch (_datosDe(mensaje)) {
  {'lat': final num lat, 'lon': final num lon} => LatLng(
    lat.toDouble(),
    lon.toDouble(),
  ),
  _ => null,
};

Map<dynamic, dynamic> _datosDe(Map<String, dynamic> mensaje) {
  final dentro = mensaje['payload'];
  return dentro is Map ? dentro : mensaje;
}
