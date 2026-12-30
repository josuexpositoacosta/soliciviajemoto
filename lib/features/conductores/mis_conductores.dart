import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/core/copia_local.dart';
import 'package:soliciviajemoto/core/red/aviso_red.dart';
import 'package:soliciviajemoto/core/red/espera_red.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/features/auth/auth_repositorio.dart';
import 'package:soliciviajemoto/features/conductores/conductores_repositorio.dart';
import 'package:soliciviajemoto/features/conductores/ultimo_viaje.dart';
import 'package:soliciviajemoto/features/pedidos/pedido.dart';
import 'package:soliciviajemoto/features/pedidos/pedidos_repositorio.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';

/// Por dónde va quitar a uno.
enum Quitando {
  /// Aún se puede deshacer: no se ha enviado nada.
  contando,
  enviando,
}

@immutable
class MisConductoresEstado {
  const new({
    this.lista,
    this.hora,
    this.cargando = false,
    this.fallo,
    this.quitando = const {},
    this.sinQuitar = const {},
    this.frescos = const {},
    this.mas = false,
    this.cargandoMas = false,
    this.falloMas,
  });

  /// null = aún no se sabe. Con los que se están quitando, que siguen hasta que lo sepa el servidor.
  final List<ConductorGuardado>? lista;

  /// Cuándo contestó el servidor por última vez.
  final DateTime? hora;
  final bool cargando;

  /// Por qué no se pudo consultar: [lista] es la del teléfono.
  final PedidoFallido? fallo;

  /// Los que se acaban de quitar, por su id.
  final Map<String, Quitando> quitando;

  /// Los que no se pudieron quitar, y por qué.
  final Map<String, PedidoFallido> sinQuitar;

  /// Los que ya dijo el servidor esta vez, por su id. Los demás de [lista] van detrás y son los del teléfono.
  final Set<String> frescos;

  /// Al servidor le quedan otros por mandar, después de los [frescos].
  final bool mas;
  final bool cargandoMas;

  /// Por qué no llegaron los que siguen.
  final PedidoFallido? falloMas;

  /// Hay que pedir los que siguen para enseñar la fila [i] (o la última): esa solo se sabe por el teléfono.
  bool faltanPara(int i) =>
      mas &&
      !cargando &&
      !cargandoMas &&
      fallo == null &&
      falloMas == null &&
      !frescos.contains(lista![math.min(i, lista!.length - 1)].id);

  /// La lista sin los que se están quitando: para todo lo que no sea su propia pantalla.
  List<ConductorGuardado>? get visibles => quitando.isEmpty
      ? lista
      : [
          for (final c in lista ?? const <ConductorGuardado>[])
            if (!quitando.containsKey(c.id)) c,
        ];

  /// Si están disponibles o no solo vale recién consultado.
  bool reciente(DateTime ahora) =>
      fallo == null &&
      hora != null &&
      ahora.difference(hora!) < const Duration(minutes: 10);

  MisConductoresEstado con({
    List<ConductorGuardado>? lista,
    DateTime? hora,
    bool? cargando,
    PedidoFallido? Function()? fallo,
    Map<String, Quitando>? quitando,
    Map<String, PedidoFallido>? sinQuitar,
    Set<String>? frescos,
    bool? mas,
    bool? cargandoMas,
    PedidoFallido? Function()? falloMas,
  }) => MisConductoresEstado(
    lista: lista ?? this.lista,
    hora: hora ?? this.hora,
    cargando: cargando ?? this.cargando,
    fallo: fallo == null ? this.fallo : fallo(),
    quitando: quitando ?? this.quitando,
    sinQuitar: sinQuitar ?? this.sinQuitar,
    frescos: frescos ?? this.frescos,
    mas: mas ?? this.mas,
    cargandoMas: cargandoMas ?? this.cargandoMas,
    falloMas: falloMas == null ? this.falloMas : falloMas(),
  );
}

/// Lo que hay en la copia: la lista, cuándo contestó el servidor y cuándo llegó entera por última vez.
typedef _Copia = ({
  List<ConductorGuardado> lista,
  DateTime? hora,
  DateTime? entera,
});

/// La copia del teléfono de [usuario]; null si no hay o es de otra versión de la app.
Future<_Copia?> _deCopia(CopiaLocal copia, String usuario) async {
  final datos = await copia.leer(usuario, ParteCopia.conductores);
  if (datos == null) return null;
  DateTime? hora(String clave) => switch (datos[clave]) {
    final int ms => DateTime.fromMillisecondsSinceEpoch(ms),
    _ => null,
  };
  try {
    return (
      lista: [
        for (final f in datos['lista'] as List)
          ConductorGuardado.desde(f as Map<String, dynamic>),
      ],
      hora: hora('hora'),
      entera: hora('entera'),
    );
  } on Object {
    return null;
  }
}

