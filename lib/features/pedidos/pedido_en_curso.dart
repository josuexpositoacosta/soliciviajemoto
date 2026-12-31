import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/core/copia_local.dart';
import 'package:soliciviajemoto/core/red/aviso_red.dart';
import 'package:soliciviajemoto/core/red/espera_red.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/core/router/rutas.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/features/funciones/funciones.dart';
import 'package:soliciviajemoto/features/pedidos/borrador.dart';
import 'package:soliciviajemoto/features/pedidos/cuenta_atras.dart';
import 'package:soliciviajemoto/features/pedidos/formato.dart';
import 'package:soliciviajemoto/features/pedidos/pedido.dart';
import 'package:soliciviajemoto/features/pedidos/pedidos_repositorio.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';

/// Lo que tarda en caducar una solicitud (lo fija el servidor).
const duracionPedido = Duration(minutes: 30);

/// Las ofertas que había la última vez que se miraron. `desde`: la más barata, si todas van en la misma `moneda`.
typedef ResumenOfertas = ({int cuantas, double? desde, String? moneda});

/// Dónde se pidió: el servidor no lo devuelve, y hace falta para cambiar el pedido o repetirlo. `enMapa`: la recogida se
/// eligió en el mapa, no es la del GPS.
typedef PuntosPedido = ({
  LatLng recogida,
  bool enMapa,
  String? direccion,
  String? ciudad,
  LatLng? destino,
});

Map<String, dynamic>? puntoAMapa(LatLng? p) =>
    p == null ? null : {'lat': p.latitude, 'lon': p.longitude};

LatLng? puntoDeMapa(Object? f) => switch (f) {
  final Map<String, dynamic> p => LatLng(
    (p['lat'] as num).toDouble(),
    (p['lon'] as num).toDouble(),
  ),
  _ => null,
};

/// El pedido abierto o el viaje asignado del cliente.
class EnCurso {
  const new({
    required this.solicitud,
    required this.caduca,
    this.viaje,
    this.conductoresCerca,
    this.preferente,
    this.conductor,
    this.pendiente = false,
    this.fallo,
    this.ofertas,
    this.puntos,
  });

  /// Lo guardado en el teléfono, aún sin comprobar.
  factory deCopia(Map<String, dynamic> f) => EnCurso(
    solicitud: Solicitud.desde(f['solicitud'] as Map<String, dynamic>),
    caduca: DateTime.parse(f['caduca'] as String).toLocal(),
    viaje: switch (f['viaje']) {
      final Map<String, dynamic> v => Viaje.desde(v),
      _ => null,
    },
    preferente: switch (f['preferente']) {
      final Map<String, dynamic> p => Preferente.desde(p),
      _ => null,
    },
    conductor: switch (f['conductor']) {
      final Map<String, dynamic> c => ConductorVisto.desde(c),
      _ => null,
    },
    conductoresCerca: f['cerca'] as int?,
    puntos: switch (f['puntos']) {
      final Map<String, dynamic> p => (
        recogida: puntoDeMapa(p['recogida'])!,
        enMapa: p['en_mapa'] as bool,
        direccion: p['direccion'] as String?,
        ciudad: p['ciudad'] as String?,
        destino: puntoDeMapa(p['destino']),
      ),
      _ => null,
    },
    pendiente: true,
  );

  final Solicitud solicitud;

  /// Cuándo caduca SEGÚN EL RELOJ DEL TELÉFONO, que puede ir mal: recién pedido son 30 min desde ahora.
  final DateTime caduca;

  /// Los datos del conductor, si ya se aceptó una oferta y se han pedido.
  final Viaje? viaje;

  /// Los que había cerca al pedirlo. Solo se sabe entonces.
  final int? conductoresCerca;

  /// Si se le pidió primero a uno.
  final Preferente? preferente;

  /// Por dónde venía el conductor la última vez que se supo; null si aún no toca verlo.
  final ConductorVisto? conductor;

  /// Sale de la copia del teléfono y el servidor aún no lo ha confirmado.
  final bool pendiente;

  /// Por qué no se pudo comprobar, si ya se intentó.
  final MotivoFallo? fallo;

  /// null si aún no se han mirado. Fuera de sus ofertas no se consulta: puede haber más.
  final ResumenOfertas? ofertas;

