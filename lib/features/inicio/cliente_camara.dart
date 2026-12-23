part of 'cliente_inicio.dart';

/// A dónde mira el mapa. El usuario manda: en cuanto toca algo, deja de moverse solo.
mixin _Camara
    on _Base, _Consultas, SingleTickerProviderStateMixin<ClienteInicio> {
  /// Falta mirar si, al abrir, el conductor más próximo se ve entero. Se hace una vez, y nunca si ya tocó la pantalla.
  bool _porEncuadrar = true;

  /// Aleja el mapa poco a poco cuando la respuesta llega con él ya a la vista.
  late final AnimationController _alejar;
  Tween<double> _zooms = Tween(begin: 0, end: 0);

  void _prepararCamara() {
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
  }

  void _dejarQuieto() {
    _porEncuadrar = false;
    _alejar.stop();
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

  /// Con menos ya no se distinguen las calles.
  static const _zoomMinimoAmbos = 13.0;

  /// Lo que ocupan los marcadores alrededor de su punto: «Tú» lleva el nombre debajo, y los conductores, un letrero de
  /// hasta 96 de ancho.
  static const _margenMarcadores = Size(104, 112);

  /// El transporte y «Tú» a la vez, alejando el mapa si hace falta. Si está demasiado lejos, solo él.
  Future<void> _verElegido(ElegidoCerca elegido) async {
    // La tarjeta puede ser más alta que lo que había: hay que esperar a que se mida.
    final hueco = await _hoja.hueco();
    if (!mounted || _elegido != elegido || _vista != _Vista.mapa) return;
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
  @override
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
}
