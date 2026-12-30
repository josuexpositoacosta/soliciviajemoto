part of 'cliente_inicio.dart';

/// Qué enseña la hoja cuando no hay nada tocado en el mapa.
enum _Vista { mapa, lista }

/// Dónde está: la lectura que vale, de cuándo es y el punto corregido a mano si manda él.
typedef _Sitio = ({LecturaGps lectura, DateTime leida, LatLng? corregido});

/// Lo que comparten las consultas, la cámara y la pantalla.
abstract class _Base extends ConsumerState<ClienteInicio> {
  LatLng? _yo;

  /// La lectura que vale para [_yo], cuándo se hizo y si en su lugar manda el punto corregido a mano.
  LecturaGps? _lectura;
  DateTime? _leida;
  bool _corregido = false;

  /// Sin GPS, el punto que confirmó y que hace de [_yo]. Con una lectura vuelve a ser null.
  PuntoConfirmado? _confirmado;

  /// Cuándo se puso solo [_confirmado] al abrir; null si después lo puso otra cosa.
  DateTime? _puestoAlAbrir;

  /// Dónde poner el mapa mientras no hay [_yo]: su punto, su ciudad o Cuba. null mientras no hace falta.
  SitioSabido? _sabido;

  /// Tocó «ubicarse» y falta la posición: al llegar se centra en ella, haya lo que haya delante. Mover el mapa lo olvida.
  bool _irAYo = false;

  /// Se está buscando una posición mejor, tras tocar «Centrar».
  bool _afinando = false;
  GpsNoDisponible? _errorGps;
  bool _cargando = false;

  /// «Tú» es del GPS: ni falta ni es el punto que confirmó.
  bool get _ubicado => _yo != null && _errorGps == null && _confirmado == null;

  /// No hay GPS ni un punto que lo supla.
  bool get _sinSitio => _errorGps != null && _confirmado == null;
  bool _posicionGuardada = false;

  /// null hasta leer lo que eligió la última vez: así no aparece un mapa que se cierra solo.
  _Vista? _vista;
  final _mapa = ControlMapa();
  final _hoja = ControlHoja();

  /// El mapa va detrás de «Tú»: hasta que el usuario lo mueve o se le enseña otra cosa.
  bool _siguiendo = true;

  /// La app se ve; la notificación desplegada o la pantalla partida también cuentan.
  bool _delante = true;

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

  /// Lo último que se eligió arriba. El que esté apagado no cuenta: ver `_servicioDe`.
  Servicio _servicio = Servicio.viaje;

  /// La última búsqueda de negocios, del teléfono; null si no hay ninguna.
  BusquedaGuardada? _negocios;

  /// El negocio que tocó en la bandeja o en el mapa. Nunca a la vez que [_elegido] o [_punto].
  Negocio? _negocio;

  bool _visible = true;

  /// La primera vez, que el mapa se puede tocar.
  bool _verPista = false;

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

  /// La ficha del elegido, si se tiene. La de quien ya no sale no se guarda: pudo apagarla.
  Ficha? _fichaDe(ConductorCerca? c) => c != null
      ? c.ficha
      : _elegido?.indice == null
      ? _elegido?.datos
      : null;

  bool get _mapaALaVista => _visible && _delante && _vista == _Vista.mapa;

  /// Sin internet: la copia del teléfono.
  Future<void> _leerNegocios() async {
    unawaited(ref.read(listasNegociosProvider.notifier).recordar());
    final guardada = await ref.read(negociosGuardadosProvider).busqueda();
    if (!mounted) return;
    setState(
      () => _negocios = guardada?.filas.isEmpty ?? true ? null : guardada,
    );
  }

  LatLng? get _desdeNegocios => _yo ?? _negocios?.busqueda.punto;

  /// Los de la última búsqueda, del más próximo al más lejano.
  List<Negocio> _negociosCerca() {
    final desde = _desdeNegocios;
    if (desde == null) return const [];
    double metros(Negocio n) => const Distance()(desde, n.punto);
    return Negocio.lista(_negocios?.filas ?? const [])
      ..sort((a, b) => metros(a).compareTo(metros(b)));
  }