  /// null si no se pidió desde este teléfono, o es de una versión anterior.
  final PuntosPedido? puntos;

  /// Cuándo se pidió, con el mismo reloj que [caduca].
  DateTime get pedidoEn => caduca.subtract(duracionPedido);

  bool get abierta => solicitud.estado == EstadoSolicitud.abierta;

  bool get asignada => solicitud.estado == EstadoSolicitud.asignada;

  /// Un domicilio que acabó y aún no ha visto cómo: entregado, o el conductor no lo llevó.
  bool get porVer =>
      solicitud.domicilio != null &&
      (solicitud.estado == EstadoSolicitud.completada ||
          solicitud.estado == EstadoSolicitud.cancelada &&
              solicitud.canceladaPor == ParteViaje.conductor);

  /// Tiene un viaje acordado que aún no se ha olvidado. Sin los datos del viaje, su hora sale de lo que pidió.
  bool viajeEnMarcha(DateTime ahora) =>
      asignada &&
      !viajeOlvidado(viaje?.recogidaEn ?? solicitud.hora ?? caduca, ahora);

  /// Cuándo dijo el conductor que llegó; null si aún no.
  DateTime? get llegadaEn => solicitud.llegadaEn ?? viaje?.llegadaEn;

  /// Con un viaje acordado lleva también los datos del conductor: sin red hay que poder reconocerlo y llamarlo. La copia se
  /// borra al cerrarse el viaje y al salir de la cuenta.
  Map<String, dynamic> aCopia() => {
    'solicitud': solicitud.aMapa(),
    'caduca': caduca.toUtc().toIso8601String(),
    if (asignada) 'viaje': ?viaje?.aMapa(),
    if (abierta) 'preferente': ?preferente?.aMapa(),
    if (abierta) 'cerca': ?conductoresCerca,
    if (puntos case final p?)
      'puntos': {
        'recogida': puntoAMapa(p.recogida),
        'en_mapa': p.enMapa,
        'direccion': ?p.direccion,
        'ciudad': ?p.ciudad,
        'destino': ?puntoAMapa(p.destino),
      },
    if (asignada && llegadaEn == null) 'conductor': ?conductor?.aMapa(),
  };

  EnCurso sinComprobar(MotivoFallo motivo) => EnCurso(
    solicitud: solicitud,
    caduca: caduca,
    viaje: viaje,
    conductoresCerca: conductoresCerca,
    preferente: preferente,
    conductor: conductor,
    pendiente: true,
    fallo: motivo,
    ofertas: ofertas,
    puntos: puntos,
  );

  EnCurso conOfertas(ResumenOfertas ofertas) => EnCurso(
    solicitud: solicitud,
    caduca: caduca,
    viaje: viaje,
    conductoresCerca: conductoresCerca,
    preferente: preferente,
    conductor: conductor,
    pendiente: pendiente,
    fallo: fallo,
    ofertas: ofertas,
    puntos: puntos,
  );

  /// Se movió el conductor. De lo demás no se sabe nada nuevo.
  EnCurso conConductor(ConductorVisto conductor) => EnCurso(
    solicitud: solicitud,
    caduca: caduca,
    viaje: viaje,
    conductoresCerca: conductoresCerca,
    preferente: preferente,
    conductor: conductor,
    pendiente: pendiente,
    fallo: fallo,
    ofertas: ofertas,
    puntos: puntos,
  );

  /// Con lo que acaba de decir el servidor.
  EnCurso con({
    Solicitud? solicitud,
    Viaje? viaje,
    ConductorVisto? conductor,
  }) => EnCurso(
    solicitud: solicitud ?? this.solicitud,
    caduca: caduca,
    viaje: viaje ?? this.viaje,
    conductoresCerca: conductoresCerca,
    preferente: preferente,
    conductor: conductor ?? this.conductor,
    ofertas: ofertas,
    puntos: puntos,
  );
}

/// El pedido o el viaje en curso. Si hay copia en el teléfono sale al momento y se comprueba después; sin red, se sigue
/// con ella y se reintenta. Después lo mantienen al día las pantallas de pedir, ofertas y viaje.
class PedidoEnCursoControl extends AsyncNotifier<EnCurso?> {
  /// Esperas para volver a comprobar la copia; la última se repite.
  static const reintentos = [
    Duration(seconds: 20),
    Duration(seconds: 40),
    Duration(minutes: 1),
    Duration(minutes: 5),
  ];

