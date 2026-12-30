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

  /// Falta encuadrar los negocios, y no ha tocado nada desde que los eligió.
  bool _porVerNegocios = false;

  void _dejarQuieto() {
    _porEncuadrar = _porVerNegocios = false;
    _alejar.stop();
  }

  /// El de siempre, o más lejos si el círculo de la precisión no cabe.
  @override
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

  /// Con «Negocios» el selector sigue arriba, y taparía un marcador. El centro no cambia: se quita también por abajo.
  static const _altoSelector = 96.0;

  /// Lo que queda para los puntos en un hueco del mapa.
  static Size _libre(Size hueco, {bool conSelector = false}) => Size(
    math.max(48, hueco.width - _margenMarcadores.width),
    math.max(
      48,
      hueco.height -
          _margenMarcadores.height -
          (conSelector ? _altoSelector : 0),
    ),
  );

  Future<void> _verElegido(ElegidoCerca elegido) => _verConTu(
    () => _elegido == elegido ? _elegidoDe(_todos())?.transporte.punto : null,
  );

  /// Lo tocado y «Tú» a la vez, alejando el mapa si hace falta. Si está demasiado lejos, solo lo tocado. [cual] es null si
  /// ya se tocó otra cosa.
  Future<void> _verConTu(LatLng? Function() cual) async {
    // La tarjeta puede ser más alta que lo que había: hay que esperar a que se mida.
    final hueco = await _hoja.hueco();
    if (!mounted || _vista != _Vista.mapa) return;
    final punto = cual();
    if (punto == null) return;
    _siguiendo = false;
    final yo = _yo;
    if (yo != null && hueco != null) {
      final v = encuadrar([
        yo,
        punto,
      ], _libre(hueco, conSelector: _negocio != null));
      if (v.zoom >= _zoomMinimoAmbos) {
        _mapa.mover(v.centro, zoom: v.zoom);
        return;
      }
    }
    _mapa.mover(punto);
  }

  bool get _enNegocios =>
      _servicio == Servicio.negocios &&
      _negocios != null &&
      ref.read(funcionesProvider).negocios;

  /// Los de la bandeja: los tres abiertos más próximos o, sin ninguno abierto, los tres más próximos.
  List<LatLng> _puntosNegocios() {
    final todos = _negociosCerca();
    final abiertos = todos.where((n) => n.horario.abierto(_ahora));
    return (abiertos.isEmpty ? todos : abiertos)
        .take(3)
        .map((n) => n.punto)
        .toList();
  }

  /// Al pasar a «Negocios», una vez y solo si alguno de la bandeja queda fuera de la vista.
  Future<void> _encuadrarNegocios() async {
    _porVerNegocios = true;
    final hueco = await _hoja.hueco();
    if (!mounted || !_porVerNegocios) return;
    _porVerNegocios = false;
    final puntos = _puntosNegocios();
    if (hueco == null || puntos.isEmpty || !_enNegocios || !_mapaALaVista) {
      return;
    }
    final libre = _libre(hueco, conSelector: true);
    final centro = _mapa.centro;
    final antes = _mapa.zoom ?? MapaCuba.zoomInicial;
    if (centro != null &&
        puntos.every((p) {
          final d = enPantalla(centro, p, antes);
          return d.dx.abs() <= libre.width / 2 &&
              d.dy.abs() <= libre.height / 2;
        })) {
      return;
    }
    final yo = _yo;
    if (yo == null) {
      final v = encuadrar(puntos, libre);
      _mapa.mover(v.centro, zoom: v.zoom);
      return;
    }
    _siguiendo = true;
    _mapa.mover(yo, zoom: math.min(_zoomYo(yo), _zoomConNegocios(yo, hueco)));
  }

  /// Con «Tú» en el centro, el zoom con el que se ven los más que se pueda de la bandeja sin perder las calles; y el más
  /// próximo, siempre.
  double _zoomConNegocios(LatLng yo, Size hueco) {
    final libre = _libre(hueco, conSelector: true);
    final puntos = _puntosNegocios();
    for (var n = puntos.length; n > 1; n--) {
      final zoom = _zoomAlrededor(yo, puntos.take(n), libre);
      if (zoom >= _zoomMinimoAmbos) return zoom;
    }
    return _zoomAlrededor(yo, puntos.take(1), libre);
  }

  /// Con [yo] en el centro, el zoom con el que se ven los [puntos].
  static double _zoomAlrededor(
    LatLng yo,
    Iterable<LatLng> puntos,
    Size libre,
  ) => encuadrar(
    puntos.expand(
      // Cada uno y el punto de enfrente: así el centro del encuadre es «Tú».
      (p) => [
        p,
        LatLng(2 * yo.latitude - p.latitude, 2 * yo.longitude - p.longitude),
      ],
    ),
    libre,
  ).zoom;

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
    final ambos = _enNegocios
        ? _zoomConNegocios(yo, hueco)
        : _zoomConElMasProximo(yo, hueco);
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
    final zoom = _zoomAlrededor(yo, [cerca], _libre(hueco));
    return zoom < _zoomMinimoAmbos ? null : zoom;
  }
}