  /// Lo que puede fallar «Tú», si hay que avisar: la misma regla que al pedir.
  double? get _gpsFlojo {
    final precision = _lectura?.precision;
    return _corregido || precision == null || !gpsFlojo(precision)
        ? null
        : precision;
  }

  Future<void> _encuadrarAlAbrir({required bool contestado});

  double _zoomYo(LatLng yo);

  void _llevarA(ElegidoCerca elegido);
}

/// Dónde está el cliente y quién hay cerca: cuándo se lee el GPS y cuándo se pregunta al servidor.
///
/// Consulta al abrir, al volver a la app, al tocar «Actualizar» y, si falló por la red, cuando vuelve ([EsperaRed]).
/// Además, solo con el mapa a la vista, una vez por minuto ([RefrescoMapa]); con la lista, no.
mixin _Consultas on _Base {
  /// Al volver a la app antes de esto, no se consulta otra vez.
  static const _descanso = Duration(seconds: 60);

  /// Para mover «Tú»: menos no se nota en el mapa, y así el GPS descansa.
  static const _cadaPaso = Duration(seconds: 10);
  static const _metrosPaso = 15;

  /// Con una precisión peor, la posición no se manda al servidor.
  static const _precisionMinima = 100.0;

  /// Pasado esto, puede haberse ido lejos de donde se leyó.
  static const _posicionVieja = Duration(minutes: 5);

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

  /// Solo mientras la última consulta falló por la red y esto se ve.
  late final _espera = EsperaRed(
    vuelve: () => ref.read(avisoRedProvider).vuelve,
    ahora: () => _ahora,
    intentar: () => unawaited(_reconectar()),
  );
  DateTime? _ultimoIntento;

  /// Con la ubicación apagada, hasta que la encienda.
  late final _vigia = VigiaUbicacion(
    gps: () => ref.read(gpsProvider),
    alEncender: _alEncender,
  );

  /// Con la app abierta se puede apagar desde la cortina de ajustes: se dice sin esperar a «Actualizar».
  StreamSubscription<void>? _oyeApagar;

  /// La encendió con una consulta en marcha: se lee el GPS al acabar.
  bool _encendio = false;

  /// Llegó con otra consulta en marcha: la suya va después.
  LecturaGps? _porAplicar;

  /// La última vez que se preguntó de verdad al servidor.
  DateTime? _consultado;

  /// Lo que se espera al GPS antes de enseñar el mapa donde se sepa.
  static const _tardaGps = Duration(seconds: 2);

  /// La ciudad en la que se consultó, o la que había al empezar.
  String? _ciudadConsultada;

  /// Se volvió a la app con esta pantalla tapada: se consulta al enseñarla.
  bool _pendiente = false;

  /// Lo que solo trabaja con el mapa a la vista. Hay que llamarlo siempre que cambie algo de esto.
  void _ajustarVivo() {
    _refresco.mirar(si: _mapaALaVista);
    _seguirme();
  }

  /// Enciende o apaga el GPS de «Tú». Solo después de una lectura buena: así nunca es quien pide el permiso.
  void _seguirme() {
    final si = _mapaALaVista && !_refresco.pausado && !_pasosFallo && _ubicado;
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
    if (!mounted || _pasos == null) return;
    _ponerYo(sitio);
    await _mirarCiudad(l);
  }

  /// Si [l] está en otra ciudad, la del perfil cambia: al acabar, [_ciudad] ya es esa.
  Future<void> _mirarCiudad(LecturaGps l) =>
      ref.read(ciudadGpsProvider.notifier).mirar(l);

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

  /// Otra lectura, sin consultar: las distancias se recalculan con lo que ya se tiene.
  Future<void> _afinar() async {
    final usuario = ref.read(perfilProvider).value?.id;
    if (_afinando || usuario == null) return;
    setState(() => _afinando = true);
    try {
      final l = await ref.read(gpsProvider).leer();
      if (!mounted) return;
      final sitio = await _situar(l, usuario);
      if (!mounted) return;
      _ponerYo(sitio);
      await _mirarCiudad(l);
    } on GpsNoDisponible {
      // Sigue la que había, con su aviso.
    } finally {
      if (mounted) setState(() => _afinando = false);
    }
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

  /// Lo mismo que al pedir una posición y encontrarla apagada, pero sin leer el GPS ni consultar: «Tú» y los conductores
  /// siguen donde estaban. Si ya faltaba algo, se sigue diciendo eso.
  Future<void> _alApagar() async {
    if (!mounted || _errorGps != null) return;
    setState(() => _errorGps = gpsApagado);
    _seguirme();
    final sabido = await ref.read(sitioSabidoProvider.future);
    // Pudo encenderla mientras tanto.
    if (!mounted || !(_errorGps?.apagada ?? false)) return;
    setState(() => _sabido = sabido);
    final punto = sabido.confirmado;
    final leida = _leida;
    if (punto != null && (leida == null || punto.en.isAfter(leida))) {
      _ponerConfirmado(punto);
    }
  }

  void _alEncender() {
    _encendio = _cargando;
    if (!_cargando) _alVolver();
  }

  void _alVolver() {
    if (!mounted) return;
    if (!_visible) {
      _pendiente = true;
      return;
    }
    // Pudo activar la ubicación o dar el permiso en los ajustes: se comprueba ya, sin pedir nada.
    final deAjustes = _errorGps?.seArreglaFuera ?? false;
    final ultimo = _ultimoIntento;
    // Falló por la red: pudo salir justo a encenderla.
    if (!deAjustes && _fallo == Fallo.red) return unawaited(_reconectar());
    if (!deAjustes &&
        ultimo != null &&
        ref.read(relojProvider)().difference(ultimo).abs() < _descanso) {
      return;
    }
    unawaited(_actualizar(alVolver: deAjustes));
  }

  /// Si el GPS corrige el punto de al abrir antes de esto, aún no hizo nada con él: no hace falta decirlo.
  static const _sinAviso = Duration(seconds: 5);

  /// Su punto sale en cuanto se lee del teléfono, sin esperar al GPS ni a la red. No consulta: lo hace quien conteste, la
  /// lectura o su fallo.
  Future<void> _ensenarPunto() async {
    final usuario = ref.read(perfilProvider).value?.id;
    final ciudad = _ciudad;
    if (usuario == null || ciudad == null) return;
    final punto = await ref
        .read(correccionProvider.notifier)
        .confirmado(usuario, ciudad);
    if (!mounted || punto == null || _yo != null) return;
    _ponerConfirmado(punto);
    _puestoAlAbrir = _ahora;
  }

  /// Confirmó otro punto en «Mi ubicación». Si lo corrigió a mano se enseña ya: la lectura que viene puede tardar 20 s o
  /// más, y mientras el pedido ya saldría de él.
  Future<void> _alCorregir() async {
    final usuario = ref.read(perfilProvider).value?.id;
    if (usuario != null) {
      final foto = await ref
          .read(correccionProvider.notifier)
          .foto(usuario, _ciudad);
      if (!mounted) return;
      final punto = foto.punto;
      final ultima = ref.read(ultimaLecturaProvider);
      if (punto != null && foto.corregido != null) {
        if (_ubicado && ultima != null) {
          _ponerYo((
            lectura: ultima.lectura,
            leida: ultima.en,
            corregido: punto.punto,
          ));
        } else {
          _ponerConfirmado(punto);
        }
      }
    }
    await _actualizar();
  }

  /// El GPS tarda: mientras tanto, el mapa de donde se sabe que anda en vez de un hueco.
  Future<void> _ensenarSabido() async {
    if (_yo != null) return;
    final sabido = await ref.read(sitioSabidoProvider.future);
    if (mounted && _yo == null) setState(() => _sabido = sabido);
  }

  /// Lo guardado en el teléfono: la elección del mapa y el último resultado, para enseñar algo sin red.
  Future<void> _recordar() async {
    final memoria = ref.read(memoriaInicioProvider);
    final abierto = await memoria.mapaAbierto();
    final pistaVista = await memoria.pistaVista();
    final servicio = await memoria.servicio();
    if (servicio == Servicio.negocios && mounted) await _leerNegocios();
    if (!mounted) return;
    setState(() {
      // La lista es de «Viaje».
      _vista ??= abierto || servicio != Servicio.viaje
          ? _Vista.mapa
          : _Vista.lista;
      if (servicio != Servicio.negocios || _negocios != null) {
        _servicio = servicio;
      }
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
    if (_vista == null) return;
    final abierto = _vista != _Vista.lista;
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

  /// Con [pedir], si falta el permiso de ubicación lo pide: solo cuando el usuario toca «Dar permiso».
  ///
  /// [alVolver]: solo a mirar si ya hay GPS. Si no, no se consulta otra vez lo que se acaba de consultar.
  Future<void> _actualizar({bool pedir = false, bool alVolver = false}) async {
    final ciudad = _ciudad;
    // Sin ciudad no hay perfil (p. ej. al cerrar la sesión): ni GPS ni red.
    final usuario = ref.read(perfilProvider).value?.id;
    if (_cargando || ciudad == null || usuario == null) return;
    _ciudadConsultada = ciudad;
    final empezo = _ahora;
    setState(() {
      _cargando = true;
      // Con su punto puesto, nada cambia hasta que conteste.
      if (_confirmado == null) _errorGps = null;
    });
    try {
      final l = await ref.read(busquedaGpsProvider.notifier).leer(pedir: pedir);
      if (mounted) await _conLectura(l, usuario);
    } on GpsNoDisponible catch (e) {
      final sabido = await ref.read(sitioSabidoProvider.future);
      if (!mounted) return;
      final antes = _yo;
      final leida = _leida;
      setState(() {
        _errorGps = e;
        _sabido = sabido;
      });
      final punto = sabido.confirmado;
      // Con una lectura posterior al punto, vale más donde estaba.
      if (punto == null || !(leida == null || punto.en.isAfter(leida))) return;
      _ponerConfirmado(punto);
      if (punto.ciudad == null) {
        unawaited(
          ref.read(ciudadGpsProvider.notifier).preguntarDeMano(punto.punto),
        );
      }
      final ultima = _consultado;
      if (_yo == antes &&
          ultima != null &&
          // Lo dijo mientras se leía el GPS, y ya se consultó desde ahí.
          (!ultima.isBefore(empezo) && antes != null ||
              alVolver && _ahora.difference(ultima).abs() < _descanso)) {
        return;
      }
      await _consultar(punto.punto, ciudad);
    } finally {
      _acabar();
    }
  }

  Future<void> _conLectura(LecturaGps l, String usuario) async {
    final sitio = await _situar(l, usuario);
    if (!mounted) return;
    _pasosFallo = false;
    final punto = _ponerYo(sitio);
    // Antes de consultar: así se pregunta una vez, y ya por la ciudad en la que está.
    await _mirarCiudad(l);
    final ciudad = _ciudad;
    if (!mounted || ciudad == null) return;
    // En el teléfono siempre, haya red o no: la próxima vez el mapa abre aquí aunque el GPS tarde.
    unawaited(
      ref.read(copiaLocalProvider).guardar(usuario, ParteCopia.ultimaLectura, {
        'punto': [punto.latitude, punto.longitude],
        'en': _ahora.millisecondsSinceEpoch,
      }),
    );
    // El corregido ya se guardó al confirmarlo: el GPS no lo pisa.
    if (sitio.corregido == null &&
        !_posicionGuardada &&
        sitio.lectura.precision <= _precisionMinima) {
      unawaited(_guardarPosicion(punto, usuario));
    }
    await _consultar(punto, ciudad);
  }

  /// La posición que se siguió buscando ([BusquedaGps]) ya está.
  Future<void> _alEncontrar(LecturaGps l) async {
    if (!mounted || (_ubicado && !_irAYo)) return;
    // La consulta en marcha es la del punto confirmado, y sin red tarda: se ve ya y se consulta al acabar.
    final ciudad = _ciudad;
    final usuario = ref.read(perfilProvider).value?.id;
    if (ciudad == null || usuario == null) return;
    if (_cargando) {
      _porAplicar = l;
      final sitio = await _situar(l, usuario);
      if (!mounted) return;
      _ponerYo(sitio);
      return await _mirarCiudad(l);
    }
    await _aplicar(l, usuario);
  }

  Future<void> _aplicar(LecturaGps l, String usuario) async {
    _ciudadConsultada = _ciudad;
    setState(() => _cargando = true);
    try {
      await _conLectura(l, usuario);
    } finally {
      _acabar();
    }
  }

  /// Terminó una consulta que se anunció con [_cargando].
  void _acabar() {
    if (!mounted) return;
    _ultimoIntento = _ahora;
    setState(() => _cargando = false);
    _refresco.programar();
    _seguirme();
    // Cambió de ciudad mientras tanto: ese resultado ya no vale.
    final tarde = _porAplicar;
    _porAplicar = null;
    final usuario = ref.read(perfilProvider).value?.id;
    if (tarde != null && usuario != null) {
      return unawaited(_aplicar(tarde, usuario));
    }
    final encendio = _encendio;
    _encendio = false;
    if (_ciudad != _ciudadConsultada) {
      unawaited(_actualizar());
    } else if (encendio && (_errorGps?.apagada ?? false)) {
      _alVolver();
    }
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
    if (yo == null || ciudad == null || _sinSitio) {
      return _actualizar();
    }
    _ciudadConsultada = ciudad;
    setState(() => _cargando = true);
    try {
      await _consultar(yo, ciudad);
    } finally {
      _acabar();
    }
    final leida = _leida;
    if (mounted &&
        _pasos == null &&
        leida != null &&
        _ahora.difference(leida).abs() > _posicionVieja) {
      await _afinar();
    }
  }

  /// Sobre la hoja, para no tapar su botón. Con otra pantalla delante, donde siempre.
  Future<void> _avisar(
    String texto, {
    ({String texto, VoidCallback alPulsar})? accion,
    ({String texto, VoidCallback alPulsar})? otra,
    Duration dura = const Duration(seconds: 4),
    bool Function()? siempreQue,
  }) async {
    final alto = await _hoja.alto();
    if (!mounted || !(siempreQue?.call() ?? true)) return;
    final delante = ModalRoute.of(context)?.isCurrent ?? true;
    avisarGps(
      context,
      texto,
      accion: accion,
      otra: otra,
      dura: dura,
      // Sin sitio encima, se sale de la pantalla.
      hoja:
          delante &&
              alto != null &&
              MediaQuery.sizeOf(context).height - alto >
                  (letraMuyGrande(context) ? 540 : 380)
          ? alto
          : null,
    );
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
    final sinGps = _errorGps != null || _confirmado != null;
    // Contaba desde su punto y ahora manda otro sitio: que no cambie sin decirlo.
    final alAbrir = _puestoAlAbrir;
    final reciente =
        alAbrir != null && _ahora.difference(alAbrir).abs() < _sinAviso;
    if (_confirmado != null && sitio.corregido == null && !reciente) {
      // En otra ciudad ya se dice cuál.
      final ciudad = ref.read(ciudadGpsProvider);
      unawaited(
        _avisar(
          'El GPS ya te encontró: contamos desde donde estás.',
          siempreQue: () => ref.read(ciudadGpsProvider) == ciudad,
        ),
      );
    }
    _errorGps = null;
    _confirmado = null;
    // Una lectura que no cambia nada de lo que se ve no rehace la pantalla.
    if (movido || sinGps || seVe() != antes) setState(() {});
    ref.read(ultimaLecturaProvider.notifier).poner(sitio.lectura, sitio.leida);
    if (_irAYo) {
      _irAYo = false;
      _siguiendo = true;
      _mapa.mover(punto, zoom: _zoomYo(punto));
    }
    _llevarYo(punto);
    return punto;
  }

  /// Sin GPS: el punto que confirmó, sin precisión ni distancias que no son.
  void _ponerConfirmado(PuntoConfirmado punto) {
    setState(() {
      _lectura = null;
      _leida = null;
      _corregido = true;
      _confirmado = punto;
      _puestoAlAbrir = null;
    });
    _llevarYo(punto.punto);
  }

  void _llevarYo(LatLng punto) {
    final antes = _yo;
    if (punto != antes) {
      setState(() => _yo = punto);
      // Con algo elegido, moverlo lo sacaría de la vista.
      if (_siguiendo &&
          _punto == null &&
          _elegido == null &&
          _negocio == null) {
        // Podía estar viéndose la ciudad, o toda Cuba.
        _mapa.mover(punto, zoom: antes == null ? MapaCuba.zoomInicial : null);
      }
    }
    unawaited(_encuadrarAlAbrir(contestado: false));
  }

  Future<void> _consultar(LatLng yo, String ciudad) async {
    _consultado = _ahora;
    _ciudadConsultada = ciudad;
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
}