  bool _cambiado = false;
  bool _porAbrir = false;

  /// Hay que mirar una vez qué tiene abierto el servidor.
  bool _porComprobar = false;
  bool _comprobando = false;
  late EsperaRed _espera;

  CopiaLocal get _copia => ref.read(copiaLocalProvider);

  @override
  Future<EnCurso?> build() async {
    final r = ref;
    _cambiado = false;
    _porAbrir = false;
    _porComprobar = false;
    _comprobando = false;
    final espera = _espera = EsperaRed(
      vuelve: () => r.read(avisoRedProvider).vuelve,
      ahora: r.read(relojProvider),
      intentar: () => unawaited(comprobarPendiente()),
    );
    r.onDispose(espera.dejar);
    final id = r.watch(usuarioConPerfilProvider);
    final cliente = r.watch(
      perfilProvider.select((p) => p.value?.rol == Rol.cliente),
    );
    if (id == null || !cliente) return null;
    final guardado = await _leerCopia(id);
    if (!r.mounted) return null;
    // Si mientras tanto se pidió un viaje, manda lo nuevo.
    if (_cambiado) return state.value;
    if (guardado != null) {
      unawaited(Future(() => _ponerAlDia(r, 0)));
      return guardado;
    }
    final s = await r.read(pedidosRepositorioProvider).solicitudEnCurso();
    if (!r.mounted) return null;
    if (_cambiado) return state.value;
    if (s == null) return null;
    _porAbrir = s.estado == EstadoSolicitud.abierta;
    final nuevo = EnCurso(solicitud: s, caduca: s.caducaEn);
    _guardarCopia(nuevo);
    return nuevo;
  }

  /// El servidor ya no tiene [antes] en curso. De un domicilio que llevaban se trae cómo acabó; de lo demás, nada.
  Future<EnCurso?> _comoAcabo(Ref r, EnCurso? antes) async {
    if (antes == null || !antes.asignada || antes.solicitud.domicilio == null) {
      return null;
    }
    final s = await r
        .read(pedidosRepositorioProvider)
        .solicitud(antes.solicitud.id);
    return s == null ? null : antes.con(solicitud: s);
  }

  Future<void> _ponerAlDia(Ref r, int intento) async {
    if (!r.mounted || _cambiado) return;
    try {
      final s = await r.read(pedidosRepositorioProvider).solicitudEnCurso();
      if (!r.mounted || _cambiado) return;
      final antes = state.value;
      final acabado = s == null ? await _comoAcabo(r, antes) : null;
      if (!r.mounted || _cambiado) return;
      poner(
        s == null
            ? acabado
            : antes != null && antes.solicitud.id == s.id
            ? antes.con(solicitud: s)
            : EnCurso(solicitud: s, caduca: s.caducaEn),
      );
      // Más tarde el cliente ya estará a otra cosa: tiene la tarjeta.
      _porAbrir = intento == 0 && s?.estado == EstadoSolicitud.abierta;
    } on PedidoFallido catch (e) {
      if (!r.mounted || _cambiado) return;
      state = AsyncData(state.value?.sinComprobar(e.motivo));
      final espera = Timer(
        reintentos[min(intento, reintentos.length - 1)],
        () => _ponerAlDia(r, intento + 1),
      );
      r.onDispose(espera.cancel);
    }
  }

  Future<EnCurso?> _leerCopia(String usuario) async {
    final datos = await _copia.leer(usuario, ParteCopia.pedido);
    if (datos == null) return null;
    try {
      return EnCurso.deCopia(datos);
    } on Object {
      // Guardada por otra versión de la app.
      return null;
    }
  }

  void _guardarCopia(EnCurso? e) {
    if (e == null || !(e.abierta || e.asignada)) {
      return unawaited(_copia.quitar(ParteCopia.pedido));
    }
    final id = ref.read(usuarioConPerfilProvider);
    if (id != null) {
      unawaited(_copia.guardar(id, ParteCopia.pedido, e.aCopia()));
    }
  }

  /// Una cancelación se quedó sin respuesta: el servidor puede tener un pedido abierto que aquí no se ve, o haber cerrado el
  /// que se ve. En cuanto vuelva la red, o la app, se mira una vez.
  void comprobarAlVolverLaRed() {
    _porComprobar = true;
    _espera.falto();
  }

