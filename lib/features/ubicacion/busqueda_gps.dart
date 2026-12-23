import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/features/auth/auth_repositorio.dart';
import 'package:soliciviajemoto/features/ubicacion/ubicacion.dart';

enum FaseBusqueda {
  parada,

  /// La lectura normal no dio nada y se sigue escuchando.
  buscando,

  /// Igual, pero ya va para largo: se aconseja otra cosa.
  larga,
}

@immutable
class EstadoBusqueda {
  const new(this.fase, {this.encontrada});

  final FaseBusqueda fase;

  /// La posición con la que acabó la última búsqueda.
  final LecturaGps? encontrada;

  bool get buscando => fase != FaseBusqueda.parada;

  static const titulo = 'Buscando satélites…';

  /// Qué puede hacer mientras.
  String get consejo => fase == FaseBusqueda.larga
      ? 'Aún no llega. Ponte al aire libre o elige tu punto en el mapa.'
      : 'La primera vez puede tardar unos minutos; mejor junto a una ventana.';
}

/// Un GPS que arranca en frío y sin internet tarda minutos: baja del propio satélite dónde está cada uno, unos 30 s seguidos con
/// buena señal. Si a los 20 s de [leer] no hay posición, la pantalla sigue con lo que tenga y aquí se sigue escuchando, una sola
/// vez para toda la app, hasta la primera. No se rinde mientras la app se vea; escondida se apaga, y al volver se sigue.
class BusquedaGps extends Notifier<EstadoBusqueda> {
  /// Desde aquí cambia el consejo.
  static const larga = Duration(minutes: 3);

  StreamSubscription<LecturaGps>? _escucha;
  Timer? _reloj;
  Future<LecturaGps>? _leyendo;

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
    return _leyendo ??= _leer(pedir: pedir).whenComplete(() => _leyendo = null);
  }

  Future<LecturaGps> _leer({required bool pedir}) async {
    try {
      return await ref.read(gpsProvider).leer(pedir: pedir);
    } on GpsNoDisponible catch (e) {
      if (e.sinLectura && ref.mounted) _empezar();
      rethrow;
    }
  }

  /// Ya no hace falta.
  void parar() {
    _interrumpida = false;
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
      _escucha = ref
          .read(gpsProvider)
          .buscar()
          .listen(
            (l) => _acabar(encontrada: l),
            // Apagaron la ubicación o quitaron el permiso: lo dirá la próxima lectura.
            onError: (Object _) => _acabar(),
            onDone: _acabar,
          );
      _reloj = Timer(
        larga,
        () => state = const EstadoBusqueda(FaseBusqueda.larga),
      );
    }
    if (!state.buscando) state = const EstadoBusqueda(FaseBusqueda.buscando);
  }

  void _acabar({LecturaGps? encontrada}) {
    _callar();
    state = EstadoBusqueda(FaseBusqueda.parada, encontrada: encontrada);
  }

  void _callar() {
    _reloj?.cancel();
    _reloj = null;
    unawaited(_escucha?.cancel());
    _escucha = null;
  }
}

final busquedaGpsProvider = NotifierProvider<BusquedaGps, EstadoBusqueda>(
  BusquedaGps.new,
);
