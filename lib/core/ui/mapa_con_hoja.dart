import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';

/// Cuánto se ve de la hoja sobre el mapa.
enum AlturaHoja {
  recogida('recogido'),
  media('a media altura'),
  completa('completo');

  const new(this.estado);

  /// Lo que dice el lector de pantalla.
  final String estado;
}

/// Cambia la altura de la hoja desde fuera. En horizontal, cualquiera la enseña si estaba escondida. Antes de dibujarse no
/// hace nada.
class ControlHoja {
  _MapaConHojaState? _de;

  void ir(AlturaHoja altura) => _de?._ir(altura);

  /// Sube la hoja y la desplaza hasta que se vea entero lo que lleva [clave].
  Future<void> ensenar(GlobalKey clave) async => _de?._ensenar(clave);

  /// Lo que queda libre del mapa con la hoja recogida, cuando acaba de medir lo que enseña ahora. Su centro es el centro
  /// del mapa. null si no hay mapa a la vista.
  Future<Size?> hueco() async {
    // Un dibujado para medir el contenido nuevo y otro para usar lo medido.
    await WidgetsBinding.instance.endOfFrame;
    await WidgetsBinding.instance.endOfFrame;
    return _de?._huecoRecogida;
  }

  /// Lo que ocupa la hoja recogida, cuando acaba de medir lo que enseña ahora.
  Future<double?> alto() async {
    await hueco();
    return _de?._alturas.recogida;
  }
}

/// Lo de una [Hoja] que puede crecer: [child] es un sliver, como `ListaPorPartes`, y solo construye lo que se ve. Solo sobre un
/// mapa ([MapaConHoja]), que es quien desplaza.
class FilasDeHoja extends StatelessWidget {
  const new({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) => child;
}

/// Contenido de la hoja inferior: esquinas de 28 dp arriba, asa y sombra hacia arriba. Dentro de [MapaConHoja] el fondo y
/// el asa los pone él, para que no se desplacen con lo demás.
class Hoja extends StatelessWidget {
  const new({
    required this.children,
    super.key,
    this.separacion = Medidas.m,
    this.recogidos,
  });

  final List<Widget> children;
  final double separacion;

  /// Cuántos de [children], desde el primero, se ven con la hoja recogida: lo imprescindible, con el botón principal.
  final int? recogidos;

  bool get _porPartes => children.any((w) => w is FilasDeHoja);

  @override
  Widget build(BuildContext context) {
    final ambito = _AmbitoHoja.de(context);
    if (ambito != null) return _sobreMapa(context, ambito);
    assert(!_porPartes, '«FilasDeHoja» necesita un «MapaConHoja».');
    final p = Paleta.de(context);
    return Container(
      decoration: BoxDecoration(
        color: p.superficie,
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(Medidas.radioHoja),
        ),
        boxShadow: p.sombraHoja,
      ),
      padding: const EdgeInsets.fromLTRB(Medidas.m, 0, Medidas.m, Medidas.m),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Padding(
            padding: EdgeInsets.symmetric(vertical: Medidas.s),
            child: Center(child: _Asa()),
          ),
          ..._separados(children),
        ],
      ),
    );
  }

  Widget _sobreMapa(BuildContext context, _AmbitoHoja ambito) {
    final n = math.min(recogidos ?? 0, children.length);
    final resto = children.sublist(n);
    final trozos = [
      if (n > 0)
        _Medir(
          alMedir: ambito.alMedirRecogida,
          child: Padding(
            padding: const EdgeInsets.only(bottom: Medidas.sm),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: _separados(children.sublist(0, n)),
            ),
          ),
        ),
      if (resto.isNotEmpty) ...[
        if (n > 0) const SizedBox(height: Medidas.xs),
        ..._separados(resto),
        const SizedBox(height: Medidas.m),
      ],
    ];
    const margen = EdgeInsets.symmetric(horizontal: Medidas.m);
    if (_porPartes) {
      return _MedirSliver(
        alMedir: ambito.alMedirTodo,
        // Más alta que la pantalla da igual cuánto.
        tope: MediaQuery.sizeOf(context).longestSide,
        child: SliverPadding(
          padding: margen,
          sliver: SliverMainAxisGroup(
            slivers: [
              for (final trozo in trozos)
                trozo is FilasDeHoja
                    ? trozo
                    : SliverToBoxAdapter(child: trozo),
            ],
          ),
        ),
      );
    }
    return _Medir(
      alMedir: ambito.alMedirTodo,
      child: Padding(
        padding: margen,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: trozos,
        ),
      ),
    );
  }

  List<Widget> _separados(List<Widget> hijos) => [
    for (final (i, hijo) in hijos.indexed) ...[
      if (i > 0) SizedBox(height: separacion),
      hijo,
    ],
  ];
}

