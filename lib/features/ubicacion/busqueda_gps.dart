import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/features/auth/auth_repositorio.dart';
import 'package:soliciviajemoto/features/ubicacion/ubicacion.dart';

enum FaseBusqueda {
  parada,

  /// La lectura normal, que espera hasta 20 s.
  leyendo,

  /// La lectura normal no dio nada y se sigue escuchando.
  buscando,

  /// Igual, pero ya va para largo: se aconseja otra cosa.
  larga,

  /// Apagaron la ubicación a mitad: al encenderla sigue sola.
  apagada,
}

@immutable
class EstadoBusqueda {
  const new(this.fase, {this.encontrada, this.conSatelites});

  final FaseBusqueda fase;

  /// La posición con la que acabó la última búsqueda.
  final LecturaGps? encontrada;

  /// Si al teléfono le llega algún satélite; null mientras no es seguro.
  final bool? conSatelites;

  /// No se rinde: quien lea ahora no espera, la recibirá en [encontrada].
  bool get buscando => switch (fase) {
    FaseBusqueda.buscando || FaseBusqueda.larga || FaseBusqueda.apagada => true,
    FaseBusqueda.parada || FaseBusqueda.leyendo => false,
  };

  bool get apagada => fase == FaseBusqueda.apagada;

  /// El GPS está trabajando: es lo que enseña el anillo de «ubicarse».
  bool get ocupada => fase != FaseBusqueda.parada && !apagada;

  static const buscandoTitulo = 'Buscando tu ubicación…';

  String get titulo => apagada ? 'La ubicación está apagada' : buscandoTitulo;

  /// Para la píldora sobre el mapa, mientras busca: lo que pasa, sin tener que tocar nada.
  String get corto => switch (conSatelites) {
    false => 'Sin señal aquí · sal afuera',
    true => 'Ya vemos satélites…',
    null => buscandoTitulo,
  };

  /// Lo mismo para el conductor, corto: tiene un botón para decir dónde está.
  String get consejoConductor =>
      conSatelites == false || fase == FaseBusqueda.larga
      ? 'Aquí no llega el GPS. Sal al aire libre o di dónde estás.'
      : apagada
      ? 'Enciéndela o di dónde estás.'
      : 'Puede tardar. Si tienes prisa, di dónde estás.';

  /// Qué puede hacer mientras.
  String get consejo => apagada
      ? 'Enciéndela y seguimos buscando.'
      : conSatelites == false
      ? 'Aquí no llega señal de satélites: sal al aire libre o elige en el mapa.'
      : fase == FaseBusqueda.larga
      ? 'Aún no llega. Ponte al aire libre o elige tu punto en el mapa.'
      : conSatelites ?? false
      ? 'Ya vemos satélites, falta poco.'
      : 'La primera vez puede tardar unos minutos; mejor junto a una ventana.';
}

/// Un GPS que arranca en frío y sin internet tarda minutos: baja del propio satélite dónde está cada uno, unos 30 s seguidos con
/// buena señal. Si a los 20 s de [leer] no hay posición, la pantalla sigue con lo que tenga y aquí se sigue escuchando, una sola
/// vez para toda la app, hasta la primera. No se rinde mientras la app se vea, ni si apagan la ubicación un momento; escondida
/// se apaga, y al volver se sigue.
class BusquedaGps extends Notifier<EstadoBusqueda> {
  /// Desde aquí cambia el consejo.
  static const larga = Duration(minutes: 3);

  /// Sin ver ninguno en este rato, ahí no llega la señal.
  static const sinSatelites = Duration(minutes: 1);

  StreamSubscription<LecturaGps>? _escucha;
  StreamSubscription<SenalGps>? _senal;
  Timer? _reloj;
  Timer? _relojSenal;
  Future<LecturaGps>? _leyendo;

  /// Se dejó de esperar a mitad de la lectura normal: si no da nada, no se sigue.
  bool _dejada = false;

  /// La app se escondió a mitad.
  bool _interrumpida = false;

  @override
  EstadoBusqueda build() {
    // Al cambiar de cuenta ya no la espera nadie.
    ref.watch(usuarioProvider.select((u) => u.value?.id));
    _interrumpida = false;
    final ciclo = AppLifecycleListener(
      onHide: () {
        if (!state.buscando) return;
        _callar();
        _interrumpida = true;
      },
      onShow: () {
        if (!_interrumpida) return;
        _interrumpida = false;
        _empezar();
      },
    );
    ref.onDispose(() {
      ciclo.dispose();
      _callar();
    });
    return const EstadoBusqueda(FaseBusqueda.parada);
  }

