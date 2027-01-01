import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/core/copia_local.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/features/auth/auth_repositorio.dart';
import 'package:soliciviajemoto/features/auxilio/auxilio.dart';
import 'package:soliciviajemoto/features/auxilio/auxilio_control.dart';
import 'package:soliciviajemoto/features/funciones/funciones.dart';
import 'package:soliciviajemoto/features/inicio/ritmo_envio.dart';
import 'package:soliciviajemoto/features/inicio/servicio_turno.dart';
import 'package:soliciviajemoto/features/inicio/turno.dart';
import 'package:soliciviajemoto/features/licencia/licencia.dart';
import 'package:soliciviajemoto/features/pedidos/pedido.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';
import 'package:soliciviajemoto/features/ubicacion/ciudad_gps.dart';
import 'package:soliciviajemoto/features/ubicacion/correccion.dart';
import 'package:soliciviajemoto/features/ubicacion/ubicacion.dart';
import 'package:soliciviajemoto/features/ubicacion/vigia_ubicacion.dart';

/// Horas de recogida de los viajes aceptados, según la última consulta. Las pone el control del conductor.
class Recogidas extends Notifier<List<DateTime>> {
  @override
  List<DateTime> build() {
    ref.watch(usuarioConPerfilProvider);
    return const [];
  }

  // Un método se lee mejor que asignar desde fuera.
  // ignore: use_setters_to_change_properties
  void poner(List<DateTime> horas) => state = horas;
}

final recogidasProvider = NotifierProvider<Recogidas, List<DateTime>>(
  Recogidas.new,
);

/// Los viajes que lleva, según la última consulta; null si aún no se sabe. Los pone el control del conductor, y de aquí los
/// quita [CompartirPosicion] cuando el servidor le dice que ya no siguen.
class ViajesQueLleva extends Notifier<List<Viaje>?> {
  @override
  List<Viaje>? build() {
    ref.watch(usuarioConPerfilProvider);
    return null;
  }

  // ignore: use_setters_to_change_properties
  void poner(List<Viaje> viajes) => state = viajes;
}

final viajesQueLlevaProvider = NotifierProvider<ViajesQueLleva, List<Viaje>?>(
  ViajesQueLleva.new,
);

/// Cuándo llegó a recoger al cliente que lleva ahora, o null si no lleva a nadie. Lo pone el control del conductor.
class ClienteABordo extends Notifier<DateTime?> {
  @override
  DateTime? build() {
    ref.watch(usuarioConPerfilProvider);
    return null;
  }

  // ignore: use_setters_to_change_properties
  void poner(DateTime? desde) => state = desde;
}

final clienteABordoProvider = NotifierProvider<ClienteABordo, DateTime?>(
  ClienteABordo.new,
);

/// La app está delante. Con la barra de avisos bajada también se ve.
bool get appALaVista => switch (WidgetsBinding.instance.lifecycleState) {
  null || AppLifecycleState.resumed || AppLifecycleState.inactive => true,
  _ => false,
};

/// Lo que el inicio enseña del turno.
@immutable
class EstadoTurno {
  const new({
    this.lectura,
    this.enviada,
    this.aviso = AvisoTurno.disponible,
    this.cortado = false,
    this.sinGps,
    this.aMano = false,
    this.dejado = false,
  });

  /// La última del GPS, o el punto que puso él mientras el GPS no dé uno mejor ([aMano]).
  final LecturaGps? lectura;

  /// La última que llegó al servidor.
  final LatLng? enviada;
  final AvisoTurno aviso;

  /// El teléfono cerró la app mientras estaba disponible, sin que nadie lo pidiera.
  final bool cortado;

  /// Por qué el GPS no da posiciones; null si las da.
  final GpsNoDisponible? sinGps;

  final bool aMano;

  /// No contestó si seguía ahí y se le quitó «Disponible».
  final bool dejado;

  EstadoTurno conSinGps(GpsNoDisponible? sinGps) => EstadoTurno(
    lectura: lectura,
    enviada: enviada,
    aviso: aviso,
    cortado: cortado,
    sinGps: sinGps,
    aMano: aMano,
  );

  EstadoTurno con({
    LecturaGps? lectura,
    LatLng? enviada,
    AvisoTurno? aviso,
    bool? cortado,
    bool? aMano,
  }) => EstadoTurno(
    lectura: lectura ?? this.lectura,
    enviada: enviada ?? this.enviada,
    aviso: aviso ?? this.aviso,
    cortado: cortado ?? this.cortado,
    sinGps: sinGps,
    aMano: aMano ?? this.aMano,
  );
}

