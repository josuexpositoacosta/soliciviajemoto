import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/core/copia_local.dart';
import 'package:soliciviajemoto/core/fallos.dart';
import 'package:soliciviajemoto/core/mapa/encuadre.dart';
import 'package:soliciviajemoto/core/mapa/mapa_cuba.dart';
import 'package:soliciviajemoto/core/mapa/motor_mapa.dart';
import 'package:soliciviajemoto/core/red/aviso_red.dart';
import 'package:soliciviajemoto/core/red/espera_red.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/core/router/rutas.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/barra.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/cabecera.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/core/ui/viaje.dart';
import 'package:soliciviajemoto/features/auth/auth_repositorio.dart';
import 'package:soliciviajemoto/features/cerca/cerca.dart';
import 'package:soliciviajemoto/features/cerca/cerca_control.dart';
import 'package:soliciviajemoto/features/cerca/conductor_elegido.dart';
import 'package:soliciviajemoto/features/cerca/ficha.dart';
import 'package:soliciviajemoto/features/cerca/filtro_control.dart';
import 'package:soliciviajemoto/features/cerca/filtros_cerca.dart';
import 'package:soliciviajemoto/features/conductores/numeros_ficha.dart';
import 'package:soliciviajemoto/features/inicio/accesos_rapidos.dart';
import 'package:soliciviajemoto/features/inicio/barra_buscar.dart';
import 'package:soliciviajemoto/features/inicio/lista_cerca.dart';
import 'package:soliciviajemoto/features/inicio/mapa_cerca.dart';
import 'package:soliciviajemoto/features/inicio/memoria_inicio.dart';
import 'package:soliciviajemoto/features/inicio/posicion_enviada.dart';
import 'package:soliciviajemoto/features/inicio/refresco_mapa.dart';
import 'package:soliciviajemoto/features/inicio/resumen_cerca.dart';
import 'package:soliciviajemoto/features/inicio/tarjetas_mapa.dart';
import 'package:soliciviajemoto/features/licencia/licencia_pantalla.dart';
import 'package:soliciviajemoto/features/lugares/guardar_lugar_pantalla.dart';
import 'package:soliciviajemoto/features/lugares/lugar.dart';
import 'package:soliciviajemoto/features/lugares/mis_lugares.dart';
import 'package:soliciviajemoto/features/lugares/pedir_a.dart';
import 'package:soliciviajemoto/features/pedidos/formato.dart'
    show primerNombre;
import 'package:soliciviajemoto/features/pedidos/pedido_en_curso.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart'
    show EnlaceAccion, NotaPrimero;
import 'package:soliciviajemoto/features/perfil/perfil.dart';
import 'package:soliciviajemoto/features/ubicacion/correccion.dart';
import 'package:soliciviajemoto/features/ubicacion/ubicacion.dart';

/// P05 · Inicio del cliente: el mapa con quién hay cerca y, en la hoja, a dónde va y pedir viaje. El mapa va en la app y
/// no gasta datos; quien prefiera la lista se queda con ella. Tocar el mapa es elegir un punto.
///
/// Consulta al abrir, al volver a la app, al tocar «Actualizar» y, si falló por la red, cuando vuelve ([EsperaRed]).
/// Además, solo con el mapa a la vista, una vez por minuto ([RefrescoMapa]). La distancia y los tipos filtran lo ya
/// consultado.
class ClienteInicio extends ConsumerStatefulWidget {
  const new({required this.alAbrirPerfil, this.alMostrar, super.key});

  final VoidCallback alAbrirPerfil;

  /// Se abrió un conductor desde otro sitio: esta pestaña tiene que quedar delante.
  final VoidCallback? alMostrar;

  @override
  ConsumerState<ClienteInicio> createState() => _ClienteInicioState();
}

