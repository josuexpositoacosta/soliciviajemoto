part of 'cliente_inicio.dart';

/// Lo que se toca: el servicio, el mapa, un conductor y la lista. Una cosa a la vez en la hoja.
mixin _Acciones on _Base, _Consultas, _Camara {
  final _claveCerca = GlobalKey();
  final _claveFila = GlobalKey();

  /// La hoja con la lista llegó a estar arriba: desde ahora, bajarla es cerrarla.
  bool _subida = false;

  /// La lista se está abriendo: la hoja pasa por abajo, y eso no es cerrarla.
  bool _abriendo = false;

  @override
  void initState() {
    super.initState();
    // Al acabar lo último que tenía no queda abierta la lista ni la ficha desde la que se pidió. Si aún le queda un viaje, no se le
    // quita lo que esté mirando: pudo acabar otro.
    ref.listenManual(
      todoEnCursoProvider.select(
        (todo) => todo.where((e) => e.abierta || e.asignada).length,
      ),
      (antes, ahora) {
        // Después: puede avisar mientras se construye algo.
        if (ahora == 0 && (antes ?? 0) > 0) {
          scheduleMicrotask(_alCerrarPedido);
        }
      },
    );
  }

  void _alCerrarPedido() {
    if (!mounted) return;
    // Solo sale de ella: la próxima vez la app se abrirá como prefiere.
    if (_vista == _Vista.lista) return _cerrarLista(recordar: false);
    if (_elegido == null && _negocio == null) return;
    _quitarTarjeta();
    _hoja.ir(AlturaHoja.recogida);
  }

  /// El botón de ubicarse: a «Tú» y otra lectura. Sin GPS no lleva al punto que confirmó, que parecería que lo encontró.
  Future<void> _ubicarse() async {
    if (_ubicado) {
      _siguiendo = true;
      _mapa.mover(_yo!, zoom: _zoomYo(_yo!));
      return await _afinar();
    }
    final gps = ref.read(busquedaGpsProvider.notifier);
    final busqueda = ref.read(busquedaGpsProvider);
    _irAYo = true;
    if (busqueda.ocupada) return await _explicarBusqueda();
    if (busqueda.apagada) return _explicarGps(gpsApagado);
    try {
      final l = await gps.leer(pedir: true);
      if (!mounted) return;
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      await _alEncontrar(l);
    } on GpsNoDisponible catch (e) {
      if (!mounted) return;
      setState(() => _errorGps = e);
      if (e.sinLectura) {
        await _explicarBusqueda();
      } else {
        _explicarGps(e);
      }
    }
  }

  Future<void> _explicarBusqueda() async {
    final bajoTecho = ref.read(bajoTechoProvider.notifier);
    final ofrece = await bajoTecho.mirar();
    if (!mounted) return;
    await _avisar(
      ofrece
          ? 'Sin señal de satélites. Bajo techo usa internet: Google recibe las redes cercanas.'
          : textoBusqueda(ref.read(busquedaGpsProvider)),
      accion: (
        texto: 'Elegir en el mapa',
        alPulsar: () => _decirDonde(ModoUbicacion.mapa),
      ),
      otra: ofrece
          ? (
              texto: 'Ubicarme bajo techo',
              alPulsar: () => unawaited(bajoTecho.activar()),
            )
          : null,
      dura: Duration(seconds: ofrece ? 10 : 4),
    );
  }

  void _explicarGps(GpsNoDisponible e) => unawaited(
    _avisar(
      // Que está apagada ya lo dice la píldora.
      e.apagada ? 'Enciende la ubicación para encontrarte.' : e.mensaje,
      accion: (texto: e.textoArreglo, alPulsar: () => _arreglarGps(e)),
    ),
  );

  void _arreglarGps(GpsNoDisponible e) => unawaited(
    e.ajustes == AjustesGps.ninguno
        ? _actualizar(pedir: e.sinPermiso)
        : ref.read(gpsProvider).abrirAjustes(e.ajustes),
  );

  /// A decir a mano dónde está: funciona sin internet.
  void _decirDonde(ModoUbicacion modo) {
    if (mounted) context.push(Rutas.ubicacion, extra: modo).ignore();
  }

  /// Con el mapa más lejos no se distingue la calle: un toque puede errar kilómetros.
  static const _zoomCalle = 13.0;

  /// Solo si el GPS no lo sabe o puede fallar: con uno bueno, decir otra cosa movería a los conductores y la ciudad de sitio
  /// sin querer. Con un pedido abierto o un viaje acordado tampoco: su recogida ya la tiene el conductor.
  bool _puedeEstar({required bool conPedido}) =>
      !conPedido &&
      !ref.read(todoEnCursoProvider).any((e) => e.viajeEnMarcha(_ahora)) &&
      (!_ubicado || _gpsFlojo != null);

  /// Dice dónde está: queda como su punto confirmado, sin internet, hasta que lo encuentre el GPS.
  Future<void> _estoyAqui(LatLng punto) async {
    final perfil = ref.read(perfilProvider).value;
    final ciudadAntes = perfil?.ciudad;
    if (perfil == null || ciudadAntes == null) return;
    final lugar = _lugar;
    _quitarTarjeta();
    _hoja.ir(AlturaHoja.recogida);
    _siguiendo = true;
    if ((_mapa.zoom ?? _zoomCalle) < _zoomCalle) {
      _mapa.mover(punto, zoom: MapaCuba.zoomInicial);
      return await _avisar('Más de cerca: toca ahora tu calle.');
    }
    final correccion = ref.read(correccionProvider.notifier);
    final antes = (
      foto: await correccion.foto(perfil.id, ciudadAntes),
      yo: _yo,
      confirmado: _confirmado,
      lectura: _lectura,
      leida: _leida,
      corregido: _corregido,
      ciudad: ciudadAntes,
      centro: _mapa.centro,
      zoom: _mapa.zoom,
    );
    if (!mounted) return;
    final suyo = PuntoConfirmado(
      punto: punto,
      en: _ahora,
      nombre: (lugar?.conNombre ?? false) ? lugar!.completo : null,
    );
    final lectura = _lectura;
    final leida = _leida;
    if (_ubicado && lectura != null && leida != null) {
      _ponerYo((lectura: lectura, leida: leida, corregido: punto));
    } else {
      _ponerConfirmado(suyo);
    }
    _mapa.mover(punto);
    void avisar([String? ciudad]) => unawaited(
      _avisar(
        ciudad == null
            ? 'Contamos desde aquí.'
            : 'Contamos desde aquí, en $ciudad.',
        dura: const Duration(seconds: 8),
        accion: (
          texto: 'Deshacer',
          alPulsar: () => unawaited(_noEstoyAqui(punto, antes)),
        ),
        siempreQue: () => _yo == punto,
      ),
    );
    avisar();
    final ciudad = await ref.read(ciudadGpsProvider.notifier).deMano(punto);
    // Ya se deshizo, o llegó el GPS.
    if (!mounted || _yo != punto) return;
    await correccion.confirmar(
      usuario: perfil.id,
      punto: punto,
      nombre: suyo.nombre,
      ciudad: ciudad,
    );
    await correccion.guardar(
      usuario: perfil.id,
      punto: punto,
      gps: lectura?.punto,
    );
    if (!mounted || _yo != punto) return;
    ref.invalidate(sitioSabidoProvider);
    if (ciudad == null) {
      unawaited(ref.read(ciudadGpsProvider.notifier).preguntarDeMano(punto));
    } else if (_confirmado != null) {
      setState(
        () => _confirmado = PuntoConfirmado(
          punto: punto,
          en: suyo.en,
          nombre: suyo.nombre,
          ciudad: ciudad,
        ),
      );
    }
    await _consultarDesde(punto, () {
      if (ciudad == null || ciudad == ciudadAntes) return;
      ref.read(perfilProvider.notifier).mudarse(punto, ciudad);
      avisar(ciudad);
    });
  }

  /// Una sola consulta: [antes], que puede cambiar la ciudad, no provoca otra.
  Future<void> _consultarDesde(LatLng punto, VoidCallback antes) async {
    final mia = !_cargando;
    if (mia) setState(() => _cargando = true);
    antes();
    try {
      if (_ciudad case final ciudad?) await _consultar(punto, ciudad);
    } finally {
      if (mia) _acabar();
    }
  }

  Future<void> _noEstoyAqui(
    LatLng punto,
    ({
      ({PuntoConfirmado? punto, String? corregido}) foto,
      LatLng? yo,
      PuntoConfirmado? confirmado,
      LecturaGps? lectura,
      DateTime? leida,
      bool corregido,
      String ciudad,
      LatLng? centro,
      double? zoom,
    })
    antes,
  ) async {
    final usuario = ref.read(perfilProvider).value?.id;
    // Mientras tanto llegó el GPS, o dijo otro sitio.
    if (!mounted || usuario == null || _yo != punto) return;
    final yo = antes.yo;
    final lectura = antes.lectura;
    final leida = antes.leida;
    if (antes.confirmado case final suyo?) {
      _ponerConfirmado(suyo);
    } else if (yo != null && lectura != null && leida != null) {
      _ponerYo((
        lectura: lectura,
        leida: leida,
        corregido: antes.corregido ? yo : null,
      ));
    } else {
      setState(() {
        _yo = null;
        _confirmado = null;
        _corregido = false;
      });
    }
    if (antes.centro case final centro?) _mapa.mover(centro, zoom: antes.zoom);
    await ref.read(correccionProvider.notifier).volver(usuario, antes.foto);
    if (!mounted) return;
    ref.invalidate(sitioSabidoProvider);
    final otra = _ciudad != antes.ciudad;
    if (yo == null && !otra) return;
    final donde =
        yo ??
        await centroDeCiudad(ref.read(buscadorLugaresProvider), antes.ciudad) ??
        punto;
    if (!mounted) return;
    if (yo == null) {
      // Sin saber dónde está no hay nada que consultar.
      ref.read(perfilProvider.notifier).mudarse(donde, antes.ciudad);
      return;
    }
    await _consultarDesde(yo, () {
      if (otra) {
        ref.read(perfilProvider.notifier).mudarse(donde, antes.ciudad);
      }
    });
  }

  Future<void> _sigoAqui() async {
    final punto = _confirmado;
    final usuario = ref.read(perfilProvider).value?.id;
    if (punto == null || usuario == null) return;
    await ref.read(correccionProvider.notifier).renovar(usuario, punto);
  }

  /// Lo que enseña la hoja acaba de cambiar: hay que esperar a que se mida antes de moverla.
  Future<bool> _medida() async {
    await WidgetsBinding.instance.endOfFrame;
    await WidgetsBinding.instance.endOfFrame;
    return mounted;
  }

  void _recordarVista({required bool mapa}) => unawaited(
    ref.read(memoriaInicioProvider).guardarMapaAbierto(abierto: mapa),
  );

  /// Con poco sitio, la lista sube del todo: a media altura solo se verían el título y los filtros.
  AlturaHoja get _alturaLista {
    final alto = MediaQuery.sizeOf(context).height;
    final escala = MediaQuery.textScalerOf(context).scale(10) / 10;
    return alto / escala < 650 ? AlturaHoja.completa : AlturaHoja.media;
  }

  /// La lista en la hoja, con la fila marcada a la vista si la hay.
  Future<void> _abrirLista({bool recordar = false}) async {
    if (recordar) _recordarVista(mapa: false);
    if (_vista == _Vista.lista) return;
    // Recogida vuelve a enseñar el principio: si no, la lista saldría desplazada.
    _hoja.ir(AlturaHoja.recogida);
    setState(() {
      _vista = _Vista.lista;
      _abriendo = true;
      _deLista = false;
      _punto = null;
      _lugar = null;
      _negocio = null;
      // Era el marcado, pero ya no está entre los cercanos.
      if (_elegidoDe(_todos()) == null) _elegido = null;
    });
    _ajustarVivo();
    _quitarPista();
    unawaited(_pedirFichas());
    final lista = await _medida();
    _abriendo = false;
    _subida = false;
    if (!lista || _vista != _Vista.lista) return;
    _hoja.ir(_alturaLista);
    if (_elegido != null) await _hoja.ensenar(_claveFila);
  }

  /// Vuelve al mapa. [recordar]: así se abrirá la próxima vez.
  void _cerrarLista({bool recordar = true}) {
    if (_vista != _Vista.lista) return;
    if (recordar) _recordarVista(mapa: true);
    setState(() {
      _vista = _Vista.mapa;
      _elegido = null;
      _deLista = false;
    });
    _hoja.ir(AlturaHoja.recogida);
    _ajustarVivo();
    if (_siguiendo) _centrarMapa();
  }

  /// Bajar la hoja de la lista es volver al mapa.
  bool _alMoverHoja(DraggableScrollableNotification n) {
    if (_vista != _Vista.lista || _abriendo) return false;
    if (n.extent > n.minExtent + 0.02) {
      _subida = true;
    } else if (_subida && n.extent <= n.minExtent + 0.001) {
      _subida = false;
      // Avisa en mitad del movimiento: ahí no se puede repintar.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _cerrarLista();
      });
    }
    return false;
  }

  /// Cambia la hoja y los puntos del mapa; no pide nada. Sin negocios que enseñar se abre su pantalla, que los busca.
  Future<void> _cambiarServicio(Servicio servicio) async {
    if (servicio == Servicio.negocios) {
      await _leerNegocios();
      if (!mounted) return;
      if (_negocios == null) return await _abrirNegocios();
    }
    unawaited(ref.read(memoriaInicioProvider).guardarServicio(servicio));
    setState(() {
      _servicio = servicio;
      _negocio = null;
    });
    _hoja.ir(AlturaHoja.recogida);
    if (servicio == Servicio.negocios) unawaited(_encuadrarNegocios());
  }

  /// Al volver, la hoja enseña lo que se buscó. [categoria]: se abre con ella puesta.
  Future<void> _abrirNegocios({
    String ruta = Rutas.negocios,
    int? categoria,
  }) async {
    final antes = _negocios?.en;
    await context.push(ruta, extra: categoria);
    if (!mounted) return;
    await _leerNegocios();
    if (mounted && _enNegocios && _negocios?.en != antes) {
      unawaited(_encuadrarNegocios());
    }
  }

  /// La hoja pasa a ser ese negocio, y el mapa lo enseña con «Tú».
  void _abrirNegocio(Negocio n) {
    _dejarQuieto();
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    setState(() {
      _quitar();
      _negocio = n;
    });
    _hoja.ir(AlturaHoja.recogida);
    unawaited(_verConTu(() => _negocio?.id == n.id ? n.punto : null));
  }

  void _mandar(FichaDomicilio tipo) => pedirCon(context, ref, (b) {
    b.pideDomicilio = true;
    b.domicilio
      ..tipo = tipo.nombre
      ..icono = tipo.icono ?? claveOtros;
  });

  /// Al mapa, con su tarjeta. No cambia lo que prefiere ver al abrir la app.
  @override
  void _llevarA(ElegidoCerca elegido) {
    _dejarQuieto();
    setState(() {
      _deLista = _vista == _Vista.lista;
      _elegido = elegido;
      _fichaFallo = false;
      _punto = null;
      _lugar = null;
      _negocio = null;
      _vista = _Vista.mapa;
    });
    _ajustarVivo();
    _hoja.ir(AlturaHoja.recogida);
    if (_deLista) {
      _centrarMapa();
    } else {
      unawaited(_verElegido(elegido));
    }
    unawaited(_pedirFichas());
  }

  void _elegir(ConductorCerca c) {
    final cerca = _cerca;
    if (cerca != null) _llevarA(ElegidoCerca.de(c, cerca));
  }

  void _filtrar(FiltroCerca filtro) {
    ref.read(filtroCercaProvider.notifier).poner(filtro);
    // Si el marcado ya no entra, deja de estarlo.
    final c = _elegidoDe(_todos());
    if (c != null && !filtro.deja(c.transporte.tipo, c.distancia)) {
      setState(() => _elegido = null);
    }
  }

  /// La única entrada para «tocar el mapa»: abre la tarjeta del sitio dibujado que se tocó o, si no había, la del punto.
  Future<void> _tocarMapa(LatLng tocado, {SitioDibujado? sitio}) async {
    // Tocar un sitio del mapa es tocar justo donde está.
    final punto = sitio?.punto ?? tocado;
    // Fuera de Cuba el mapa está vacío: no hay a dónde ir.
    if (!MapaCuba.cubre(punto)) return;
    // El aviso de antes quedaría encima de la tarjeta.
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    setState(() {
      _punto = punto;
      _lugar = sitio == null
          ? null
          : LugarMapa(nombre: sitio.nombre, punto: punto);
      _elegido = null;
      _negocio = null;
      _deLista = false;
      _vista = _Vista.mapa;
    });
    _ajustarVivo();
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

  /// Una cosa atrás: la lista o la tarjeta.
  void _atras() => switch (_vista) {
    // Solo sale de ella: la próxima vez se abrirá como prefiere.
    _Vista.lista => _cerrarLista(recordar: false),
    _ => _cerrarTarjeta(),
  };

  void _cerrarTarjeta() {
    // Vino de la lista: vuelve a ella, donde estaba.
    if (_deLista && _punto == null) return unawaited(_abrirLista());
    // El que ya no está se quitó de lo guardado al abrirlo.
    if (_negocio != null) unawaited(_leerNegocios());
    _quitarTarjeta();
    // La tarjeta pudo quedar desplazada: la hoja empieza por arriba, con su botón a la vista.
    _hoja.ir(AlturaHoja.recogida);
  }

  void _quitarTarjeta() => setState(_quitar);

  void _quitar() {
    _elegido = null;
    _deLista = false;
    _punto = null;
    _lugar = null;
    _negocio = null;
  }

  /// Sube la hoja hasta que se ven enteros los detalles de quién hay cerca.
  Future<void> _verDetalles() async {
    if (_punto != null || _elegido != null || _servicio != Servicio.viaje) {
      _quitarTarjeta();
      // Solo ahora: la próxima vez se abre con el que eligió.
      setState(() => _servicio = Servicio.viaje);
      if (!await _medida()) return;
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
}