/// Mientras el conductor está disponible, manda su posición cuando lo dice [Turno], también con la pantalla apagada
/// gracias a [ServicioTurno]. Yendo a ayudar a otro, aunque haya dejado de estarlo: quien espera tiene que verle venir.
///
/// Corre siempre en el Dart de la app, nunca en otro isolate: la sesión de Supabase se renueva en un solo sitio.
class CompartirPosicion extends Notifier<EstadoTurno> {
  static const _plazo = Duration(seconds: 30);

  /// Sin permiso o con la ubicación apagada, cada cuánto se vuelve a mirar.
  static const _sinGps = Duration(minutes: 5);

  Turno? _turno;
  bool _enMarcha = false;
  bool _dejando = false;

  StreamSubscription<LecturaGps>? _gps;

  /// Cada cuánto lee el GPS; null = apagado.
  Duration? _cadaCuanto;

  /// Cuenta los cambios del GPS: uno a medias que ya no vale se abandona.
  int _vez = 0;
  bool _gpsFallo = false;

  /// Mientras falla: si fue por apagar la ubicación, al encenderla se prueba ya, sin esperar los [_sinGps].
  late final _vigia = VigiaUbicacion(
    gps: () => ref.read(gpsProvider),
    alEncender: _revisar,
    escondida: true,
  );

  Timer? _proximo;
  DateTime? _alarma;

  bool _conServicio = false;
  bool _hayRed = true;
  bool _despierto = false;

  /// El punto a mano que el servidor ya tiene marcado: repetirlo es un «sigo aquí» como los demás.
  LatLng? _marcado;

  /// Se está preguntando por una ayuda: el teléfono no debe dormirse aún.
  bool _preguntando = false;

  ServicioTurno get _servicio => ref.read(servicioTurnoProvider);
  DateTime get _ahora => ref.read(relojProvider)();

  bool get _activo => _trabaja || _ayudando;

  /// Conductor disponible y con sesión. Sin licencia, solo mientras va a recoger a un cliente que ya le eligió.
  bool get _trabaja =>
      _disponible &&
      (ref.read(licenciaProvider).vale ||
          Cadencia.segun(ref.read(recogidasProvider), _ahora) ==
              Cadencia.recogida);

  /// Va hacia quien pidió ayuda. A su hora se cierra sola: sin red no se queda el GPS encendido.
  bool get _ayudando {
    if (_conductor == null) return false;
    final ayuda = ref.read(auxilioProvider);
    return ayuda.enCamino && (ayuda.actual!.caducaEn?.isAfter(_ahora) ?? false);
  }

  bool get _disponible => _conductor?.disponible ?? false;

  /// El perfil, si es de conductor y de quien tiene la sesión.
  Perfil? get _conductor {
    final usuario = ref.read(usuarioProvider).value;
    final perfil = ref.read(perfilProvider).value;
    return usuario != null &&
            perfil?.id == usuario.id &&
            perfil?.rol == Rol.conductor
        ? perfil
        : null;
  }

  /// Sin licencia y con un viaje para más tarde: se empieza cuando el cliente ya puede verle venir.
  void _esperarRecogida() {
    if (!_disponible) return;
    final ahora = _ahora;
    final empiezan = [
      for (final r in ref.read(recogidasProvider))
        r.subtract(Cadencia.margenRecogida),
    ].where((d) => !d.isBefore(ahora)).toList()..sort();
    final primera = empiezan.firstOrNull;
    if (primera == null) return;
    _proximo = Timer(
      primera.difference(ahora) + const Duration(seconds: 1),
      _revisar,
    );
  }

  @override
  EstadoTurno build() {
    final servicio = ref.read(servicioTurnoProvider);
    final sucesos = servicio.sucesos.listen(_alSuceder);
    final ciclo = AppLifecycleListener(
      onResume: _revisar,
      onHide: _revisar,
      onDetach: _alCerrarPantalla,
    );
    // Se escucha en vez de recalcular: en segundo plano no hay pantallas que pidan el valor nuevo.
    ref
      ..listen(usuarioProvider, (_, _) => _revisarLuego())
      ..listen(perfilProvider, (_, _) => _revisarLuego())
      ..listen(licenciaProvider, (_, _) => _revisarLuego())
      ..listen(recogidasProvider, (_, _) => _revisarLuego())
      ..listen(clienteABordoProvider, (_, _) => _revisarLuego())
      ..listen(
        auxilioProvider.select((e) => e.enCamino),
        (_, _) => _revisarLuego(),
      )
      ..onDispose(() {
        unawaited(sucesos.cancel());
        ciclo.dispose();
        _vez++;
        unawaited(_gps?.cancel());
        _vigia.mirar(si: false);
        _proximo?.cancel();
        if (_conServicio) unawaited(servicio.parar());
      });
    _revisarLuego();
    return const EstadoTurno();
  }