class _ClienteInicioState extends ConsumerState<ClienteInicio>
    with SingleTickerProviderStateMixin {
  /// Al volver a la app antes de esto, no se consulta otra vez.
  static const _descanso = Duration(seconds: 60);

  /// Para mover «Tú»: menos no se nota en el mapa, y así el GPS descansa.
  static const _cadaPaso = Duration(seconds: 10);
  static const _metrosPaso = 15;

  /// Con una precisión peor, la posición no se manda al servidor.
  static const _precisionMinima = 100.0;

  /// Pasado esto, puede haberse ido lejos de donde se leyó.
  static const _posicionVieja = Duration(minutes: 5);

  late final AppLifecycleListener _ciclo;
  late final Timer _minutero;
  LatLng? _yo;

  /// La lectura que vale para [_yo], cuándo se hizo y si en su lugar manda el punto corregido a mano.
  LecturaGps? _lectura;
  DateTime? _leida;
  bool _corregido = false;

  /// Se está buscando una posición mejor, tras tocar «Centrar».
  bool _afinando = false;
  GpsNoDisponible? _errorGps;
  bool _cargando = false;
  bool _posicionGuardada = false;

  /// null hasta leer lo que eligió la última vez: así no aparece un mapa que se cierra solo.
  bool? _mapaAbierto;
  final _mapa = ControlMapa();
  final _hoja = ControlHoja();

  /// El mapa va detrás de «Tú»: hasta que el usuario lo mueve o se le enseña otra cosa.
  bool _siguiendo = true;

  /// Falta mirar si, al abrir, el conductor más próximo se ve entero. Se hace una vez, y nunca si ya tocó la pantalla.
  bool _porEncuadrar = true;

  /// Aleja el mapa poco a poco cuando la respuesta llega con él ya a la vista.
  late final AnimationController _alejar;
  Tween<double> _zooms = Tween(begin: 0, end: 0);

  /// La app se ve; la notificación desplegada o la pantalla partida también cuentan.
  bool _delante = true;

  /// La app se escondió de verdad desde la última vez que tuvo el foco.
  bool _salio = false;

  /// El GPS, mientras «Tú» se mueve en el mapa.
  StreamSubscription<LecturaGps>? _pasos;

  /// Se cortó (apagaron la ubicación): no se vuelve a probar hasta la próxima lectura buena.
  bool _pasosFallo = false;
  late final _refresco = RefrescoMapa(
    ahora: ref.read(relojProvider),
    consultar: _refrescar,
    alCambiar: () {
      if (!mounted) return;
      setState(() {});
      _seguirme();
    },
  );
  final _claveCerca = GlobalKey();
  bool _verPista = false;

  /// El punto que tocó en el mapa y cómo se llama (null mientras se busca).
  LatLng? _punto;
  LugarMapa? _lugar;

  /// El conductor que tocó en el mapa o en la lista, o que se abrió desde fuera. Como mucho hay uno de los dos: una sola
  /// tarjeta a la vez. En la lista es la fila marcada.
  ElegidoCerca? _elegido;

  /// Su ficha no se pudo pedir.
  bool _fichaFallo = false;

  /// El mapa se abrió al tocar una fila: al cerrar la tarjeta se vuelve a la lista.
  bool _deLista = false;
  final _claveFila = GlobalKey();
  final _claveCambio = GlobalKey();

  /// Solo mientras la última consulta falló por la red y esto se ve.
  late final _espera = EsperaRed(
    vuelve: () => ref.read(avisoRedProvider).vuelve,
    ahora: () => _ahora,
    intentar: () => unawaited(_reconectar()),
  );
  DateTime? _ultimoIntento;

  /// Se volvió a la app con esta pantalla tapada: se consulta al enseñarla.
  bool _pendiente = false;
  bool _visible = true;

  @override
  void initState() {
    super.initState();
    _alejar =
        AnimationController(
          vsync: this,
          duration: const Duration(milliseconds: 400),
        )..addListener(() {
          final centro = _mapa.centro;
          if (centro == null) return;
          final t = Curves.easeInOut.transform(_alejar.value);
          _mapa.mover(centro, zoom: _zooms.transform(t));
        });
    _ciclo = AppLifecycleListener(
      onResume: _alTenerFoco,
      onShow: _alMostrar,
      onHide: _alEsconder,
    );
    // Solo repinta «hace N min»; no pide nada. Tapada no hace falta: al volver a verse se reconstruye igual.
    _minutero = Timer.periodic(const Duration(minutes: 1), (_) {
      if (_visible && _delante) setState(() {});
    });
    unawaited(_recordar());
    unawaited(_actualizar());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Tapada por otra pestaña (IndexedStack) o por otra pantalla encima.
    _visible = Visibility.of(context) && TickerMode.valuesOf(context).enabled;
    if (_visible && _pendiente) {
      _pendiente = false;
      unawaited(Future.microtask(_alVolver));
    }
    if (_visible) {
      unawaited(Future.microtask(_abrirDeFuera));
    } else if (_fallo == Fallo.red) {
      _espera.dejar();
      _pendiente = true;
    }
    _ajustarVivo();
  }

  @override
  void dispose() {
    _ciclo.dispose();
    _alejar.dispose();
    _minutero.cancel();
    _refresco.cerrar();
    unawaited(_pasos?.cancel());
    _espera.dejar();
    super.dispose();
  }

  String? get _ciudad => ref.read(perfilProvider).value?.ciudad;

  DateTime get _ahora => ref.read(relojProvider)();

  EstadoCerca? get _estado => ref.read(cercaProvider).value;

  /// Lo que se sabe de los conductores de esta ciudad. Al cambiarla, un instante sigue lo de la otra.
  Cerca? get _cerca {
    final guardado = _estado?.guardado;
    return guardado?.ciudad == _ciudad ? guardado : null;
  }

  Fallo? get _fallo => _estado?.fallo;

  List<ConductorCerca> _todos() =>
      _cerca?.todos(ahora: _ahora, yo: _yo) ?? const [];

  /// El elegido tal como está ahora; null si no hay, si ya no sale o si no se sabe dónde está.
  ConductorCerca? _elegidoDe(List<ConductorCerca> todos) {
    final elegido = _elegido;
    final indice = elegido == null ? null : _cerca?.donde(elegido);
    return indice == null
        ? null
        : todos.where((c) => c.indice == indice).firstOrNull;
  }

  /// La ficha del elegido, si se tiene.
  /// La de quien ya no sale no se guarda: pudo apagarla.
  Ficha? _fichaDe(ConductorCerca? c) => c != null
      ? c.ficha
      : _elegido?.indice == null
      ? _elegido?.datos
      : null;

  void _alMostrar() {
    _delante = true;
    _ajustarVivo();
    setState(() {});
  }

  void _alEsconder() {
    _delante = false;
    _salio = true;
    _espera.dejar();
    _ajustarVivo();
  }

  /// Lo que solo trabaja con el mapa a la vista. Hay que llamarlo siempre que cambie algo de esto.
  void _ajustarVivo() {
    _refresco.mirar(si: _mapaALaVista);
    _seguirme();
  }

  bool get _mapaALaVista => _visible && _delante && (_mapaAbierto ?? false);

  /// Enciende o apaga el GPS de «Tú». Solo después de una lectura buena: así nunca es quien pide el permiso.
  void _seguirme() {
    final si =
        _mapaALaVista &&
        !_refresco.pausado &&
        !_pasosFallo &&
        _yo != null &&
        _errorGps == null;
    if (si == (_pasos != null)) return;
    if (!si) {
      unawaited(_pasos?.cancel());
      _pasos = null;
      return;
    }
    _pasos = ref
        .read(gpsProvider)
        .moverse(cada: _cadaPaso, metros: _metrosPaso)
        .listen(
          _moverme,
          onError: (Object _) {
            _pasosFallo = true;
            _seguirme();
          },
        );
  }

  /// «Tú» se mueve; al servidor no va nada. El punto corregido a mano manda igual que al pedir: «Tú» se queda en él hasta
  /// que el teléfono se aleja, y entonces la corrección se olvida.
  Future<void> _moverme(LecturaGps l) async {
    final usuario = ref.read(perfilProvider).value?.id;
    if (usuario == null) return;
    final sitio = await _situar(l, usuario);
    if (mounted && _pasos != null) _ponerYo(sitio);
  }

  /// Dónde está con la lectura [l]. Si es mala y se tiene una buena y reciente, vale esa: si no, «Tú» daría un salto y las
  /// distancias serían otras sin haberse movido.
  Future<_Sitio> _situar(LecturaGps l, String usuario) async {
    final antes = _lectura;
    final leida = _leida;
    final guardada =
        antes != null &&
        leida != null &&
        !l.mejorQue(antes, _ahora.difference(leida).abs());
    final lectura = guardada ? antes : l;
    final corregido = await ref
        .read(correccionProvider.notifier)
        .puntoPara(usuario, lectura.punto, precision: lectura.precision);
    return (
      lectura: lectura,
      leida: guardada ? leida : _ahora,
      corregido: corregido,
    );
  }

  /// Lo que puede fallar «Tú», si hay que avisar: la misma regla que al pedir.
  double? get _gpsFlojo {
    final precision = _lectura?.precision;
    return _corregido || precision == null || !gpsFlojo(precision)
        ? null
        : precision;
  }

  /// Otra lectura, sin consultar: las distancias se recalculan con lo que ya se tiene.
  Future<void> _afinar() async {
    final usuario = ref.read(perfilProvider).value?.id;
    if (_afinando || _cargando || usuario == null) return;
    setState(() => _afinando = true);
    try {
      final l = await ref.read(gpsProvider).leer();
      if (!mounted) return;
      final sitio = await _situar(l, usuario);
      if (mounted) _ponerYo(sitio);
    } on GpsNoDisponible {
      // Sigue la que había, con su aviso.
    } finally {
      if (mounted) setState(() => _afinando = false);
    }
  }

  void _centrar(LatLng yo) {
    _siguiendo = true;
    _mapa.mover(yo, zoom: _zoomYo(yo));
    if (_gpsFlojo != null) unawaited(_afinar());
  }

  /// El de siempre, o más lejos si el círculo de la precisión no cabe.
  double _zoomYo(LatLng yo) {
    final flojo = _gpsFlojo;
    return flojo == null ? MapaCuba.zoomInicial : zoomPara(2 * flojo, yo, 280);
  }

  /// La consulta de cada minuto: desde donde se sabe que está, sin leer el GPS ni enseñar que se está actualizando.
  Future<bool> _refrescar() async {
    final yo = _yo;
    final ciudad = _ciudad;
    if (_cargando || yo == null || ciudad == null) return false;
    await _consultar(yo, ciudad);
    if (mounted) _ultimoIntento = _ahora;
    return true;
  }

  /// El foco también se pierde un momento al bajar los avisos o al salir un cuadro: eso no es volver a la app y no
  /// consulta, salvo si falta algo que se enciende justo ahí (los datos o la ubicación).
  void _alTenerFoco() {
    final salio = _salio;
    _salio = false;
    if (salio || _errorGps != null || _fallo == Fallo.red) _alVolver();
  }

  void _alVolver() {
    if (!mounted) return;
    if (!_visible) {
      _pendiente = true;
      return;
    }
    // Pudo activar la ubicación en los ajustes: se comprueba ya.
    final deAjustes =
        _errorGps != null && _errorGps!.ajustes != AjustesGps.ninguno;
    final ultimo = _ultimoIntento;
    // Falló por la red: pudo salir justo a encenderla.
    if (!deAjustes && _fallo == Fallo.red) return unawaited(_reconectar());
    if (!deAjustes &&
        ultimo != null &&
        ref.read(relojProvider)().difference(ultimo).abs() < _descanso) {
      return;
    }
    unawaited(_actualizar());
  }

  /// Lo guardado en el teléfono: la elección del mapa y el último resultado, para enseñar algo sin red.
  Future<void> _recordar() async {
    final memoria = ref.read(memoriaInicioProvider);
    final abierto = await memoria.mapaAbierto();
    final pistaVista = await memoria.pistaVista();
    if (!mounted) return;
    setState(() {
      _mapaAbierto ??= abierto;
      _verPista = !pistaVista;
    });
    _ajustarVivo();
    unawaited(_encuadrarAlAbrir(contestado: false));
    // Si la consulta aún no terminó, las pide ella: antes se pedirían las de quien ya no está.
    if (!_cargando) unawaited(_pedirFichas());
  }

  /// Las fichas se piden cuando se van a enseñar: todas en la lista (así filtrar no pide nada) y en el mapa solo la del
  /// elegido. Las que ya están en el teléfono no se vuelven a pedir.
  Future<void> _pedirFichas() async {
    final abierto = _mapaAbierto;
    if (abierto == null) return;
    final elegido = _elegidoDe(_todos());
    final id = elegido?.transporte.ficha;
    if (abierto && id == null) return;
    if (_fichaFallo) setState(() => _fichaFallo = false);
    final bien = await ref
        .read(cercaProvider.notifier)
        .pedirFichas(id: abierto ? id : null);
    if (mounted && !bien) setState(() => _fichaFallo = true);
  }

  /// Un conductor que se abrió desde otra pantalla ([conductorElegidoProvider]).
  void _abrirDeFuera() {
    if (!mounted) return;
    final ficha = ref.read(conductorElegidoProvider.notifier).tomar();
    if (ficha == null) return;
    widget.alMostrar?.call();
    ref.read(cercaProvider.notifier).recordarFicha(ficha);
    _llevarA(ElegidoCerca.deFicha(ficha));
  }

  Future<void> _actualizar() async {
    final ciudad = _ciudad;
    // Sin ciudad no hay perfil (p. ej. al cerrar la sesión): ni GPS ni red.
    final usuario = ref.read(perfilProvider).value?.id;
    if (_cargando || ciudad == null || usuario == null) return;
    setState(() {
      _cargando = true;
      _errorGps = null;
    });
    try {
      final l = await ref.read(gpsProvider).leer();
      if (!mounted) return;
      final sitio = await _situar(l, usuario);
      if (!mounted) return;
      _pasosFallo = false;
      final punto = _ponerYo(sitio);
      // El corregido ya se guardó al confirmarlo: el GPS no lo pisa.
      if (sitio.corregido == null &&
          !_posicionGuardada &&
          sitio.lectura.precision <= _precisionMinima) {
        unawaited(_guardarPosicion(punto, usuario));
      }
      await _consultar(punto, ciudad);
    } on GpsNoDisponible catch (e) {
      if (mounted) setState(() => _errorGps = e);
    } finally {
      _acabar(ciudad);
    }
  }

  /// Terminó una consulta que se anunció con [_cargando].
  void _acabar(String ciudad) {
    if (!mounted) return;
    _ultimoIntento = _ahora;
    setState(() => _cargando = false);
    _refresco.programar();
    _seguirme();
    // Cambió de ciudad mientras tanto: ese resultado ya no vale.
    if (_ciudad != ciudad) unawaited(_actualizar());
  }

  /// Pudo volver la red. Se consulta desde donde se sabe que está: leer antes el GPS puede tardar 20 s, y la distancia se
  /// recalcula sola si después resulta que se movió.
  Future<void> _reconectar() async {
    if (!mounted || _fallo != Fallo.red) return;
    if (!_visible) {
      _pendiente = true;
      return;
    }
    // Si la que está en marcha falla, ella lo dice; si está leyendo el GPS, consulta al acabar.
    if (_cargando) return _espera.falto();
    final yo = _yo;
    final ciudad = _ciudad;
    if (yo == null || ciudad == null || _errorGps != null) {
      return _actualizar();
    }
    setState(() => _cargando = true);
    try {
      await _consultar(yo, ciudad);
    } finally {
      _acabar(ciudad);
    }
    final leida = _leida;
    if (mounted &&
        _pasos == null &&
        leida != null &&
        _ahora.difference(leida).abs() > _posicionVieja) {
      await _afinar();
    }
  }

  LatLng _ponerYo(_Sitio sitio) {
    final punto = sitio.corregido ?? sitio.lectura.punto;
    final movido = punto != _yo;
    ({bool corregido, double? precision}) seVe() =>
        (corregido: _corregido, precision: _lectura?.precision);
    final antes = seVe();
    _lectura = sitio.lectura;
    _leida = sitio.leida;
    _corregido = sitio.corregido != null;
    _yo = punto;
    // Una lectura que no cambia nada de lo que se ve no rehace la pantalla.
    if (movido || seVe() != antes) setState(() {});
    // Con algo elegido, moverlo lo sacaría de la vista.
    if (movido && _siguiendo && _punto == null && _elegido == null) {
      _mapa.mover(punto);
    }
    unawaited(_encuadrarAlAbrir(contestado: false));
    return punto;
  }

  Future<void> _consultar(LatLng yo, String ciudad) async {
    await ref.read(cercaProvider.notifier).consultar(yo);
    if (!mounted) return;
    _refresco.consultado(sinRed: _fallo == Fallo.red);
    if (_ciudad != ciudad) return;
    setState(() {});
    if (_fallo == Fallo.red) {
      _vigilarRed();
    } else {
      _espera.dejar();
      unawaited(_pedirFichas());
      if (_fallo == null) unawaited(_encuadrarAlAbrir(contestado: true));
    }
  }

  void _vigilarRed() {
    // Falló con la app ya escondida: al volver se consulta igual.
    final ciclo = WidgetsBinding.instance.lifecycleState;
    if (ciclo == AppLifecycleState.hidden ||
        ciclo == AppLifecycleState.paused) {
      return;
    }
    if (_visible) {
      _espera.falto();
    } else {
      _pendiente = true;
    }
  }

  /// Una vez al abrir, y solo si el servidor tiene otra. No es imprescindible: al pedir se manda la de ese momento.
  Future<void> _guardarPosicion(LatLng punto, String usuario) async {
    final copia = ref.read(copiaLocalProvider);
    final perfiles = ref.read(perfilRepositorioProvider);
    final ahora = ref.read(relojProvider)();
    _posicionGuardada = true;
    try {
      final datos = await copia.leer(usuario, ParteCopia.posicion);
      if (datos != null &&
          !PosicionEnviada.desde(datos).tocaOtra(punto, ahora)) {
        return;
      }
      await perfiles.actualizarPosicion(punto);
      if (!mounted || ref.read(perfilProvider).value?.id != usuario) return;
      await copia.guardar(
        usuario,
        ParteCopia.posicion,
        PosicionEnviada(punto, ahora).aMapa(),
      );
    } on Exception {
      // Sin red: se manda la próxima vez que se actualice.
      _posicionGuardada = false;
    }
  }

  /// Entre mapa y lista. El transporte elegido sigue elegido; el punto solo tiene sentido en el mapa.
  // Lo llama el control segmentado, que da el valor suelto.
  // ignore: avoid_positional_boolean_parameters
  void _cambiarMapa(bool abierto) {
    if (abierto == _mapaAbierto) return;
    setState(() {
      _mapaAbierto = abierto;
      _deLista = false;
      _punto = null;
      _lugar = null;
      // Era el marcado de la lista, pero ya no está en ella.
      if (_elegidoDe(_todos()) == null) _elegido = null;
    });
    _ajustarVivo();
    if (abierto) {
      _centrarMapa();
    } else {
      _mostrarFila();
    }
    unawaited(_pedirFichas());
    unawaited(
      ref.read(memoriaInicioProvider).guardarMapaAbierto(abierto: abierto),
    );
  }

  /// Al abrir el mapa: en el elegido o en uno mismo.
  void _centrarMapa() {
    final elegido = _elegido;
    final centro = _elegidoDe(_todos())?.transporte.punto ?? _yo;
    if (centro == null) return;
    _siguiendo = elegido == null;
    _mapa.mover(
      centro,
      zoom: elegido == null ? _zoomYo(centro) : MapaCuba.zoomInicial,
    );
    if (elegido != null) unawaited(_verElegido(elegido));
  }

  /// De la lista al mapa, con su tarjeta. No cambia lo que prefiere ver al abrir la app.
  void _llevarA(ElegidoCerca elegido) {
    _porEncuadrar = false;
    _alejar.stop();
    final deLista = !(_mapaAbierto ?? true);
    setState(() {
      _elegido = elegido;
      _fichaFallo = false;
      _punto = null;
      _lugar = null;
      _mapaAbierto = true;
      _deLista = deLista;
    });
    _ajustarVivo();
    if (deLista) {
      _centrarMapa();
    } else {
      _hoja.ir(AlturaHoja.recogida);
      unawaited(_verElegido(elegido));
    }
    unawaited(_pedirFichas());
  }

  /// Del mapa a la lista, con su fila marcada y a la vista.
  void _verEnLista() {
    setState(() {
      _mapaAbierto = false;
      _deLista = false;
    });
    _ajustarVivo();
    _mostrarFila();
    unawaited(_pedirFichas());
  }

  /// La fila marcada, en el centro. Sin ninguna, el principio de la lista: está al final de la pantalla y no se vería.
  void _mostrarFila() => WidgetsBinding.instance.addPostFrameCallback((_) {
    final fila = _claveFila.currentContext;
    final sitio = fila ?? _claveCambio.currentContext;
    if (sitio == null || !sitio.mounted) return;
    unawaited(
      Scrollable.ensureVisible(sitio, alignment: fila == null ? 0 : 0.5),
    );
  });

  void _filtrar(FiltroCerca filtro) {
    ref.read(filtroCercaProvider.notifier).poner(filtro);
    // Si el marcado ya no entra, deja de estarlo.
    final c = _elegidoDe(_todos());
    if (c != null && !filtro.deja(c.transporte.tipo, c.distancia)) {
      setState(() => _elegido = null);
    }
  }

  Future<void> _tocarMapa(LatLng tocado, {SitioDibujado? sitio}) async {
    // Tocar un sitio del mapa es tocar justo donde está.
    final punto = sitio?.punto ?? tocado;
    // Fuera de Cuba el mapa está vacío: no hay a dónde ir.
    if (!MapaCuba.cubre(punto)) return;
    setState(() {
      _punto = punto;
      _lugar = sitio == null
          ? null
          : LugarMapa(nombre: sitio.nombre, punto: punto);
      _elegido = null;
      _deLista = false;
    });
    // La tarjeta puede tapar donde tocó: se lleva al centro del hueco libre.
    _siguiendo = false;
    _mapa.mover(punto);
    _hoja.ir(AlturaHoja.recogida);
    _quitarPista();
    final lugar = await nombrar(
      ref.read(buscadorLugaresProvider),
      punto,
      nombre: sitio?.nombre,
    );
    // Pudo tocar otro sitio mientras se buscaba.
    if (mounted && _punto == punto) setState(() => _lugar = lugar);
  }

  void _elegir(ConductorCerca c) {
    final cerca = _cerca;
    if (cerca != null) _llevarA(ElegidoCerca.de(c, cerca));
  }

  /// Con menos ya no se distinguen las calles.
  static const _zoomMinimoAmbos = 13.0;

  /// Lo que ocupan los marcadores alrededor de su punto: «Tú» lleva el nombre debajo, y los conductores, un letrero de
  /// hasta 96 de ancho.
  static const _margenMarcadores = Size(104, 112);

  /// El transporte y «Tú» a la vez, alejando el mapa si hace falta. Si está demasiado lejos, solo él.
  Future<void> _verElegido(ElegidoCerca elegido) async {
    // La tarjeta puede ser más alta que lo que había: hay que esperar a que se mida.
    final hueco = await _hoja.hueco();
    if (!mounted || _elegido != elegido || !(_mapaAbierto ?? false)) return;
    final t = _elegidoDe(_todos())?.transporte;
    if (t == null) return;
    _siguiendo = false;
    final yo = _yo;
    if (yo != null && hueco != null) {
      final v = encuadrar(
        [yo, t.punto],
        Size(
          hueco.width - _margenMarcadores.width,
          hueco.height - _margenMarcadores.height,
        ),
      );
      if (v.zoom >= _zoomMinimoAmbos) {
        _mapa.mover(v.centro, zoom: v.zoom);
        return;
      }
    }
    _mapa.mover(t.punto);
  }

  /// Al abrir, si el conductor más próximo no se ve entero, el mapa se aleja lo justo. «Tú» sigue en el centro: el mapa va
  /// detrás de él, y en otro sitio el primer paso lo desharía. Con lo guardado en el teléfono no espera a la red; si no hay
  /// nadie visto hace poco, lo decide la primera respuesta ([contestado]).
  Future<void> _encuadrarAlAbrir({required bool contestado}) async {
    if (!_porEncuadrar) return;
    if (!contestado) await ref.read(cercaProvider.future);
    final hueco = await _hoja.hueco();
    if (!mounted || !_porEncuadrar) return;
    if (contestado) _porEncuadrar = false;
    final yo = _yo;
    if (yo == null || hueco == null || !_mapaALaVista || !_siguiendo) return;
    final ambos = _zoomConElMasProximo(yo, hueco);
    if (ambos == null && !contestado) return;
    _porEncuadrar = false;
    final antes = _mapa.zoom ?? MapaCuba.zoomInicial;
    final zoom = math.min(_zoomYo(yo), ambos ?? MapaCuba.zoomInicial);
    if (zoom >= antes) return;
    // Con lo guardado se decide mientras el motor del mapa arranca: ya empieza así, sin nada que mover despacio.
    if (!contestado || MediaQuery.disableAnimationsOf(context)) {
      _mapa.mover(yo, zoom: zoom);
      return;
    }
    _zooms = Tween(begin: antes, end: zoom);
    unawaited(_alejar.forward(from: 0));
  }

  /// Con «Tú» en el centro, el zoom con el que se ve entero el más próximo de los vistos hace poco. null si no hay nadie o si
  /// está tan lejos que ya no se distinguirían las calles.
  double? _zoomConElMasProximo(LatLng yo, Size hueco) {
    final filtro = ref.read(filtroCercaProvider);
    LatLng? cerca;
    var menos = double.infinity;
    for (final c in _todos()) {
      if (c.estado != EdadPosicion.reciente ||
          !filtro.deja(c.transporte.tipo, c.distancia)) {
        continue;
      }
      final metros = const Distance()(yo, c.transporte.punto);
      if (metros >= menos) continue;
      menos = metros;
      cerca = c.transporte.punto;
    }
    if (cerca == null) return null;
    // Él y el punto de enfrente: así el centro del encuadre es «Tú».
    final enfrente = LatLng(
      2 * yo.latitude - cerca.latitude,
      2 * yo.longitude - cerca.longitude,
    );
    final zoom = encuadrar(
      [cerca, enfrente],
      Size(
        hueco.width - _margenMarcadores.width,
        hueco.height - _margenMarcadores.height,
      ),
    ).zoom;
    return zoom < _zoomMinimoAmbos ? null : zoom;
  }

  void _cerrarTarjeta() {
    // Vino de la lista: vuelve a ella, donde estaba.
    if (_deLista && _punto == null) {
      // Uno del buscador que no está cerca no tiene fila.
      if (_elegidoDe(_todos()) == null) _elegido = null;
      return _verEnLista();
    }
    _quitarTarjeta();
  }

  void _quitarTarjeta() => setState(() {
    _elegido = null;
    _deLista = false;
    _punto = null;
    _lugar = null;
  });

  /// Sube la hoja hasta que se ven enteros los detalles de quién hay cerca.
  Future<void> _verDetalles() async {
    if (_punto != null || _elegido != null) {
      _quitarTarjeta();
      // La hoja tiene que medir lo que vuelve a enseñar antes de saber hasta dónde sube.
      await WidgetsBinding.instance.endOfFrame;
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
    }
    await _hoja.ensenar(_claveCerca);
  }

  void _quitarPista() {
    if (!_verPista) return;
    setState(() => _verPista = false);
    unawaited(ref.read(memoriaInicioProvider).guardarPistaVista());
  }

  /// El punto tocado, aunque aún no se sepa cómo se llama.
  LugarMapa _lugarDe(LatLng punto) =>
      _lugar ?? LugarMapa(nombre: sinNombre, punto: punto);

  void _irAlPunto(LatLng punto) {
    final lugar = _lugarDe(punto);
    _cerrarTarjeta();
    pedirA(context, ref, DestinoViaje(texto: lugar.completo, punto: punto));
  }

  void _recogerEnPunto(LatLng punto) {
    final lugar = _lugarDe(punto);
    _cerrarTarjeta();
    pedirCon(
      context,
      ref,
      (b) => b.recogerEn(
        punto,
        direccion: lugar.conNombre ? lugar.completo : null,
      ),
    );
  }

  Future<void> _guardarPunto(LatLng punto) async {
    final guardado = await GuardarLugarPantalla.abrir(
      context,
      lugar: _lugarDe(punto),
      cerca: _yo,
    );
    if (!guardado || !mounted) return;
    _cerrarTarjeta();
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Guardado en Mis lugares.')));
  }

  @override
  Widget build(BuildContext context) => PopScope(
    // «Atrás» quita la tarjeta antes de salir. En otra pestaña manda InicioPantalla.
    canPop:
        !_visible ||
        !(_mapaAbierto ?? false) ||
        (_punto == null && _elegido == null),
    onPopInvokedWithResult: (salio, _) {
      if (!salio && _visible) _cerrarTarjeta();
    },
    // Cualquier toque cuenta, también sobre el mapa o la hoja.
    child: Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) {
        _porEncuadrar = false;
        _alejar.stop();
        _refresco.tocar();
      },
      child: _contenido(context),
    ),
  );

  Widget _contenido(BuildContext context) {
    ref
      ..watch(cercaProvider)
      ..listen(conductorElegidoProvider, (_, ficha) {
        // No se puede cambiar un proveedor mientras avisa.
        if (ficha != null) unawaited(Future.microtask(_abrirDeFuera));
      });
    final filtro = ref.watch(filtroCercaProvider);
    ref.listen(perfilProvider.select((p) => p.value?.ciudad), (_, ciudad) {
      if (ciudad == null) return;
      _siguiendo = true;
      setState(() => _elegido = null);
      unawaited(_actualizar());
    });
    // Corrigió el punto sin cambiar de ciudad.
    ref.listen(correccionProvider, (_, _) {
      _siguiendo = true;
      unawaited(_actualizar());
    });
    final usuario = ref.watch(usuarioProvider).value;
    final ciudad = ref.watch(perfilProvider).value?.ciudad ?? '';
    final nombre = usuario?.nombre.trim().split(RegExp(r'\s+')).first ?? '';
    final arriba = Row(
      children: [
        Expanded(
          child: Align(
            alignment: Alignment.centerLeft,
            child: _ChipCiudad(ciudad: ciudad),
          ),
        ),
        const SizedBox(width: Medidas.s),
        Semantics(
          button: true,
          label: 'Tu perfil',
          child: GestureDetector(
            onTap: widget.alAbrirPerfil,
            child: Avatar(iniciales: usuario?.iniciales ?? '?'),
          ),
        ),
      ],
    );
    // Con uno abierto no se puede pedir otro: el botón lleva a ese.
    final conPedido = ref.watch(
      pedidoEnCursoProvider.select((e) => e.value?.abierta ?? false),
    );
    final pedir = Boton(
      key: const Key('boton-pedir'),
      texto: conPedido ? 'Ir a tu pedido' : 'Pedir viaje aquí',
      icono: conPedido ? Icons.sell : Icons.hail,
      alPulsar: () => pedirATodos(context, ref),
    );
    final todos = _todos();
    final elegido = _elegidoDe(todos);
    // El elegido sale aunque no entre en los filtros: se pudo abrir desde fuera.
    final conductores = [
      for (final c in todos)
        if (c.indice == elegido?.indice ||
            filtro.deja(c.transporte.tipo, c.distancia))
          c,
    ];
    final mapaAbierto = _mapaAbierto;
    // Un instante, al abrir la app.
    if (mapaAbierto == null) return const SizedBox.shrink();
    final buscar = BarraBuscar(
      key: const Key('buscar-inicio'),
      alPulsar: () => buscarYPedir(context, ref, cerca: _yo),
    );
    if (mapaAbierto) {
      final punto = _punto;
      final ficha = _fichaDe(elegido);
      // Un viaje acordado no tiene otro botón que lleve a él: su tarjeta se ve siempre.
      final acordado = ref.watch(
        pedidoEnCursoProvider.select((e) => e.value?.asignada ?? false),
      );
      final yo = _yo;
      final letraGrande = MediaQuery.textScalerOf(context).scale(10) > 15;
      return MapaConHoja(
        control: _hoja,
        altoPin: punto == null ? 0 : PinRecogida.alto,
        mapa: MapaCerca(
          yo: yo,
          precision: _corregido ? null : _lectura?.precision,
          conductores: conductores,
          control: _mapa,
          sinGps: _errorGps != null,
          punto: punto,
          elegido: elegido,
          alTocar: _tocarMapa,
          alElegir: _elegir,
          alMover: (_, {required conGesto}) {
            if (conGesto) _siguiendo = false;
          },
        ),
        arriba: Padding(
          padding: const EdgeInsets.all(Medidas.m),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              arriba,
              const SizedBox(height: Medidas.s),
              // Una sola línea sobre el mapa. La primera vez es la pista; al tocar el mapa o quitarla, quién hay cerca.
              if (_refresco.pausado)
                PildoraMapa(
                  key: const Key('mapa-en-pausa'),
                  texto: 'En pausa · toca para actualizar',
                  icono: Icons.pause_circle,
                  ayuda: 'Volver a actualizar los conductores',
                  // Con el dedo ya se reanudó al apoyarlo; esto es para el lector de pantalla.
                  alPulsar: _refresco.tocar,
                )
              else if (_gpsFlojo case final flojo?
                  when yo != null && _errorGps == null && _fallo != Fallo.red)
                PildoraMapa(
                  key: const Key('pildora-gps'),
                  texto: _afinando
                      ? 'Buscando una posición mejor…'
                      : textoGpsFlojo(flojo),
                  icono: Icons.gps_not_fixed,
                  ayuda: 'Ver los detalles',
                  alPulsar: _verDetalles,
                )
              else if (_verPista && yo != null)
                PildoraMapa(
                  key: const Key('cerrar-pista'),
                  texto: 'Toca el mapa para elegir un punto',
                  icono: Icons.touch_app,
                  ayuda: 'Quitar este aviso',
                  cerrable: true,
                  alPulsar: _quitarPista,
                )
              else
                PildoraMapa(
                  key: const Key('pildora-cerca'),
                  texto: _errorGps != null
                      ? 'Sin GPS'
                      : lineaCerca(
                          _vista(conductores),
                          ahora: _ahora,
                          fallo: _fallo,
                          sinConexion: _sinConexion(context),
                          filtro: filtro,
                          ocultos: todos.length - conductores.length,
                        ),
                  icono: _aspectoCerca(conductores).$1,
                  ayuda: 'Ver los detalles',
                  alPulsar: _verDetalles,
                ),
            ],
          ),
        ),
        abajo: PieMapa(
          control: _mapa,
          yo: yo,
          alCentrar: yo == null ? null : () => _centrar(yo),
        ),
        // Una sola tarjeta a la vez: la de lo que se tocó sustituye a lo demás.
        hoja: punto != null
            ? Hoja(
                recogidos: 1,
                children: [
                  TarjetaPunto(
                    lugar: _lugar,
                    metros: yo == null ? null : const Distance()(yo, punto),
                    conPedido: conPedido,
                    alIr: () => _irAlPunto(punto),
                    alRecoger: () => _recogerEnPunto(punto),
                    alGuardar: () => _guardarPunto(punto),
                    alCerrar: _cerrarTarjeta,
                  ),
                ],
              )
            : _elegido != null
            ? _hojaElegido(elegido, ficha, pedir, conPedido: conPedido)
            : Hoja(
                separacion: Medidas.s,
                // Con la letra muy grande, los dos juntos se comerían más de medio mapa: recogida, solo el principal.
                recogidos: (letraGrande ? 1 : 2) + (acordado ? 1 : 0),
                children: [
                  if (!letraGrande) buscar,
                  pedir,
                  const AvisoPedidoEnCurso(),
                  if (letraGrande) buscar,
                  const AvisoLicencia(),
                  if (!conPedido) AccesosRapidos(cerca: yo, enFila: true),
                  KeyedSubtree(
                    key: _claveCerca,
                    child: _resumen(todos, conductores, filtro),
                  ),
                  _buscarConductor(),
                ],
              ),
      );
    }
    // En horizontal no queda alto para un botón fijo: va antes de los detalles.
    final baja = PantallaConPie.esBaja(context);
    return SafeArea(
      bottom: false,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: Medidas.anchoMaximo),
          child: Column(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(Medidas.m),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      arriba,
                      const SizedBox(height: Medidas.l),
                      const AvisoLicencia(),
                      const AvisoPedidoEnCurso(),
                      const SizedBox(height: Medidas.s),
                      _saludo(nombre),
                      const SizedBox(height: Medidas.s),
                      buscar,
                      if (!conPedido) ...[
                        const SizedBox(height: Medidas.s),
                        AccesosRapidos(cerca: _yo),
                      ],
                      const SizedBox(height: Medidas.m),
                      if (baja) ...[pedir, const SizedBox(height: Medidas.m)],
                      _resumen(todos, conductores, filtro, elegido: elegido),
                      const SizedBox(height: Medidas.s),
                      _buscarConductor(),
                    ],
                  ),
                ),
              ),
              if (!baja)
                Padding(padding: const EdgeInsets.all(Medidas.m), child: pedir),
            ],
          ),
        ),
      ),
    );
  }

  /// La tarjeta del elegido. Con ficha y visto hace poco se le puede pedir a él antes que a los demás.
  Widget _hojaElegido(
    ConductorCerca? c,
    Ficha? ficha,
    Widget pedir, {
    required bool conPedido,
  }) {
    final cerca = _cerca;
    // Los que da el servidor están disponibles, pero eso solo vale recién consultado.
    final disponible = c == null
        ? (_fallo == null ? ficha?.disponible : null)
        : cerca != null &&
              _fallo == null &&
              cerca.edad(_ahora) <= cercaAhora &&
              c.estado == EdadPosicion.reciente
        ? true
        : null;
    final primero =
        !conPedido &&
        ficha != null &&
        (c == null ? ficha.disponible : c.estado == EdadPosicion.reciente);
    return Hoja(
      separacion: Medidas.sm,
      recogidos: 2,
      children: [
        TarjetaTransporte(
          tipo: c?.transporte.tipo ?? _elegido!.tipo,
          conductor: c,
          ficha: ficha,
          disponible: disponible,
          sinFicha: ficha != null || c?.transporte.ficha == null
              ? null
              : _fallo == Fallo.red
              ? 'Tiene ficha, pero hace falta conexión para verla.'
              : _fichaFallo
              ? 'Tiene ficha, pero no se pudo cargar.'
              : 'Cargando quién es…',
          alCerrar: _cerrarTarjeta,
        ),
        if (primero)
          Boton(
            key: const Key('pedir-a'),
            texto: 'Pedir a ${primerNombre(ficha.nombre)}',
            icono: Icons.hail,
            alPulsar: () => pedirAConductor(context, ref, ficha),
          )
        else
          pedir,
        // Debajo del botón: encima lo sacaban de la vista con la hoja recogida.
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (ficha != null)
              NumerosDeFicha(
                ficha: ficha.id,
                margen: const EdgeInsets.only(bottom: Medidas.sm),
              ),
            if (primero)
              NotaPrimero(nombre: ficha.nombre)
            else
              const NotaParaTodos(),
          ],
        ),
        if (c != null)
          EnlaceAccion(
            key: const Key('ver-en-lista'),
            texto: 'Verlo en la lista',
            icono: Icons.list,
            alPulsar: _verEnLista,
          ),
      ],
    );
  }

  /// Los que se enseñan, para contarlos. null si aún no se sabe nada.
  CercaniaVista? _vista(List<ConductorCerca> conductores) {
    final cerca = _cerca;
    return cerca == null
        ? null
        : CercaniaVista(
            transportes: [for (final c in conductores) c.transporte],
            hora: cerca.hora,
            ciudad: cerca.ciudad,
          );
  }

  String _sinConexion(BuildContext context) {
    final desde = _estado?.sinConexionDesde;
    return desde == null
        ? 'Sin conexión'
        : sinConexionTexto(
            desde,
            _ahora,
            de24: MediaQuery.alwaysUse24HourFormatOf(context),
          );
  }

  Widget _buscarConductor() => EnlaceAccion(
    key: const Key('inicio-buscar-conductor'),
    texto: 'Buscar un conductor por nombre, teléfono o chapa',
    icono: Icons.person_search,
    alPulsar: () => context.push(Rutas.buscarConductor).ignore(),
  );

  Widget _saludo(String nombre) => Text(
    nombre.isEmpty ? saludo() : '${saludo()}, $nombre',
    style: TextStyle(
      fontSize: Letra.pequeno,
      fontWeight: FontWeight.w600,
      color: Paleta.de(context).tenue,
    ),
  );

  (IconData, Tono) _aspectoCerca(List<ConductorCerca> conductores) {
    final primero = conductores.firstOrNull;
    return _errorGps != null
        ? (Icons.gps_off, Tono.peligro)
        : _fallo != null
        ? (Icons.cloud_off, Tono.peligro)
        : primero == null
        ? (Icons.commute, Tono.neutro)
        : (primero.transporte.tipo.icono, Tono.exito);
  }

  /// Quién hay cerca, con los filtros. [conductores]: los de [todos] que pasan.
  Widget _resumen(
    List<ConductorCerca> todos,
    List<ConductorCerca> conductores,
    FiltroCerca filtro, {
    ConductorCerca? elegido,
  }) {
    final mapaAbierto = _mapaAbierto ?? true;
    final errorGps = _errorGps;
    final (titulo, detalle) = errorGps != null
        ? ('Sin GPS', errorGps.mensaje)
        : textosCerca(
            _vista(conductores),
            ahora: _ahora,
            fallo: _fallo,
            sinConexion: _sinConexion(context),
            filtro: filtro,
            ocultos: todos.length - conductores.length,
            viejos: todos.isEmpty && (_cerca?.transportes.isNotEmpty ?? false),
          );
    final (icono, tono) = _aspectoCerca(conductores);
    final ampliado = conductores.isEmpty ? filtro.ampliado(todos) : null;
    return ResumenCerca(
      titulo: titulo,
      detalle: detalle,
      icono: icono,
      tono: tono,
      cargando: _cargando,
      mapaAbierto: mapaAbierto,
      aviso: _gpsFlojo == null || errorGps != null
          ? null
          : avisoGpsFlojo(_gpsFlojo!),
      claveCambio: mapaAbierto ? null : _claveCambio,
      alActualizar: _actualizar,
      alCambiarMapa: _cambiarMapa,
      alActivarGps: errorGps == null || errorGps.ajustes == AjustesGps.ninguno
          ? null
          : () => ref.read(gpsProvider).abrirAjustes(errorGps.ajustes),
      ampliar: ampliado == null
          ? null
          : (
              texto: ampliado.metros == filtro.metros
                  ? 'Ver todos los tipos'
                  : 'Ver hasta ${distanciaCorta(ampliado.metros)}'
                        '${ampliado.tipos.length == filtro.tipos.length ? '' : ', de cualquier tipo'}',
              alPulsar: () => _filtrar(ampliado),
            ),
      filtros: todos.isEmpty
          ? null
          : FiltrosCerca(
              filtro: filtro,
              hay: {for (final c in todos) c.transporte.tipo},
              alCambiar: _filtrar,
            ),
      lista: mapaAbierto || conductores.isEmpty
          ? null
          : ListaCerca(
              conductores: conductores,
              elegido: elegido,
              claveElegido: _claveFila,
              alElegir: _elegir,
            ),
    );
  }
}

/// Dónde está: la lectura que vale, de cuándo es y el punto corregido a mano si manda él.
typedef _Sitio = ({LecturaGps lectura, DateTime leida, LatLng? corregido});

class _ChipCiudad extends StatelessWidget {
  const new({required this.ciudad});

  final String ciudad;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    return Container(
      constraints: const BoxConstraints(minHeight: 48),
      padding: const EdgeInsets.symmetric(
        horizontal: Medidas.m,
        vertical: Medidas.xs,
      ),
      decoration: BoxDecoration(
        color: p.vidrio,
        borderRadius: BorderRadius.circular(Medidas.radioPildora),
        border: Border.all(color: p.borde),
        boxShadow: p.sombraElevada,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.location_on, size: 20, color: p.acento),
          const SizedBox(width: Medidas.s),
          Flexible(
            child: Text(
              ciudad,
              // Con letra grande, «Santiago de Cuba» pasa a dos líneas en vez de cortarse.
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: Letra.cuerpo,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