  /// Como [Gps.leer], pero si no hay posición se sigue buscando: quien la espera la recibe en [EstadoBusqueda.encontrada].
  /// Mientras se busca no se lee otra vez: falla en el acto.
  Future<LecturaGps> leer({bool pedir = false}) {
    if (state.buscando) return Future.error(sinPosicion);
    _dejada = false;
    return _leyendo ??= _leer(pedir: pedir).whenComplete(() => _leyendo = null);
  }

  Future<LecturaGps> _leer({required bool pedir}) async {
    final gps = ref.read(gpsProvider);
    // Se llama mientras se construye la pantalla, y ahí no se puede cambiar el estado.
    await null;
    if (ref.mounted) state = const EstadoBusqueda(FaseBusqueda.leyendo);
    var sigue = false;
    try {
      return await gps.leer(pedir: pedir);
    } on GpsNoDisponible catch (e) {
      sigue = e.sinLectura && !_dejada;
      rethrow;
    } finally {
      if (ref.mounted) sigue ? _empezar() : _acabar();
    }
  }

  /// Ya no hace falta.
  void parar() {
    _interrumpida = false;
    _dejada = true;
    _acabar();
  }

  void _empezar() {
    _callar();
    final ciclo = WidgetsBinding.instance.lifecycleState;
    if (ciclo == AppLifecycleState.hidden ||
        ciclo == AppLifecycleState.paused) {
      // Se salió mientras se leía: empieza al volver.
      _interrumpida = true;
    } else {
      final gps = ref.read(gpsProvider);
      _escucha = gps.buscar().listen(
        (l) => _acabar(encontrada: l),
        // Quitaron el permiso: lo dirá la próxima lectura.
        onError: (Object _) => _acabar(),
        onDone: _acabar,
      );
      _senal = gps.senal().listen(_alCambiarSenal, onError: (Object _) {});
      _ponerReloj();
    }
    if (!state.buscando) state = const EstadoBusqueda(FaseBusqueda.buscando);
  }

  void _ponerReloj() {
    _reloj?.cancel();
    _reloj = Timer(
      larga,
      () => state = EstadoBusqueda(
        FaseBusqueda.larga,
        conSatelites: state.conSatelites,
      ),
    );
  }

  void _alCambiarSenal(SenalGps s) {
    if (s == SenalGps.sinSatelites) {
      _relojSenal ??= Timer(
        sinSatelites,
        () => state = EstadoBusqueda(state.fase, conSatelites: false),
      );
      return;
    }
    _relojSenal?.cancel();
    _relojSenal = null;
    switch (s) {
      case SenalGps.apagada:
        _reloj?.cancel();
        state = const EstadoBusqueda(FaseBusqueda.apagada);
      case SenalGps.encendida:
        if (!state.apagada) return;
        _ponerReloj();
        state = const EstadoBusqueda(FaseBusqueda.buscando);
      case SenalGps.conSatelites || SenalGps.sinSatelites:
        state = EstadoBusqueda(state.fase, conSatelites: true);
    }
  }

  void _acabar({LecturaGps? encontrada}) {
    _callar();
    state = EstadoBusqueda(FaseBusqueda.parada, encontrada: encontrada);
  }

  void _callar() {
    _reloj?.cancel();
    _reloj = null;
    _relojSenal?.cancel();
    _relojSenal = null;
    unawaited(_escucha?.cancel());
    _escucha = null;
    unawaited(_senal?.cancel());
    _senal = null;
  }
}

final busquedaGpsProvider = NotifierProvider<BusquedaGps, EstadoBusqueda>(
  BusquedaGps.new,
);

/// La última posición que valió en el inicio y cuándo se leyó: «Tu pedido» parte de ella sin esperar otra.
class UltimaLectura extends Notifier<({LecturaGps lectura, DateTime en})?> {
  @override
  ({LecturaGps lectura, DateTime en})? build() {
    ref.watch(usuarioProvider.select((u) => u.value?.id));
    return null;
  }

  void poner(LecturaGps lectura, DateTime en) =>
      state = (lectura: lectura, en: en);
}

final ultimaLecturaProvider =
    NotifierProvider<UltimaLectura, ({LecturaGps lectura, DateTime en})?>(
      UltimaLectura.new,
    );