  /// Justo antes de ponerse disponible: manda [punto] y lo cuenta como último envío, para no repetirlo.
  /// Lanza una excepción si no llega.
  Future<void> enviarAhora(LatLng punto) async {
    final turno = Turno(ahora: ref.read(relojProvider))..posicion(punto);
    if (!_enMarcha) {
      _turno = turno;
      _olvidarAMano();
    }
    unawaited(_mirarAyuda(await _enviar(turno)));
  }

  /// Dice en el mapa dónde está, antes de ponerse disponible o ya estándolo. Lanza [RegistroFallido] si el servidor no lo
  /// recibe o no lo quiere, y entonces todo sigue como estaba.
  Future<void> ponerAMano(LatLng punto) async {
    await ref.read(perfilRepositorioProvider).ponerAMano(punto).timeout(_plazo);
    if (!ref.mounted) return;
    _marcado = punto;
    final turno = _enMarcha ? _turno! : Turno(ahora: ref.read(relojProvider));
    turno
      ..ponerAMano(punto)
      ..sinPreguntas()
      ..empezarEnvio()
      ..enviado();
    _turno = turno;
    _guardarAMano();
    _apuntarSitio(punto);
    if (!_enMarcha) return;
    state = state.con(
      lectura: LecturaGps(punto, 0),
      enviada: punto,
      aMano: true,
    );
    _revisar();
  }

  /// Para seguir ahí si el teléfono cierra la app.
  void _guardarAMano() {
    final turno = _turno;
    final id = ref.read(perfilProvider).value?.id;
    if (id == null || turno == null) return;
    if ((turno.aMano, turno.aManoEn) case (final p?, final en?)) {
      unawaited(
        ref.read(copiaLocalProvider).guardar(id, ParteCopia.aMano, {
          'punto': [p.latitude, p.longitude],
          'en': en.millisecondsSinceEpoch,
        }),
      );
    }
  }

  void _olvidarAMano() {
    _marcado = null;
    unawaited(ref.read(copiaLocalProvider).quitar(ParteCopia.aMano));
  }

  /// En el teléfono siempre, haya red o no: la próxima vez el mapa abre aquí.
  void _apuntarSitio(LatLng punto) {
    if (ref.read(perfilProvider).value?.id case final id?) {
      unawaited(
        ref.read(copiaLocalProvider).guardar(id, ParteCopia.ultimaLectura, {
          'punto': [punto.latitude, punto.longitude],
          'en': _ahora.millisecondsSinceEpoch,
        }),
      );
    }
  }

  /// Deja de estar disponible aunque no haya red: aquí ya, y en el servidor en cuanto se pueda.
  Future<void> dejar() async {
    if (_dejando) return;
    _dejando = true;
    _proximo?.cancel();
    _ponerGps(null);
    try {
      // El servicio aguanta hasta que el servidor conteste (o se agote el plazo): con la pantalla apagada, sin él el
      // aviso podría no salir.
      await ref.read(perfilProvider.notifier).dejarDeEstarDisponible();
    } finally {
      _dejando = false;
      _revisar();
    }
  }

  /// No contestó: se le quita y se le dice, también con la app escondida.
  Future<void> _dejarSolo() async {
    if (_dejando) return;
    if (_conServicio && !appALaVista) unawaited(_servicio.despedir());
    await dejar();
    if (ref.mounted && !_enMarcha) state = const EstadoTurno(dejado: true);
  }

  /// «Sigo trabajando» o «Sigo aquí».
  void seguir() {
    final turno = _turno;
    if (turno == null) return;
    turno.seguir();
    if (turno.aMano case final punto?) {
      _guardarAMano();
      state = state.con(lectura: LecturaGps(punto, 0), aMano: true);
    }
    _revisar();
  }

  /// Pudo dar el permiso: el GPS se vuelve a probar ya.
  void probarGps() => _revisar();