/// Los guardados en el teléfono cuando ni el perfil se pudo cargar: para llamarles igual.
final conductoresDelTelefonoProvider =
    FutureProvider.autoDispose<List<ConductorGuardado>>((ref) async {
      final id = ref.watch(usuarioProvider.select((u) => u.value?.id));
      if (id == null) return const [];
      final leido = await _deCopia(ref.read(copiaLocalProvider), id);
      return [
        for (final c in leido?.lista ?? const <ConductorGuardado>[])
          if (c.telefono != null) c,
      ];
    }, retry: (_, _) => null);

/// «Mis conductores» del cliente. Se consulta al abrir la pestaña y, si falló por la red, cuando vuelve con la pestaña
/// delante; nunca en bucle. Sin red vale la copia del teléfono, con sus números. Lo que el servidor ya no devuelve se borra
/// también de la copia.
///
/// Llegan de veinte en veinte: los primeros al abrir y los demás al bajar. Mientras, detrás siguen los del teléfono. Una vez al
/// día, y la primera, se piden todos seguidos: así se puede llamar a cualquiera sin red y no queda un número que ya ocultó.
///
/// Quitar a uno espera [paraDeshacer] sin enviar nada. Si la app se cierra antes, sigue guardado: es lo que se puede arreglar.
class MisConductoresControl extends Notifier<MisConductoresEstado> {
  /// Ir y venir entre pestañas no vuelve a preguntar.
  static const _recien = Duration(minutes: 1);

  /// Cada cuánto se repasa la lista entera.
  static const _repaso = Duration(days: 1);

  /// Lo que se puede deshacer al quitar a uno, y con el lector de pantalla, que tarda más en llegar al botón.
  static const paraDeshacer = Duration(seconds: 6);
  static const paraDeshacerLector = Duration(seconds: 20);

  /// Los que esperan para quitarse: cuánto, y su reloj (null con la app escondida).
  final _cuentas = <String, (Duration, Timer?)>{};

  /// Cambios hechos aquí: una respuesta pedida antes de uno ya no vale.
  int _cambios = 0;
  bool _pidiendo = false;
  DateTime? _consultado;

  /// Cuándo llegó entera por última vez.
  DateTime? _entera;

  /// El último que mandó el servidor: los que siguen se piden tras él.
  ConductorGuardado? _ultimo;

  /// La pestaña está delante.
  bool _mirando = false;

  /// Un cambio falló por la red: la lista está bien, pero hay que saber cuándo vuelve.
  bool _cambioSinRed = false;
  late EsperaRed _espera;
  Future<void> _copiaLeida = Future.value();

  @override
  MisConductoresEstado build() {
    _pidiendo = false;
    _consultado = null;
    _entera = null;
    _ultimo = null;
    _cambioSinRed = false;
    final r = ref;
    final espera = _espera = EsperaRed(
      vuelve: () => r.read(avisoRedProvider).vuelve,
      ahora: r.read(relojProvider),
      intentar: () => unawaited(actualizar()),
    );
    r.onDispose(() {
      espera.dejar();
      for (final (_, reloj) in _cuentas.values) {
        reloj?.cancel();
      }
      _cuentas.clear();
    });
    final id = ref.watch(usuarioConPerfilProvider);
    _copiaLeida = id == null ? Future.value() : _leerCopia(ref, id);
    return const MisConductoresEstado();
  }

  Future<void> _leerCopia(Ref r, String usuario) async {
    final leido = await _deCopia(r.read(copiaLocalProvider), usuario);
    if (leido == null || !r.mounted) return;
    _entera = leido.entera;
    state = state.con(lista: leido.lista, hora: leido.hora);
  }

  void _poner(String usuario, List<ConductorGuardado> lista) {
    state = state.con(lista: lista);
    unawaited(
      ref.read(copiaLocalProvider).guardar(usuario, ParteCopia.conductores, {
        'hora': state.hora?.millisecondsSinceEpoch,
        'entera': _entera?.millisecondsSinceEpoch,
        'lista': [for (final c in lista) c.aMapa()],
      }),
    );
  }