  /// Mira lo que quedó pendiente de comprobar; si no hay nada, no consulta.
  Future<void> comprobarPendiente() async {
    if (!_porComprobar || _comprobando) return;
    final r = ref;
    final espera = _espera;
    final antes = state.value;
    _comprobando = true;
    try {
      final s = await r.read(pedidosRepositorioProvider).solicitudEnCurso();
      if (!r.mounted) return;
      final acabado = s == null ? await _comoAcabo(r, antes) : null;
      if (!r.mounted) return;
      _porComprobar = false;
      espera.dejar();
      // Mientras tanto se pidió, cambió o cerró algo: eso es más nuevo.
      if (!identical(state.value, antes)) return;
      if (s != null || antes != null) {
        poner(
          s == null
              ? acabado
              : antes?.solicitud.id == s.id
              ? antes!.con(solicitud: s)
              : EnCurso(solicitud: s, caduca: s.caducaEn),
        );
      }
    } on PedidoFallido catch (e) {
      if (r.mounted && e.motivo == MotivoFallo.sinRed) espera.falto();
    } finally {
      _comprobando = false;
    }
  }

  /// true una sola vez, si al abrir la app había un pedido abierto: hay que volver a sus ofertas.
  bool tomarPorAbrir() {
    final abrir = _porAbrir;
    _porAbrir = false;
    return abrir;
  }

  void poner(EnCurso? nuevo) {
    _cambiado = true;
    _porAbrir = false;
    // Lo acaba de decir el servidor: no queda nada por comprobar.
    _porComprobar = false;
    _espera.dejar();
    state = AsyncData(nuevo);
    _guardarCopia(nuevo);
  }

  /// Lo que se acaba de ver en las ofertas de [solicitudId], para enseñarlo en el inicio sin otra consulta.
  void apuntarOfertas(String solicitudId, ResumenOfertas ofertas) {
    final e = state.value;
    if (e == null || !e.abierta || e.solicitud.id != solicitudId) return;
    if (e.ofertas == ofertas) return;
    state = AsyncData(e.conOfertas(ofertas));
  }

  /// Vuelve a leer la solicitud (y el viaje, si ya tiene conductor). Lanza [PedidoFallido].
  Future<EnCurso?> recomprobar() async {
    final actual = state.value;
    if (actual == null) return null;
    final repo = ref.read(pedidosRepositorioProvider);
    final pedida = ref.read(relojProvider)();
    final s = await repo.solicitud(actual.solicitud.id);
    var nuevo = s == null ? null : actual.con(solicitud: s);
    if (nuevo != null && nuevo.asignada && nuevo.viaje == null) {
      final viajes = await repo.viajesActuales();
      final suyo = viajes.where((v) => v.id == s!.id).firstOrNull;
      nuevo = nuevo.con(viaje: suyo);
    }
    // Pudo cancelarse o pedirse otro mientras se consultaba.
    if (!ref.mounted || state.value?.solicitud.id != actual.solicitud.id) {
      return null;
    }
    // Si llegó una posición en vivo mientras se preguntaba, es más nueva que la respuesta.
    final ultima = state.value?.conductor;
    final leida = s?.conductor;
    nuevo = nuevo?.con(
      conductor: leida == null || !identical(ultima, actual.conductor)
          ? ultima
          : ConductorVisto(
              leida.punto,
              pedida.subtract(leida.hace),
              aMano: leida.aMano,
            ),
    );
    poner(nuevo);
    return nuevo;
  }

  /// Aviso en vivo: el conductor de [solicitudId] acaba de decir que está en [punto], y si lo puso él en el mapa.
  void moverConductor(String solicitudId, LatLng punto, {bool aMano = false}) {
    final e = state.value;
    if (e == null || !e.asignada || e.solicitud.id != solicitudId) return;
    if (e.llegadaEn != null) return;
    final nuevo = e.conConductor(
      ConductorVisto(punto, ref.read(relojProvider)(), aMano: aMano),
    );
    state = AsyncData(nuevo);
    _guardarCopia(nuevo);
  }