/// El mapa a pantalla completa con su [hoja] encima, a tres alturas ([AlturaHoja]) según lo que se arrastre. Mover o tocar
/// el mapa la recoge, y «Atrás» también. En horizontal la hoja va al lado y se puede esconder.
///
/// El mapa mide siempre lo mismo y solo se desliza para que su centro caiga en el centro del hueco libre, el que queda entre
/// los controles de arriba y los de abajo: lo que se dibuja en su centro (el pin de elegir un punto) marca de verdad ese
/// punto, esté la hoja como esté.
///
/// Los controles van en [arriba] y [abajo]. Sin ninguno de los dos, [mapa] trae los suyos dentro: entonces ocupa solo lo
/// que deja libre la hoja recogida, y puede seguir [Medidas.radioHoja] por debajo.
class MapaConHoja extends StatefulWidget {
  const new({
    required this.mapa,
    required this.hoja,
    super.key,
    this.arriba,
    this.abajo,
    this.inicial = AlturaHoja.recogida,
    this.control,
    this.altoPin = 0,
    this.topeRecogida = 0.5,
  });

  final Widget mapa;

  /// Una [Hoja], con `recogidos` para decir qué se ve al recogerla.
  final Widget hoja;

  /// Pegado arriba, dentro de la zona segura. Se quita cuando la hoja no le deja sitio.
  final Widget? arriba;

  /// Pegado al borde de la hoja, siempre a la vista: aquí va la atribución, que es obligatoria.
  final Widget? abajo;
  final AlturaHoja inicial;
  final ControlHoja? control;

  /// Lo que sobresale hacia arriba el pin que hay en el centro del mapa. Con poco hueco se baja, para que se vea entero.
  final double altoPin;

  /// Qué parte del alto puede tapar como mucho la hoja recogida.
  final double topeRecogida;

  @override
  State<MapaConHoja> createState() => _MapaConHojaState();
}

/// Las tres alturas de la hoja en dp, sin contar lo que el asa sobresale.
typedef _Alturas = ({double recogida, double media, double completa});