  /// Si la pestaña está a la vista. Solo entonces se espera a que vuelva la red.
  void mirar({required bool si}) {
    _mirando = si;
    if (!si) {
      _espera.dejar();
    } else if (_cambioSinRed ||
        (state.fallo ?? state.falloMas)?.motivo == MotivoFallo.sinRed) {
      _espera.falto();
    }
  }

  void _fallo(PedidoFallido e) {
    if (e.motivo != MotivoFallo.sinRed) {
      _espera.dejar();
    } else if (_mirando) {
      _espera.falto();
    }
  }

  /// Se abrió la pestaña o la app volvió con ella delante. Con [todos], los trae todos: para buscar entre ellos.
  Future<void> abrir({bool todos = false}) async {
    final antes = _consultado;
    final ahora = ref.read(relojProvider)();
    if (state.fallo == null &&
        state.falloMas == null &&
        !_cambioSinRed &&
        antes != null &&
        ahora.difference(antes) < _recien) {
      return todos ? await verMas(todos: true) : null;
    }
    await actualizar();
    if (todos) await verMas(todos: true);
  }

  /// Los que siguen a [tras]; sin él, los primeros. Si mientras cambió algo aquí, se vuelve a pedir.
  Future<PaginaConductores> _pagina([ConductorGuardado? tras]) async {
    final r = ref;
    while (true) {
      final antes = _cambios;
      final pagina = await r
          .read(conductoresRepositorioProvider)
          .misConductores(antes: tras?.guardadoEn, antesId: tras?.id);
      if (!r.mounted || antes == _cambios) return pagina;
    }
  }

  /// Pone [pagina] tras lo que ya mandó el servidor. Detrás siguen los del teléfono que aún no han llegado.
  void _juntar(String usuario, PaginaConductores pagina) {
    final nuevos = {for (final c in pagina.conductores) c.id};
    final frescos = {...state.frescos, ...nuevos};
    final antes = state.lista ?? const <ConductorGuardado>[];
    _ultimo = pagina.conductores.lastOrNull ?? _ultimo;
    if (!pagina.mas) _entera = ref.read(relojProvider)();
    state = state.con(mas: pagina.mas, frescos: frescos);
    _poner(usuario, [
      for (final c in antes)
        if (state.frescos.contains(c.id) && !nuevos.contains(c.id)) c,
      ...pagina.conductores,
      if (pagina.mas)
        for (final c in antes)
          if (!frescos.contains(c.id) && !_yaNoEsta(c)) c.sinPreguntar,
    ]);
  }

  /// Iba antes de [_ultimo] y el servidor no lo mandó: ya no lo tiene.
  bool _yaNoEsta(ConductorGuardado c) {
    final (suya, hasta) = (c.guardadoEn, _ultimo?.guardadoEn);
    if (suya == null || hasta == null) return false;
    final orden = DateTime.parse(suya).compareTo(DateTime.parse(hasta));
    return orden > 0 || orden == 0 && c.id.compareTo(_ultimo!.id) < 0;
  }

  Future<void> actualizar() async {
    final r = ref;
    final usuario = r.read(usuarioConPerfilProvider);
    if (usuario == null || _pidiendo) return;
    _pidiendo = true;
    await _copiaLeida;
    if (!r.mounted) return;
    state = state.con(
      cargando: true,
      fallo: () => null,
      falloMas: () => null,
    );
    try {
      final primeros = await _pagina();
      if (!r.mounted) return;
      final ahora = r.read(relojProvider)();
      _consultado = ahora;
      _cambioSinRed = false;
      _espera.dejar();
      state = state.con(
        hora: ahora,
        cargando: false,
        frescos: const {},
        // Ya hay red: se puede volver a probar.
        sinQuitar: {
          for (final MapEntry(:key, :value) in state.sinQuitar.entries)
            if (value.motivo != MotivoFallo.sinRed) key: value,
        },
      );
      _juntar(usuario, primeros);
    } on PedidoFallido catch (e) {
      if (!r.mounted) return;
      state = state.con(cargando: false, fallo: () => e);
      _fallo(e);
    }
    _pidiendo = false;
    final entera = _entera;
    if (state.fallo == null &&
        (entera == null || state.hora!.difference(entera) >= _repaso)) {
      await verMas(todos: true);
    }
  }