  /// El cliente da el viaje por hecho. Lanza [PedidoFallido]; repetirlo no hace daño.
  Future<void> terminar() => _cerrar(
    ref.read(pedidosRepositorioProvider).terminarViaje,
    EstadoSolicitud.completada,
  );

  /// El cliente cancela el viaje ya acordado. Lanza [PedidoFallido]; repetirlo no hace daño.
  Future<void> cancelar() => _cerrar(
    ref.read(pedidosRepositorioProvider).cancelarSolicitud,
    EstadoSolicitud.cancelada,
  );

  Future<void> _cerrar(
    Future<void> Function(String) como,
    EstadoSolicitud estado,
  ) async {
    final id = state.value?.solicitud.id;
    if (id == null) return;
    try {
      await como(id);
    } on PedidoFallido catch (e) {
      // Ya lo había cerrado el otro: se enseña cómo quedó.
      if (ref.mounted && e.cambioDeEstado) {
        try {
          await recomprobar();
        } on PedidoFallido {
          // Sin red ahora: se verá al volver a mirar.
        }
      }
      rethrow;
    }
    if (!ref.mounted) return;
    final actual = state.value;
    if (actual == null || actual.solicitud.id != id) return;
    poner(actual.con(solicitud: actual.solicitud.conEstado(estado)));
  }
}

final pedidoEnCursoProvider =
    AsyncNotifierProvider<PedidoEnCursoControl, EnCurso?>(
      PedidoEnCursoControl.new,
      // Sin reintentos solos: se vuelve a mirar al volver a la app.
      retry: (_, _) => null,
    );

/// «Pedir»: a las ofertas si ya hay un pedido abierto; si no, o si se está enviando uno, al formulario.
void abrirPedido(BuildContext context, WidgetRef ref) {
  final abierto =
      !ref.read(borradorProvider).enviando &&
      (ref.read(pedidoEnCursoProvider).value?.abierta ?? false);
  context.push(abierto ? Rutas.ofertas : Rutas.pedir).ignore();
}

/// En el inicio del cliente: vuelve a las ofertas al reabrir la app con un pedido abierto, y deja una tarjeta para
/// entrar en el pedido o en el viaje. Sin nada en curso no ocupa sitio.
///
/// Con [soloViaje], en la pantalla de licencia, enseña solo un viaje acordado: para las ofertas hace falta licencia.
class AvisoPedidoEnCurso extends ConsumerStatefulWidget {
  const new({super.key, this.soloViaje = false});

  final bool soloViaje;

  @override
  ConsumerState<AvisoPedidoEnCurso> createState() => _AvisoPedidoEnCursoState();
}

class _AvisoPedidoEnCursoState extends ConsumerState<AvisoPedidoEnCurso> {
  late final AppLifecycleListener _ciclo;

  @override
  void initState() {
    super.initState();
    _ciclo = AppLifecycleListener(
      onResume: () {
        // No se pudo comprobar (p. ej. sin red): se mira ahora.
        final p = ref.read(pedidoEnCursoProvider);
        if (p.hasError || p.value?.fallo != null) {
          ref.invalidate(pedidoEnCursoProvider);
        } else {
          unawaited(
            ref.read(pedidoEnCursoProvider.notifier).comprobarPendiente(),
          );
        }
      },
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => _volver());
  }

  @override
  void dispose() {
    _ciclo.dispose();
    super.dispose();
  }

  void _volver() {
    if (!mounted || widget.soloViaje) return;
    if (ref.read(pedidoEnCursoProvider).value == null) return;
    // Solo si el inicio está a la vista: no se interrumpe a quien ya está en otra pantalla.
    final aLaVista = ModalRoute.of(context)?.isCurrent ?? true;
    final abrir = ref.read(pedidoEnCursoProvider.notifier).tomarPorAbrir();
    if (abrir && aLaVista) context.push(Rutas.ofertas).ignore();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(
      pedidoEnCursoProvider,
      (_, _) => WidgetsBinding.instance.addPostFrameCallback((_) => _volver()),
    );
    // Lo que quedó a medio pedir se lee del teléfono al abrir la app: cuando se vaya a pedir ya estará.
    if (!widget.soloViaje) {
      ref
        ..listen(pedidoSinEnviarProvider, (_, _) {})
        // Igual con lo que está encendido.
        ..listen(funcionesProvider, (_, _) {});
    }
    final enCurso = ref.watch(pedidoEnCursoProvider).value;
    if (enCurso == null ||
        !(enCurso.abierta || enCurso.asignada || enCurso.porVer)) {
      return const SizedBox.shrink();
    }
    if (widget.soloViaje && !enCurso.viajeEnMarcha(ref.read(relojProvider)())) {
      return const SizedBox.shrink();
    }
    // Lo que queda cambia solo, de minuto en minuto.
    return enCurso.abierta
        ? CuentaAtras(
            caduca: enCurso.caduca,
            construir: (context, falta) => _tarjeta(enCurso, falta),
          )
        : _tarjeta(enCurso, Duration.zero);
  }