  void olvidarCorte() => state = state.con(cortado: false);

  void _alSuceder(SucesoTurno suceso) {
    if (!ref.mounted) return;
    switch (suceso) {
      case SucesoTurno.hayRed:
        _despierto = true;
        _hayRed = true;
        _turno?.red(hay: true);
        _revisar();
      case SucesoTurno.sinRed:
        _hayRed = false;
        _turno?.red(hay: false);
        _revisar();
      case SucesoTurno.desperto:
        _despierto = true;
        _alarma = null;
        _revisar();
      case SucesoTurno.dejar:
        unawaited(dejar());
      case SucesoTurno.seguir:
        seguir();
      case SucesoTurno.ayuda:
        // De eso se ocupa `AvisosAyuda`.
        break;
      case SucesoTurno.cerrado:
        // Se vuelve a intentar cuando la app esté a la vista; sin él, no hay quien avise de la red.
        _conServicio = false;
        _alarma = null;
        _hayRed = true;
        _turno?.red(hay: true);
    }
  }

  /// Quitaron la app de recientes. Al irse la pantalla, geolocator (teléfonos sin servicios de Google) corta la lectura sin
  /// avisar: hay que abrirla otra vez.
  void _alCerrarPantalla() {
    _ponerGps(null);
    _revisar();
  }

  /// Los cambios de otros proveedores pueden llegar mientras se pinta, y entonces no se puede cambiar el estado.
  void _revisarLuego() => scheduleMicrotask(_revisar);

  /// Un viaje más largo no lo hay: así, si nadie lo termina, el GPS no se queda encendido sin red.
  static const _viajeLargo = Duration(hours: 4);

  bool get _enViaje {
    final aBordo = ref.read(clienteABordoProvider);
    return Cadencia.segun(ref.read(recogidasProvider), _ahora) ==
            Cadencia.recogida ||
        _ayudando ||
        aBordo != null && _ahora.difference(aBordo).abs() < _viajeLargo;
  }

  /// Mira qué toca y lo hace. Se puede llamar siempre que cambie algo.
  void _revisar() {
    if (!ref.mounted || _dejando) return;
    _proximo?.cancel();
    if (!_activo) {
      _parar();
      return _esperarRecogida();
    }
    if (!_enMarcha) _empezar();
    final trabaja = _trabaja;
    final turno = _turno!
      ..cadencia = _ayudando
          ? Cadencia.recogida
          : Cadencia.segun(ref.read(recogidasProvider), _ahora)
      ..gpsSinRed = appALaVista || _enViaje
      ..enViaje = _enViaje
      ..ajustes = ref.read(funcionesProvider).ubicacion;
    // Las preguntas son para quien está disponible.
    if (!trabaja) turno.sinPreguntas();
    final paso = turno.paso();
    if (paso.parar) {
      unawaited(_dejarSolo());
      return;
    }
    final aviso = !trabaja
        ? AvisoTurno.ayuda
        : paso.aviso == AvisoTurno.disponible &&
              !ref.read(licenciaProvider).vale
        ? AvisoTurno.viaje
        : paso.aviso;
    if (aviso != state.aviso) {
      state = state.con(aviso: aviso);
      if (_conServicio) unawaited(_servicio.avisar(aviso));
    }
    _asegurarServicio();
    _ponerGps(paso.gps ? turno.cadencia.espera : null);
    if (paso.enviar) {
      unawaited(_enviarYSeguir(turno));
      return;
    }
    if (_despierto && !paso.ocupado && !_preguntando) _dormir();
    _programar(paso.revisarEn);
  }

  void _empezar() {
    _enMarcha = true;
    final nuevo = _turno == null;
    final turno = _turno ??= Turno(ahora: ref.read(relojProvider));
    state = turno.aMano == null
        ? state.con()
        : state.con(
            lectura: LecturaGps(turno.aMano!, 0),
            enviada: turno.aMano,
            aMano: true,
          );
    if (!_hayRed) _turno!.red(hay: false);
    unawaited(_apuntarInicio(mirarCorte: nuevo));
  }

  /// Si al abrir la app ya constaba un turno abierto, el teléfono la cerró a mitad.
  Future<void> _apuntarInicio({required bool mirarCorte}) async {
    final id = ref.read(perfilProvider).value?.id;
    if (id == null) return;
    final copia = ref.read(copiaLocalProvider);
    final cortado = mirarCorte && await copia.marcado(id, Marca.turnoAbierto);
    if (!ref.mounted || !_enMarcha) return;
    if (cortado) state = state.con(cortado: true);
    if (mirarCorte) await _recordarSitio(id);
    if (!ref.mounted || !_enMarcha) return;
    await copia.marcar(id, Marca.turnoAbierto, puesta: true);
  }

