part of 'cliente_inicio.dart';

/// Lo que se toca: el mapa, un conductor, la lista y los filtros. Una cosa a la vez en la hoja.
mixin _Acciones on _Base, _Consultas, _Camara {
  final _claveCerca = GlobalKey();
  final _claveFila = GlobalKey();

  /// La hoja con la lista llegó a estar arriba: desde ahora, bajarla es cerrarla.
  bool _subida = false;

  /// La lista se está abriendo: la hoja pasa por abajo, y eso no es cerrarla.
  bool _abriendo = false;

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
    if (busqueda.ocupada) return _explicarBusqueda();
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
        _explicarBusqueda();
      } else {
        _explicarGps(e);
      }
    }
  }

  void _explicarBusqueda() => explicarBusqueda(
    context,
    ref.read(busquedaGpsProvider),
    accion: (
      texto: 'Elegir en el mapa',
      alPulsar: () => _decirDonde(ModoUbicacion.mapa),
    ),
  );

  void _explicarGps(GpsNoDisponible e) => avisarGps(
    context,
    e.mensaje,
    accion: (texto: e.textoArreglo, alPulsar: () => _arreglarGps(e)),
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
    _hoja.ir(AlturaHoja.media);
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

  Future<void> _abrirFiltros() async {
    _filtrosDeLista = _vista == _Vista.lista;
    // Antes de subir, el principio.
    setState(() => _vista = _Vista.filtros);
    _hoja.ir(AlturaHoja.recogida);
    _ajustarVivo();
    _quitarPista();
    if (await _medida() && _vista == _Vista.filtros) {
      _hoja.ir(AlturaHoja.media);
    }
  }

  void _cerrarFiltros() {
    if (_filtrosDeLista) return unawaited(_abrirLista());
    setState(() => _vista = _Vista.mapa);
    _hoja.ir(AlturaHoja.recogida);
    _ajustarVivo();
  }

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
    setState(() {
      _punto = punto;
      _lugar = sitio == null
          ? null
          : LugarMapa(nombre: sitio.nombre, punto: punto);
      _elegido = null;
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

  /// Una cosa atrás: los filtros, la lista o la tarjeta.
  void _atras() => switch (_vista) {
    _Vista.filtros => _cerrarFiltros(),
    // Solo sale de ella: la próxima vez se abrirá como prefiere.
    _Vista.lista => _cerrarLista(recordar: false),
    _ => _cerrarTarjeta(),
  };

  void _cerrarTarjeta() {
    // Vino de la lista: vuelve a ella, donde estaba.
    if (_deLista && _punto == null) return unawaited(_abrirLista());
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