  static String _titulo(ResumenOfertas? o) => o == null || o.cuantas == 0
      ? 'Tienes un pedido abierto'
      : '${preciosTexto(o.cuantas)}'
            '${o.desde == null ? '' : ', ${o.cuantas == 1 ? 'por' : 'desde'} ${precioTexto(o.desde!)} ${o.moneda}'}';

  static (IconData, String, String) _domicilio(EnCurso e) {
    final d = e.solicitud.domicilio!;
    final lleva = e.viaje == null
        ? 'Tu conductor'
        : primerNombre(e.viaje!.nombre);
    return switch (e.solicitud.estado) {
      EstadoSolicitud.completada => (
        Icons.check_circle,
        'Tu domicilio se entregó',
        'Ver las cuentas',
      ),
      EstadoSolicitud.asignada => (
        Icons.local_shipping,
        d.recogidoEn == null
            ? '$lleva va a recogerlo'
            : '$lleva lleva tu paquete',
        'Ver por dónde va',
      ),
      _ => (Icons.cancel, '$lleva no puede llevarlo', 'Ver por qué'),
    };
  }

  Widget _tarjeta(EnCurso enCurso, Duration falta) {
    final p = Paleta.de(context);
    final fallo = enCurso.fallo;
    final destino = enCurso.solicitud.destino;
    final (
      icono,
      titulo,
      detalle,
    ) = enCurso.solicitud.domicilio != null && !enCurso.abierta
        ? _domicilio(enCurso)
        : enCurso.asignada
        ? enCurso.llegadaEn != null
              ? (
                  Icons.where_to_vote,
                  'Tu conductor ya llegó',
                  'Ver el conductor',
                )
              : (
                  Icons.handshake,
                  'Tienes un viaje acordado',
                  'Ver el conductor',
                )
        : falta == Duration.zero
        ? (Icons.timer_off, 'Tu pedido caducó', 'Volver a pedir')
        : (
            Icons.sell,
            _titulo(enCurso.ofertas),
            [
              if (destino != null) 'A $destino',
              quedaTexto(falta).toLowerCase(),
            ].join(' · '),
          );
    final radio = BorderRadius.circular(Medidas.radioTarjeta);
    return Padding(
      padding: const EdgeInsets.only(top: Medidas.s),
      child: Semantics(
        button: true,
        child: Material(
          color: p.primarioSuave,
          borderRadius: radio,
          child: InkWell(
            key: const Key('pedido-en-curso'),
            borderRadius: radio,
            onTap: () => enCurso.asignada || enCurso.porVer
                ? context.push(Rutas.viaje).ignore()
                : abrirPedido(context, ref),
            child: Padding(
              padding: const EdgeInsets.all(Medidas.m),
              child: Row(
                children: [
                  IconoCirculo(icono: fallo == null ? icono : Icons.cloud_off),
                  const SizedBox(width: Medidas.sm),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          titulo,
                          style: const TextStyle(
                            fontSize: Letra.cuerpo,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: Medidas.xxs),
                        Text(
                          detalle,
                          style: TextStyle(
                            fontSize: Letra.pequeno,
                            color: p.tenue,
                          ),
                        ),
                        if (fallo != null) ...[
                          const SizedBox(height: Medidas.xxs),
                          Text(
                            fallo == MotivoFallo.sinRed
                                ? 'Sin conexión: puede haber cambiado.'
                                : 'No se pudo comprobar: puede haber cambiado.',
                            key: const Key('pedido-sin-comprobar'),
                            style: const TextStyle(
                              fontSize: Letra.pequeno,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  Icon(Icons.chevron_right, color: p.tenue),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