  /// Abre la app estando disponible: sigue en el punto que puso, si el GPS no contestó antes. Si no puso ninguno, se recuerda
  /// dónde estaba por si hay que preguntárselo.
  Future<void> _recordarSitio(String id) async {
    final copia = ref.read(copiaLocalProvider);
    final suyo = _leerSitio(await copia.leer(id, ParteCopia.aMano));
    final ultimo = _leerSitio(await copia.leer(id, ParteCopia.ultimaLectura));
    final turno = _turno;
    if (!ref.mounted || !_enMarcha || turno == null || !turno.sinPosicion) {
      return;
    }
    if (suyo != null) {
      turno.ponerAMano(suyo.punto, en: suyo.en);
      state = state.con(lectura: LecturaGps(suyo.punto, 0), aMano: true);
      _revisar();
    } else if (ultimo != null &&
        _ahora.difference(ultimo.en).abs() < PuntoConfirmado.vale) {
      turno.sitio ??= ultimo.punto;
    }
  }

  static ({LatLng punto, DateTime en})? _leerSitio(
    Map<String, dynamic>? datos,
  ) => switch (datos) {
    {'punto': [final num lat, final num lon], 'en': final int en} => (
      punto: LatLng(lat.toDouble(), lon.toDouble()),
      en: DateTime.fromMillisecondsSinceEpoch(en),
    ),
    _ => null,
  };

  void _parar() {
    if (!_enMarcha) return;
    _enMarcha = false;
    _turno = null;
    _ponerGps(null);
    _alarma = null;
    _despierto = false;
    if (_conServicio) unawaited(_servicio.parar());
    _conServicio = false;
    _hayRed = true;
    _olvidarAMano();
    state = const EstadoTurno();
    unawaited(ref.read(copiaLocalProvider).desmarcar(Marca.turnoAbierto));
  }

  /// Android solo deja empezarlo con la app a la vista; si ahora no lo está, se hará al volver.
  void _asegurarServicio() {
    final ciclo = WidgetsBinding.instance.lifecycleState;
    if (_conServicio || (ciclo != null && ciclo != AppLifecycleState.resumed)) {
      return;
    }
    _conServicio = true;
    unawaited(
      _servicio.empezar(state.aviso).then((bien) {
        if (!bien) _conServicio = false;
      }),
    );
  }

  void _ponerGps(Duration? cada) {
    if (cada == _cadaCuanto && !(_gpsFallo && cada != null)) return;
    _cadaCuanto = cada;
    _gpsFallo = false;
    final vez = ++_vez;
    final antes = _gps;
    _gps = null;
    // Antes de abrir otra: solo hay una lectura a la vez.
    unawaited(antes?.cancel());
    if (cada == null) return _vigia.mirar(si: false);
    _gps = ref
        .read(gpsProvider)
        .seguir(cada: cada)
        .listen(
          (l) {
            if (vez != _vez) return;
            _vigia.mirar(si: false);
            if (!(_turno?.posicion(l.punto, error: l.error()) ?? true)) {
              // Vale más lo que dijo él.
              state = state.conSinGps(null);
              return _revisar();
            }
            if (state.aMano) _olvidarAMano();
            state = state.con(lectura: l, aMano: false).conSinGps(null);
            // Con un cliente, la ciudad por la que pasa no cuenta. Preguntarla gastaría datos.
            if (!_enViaje) {
              unawaited(
                ref.read(ciudadGpsProvider.notifier).mirar(l, preguntar: false),
              );
            }
            _revisar();
          },
          // Si el GPS se corta, se sigue diciendo «sigo aquí» con la última posición y se vuelve a probar.
          onError: (Object e) {
            if (vez != _vez) return;
            _gpsFallo = true;
            _vigia.mirar(si: true);
            if (e is GpsNoDisponible) state = state.conSinGps(e);
            final revisarEn = _turno?.paso().revisarEn ?? _sinGps;
            _programar(revisarEn < _sinGps ? revisarEn : _sinGps);
          },
        );
  }