  /// Los veinte que siguen o, con [todos], los que queden, también de veinte en veinte.
  Future<void> verMas({bool todos = false}) async {
    final r = ref;
    final usuario = r.read(usuarioConPerfilProvider);
    if (usuario == null || _pidiendo || !state.mas) return;
    _pidiendo = true;
    // Fuera de la construcción: cambia el estado.
    await _copiaLeida;
    if (!r.mounted) return;
    state = state.con(cargandoMas: true, falloMas: () => null);
    try {
      do {
        final pagina = await _pagina(_ultimo);
        if (!r.mounted) return;
        _juntar(usuario, pagina);
      } while (todos && state.mas);
      state = state.con(cargandoMas: false);
      if (!_cambioSinRed) _espera.dejar();
    } on PedidoFallido catch (e) {
      if (!r.mounted) return;
      state = state.con(cargandoMas: false, falloMas: () => e);
      _fallo(e);
    }
    _pidiendo = false;
    // Mientras, guardó a uno: va el primero.
    if (_consultado == null && state.falloMas == null) await actualizar();
  }

  /// Guarda al del viaje terminado [solicitud]. Lanza [PedidoFallido].
  Future<void> guardar(String solicitud, Viaje? viaje) async {
    final r = ref;
    final usuario = r.read(usuarioConPerfilProvider);
    if (usuario == null) return;
    final id = await r.read(conductoresRepositorioProvider).guardar(solicitud);
    await _copiaLeida;
    if (!r.mounted) return;
    _cambios++;
    // Al abrir la pestaña se piden sus datos de ahora.
    _consultado = null;
    r.read(ultimoViajeProvider.notifier).olvidar(solicitud);
    // Lo acababa de quitar y se arrepintió por este camino.
    deshacer(id);
    if (viaje == null) return;
    state = state.con(frescos: {...state.frescos, id});
    // Ya se sabe todo del viaje: queda en el teléfono sin otra consulta.
    _poner(usuario, [
      ConductorGuardado(
        id: id,
        nombre: viaje.nombre,
        tipo: viaje.tipo,
        marca: viaje.marca,
        color: viaje.color,
        telefono: viaje.telefono,
      ),
      for (final c in state.lista ?? const <ConductorGuardado>[])
        if (c.id != id) c,
    ]);
  }

  /// Lo quita de la vista y, si en [plazo] no se deshace, del servidor. Si falla, vuelve a la lista con el motivo.
  void quitar(ConductorGuardado conductor, {Duration plazo = paraDeshacer}) {
    final id = conductor.id;
    if (state.quitando.containsKey(id)) return;
    _contar(id, plazo);
    state = state.con(
      quitando: {...state.quitando, id: Quitando.contando},
      sinQuitar: {...state.sinQuitar}..remove(id),
    );
  }

  void _contar(String id, Duration plazo) =>
      _cuentas[id] = (plazo, Timer(plazo, () => unawaited(_enviarQuitar(id))));

  /// Solo mientras no se haya enviado.
  void deshacer(String id) {
    final cuenta = _cuentas.remove(id);
    if (cuenta == null) return;
    cuenta.$2?.cancel();
    state = state.con(quitando: {...state.quitando}..remove(id));
  }

  /// Con la app escondida nadie puede deshacer: la cuenta se para y, al volver, empieza otra vez.
  void esconder() {
    for (final MapEntry(key: id, value: (plazo, reloj))
        in _cuentas.entries.toList()) {
      reloj?.cancel();
      _cuentas[id] = (plazo, null);
    }
  }

  void volver() {
    for (final MapEntry(key: id, value: (plazo, reloj))
        in _cuentas.entries.toList()) {
      if (reloj == null) _contar(id, plazo);
    }
  }

  Future<void> _enviarQuitar(String id) async {
    final r = ref;
    _cuentas.remove(id);
    final usuario = r.read(usuarioConPerfilProvider);
    if (usuario == null) return;
    state = state.con(quitando: {...state.quitando, id: Quitando.enviando});
    try {
      await r.read(conductoresRepositorioProvider).quitar(id);
    } on PedidoFallido catch (e) {
      if (!r.mounted) return;
      state = state.con(
        quitando: {...state.quitando}..remove(id),
        sinQuitar: {...state.sinQuitar, id: e},
      );
      if (e.motivo == MotivoFallo.sinRed) {
        _cambioSinRed = true;
        _fallo(e);
      }
      return;
    }
    if (!r.mounted) return;
    _cambios++;
    state = state.con(quitando: {...state.quitando}..remove(id));
    _poner(usuario, [
      for (final c in state.lista ?? const <ConductorGuardado>[])
        if (c.id != id) c,
    ]);
    // Si estaba sin red, ya la hay.
    if (_cambioSinRed || state.fallo != null) unawaited(actualizar());
  }
}

final misConductoresProvider =
    NotifierProvider<MisConductoresControl, MisConductoresEstado>(
      MisConductoresControl.new,
    );