class _MapaConHojaState extends State<MapaConHoja>
    with SingleTickerProviderStateMixin {
  /// Parte del asa que se toca por encima del borde: así mide 48 dp sin gastar hoja.
  static const _sobresale = 20.0;
  static const _asa = Medidas.altoToque - _sobresale;
  static const _duracion = Duration(milliseconds: 220);

  final _hoja = DraggableScrollableController();
  final _claveHoja = GlobalKey();

  /// La de una hoja por partes: es otra clase de pieza y no puede ocupar el sitio de la normal.
  final _clavePartes = GlobalKey();
  ScrollController? _dentro;

  /// Lleva la hoja a [_altura], que se mira en cada cuadro: puede medir otra cosa antes de llegar. No vale el `animateTo` del
  /// controlador: al reconstruirse la hoja olvida qué animación había, y seguían dos a la vez, cada una a su sitio.
  late final AnimationController _anima;

  /// Desde dónde salió la animación.
  double _desde = 0;

  /// Lo que tapa la hoja ahora mismo.
  final _tapa = ValueNotifier<double>(0);

  late AlturaHoja _altura = widget.inicial;
  double? _medidaRecogida;
  double? _medidaTodo;
  double _medidaArriba = 0;
  double _medidaAbajo = 64;

  double _alto = 0;
  _Alturas _alturas = (recogida: 0, media: 0, completa: 0);
  List<double> _paradas = const [];

  /// Lo más alto que ha sido el hueco con este ancho: el teclado lo encoge, y el mapa no debe cambiar de tamaño.
  Size _mapa = Size.zero;
  bool _escondida = false;

  /// Lo que el mapa mide de más para llegar a los bordes cuando su centro no es el de la pantalla.
  double _sobra = 0;

  /// El hueco entre controles con la hoja recogida.
  Size? _huecoRecogida;

  /// Con menos hueco que esto, lo de arriba deja de contar poco a poco: al subir la hoja el mapa no da un salto.
  static const _minimoLibre = 64.0;

  @override
  void initState() {
    super.initState();
    _hoja.addListener(_alMoverse);
    _anima = AnimationController(vsync: this, duration: _duracion)
      ..addListener(_animar);
    widget.control?._de = this;
  }

  @override
  void didUpdateWidget(MapaConHoja anterior) {
    super.didUpdateWidget(anterior);
    if (widget.control == anterior.control) return;
    if (anterior.control?._de == this) anterior.control?._de = null;
    widget.control?._de = this;
  }

  @override
  void dispose() {
    if (widget.control?._de == this) widget.control?._de = null;
    _anima.dispose();
    _hoja.dispose();
    _tapa.dispose();
    super.dispose();
  }

  bool get _conControles => widget.arriba != null || widget.abajo != null;

  /// Al cambiar los límites, la hoja avisa en mitad del dibujado: ahí no se puede repintar nada.
  void _alMoverse() {
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      _despues(_leer);
    } else {
      _leer();
    }
  }

  void _despues(VoidCallback hacer) =>
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) hacer();
      });

  void _leer() {
    if (!mounted || !_hoja.isAttached || _alto == 0) return;
    final dp = _hoja.size * _alto - _sobresale;
    _tapa.value = math.max(0, dp);
    // De paso por otra altura no se queda en ella.
    if (_anima.isAnimating) return;
    bool en(double altura) => (dp - altura).abs() < 1;
    final parada = en(_alturas.recogida)
        ? AlturaHoja.recogida
        : en(_alturas.completa)
        ? AlturaHoja.completa
        : en(_alturas.media)
        ? AlturaHoja.media
        : null;
    if (parada != null && parada != _altura) setState(() => _altura = parada);
  }

  /// Cambió lo que mide algo: la hoja sigue a la misma altura, que ahora son otros dp.
  void _recolocar() {
    if (!_hoja.isAttached) return;
    final sitio = _fraccion(_altura);
    // Si se está moviendo, ya va al sitio nuevo.
    if (!_anima.isAnimating && (_hoja.size - sitio).abs() > 0.0005) {
      _hoja.jumpTo(sitio);
    }
    _leer();
  }

  void _animar() {
    // Se giró el teléfono: al volver sale ya a su altura.
    if (!_hoja.isAttached) return _anima.stop();
    _hoja.jumpTo(
      lerpDouble(
        _desde,
        _fraccion(_altura),
        Curves.easeOutCubic.transform(_anima.value),
      )!,
    );
  }

  void _medido(VoidCallback apuntar) {
    if (!mounted) return;
    setState(apuntar);
    _despues(_recolocar);
  }

  double _dp(AlturaHoja a) => switch (a) {
    AlturaHoja.recogida => _alturas.recogida,
    AlturaHoja.media => _alturas.media,
    AlturaHoja.completa => _alturas.completa,
  };

  double _fraccion(AlturaHoja a) => _aFraccion(_dp(a));

  double _aFraccion(double dp) =>
      _alto == 0 ? 0 : ((dp + _sobresale) / _alto).clamp(0.0, 1.0);

  /// Las alturas distintas de verdad: con poco contenido puede haber solo una.
  List<AlturaHoja> get _distintas => [
    AlturaHoja.recogida,
    if (_alturas.media > _alturas.recogida + 24 &&
        _alturas.media < _alturas.completa - 24)
      AlturaHoja.media,
    if (_alturas.completa > _alturas.recogida + 1) AlturaHoja.completa,
  ];

  void _ir(AlturaHoja pedida) => unawaited(_irA(pedida));

  Future<void> _irA(AlturaHoja pedida) async {
    if (!mounted) return;
    if (!_hoja.isAttached) {
      if (_escondida) setState(() => _escondida = false);
      return;
    }
    // Sin media (poco contenido), la siguiente.
    final altura = _distintas.contains(pedida) ? pedida : _distintas.last;
    final dentro = _dentro;
    if (altura == AlturaHoja.recogida &&
        dentro != null &&
        dentro.hasClients &&
        dentro.offset != 0) {
      // Recogida enseña siempre el principio.
      dentro.jumpTo(0);
    }
    _anima.stop();
    if (altura != _altura) setState(() => _altura = altura);
    final sitio = _fraccion(altura);
    if ((_hoja.size - sitio).abs() < 0.0005) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _hoja.jumpTo(sitio);
    } else {
      _desde = _hoja.size;
      await _anima.forward(from: 0);
    }
  }

  bool get _porPartes => switch (widget.hoja) {
    final Hoja h => h._porPartes,
    _ => false,
  };

  /// Baja por las filas hasta que se construya lo que lleva [clave].
  Future<void> _buscar(GlobalKey clave) async {
    final hoja = _clavePartes.currentContext;
    if (hoja == null) return;
    final sitio = Scrollable.maybeOf(hoja)?.position;
    if (sitio == null) return;
    while (mounted &&
        hoja.mounted &&
        clave.currentContext == null &&
        sitio.pixels < sitio.maxScrollExtent) {
      sitio.jumpTo(
        math.min(
          sitio.pixels + sitio.viewportDimension,
          sitio.maxScrollExtent,
        ),
      );
      await WidgetsBinding.instance.endOfFrame;
    }
  }

  Future<void> _ensenar(GlobalKey clave) async {
    if (_porPartes && clave.currentContext == null) {
      await _irA(AlturaHoja.media);
      await _buscar(clave);
    }
    final alto = clave.currentContext?.size?.height;
    if (alto == null) return;
    bool cabe(double altura) => alto + Medidas.m <= altura - _asa;
    await _irA(cabe(_alturas.media) ? AlturaHoja.media : AlturaHoja.completa);
    // La lista mide lo nuevo al dibujarse.
    await WidgetsBinding.instance.endOfFrame;
    final sitio = clave.currentContext;
    if (!mounted || sitio == null || !sitio.mounted) return;
    final vista = Scrollable.maybeOf(sitio)?.position.viewportDimension;
    final entero = vista == null || alto <= vista;
    await Scrollable.ensureVisible(
      sitio,
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : _duracion,
      curve: Curves.easeOutCubic,
      // Si no cabe, se ve el principio.
      alignmentPolicy: entero
          ? ScrollPositionAlignmentPolicy.keepVisibleAtEnd
          : ScrollPositionAlignmentPolicy.explicit,
    );
  }

  /// Entre qué alturas queda libre el mapa si lo de abajo empieza en [fondo].
  ({double arriba, double abajo}) _libre(double fondo) {
    final abajo = math.max<double>(
      0,
      fondo - (widget.abajo == null ? 0 : _medidaAbajo),
    );
    final arriba = widget.arriba == null ? 0.0 : _medidaArriba;
    return (
      arriba: math.min(arriba, math.max(0, abajo - _minimoLibre)),
      abajo: abajo,
    );
  }

  /// A qué altura va el centro del mapa.
  double _centro(double fondo) {
    final h = _libre(fondo);
    return math.min(
      math.max((h.arriba + h.abajo) / 2, h.arriba + widget.altoPin),
      h.abajo,
    );
  }

  void _recoger() => _ir(AlturaHoja.recogida);

  void _tocarAsa() {
    final todas = _distintas;
    _ir(todas[(todas.indexOf(_altura) + 1) % todas.length]);
  }

  void _arrastrarAsa(DragUpdateDetails d) {
    if (!_hoja.isAttached) return;
    _anima.stop();
    _hoja.jumpTo(
      (_hoja.size - d.delta.dy / _alto).clamp(
        _fraccion(AlturaHoja.recogida),
        _fraccion(AlturaHoja.completa),
      ),
    );
  }

  void _soltarAsa(DragEndDetails d) {
    if (!_hoja.isAttached) return;
    final dp = _hoja.size * _alto - _sobresale;
    final v = d.primaryVelocity ?? 0;
    final todas = _distintas;
    // Con impulso, a la siguiente en esa dirección; si no, a la más próxima.
    final destino = v < -300
        ? todas.firstWhere((a) => _dp(a) > dp, orElse: () => todas.last)
        : v > 300
        ? todas.lastWhere((a) => _dp(a) < dp, orElse: () => todas.first)
        : todas.reduce(
            (a, b) => (_dp(a) - dp).abs() <= (_dp(b) - dp).abs() ? a : b,
          );
    _ir(destino);
  }

  void _calcular(BoxConstraints caja, EdgeInsets margen) {
    final alto = caja.maxHeight;
    final todo = _medidaTodo;
    final tope = math.max<double>(
      0,
      alto -
          _sobresale -
          (_conControles ? margen.top + _medidaAbajo : alto * 0.08),
    );
    final lleno = todo == null ? tope : todo + _asa + margen.bottom;
    // Sin saber qué es lo imprescindible, se enseña algo más.
    final justa = _medidaRecogida == null
        ? math.min(lleno, alto * 0.4)
        : _medidaRecogida! + _asa + margen.bottom;
    final recogida = math.min(math.min(justa, alto * widget.topeRecogida), tope);
    final completa = lleno.clamp(recogida, tope);
    _alturas = (
      recogida: recogida,
      media: (alto * 0.55).clamp(recogida, completa),
      completa: completa,
    );
    if (alto != _alto) {
      _alto = alto;
      _despues(_recolocar);
    }
    final paradas = _distintas.contains(AlturaHoja.media)
        ? [_fraccion(AlturaHoja.media)]
        : const <double>[];
    // Con una lista nueva la hoja se recoloca, aunque diga lo mismo.
    if (!listEquals(paradas, _paradas)) _paradas = paradas;
  }

  @override
  Widget build(BuildContext context) {
    final margen = MediaQuery.paddingOf(context);
    final aLaVista = Visibility.of(context);
    return LayoutBuilder(
      builder: (context, caja) {
        // La ventana y no el hueco: con el teclado abierto queda más ancho que alto, y no se ha girado nada.
        final ventana = View.of(context).physicalSize;
        final alLado = ventana.width > ventana.height;
        if (!alLado) _calcular(caja, margen);
        final abierta = !alLado && _altura != AlturaHoja.recogida;
        return PopScope(
          canPop: !abierta || !aLaVista,
          onPopInvokedWithResult: (salio, _) {
            if (!salio && abierta && aLaVista) _recoger();
          },
          child: Stack(
            children: alLado
                ? _alLado(context, caja.biggest, margen)
                : _encima(context, caja.biggest),
          ),
        );
      },
    );
  }

  /// El mapa es siempre el primero y con la misma clave: al girar no se vuelve a crear.
  Widget _colocarMapa(
    Rect Function(double tapa) donde, {
    required bool toca,
  }) => ValueListenableBuilder(
    key: const ValueKey('mapa'),
    valueListenable: _tapa,
    builder: (_, tapa, mapa) =>
        Positioned.fromRect(rect: donde(tapa), child: mapa!),
    child: Listener(
      // Al levantar el dedo, para que el mapa no se deslice mientras se toca.
      onPointerUp: toca ? (_) => _recoger() : null,
      child: widget.mapa,
    ),
  );

  /// Detrás de la hora y los iconos del teléfono: los rótulos del mapa no se mezclan con ellos. La altura es la del teléfono,
  /// aunque la pantalla cuente más como zona segura.
  Widget _barraTelefono(BuildContext context) => Positioned(
    top: 0,
    left: 0,
    right: 0,
    height: MediaQuery.viewPaddingOf(context).top,
    child: IgnorePointer(
      child: ColoredBox(
        key: const Key('barra-telefono'),
        color: Paleta.de(context).fondo,
      ),
    ),
  );

  List<Widget> _encima(BuildContext context, Size hueco) {
    if (_mapa.width != hueco.width || hueco.height > _mapa.height) {
      _mapa = hueco;
    }
    final mapa = _mapa;
    final arriba = widget.arriba;
    final abajo = widget.abajo;
    // Donde acaba lo que se toca del asa.
    double fondo(double tapa) => hueco.height - tapa - _sobresale;
    final recogido = _libre(fondo(_alturas.recogida));
    _huecoRecogida = Size(hueco.width, recogido.abajo - recogido.arriba);
    if (hueco.height == mapa.height) {
      // Recogida es cuando el centro está más bajo; si llega ahí a los bordes, llega siempre.
      final c = _centro(fondo(_alturas.recogida));
      _sobra = [
        0.0,
        2 * c - mapa.height,
        mapa.height - 2 * (_alturas.recogida + c),
      ].reduce(math.max);
    }
    return [
      _colocarMapa((tapa) {
        if (!_conControles) {
          return Offset.zero &
              Size(hueco.width, hueco.height - _alturas.recogida);
        }
        // Más arriba de media ya no queda mapa que centrar.
        final centro = _centro(fondo(math.min(tapa, _alturas.media)));
        return Rect.fromCenter(
          center: Offset(hueco.width / 2, centro),
          width: mapa.width,
          height: mapa.height + _sobra,
        );
      }, toca: true),
      _barraTelefono(context),
      if (arriba != null)
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: ValueListenableBuilder(
            valueListenable: _tapa,
            builder: (_, tapa, hijo) => Visibility(
              visible:
                  hueco.height - tapa >=
                  _medidaArriba + _medidaAbajo + _sobresale,
              maintainState: true,
              maintainAnimation: true,
              maintainSize: true,
              child: hijo!,
            ),
            child: _Medir(
              alMedir: (alto) => _medido(() => _medidaArriba = alto),
              child: SafeArea(bottom: false, child: arriba),
            ),
          ),
        ),
      if (abajo != null)
        ValueListenableBuilder(
          valueListenable: _tapa,
          builder: (_, tapa, hijo) => Positioned(
            left: 0,
            right: 0,
            // Por encima de la parte del asa que se toca.
            bottom: tapa + _sobresale,
            child: BajoElCentro(
              dp: fondo(tapa) - _centro(fondo(math.min(tapa, _alturas.media))),
              // [_altura] solo cambia al llegar a una altura: al arrastrar no parpadea.
              recogida: _altura == AlturaHoja.recogida,
              child: hijo!,
            ),
          ),
          child: _Medir(
            alMedir: (alto) => _medido(() => _medidaAbajo = alto),
            child: SafeArea(top: false, bottom: false, child: abajo),
          ),
        ),
      Positioned.fill(
        child: DraggableScrollableSheet(
          controller: _hoja,
          initialChildSize: _fraccion(_altura).clamp(
            _fraccion(AlturaHoja.recogida),
            _fraccion(AlturaHoja.completa),
          ),
          minChildSize: _fraccion(AlturaHoja.recogida),
          maxChildSize: _fraccion(AlturaHoja.completa),
          snap: true,
          snapSizes: _paradas,
          builder: (context, dentro) {
            _dentro = dentro;
            return _hojaDibujada(context, dentro);
          },
        ),
      ),
    ];
  }

  Widget _hojaDibujada(BuildContext context, ScrollController dentro) {
    final p = Paleta.de(context);
    final fija = _distintas.length == 1;
    return Stack(
      children: [
        Positioned.fill(
          top: _sobresale,
          child: Container(
            decoration: BoxDecoration(
              color: p.superficie,
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(Medidas.radioHoja),
              ),
              boxShadow: p.sombraHoja,
            ),
            // El asa no se desplaza con lo demás.
            padding: const EdgeInsets.only(top: _asa),
            child: NotificationListener<ScrollStartNotification>(
              onNotification: (n) {
                // La coge el dedo.
                if (n.depth == 0 && n.dragDetails != null) _anima.stop();
                return false;
              },
              child: _desplazable(
                dentro: dentro,
                margen: EdgeInsets.only(
                  bottom: MediaQuery.paddingOf(context).bottom,
                ),
              ),
            ),
          ),
        ),
        if (!fija)
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: Medidas.altoToque,
            child: Semantics(
              key: const Key('asa-hoja'),
              container: true,
              button: true,
              label: 'Panel',
              value: _altura.estado,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _tocarAsa,
                onVerticalDragUpdate: _arrastrarAsa,
                onVerticalDragEnd: _soltarAsa,
                child: const Padding(
                  padding: EdgeInsets.only(top: _sobresale),
                  child: Center(child: _Asa()),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _contenido() => _AmbitoHoja(
    alMedirRecogida: (alto) => _medido(() => _medidaRecogida = alto),
    alMedirTodo: (alto) => _medido(() => _medidaTodo = alto),
    child: KeyedSubtree(
      key: _porPartes ? _clavePartes : _claveHoja,
      child: widget.hoja,
    ),
  );

  Widget _desplazable({required EdgeInsets margen, ScrollController? dentro}) =>
      _porPartes
      ? CustomScrollView(
          controller: dentro,
          // Sin subir del todo construye una pantalla más: así sabe cuánto mide y hasta dónde puede subir.
          scrollCacheExtent: dentro == null || _altura == AlturaHoja.completa
              ? null
              : ScrollCacheExtent.pixels(_alto),
          slivers: [SliverPadding(padding: margen, sliver: _contenido())],
        )
      : SingleChildScrollView(
          controller: dentro,
          padding: margen,
          child: _contenido(),
        );

  List<Widget> _alLado(BuildContext context, Size hueco, EdgeInsets margen) {
    final p = Paleta.de(context);
    final panel = math.min(Medidas.anchoMaximo, hueco.width * 0.55);
    final tapado = _escondida ? 0.0 : panel;
    final libre = hueco.width - tapado;
    final arriba = widget.arriba;
    final abajo = widget.abajo;
    final alto = _libre(hueco.height);
    final centro = _centro(hueco.height);
    _huecoRecogida = Size(libre, alto.abajo - alto.arriba);
    // El botón de esconder va entre lo de arriba y lo de abajo; si no cabe, al lado de lo de arriba, que se estrecha.
    const boton = Medidas.altoToque;
    final bajoArriba = arriba == null ? 0.0 : _medidaArriba;
    final cabe = alto.abajo - bajoArriba >= boton;
    return [
      _colocarMapa(
        (_) => _conControles
            // Igual que en vertical: del mismo tamaño siempre, con su centro en el hueco libre.
            ? Rect.fromCenter(
                center: Offset(libre / 2, centro),
                width: hueco.width,
                height: hueco.height + (2 * centro - hueco.height).abs(),
              )
            : Offset.zero & Size(libre, hueco.height),
        toca: false,
      ),
      _barraTelefono(context),
      if (arriba != null)
        Positioned(
          top: 0,
          left: 0,
          width: cabe ? libre : math.max(0, libre - boton - Medidas.s),
          child: _Medir(
            alMedir: (alto) => _medido(() => _medidaArriba = alto),
            child: SafeArea(bottom: false, right: _escondida, child: arriba),
          ),
        ),
      if (abajo != null)
        Positioned(
          bottom: 0,
          left: 0,
          width: libre,
          child: _Medir(
            alMedir: (alto) => _medido(() => _medidaAbajo = alto),
            child: SafeArea(
              top: false,
              right: _escondida,
              minimum: const EdgeInsets.only(bottom: Medidas.m),
              child: abajo,
            ),
          ),
        ),
      Positioned(
        top: 0,
        bottom: 0,
        right: 0,
        width: panel,
        // Escondida sigue viva: al volver está como se dejó.
        child: Visibility(
          visible: !_escondida,
          maintainState: true,
          child: ColoredBox(
            color: p.superficie,
            child: SafeArea(
              left: false,
              child: _desplazable(
                margen: const EdgeInsets.only(top: Medidas.m),
              ),
            ),
          ),
        ),
      ),
      Positioned(
        right: tapado + Medidas.s + (_escondida ? margen.right : 0),
        top: cabe
            ? (bajoArriba + alto.abajo - boton) / 2
            : math.max(0, math.min(bajoArriba, alto.abajo) - boton),
        child: BotonRedondo(
          key: const Key('esconder-hoja'),
          icono: _escondida ? Icons.chevron_left : Icons.chevron_right,
          descripcion: _escondida ? 'Mostrar el panel' : 'Esconder el panel',
          tono: TonoRedondo.vidrio,
          alPulsar: () => setState(() => _escondida = !_escondida),
        ),
      ),
    ];
  }
}

class _Asa extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) => Container(
    width: 36,
    height: 4,
    decoration: BoxDecoration(
      color: Paleta.de(context).borde,
      borderRadius: BorderRadius.circular(2),
    ),
  );
}

/// Cuánto hay, en dp, del centro del mapa al borde de abajo de [MapaConHoja.abajo]: lo que va ahí sabe así qué tapa.
class BajoElCentro extends InheritedWidget {
  const new({
    required this.dp,
    required this.recogida,
    required super.child,
    super.key,
  });

  final double dp;

  /// La hoja está recogida: ver [SoloRecogida].
  final bool recogida;

  /// null fuera de un [MapaConHoja] y en horizontal.
  static double? de(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<BajoElCentro>()?.dp;

  @override
  bool updateShouldNotify(BajoElCentro anterior) =>
      dp != anterior.dp || recogida != anterior.recogida;
}

/// Lo de [MapaConHoja.abajo] que solo se ve con la hoja recogida. Guarda su sitio: ni el mapa ni la atribución se mueven.
/// En horizontal la hoja va al lado y se ve siempre.
class SoloRecogida extends StatelessWidget {
  const new({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) => Visibility(
    visible:
        context
            .dependOnInheritedWidgetOfExactType<BajoElCentro>()
            ?.recogida ??
        true,
    maintainState: true,
    maintainAnimation: true,
    maintainSize: true,
    child: child,
  );
}

/// Le dice a la [Hoja] que está sobre un mapa y a quién contarle lo que mide.
class _AmbitoHoja extends InheritedWidget {
  const new({
    required this.alMedirRecogida,
    required this.alMedirTodo,
    required super.child,
  });

  final ValueChanged<double> alMedirRecogida;
  final ValueChanged<double> alMedirTodo;

  static _AmbitoHoja? de(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_AmbitoHoja>();

  @override
  bool updateShouldNotify(_AmbitoHoja anterior) => false;
}

/// Avisa, después de dibujar, cada vez que cambia el alto de [child].
class _Medir extends SingleChildRenderObjectWidget {
  const new({required this.alMedir, required super.child});

  final ValueChanged<double> alMedir;

  @override
  _RenderMedir createRenderObject(BuildContext context) =>
      _RenderMedir(alMedir);

  @override
  void updateRenderObject(BuildContext context, _RenderMedir renderObject) =>
      renderObject.alMedir = alMedir;
}

class _RenderMedir extends RenderProxyBox {
  new(this.alMedir);

  ValueChanged<double> alMedir;
  double? _contado;

  @override
  void performLayout() {
    super.performLayout();
    if (size.height == _contado) return;
    final alto = _contado = size.height;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (attached) alMedir(alto);
    });
  }
}

/// Como [_Medir], para un sliver. Lo que aún no se construye va a ojo, así que por encima de [tope] no se cuenta.
class _MedirSliver extends SingleChildRenderObjectWidget {
  const new({
    required this.alMedir,
    required this.tope,
    required super.child,
  });

  final ValueChanged<double> alMedir;
  final double tope;

  @override
  _RenderMedirSliver createRenderObject(BuildContext context) =>
      _RenderMedirSliver(alMedir, tope);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderMedirSliver renderObject,
  ) => renderObject
    ..alMedir = alMedir
    ..tope = tope;
}

class _RenderMedirSliver extends RenderProxySliver {
  new(this.alMedir, this._tope);

  ValueChanged<double> alMedir;
  double _tope;
  double? _contado;

  set tope(double tope) {
    if (tope == _tope) return;
    _tope = tope;
    markNeedsLayout();
  }

  @override
  void performLayout() {
    super.performLayout();
    // Se va a volver a colocar: todavía no vale.
    if (geometry!.scrollOffsetCorrection != null) return;
    final alto = math.min(geometry!.scrollExtent, _tope);
    if (alto == _contado) return;
    _contado = alto;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (attached) alMedir(alto);
    });
  }
}