  /// Preguntar por las ayudas añade unos bytes a cada envío: solo quien quiere ayudar o tiene una en marcha.
  bool get _conAyuda {
    final ayuda = ref.read(auxilioProvider);
    return (ayuda.actual?.vivo ?? false) ||
        ref.read(funcionesProvider).auxilio != null &&
            quiereAyudar(ayuda, _conductor);
  }

  /// Devuelve lo que diga el servidor de las ayudas.
  Future<AuxilioDicho?> _enviar(Turno turno) async {
    final punto = turno.empezarEnvio();
    if (punto == null) return null;
    _apuntarSitio(punto);
    try {
      AuxilioDicho? dicho;
      final viajes = [
        for (final v in ref.read(viajesQueLlevaProvider) ?? const <Viaje>[])
          if (!v.olvidado(_ahora)) v.id,
      ];
      if (turno.aMano == punto && _marcado != punto) {
        await ref
            .read(perfilRepositorioProvider)
            .ponerAMano(punto)
            .timeout(_plazo);
        _marcado = punto;
      } else if (_conAyuda || viajes.isNotEmpty) {
        final r = await ref
            .read(auxilioRepositorioProvider)
            // El servidor mira diez como mucho.
            .enviarPosicion(
              punto,
              ayuda: _conAyuda,
              viajes: viajes.take(10).toList(),
            )
            .timeout(_plazo);
        dicho = r.auxilio;
        _quitarCerrados(r.cerrados);
      } else {
        await ref
            .read(perfilRepositorioProvider)
            .actualizarPosicion(punto)
            .timeout(_plazo);
      }
      turno.enviado();
      if (ref.mounted) state = state.con(enviada: punto);
      return dicho;
    } on RegistroFallido catch (e) {
      turno.fallo();
      if (!e.sinRed && turno.aMano == punto) {
        turno.quitarAMano();
        _olvidarAMano();
        if (ref.mounted) state = state.con(aMano: false);
      }
      rethrow;
    } on Object {
      turno.fallo();
      rethrow;
    }
  }

  /// Uno cerrado por él mientras se enviaba ya no está en la lista: no es noticia.
  void _quitarCerrados(List<String> cerrados) {
    if (!ref.mounted) return;
    final lleva = ref.read(viajesQueLlevaProvider) ?? const <Viaje>[];
    final quedan = lleva.where((v) => !cerrados.contains(v.id)).toList();
    if (quedan.length == lleva.length) return;
    ref.read(viajesQueLlevaProvider.notifier).poner(quedan);
    ref.read(recogidasProvider.notifier).poner([
      for (final v in quedan) v.recogidaEn,
    ]);
    if (!appALaVista) unawaited(_servicio.viajeCerrado());
  }

  /// Lo que haya que preguntar se espera: con la pantalla apagada, el teléfono se dormiría antes de la respuesta.
  Future<void> _mirarAyuda(AuxilioDicho? dicho) async {
    if (!ref.mounted) return;
    _preguntando = true;
    try {
      await ref
          .read(auxilioProvider.notifier)
          .alMoverse(dicho, aLaVista: appALaVista)
          .timeout(_plazo);
    } on TimeoutException {
      // Se vuelve a mirar en el siguiente envío.
    } finally {
      _preguntando = false;
    }
  }

  Future<void> _enviarYSeguir(Turno turno) async {
    if (_conServicio) {
      _despierto = true;
      unawaited(_servicio.despierto(si: true));
    }
    try {
      await _mirarAyuda(await _enviar(turno));
    } on Exception {
      // Sin red: el turno ya sabe cuándo reintentar, con la posición que haya entonces.
    }
    _revisar();
  }

  void _dormir() {
    _despierto = false;
    if (_conServicio) unawaited(_servicio.despierto(si: false));
  }

  /// Un temporizador mientras el teléfono está despierto y una alarma de Android por si se duerme.
  void _programar(Duration espera) {
    _proximo?.cancel();
    _proximo = Timer(espera, _revisar);
    if (!_conServicio) return;
    final cuando = _ahora.add(espera);
    final puesta = _alarma;
    // Mover la alarma unos segundos en cada lectura no aporta nada.
    if (puesta != null &&
        puesta.isAfter(_ahora) &&
        puesta.difference(cuando).abs() < const Duration(seconds: 30)) {
      return;
    }
    _alarma = cuando;
    unawaited(_servicio.despertarEn(espera));
  }
}

final compartirPosicionProvider =
    NotifierProvider<CompartirPosicion, EstadoTurno>(CompartirPosicion.new);
