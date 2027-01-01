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
import 'package:soliciviajemoto/features/pedidos/viajes_acordados.dart';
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

  /// Un viaje acordado del que solo se tienen los datos del conductor.
  factory deViaje(Viaje v) => EnCurso(
    solicitud: Solicitud(
      id: v.id,
      estado: v.estado,
      caducaEn: v.recogidaEn,
      referencia: v.referencia,
      destino: v.destino,
      hora: v.recogidaEn,
      tipo: v.tipo,
      nota: v.nota,
      llegadaEn: v.llegadaEn,
      domicilio: v.domicilio,
    ),
    caduca: v.recogidaEn,
    viaje: v,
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

  /// Acabó y aún no ha visto cómo: el conductor no lo llevó, o un domicilio entregado.
  bool get porVer =>
      solicitud.estado == EstadoSolicitud.completada &&
          solicitud.domicilio != null ||
      solicitud.estado == EstadoSolicitud.cancelada &&
          solicitud.canceladaPor == ParteViaje.conductor;

  /// Cuándo es: la hora acordada o, si era para ya, cuando se pidió.
  DateTime get cuando => viaje?.recogidaEn ?? solicitud.hora ?? pedidoEn;

  /// Tiene un viaje acordado que aún no se ha olvidado. Sin los datos del viaje, su hora sale de lo que pidió.
  bool viajeEnMarcha(DateTime ahora) =>
      asignada && !viajeOlvidado(cuando, ahora);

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

/// Los demás viajes acordados del cliente, el más urgente primero. Solo los escribe [PedidoEnCursoControl].
class OtrosViajesControl extends Notifier<List<EnCurso>> {
  @override
  List<EnCurso> build() {
    ref
      ..watch(usuarioConPerfilProvider)
      ..watch(perfilProvider.select((p) => p.value?.rol));
    return const [];
  }

  // ignore: use_setters_to_change_properties
  void poner(List<EnCurso> otros) => state = otros;
}

final otrosViajesProvider = NotifierProvider<OtrosViajesControl, List<EnCurso>>(
  OtrosViajesControl.new,
);

/// Todo lo que el cliente tiene en curso: el pedido abierto y sus viajes acordados, el más urgente primero.
final todoEnCursoProvider = Provider<List<EnCurso>>(
  (ref) => [
    ?ref.watch(pedidoEnCursoProvider).value,
    ...ref.watch(otrosViajesProvider),
  ],
);

/// El de ese id; null si ya no está.
final enCursoDeProvider = Provider.family<EnCurso?, String?>(
  (ref, id) => ref
      .watch(todoEnCursoProvider)
      .where((e) => e.solicitud.id == id)
      .firstOrNull,
);

/// El pedido abierto delante (hay que elegir), el conductor que ya espera, los acordados por lo cerca que está su hora y lo ya
/// cerrado al final. Con la misma hora, siempre en el mismo orden: no cambian de sitio bajo el dedo.
List<EnCurso> porUrgencia(Iterable<EnCurso> todos, DateTime ahora) {
  int clase(EnCurso e) => e.abierta
      ? 0
      : e.asignada && e.llegadaEn != null
      ? 1
      : e.asignada || e.porVer
      ? 2
      : 3;
  return [...todos]..sort((a, b) {
    final c = clase(a).compareTo(clase(b));
    if (c != 0) return c;
    final falta = a.cuando
        .difference(ahora)
        .abs()
        .compareTo(b.cuando.difference(ahora).abs());
    return falta != 0 ? falta : a.solicitud.id.compareTo(b.solicitud.id);
  });
}

/// El pedido abierto o, sin él, el viaje acordado más urgente; los demás, en [otrosViajesProvider]. Si hay copia en el
/// teléfono sale al momento y se comprueba después; sin red, se sigue con ella y se reintenta. Después lo mantienen al día
/// las pantallas de pedir, ofertas y viaje.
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

  /// Con un viaje acordado, pasado esto se vuelve a mirar al volver a la app: sin Firebase nadie avisa de que lo cancelaron.
  static const _vale = Duration(minutes: 15);
  DateTime? _preguntado;

  CopiaLocal get _copia => ref.read(copiaLocalProvider);

  List<EnCurso> get _todos => [?state.value, ...ref.read(otrosViajesProvider)];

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
    final guardados = await _leerCopia(id);
    if (!r.mounted) return null;
    if (guardados.isNotEmpty) {
      unawaited(Future(() => _ponerAlDia(r, 0)));
      return _repartir(guardados);
    }
    final lista = await r.read(pedidosRepositorioProvider).solicitudesEnCurso();
    if (!r.mounted) return null;
    _preguntado = r.read(relojProvider)();
    unawaited(Future(() => _conConductores(r)));
    final primero = _repartir([
      for (final s in lista) EnCurso(solicitud: s, caduca: s.caducaEn),
    ]);
    if (!_cambiado) _porAbrir = primero?.abierta ?? false;
    return primero;
  }

  /// Lo leído al abrir, sin pisar lo que se haya pedido mientras tanto: eso es más nuevo. Devuelve el que va delante.
  EnCurso? _repartir(List<EnCurso> leidos) {
    final nuevos = _cambiado ? _todos : const <EnCurso>[];
    final ids = {for (final e in nuevos) e.solicitud.id};
    final abierta = nuevos.any((e) => e.abierta);
    final todos = porUrgencia([
      ...nuevos,
      for (final e in leidos)
        if (!ids.contains(e.solicitud.id) && !(abierta && e.abierta)) e,
    ], ref.read(relojProvider)());
    ref.read(otrosViajesProvider.notifier).poner([...todos.skip(1)]);
    _guardarCopia(todos);
    return todos.firstOrNull;
  }

  void _publicar(Iterable<EnCurso> todos) {
    final orden = porUrgencia(todos, ref.read(relojProvider)());
    // Primero los demás: así el que sube al primer puesto no falta ni un instante.
    ref.read(otrosViajesProvider.notifier).poner([...orden.skip(1)]);
    state = AsyncData(orden.firstOrNull);
    _guardarCopia(orden);
  }

  /// Pregunta qué hay en curso y lo junta con lo que se sabía. Lo que cambie aquí mientras tanto es más nuevo y se respeta.
  Future<void> _preguntar(Ref r) async {
    final repo = r.read(pedidosRepositorioProvider);
    final antes = {for (final e in _todos) e.solicitud.id: e};
    final lista = await repo.solicitudesEnCurso();
    if (r.mounted) _preguntado = r.read(relojProvider)();
    final dicho = <String, Solicitud?>{for (final s in lista) s.id: s};
    final enLista = {...dicho.keys};
    // Los acordados que no nombra: acabaron, o es un servidor que solo cuenta uno.
    for (final MapEntry(key: id, value: e) in antes.entries) {
      if (e.asignada && !dicho.containsKey(id)) {
        dicho[id] = await repo.solicitud(id);
      }
    }
    if (!r.mounted) return;
    final ahora = r.read(relojProvider)();
    final actuales = _todos;
    final ids = {for (final e in actuales) e.solicitud.id};
    final quedan = <EnCurso>[];
    for (final e in actuales) {
      final id = e.solicitud.id;
      if (!e.pendiente && !identical(e, antes[id]) ||
          !e.abierta && !e.asignada) {
        quedan.add(e);
      } else if (dicho[id] case final s?) {
        final nuevo = e.con(solicitud: s);
        // Lo que el servidor cuenta se enseña, aunque su hora fuera hace mucho.
        if (enLista.contains(id) ||
            nuevo.porVer ||
            nuevo.viajeEnMarcha(ahora)) {
          quedan.add(nuevo);
        }
      }
    }
    final abierta = quedan.any((e) => e.abierta);
    _publicar([
      ...quedan,
      for (final s in lista)
        if (!ids.contains(s.id) &&
            !antes.containsKey(s.id) &&
            !(abierta && s.estado == EstadoSolicitud.abierta))
          EnCurso(solicitud: s, caduca: s.caducaEn),
    ]);
    await _conConductores(r);
  }

  /// Quién lleva cada viaje: sin sus datos no se le puede llamar sin internet. Solo consulta si falta alguno.
  Future<void> _conConductores(Ref r) async {
    if (!r.mounted || !_todos.any((e) => e.asignada && e.viaje == null)) return;
    final List<Viaje> viajes;
    try {
      viajes = await r.read(pedidosRepositorioProvider).viajesActuales();
    } on PedidoFallido {
      // La pantalla del viaje los vuelve a pedir.
      return;
    }
    if (!r.mounted) return;
    final ahora = r.read(relojProvider)();
    final suyos = {
      for (final v in viajes)
        if (!v.soyConductor && !v.olvidado(ahora)) v.id: v,
    };
    _publicar([
      for (final e in _todos)
        if (suyos.remove(e.solicitud.id) case final v?
            when e.asignada && e.viaje == null)
          e.con(viaje: v)
        else
          e,
      // Un servidor que solo cuenta uno al abrir la app.
      for (final v in suyos.values) EnCurso.deViaje(v),
    ]);
  }

  Future<void> _ponerAlDia(Ref r, int intento) async {
    if (!r.mounted || !_todos.any((e) => e.pendiente)) return;
    try {
      await _preguntar(r);
      // Más tarde el cliente ya estará a otra cosa: tiene la tarjeta.
      if (r.mounted && intento == 0 && !_cambiado) {
        _porAbrir = state.value?.abierta ?? false;
      }
    } on PedidoFallido catch (e) {
      if (!r.mounted) return;
      _sinComprobar(e.motivo);
      final espera = Timer(
        reintentos[min(intento, reintentos.length - 1)],
        () => _ponerAlDia(r, intento + 1),
      );
      r.onDispose(espera.cancel);
    }
  }

  void _sinComprobar(MotivoFallo motivo) {
    EnCurso marcar(EnCurso e) => e.pendiente ? e.sinComprobar(motivo) : e;
    ref.read(otrosViajesProvider.notifier).poner([
      for (final e in ref.read(otrosViajesProvider)) marcar(e),
    ]);
    if (state.value case final e?) state = AsyncData(marcar(e));
  }

  Future<List<EnCurso>> _leerCopia(String usuario) async {
    final datos = await _copia.leer(usuario, ParteCopia.pedido);
    if (datos == null) return const [];
    try {
      return [
        EnCurso.deCopia(datos),
        for (final otro in datos['otros'] as List? ?? const [])
          EnCurso.deCopia(otro as Map<String, dynamic>),
      ];
    } on Object {
      // Guardada por otra versión de la app.
      return const [];
    }
  }

  /// El primero como siempre y los demás dentro: así la entiende también una versión anterior.
  void _guardarCopia(List<EnCurso> todos) {
    final guardar = [
      for (final e in todos)
        if (e.abierta || e.asignada) e.aCopia(),
    ];
    if (guardar.isEmpty) {
      return unawaited(_copia.quitar(ParteCopia.pedido));
    }
    final id = ref.read(usuarioConPerfilProvider);
    if (id != null) {
      unawaited(
        _copia.guardar(id, ParteCopia.pedido, {
          ...guardar.first,
          if (guardar.length > 1) 'otros': guardar.sublist(1),
        }),
      );
    }
  }

  /// Una cancelación se quedó sin respuesta: el servidor puede tener un pedido abierto que aquí no se ve, o haber cerrado el
  /// que se ve. En cuanto vuelva la red, o la app, se mira una vez.
  void comprobarAlVolverLaRed() {
    _porComprobar = true;
    _espera.falto();
  }

  /// Algo cambió con la app escondida: se mira al volver, no ahora.
  void comprobarAlVolver() => _porComprobar = true;

  /// Vuelve a la app.
  void alVolver() {
    // Pudo cambiar el día, o cuál toca antes.
    if (_todos.length > 1) _publicar(_todos);
    final antes = _preguntado;
    final viejo =
        antes != null &&
        ref.read(relojProvider)().difference(antes).abs() > _vale;
    viejo && _todos.any((e) => e.asignada)
        ? comprobarAhora()
        : unawaited(comprobarPendiente());
  }

  void comprobarAhora() {
    _porComprobar = true;
    unawaited(comprobarPendiente());
  }

  /// Mira lo que quedó pendiente de comprobar; si no hay nada, no consulta.
  Future<void> comprobarPendiente() async {
    if (!_porComprobar || _comprobando) return;
    final r = ref;
    final espera = _espera;
    _comprobando = true;
    try {
      await _preguntar(r);
      if (!r.mounted) return;
      _porComprobar = false;
      espera.dejar();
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

  /// Lo que acaba de decir el servidor de uno. Con un pedido nuevo, el abierto de antes ya no vale; los acordados siguen.
  void poner(EnCurso nuevo) {
    _tocado();
    _publicar([
      nuevo,
      for (final e in _todos)
        if (e.solicitud.id != nuevo.solicitud.id &&
            !(e.abierta && nuevo.abierta))
          e,
    ]);
  }

  /// Ya no hay nada que enseñar de ese.
  void quitar(String id) {
    _tocado();
    _publicar(_todos.where((e) => e.solicitud.id != id).toList());
  }

  void _tocado() {
    _cambiado = true;
    _porAbrir = false;
    // Lo acaba de decir el servidor: no queda nada por comprobar.
    _porComprobar = false;
    _espera.dejar();
  }

  EnCurso? _de(String? id) => id == null
      ? state.value
      : _todos.where((e) => e.solicitud.id == id).firstOrNull;

  /// Lo que se acaba de ver en las ofertas de [solicitudId], para enseñarlo en el inicio sin otra consulta.
  void apuntarOfertas(String solicitudId, ResumenOfertas ofertas) {
    final e = state.value;
    if (e == null || !e.abierta || e.solicitud.id != solicitudId) return;
    if (e.ofertas == ofertas) return;
    state = AsyncData(e.conOfertas(ofertas));
  }

  /// Vuelve a leer una solicitud (y el viaje, si ya tiene conductor); sin [id], la que va delante. Lanza [PedidoFallido].
  Future<EnCurso?> recomprobar([String? id]) async {
    final actual = _de(id);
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
    if (!ref.mounted) return null;
    final sigue = _de(actual.solicitud.id);
    if (sigue == null) return null;
    // Si llegó una posición en vivo mientras se preguntaba, es más nueva que la respuesta.
    final ultima = sigue.conductor;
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
    nuevo == null ? quitar(actual.solicitud.id) : poner(nuevo);
    return nuevo;
  }

  /// Aviso en vivo de un viaje que no es el que se está viendo. Sin red ahora, se verá al volver a mirar.
  void recomprobarOtro(String id) => unawaited(
    recomprobar(id).catchError((_) => null, test: (e) => e is PedidoFallido),
  );

  /// Aviso en vivo: el conductor de [solicitudId] acaba de decir que está en [punto], y si lo puso él en el mapa.
  void moverConductor(String solicitudId, LatLng punto, {bool aMano = false}) {
    final e = _de(solicitudId);
    if (e == null || !e.asignada || e.llegadaEn != null) return;
    final nuevo = e.conConductor(
      ConductorVisto(punto, ref.read(relojProvider)(), aMano: aMano),
    );
    _publicar([for (final x in _todos) identical(x, e) ? nuevo : x]);
  }

  /// El cliente da el viaje por hecho. Lanza [PedidoFallido]; repetirlo no hace daño.
  Future<void> terminar(String id) => _cerrar(
    id,
    ref.read(pedidosRepositorioProvider).terminarViaje,
    EstadoSolicitud.completada,
  );

  /// El cliente cancela el viaje ya acordado. Lanza [PedidoFallido]; repetirlo no hace daño.
  Future<void> cancelar(String id) => _cerrar(
    id,
    ref.read(pedidosRepositorioProvider).cancelarSolicitud,
    EstadoSolicitud.cancelada,
  );

  Future<void> _cerrar(
    String id,
    Future<void> Function(String) como,
    EstadoSolicitud estado,
  ) async {
    try {
      await como(id);
    } on PedidoFallido catch (e) {
      // Ya lo había cerrado el otro: se enseña cómo quedó.
      if (ref.mounted && e.cambioDeEstado) {
        try {
          await recomprobar(id);
        } on PedidoFallido {
          // Sin red ahora: se verá al volver a mirar.
        }
      }
      rethrow;
    }
    if (!ref.mounted) return;
    final actual = _de(id);
    if (actual == null) return;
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
        if (p.hasError ||
            ref.read(todoEnCursoProvider).any((e) => e.fallo != null)) {
          ref.invalidate(pedidoEnCursoProvider);
        } else {
          ref.read(pedidoEnCursoProvider.notifier).alVolver();
        }
        // «Mañana» pudo pasar a ser «Hoy».
        setState(() {});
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
    final ahora = ref.read(relojProvider)();
    final todos = [
      for (final e in ref.watch(todoEnCursoProvider))
        if (widget.soloViaje
            ? e.viajeEnMarcha(ahora)
            : e.abierta || e.asignada || e.porVer)
          e,
    ];
    if (todos.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (i, e) in todos.indexed)
          e.abierta
              // Lo que queda cambia solo, de minuto en minuto.
              ? CuentaAtras(
                  caduca: e.caduca,
                  construir: (context, falta) => _tarjeta(e, falta),
                )
              : TarjetaAcordado(
                  key: ValueKey(e.solicitud.id),
                  enCurso: e,
                  clave: Key(
                    i == 0 ? 'pedido-en-curso' : 'acordado-${e.solicitud.id}',
                  ),
                ),
      ],
    );
  }

  static String _titulo(ResumenOfertas? o) => o == null || o.cuantas == 0
      ? 'Tienes un pedido abierto'
      : '${preciosTexto(o.cuantas)}'
            '${o.desde == null ? '' : ', ${o.cuantas == 1 ? 'por' : 'desde'} ${precioTexto(o.desde!)} ${o.moneda}'}';

  Widget _tarjeta(EnCurso enCurso, Duration falta) {
    final p = Paleta.de(context);
    final fallo = enCurso.fallo;
    final destino = enCurso.solicitud.destino;
    final (icono, titulo, detalle) = falta == Duration.zero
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
            onTap: () => abrirPedido(context, ref),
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
                          SinComprobar(fallo),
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
