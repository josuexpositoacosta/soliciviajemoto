import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/core/mapa/archivo_mapa.dart';
import 'package:soliciviajemoto/core/mapa/motor_mapa.dart';
import 'package:soliciviajemoto/core/mapa/trazo.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';

/// Algo dibujado sobre un punto del mapa. Es un widget normal: vale cualquiera de los de `core/ui`.
@immutable
class MarcadorMapa {
  const new({
    required this.punto,
    required this.hijo,
    this.tamano = const Size.square(40),
    this.alineacion = Alignment.center,
  });

  final LatLng punto;
  final Widget hijo;
  final Size tamano;

  /// Qué parte del marcador toca el punto; para un pin, [Alignment.bottomCenter].
  final Alignment alineacion;
}

/// Mueve el mapa desde fuera y dice dónde está, avisando de cada movimiento. Se puede usar antes de que el mapa esté listo.
class ControlMapa extends ChangeNotifier {
  LatLng? _centro;
  double? _zoom;
  void Function(LatLng, double)? _mover;

  LatLng? get centro => _centro;
  double? get zoom => _zoom;

  void mover(LatLng punto, {double? zoom}) {
    _centro = punto;
    _zoom = zoom ?? _zoom ?? MapaCuba.zoomInicial;
    _mover?.call(punto, _zoom!);
    notifyListeners();
  }

  void _movido(LatLng centro, double zoom) {
    _centro = centro;
    _zoom = zoom;
    notifyListeners();
  }
}

/// El mapa de Cuba que va dentro del APK: no usa internet nunca. Claro u oscuro según el tema, y con los nombres al
/// tamaño de letra del teléfono.
///
/// [centro] y [zoom] solo son el punto de partida; después se mueve con [control].
class MapaCuba extends ConsumerStatefulWidget {
  const new({
    required this.centro,
    super.key,
    this.zoom = zoomInicial,
    this.control,
    this.marcadores = const [],
    this.marcadoresTocables = false,
    this.enCentro,
    this.alTocar,
    this.alMover,
    this.alParar,
    this.atribucion = true,
    this.trazo,
  });

  static const zoomInicial = 16.0;
  static const zoomMinimo = 5.0;
  static const zoomMaximo = 19.0;

  /// Para empezar viendo toda la isla, cuando no se sabe dónde está el usuario.
  static const LatLng cuba = LatLng(21.7, -79.5);
  static const zoomCuba = 5.5;

  /// El rectángulo que encierra a Cuba y sus cayos.
  // shortcut: entra también mar y un cayo de Bahamas, afinarlo si alguien señala allí de verdad.
  static bool enCuba(LatLng p) =>
      p.latitude > 19.7 &&
      p.latitude < 23.4 &&
      p.longitude > -85.1 &&
      p.longitude < -74;

  final LatLng centro;
  final double zoom;
  final ControlMapa? control;
  final List<MarcadorMapa> marcadores;

  /// Si los marcadores responden al toque; si no, tocarlos o arrastrar desde ellos es tocar el mapa.
  final bool marcadoresTocables;

  /// Fijo en el centro mientras el mapa se mueve debajo (el pin para elegir un punto). No sale si no hay mapa.
  final Widget? enCentro;
  final AlTocarMapa? alTocar;

  /// Mientras se mueve. `conGesto` es false si lo movió la app.
  final void Function(LatLng centro, {required bool conGesto})? alMover;

  /// Al quedarse quieto después de moverse.
  final void Function(LatLng centro)? alParar;

  /// false solo si la pantalla coloca ella misma [AtribucionOsm] donde se vea: es obligatoria.
  final bool atribucion;

  /// Un camino pintado bajo los marcadores (`Camino.trazo`). Al avanzar solo cambia la línea, no el mapa.
  final ValueListenable<TrazoMapa?>? trazo;

  /// El zoom del mapa en el que está [context] (un marcador), o null si no está en ninguno.
  static double? zoomDe(BuildContext context) =>
      context.findAncestorStateOfType<_MapaCubaState>()?._control._zoom;

  /// Si el mapa trae datos de ese sitio (la zona de `tool/mapa/generar.sh`).
  static bool cubre(LatLng p) =>
      p.latitude > 19.7 &&
      p.latitude < 23.35 &&
      p.longitude > -85 &&
      p.longitude < -74;

  @override
  ConsumerState<MapaCuba> createState() => _MapaCubaState();
}

class _MapaCubaState extends ConsumerState<MapaCuba> {
  late ControlMapa _control = widget.control ?? ControlMapa();

  /// Con qué se creó el motor. No cambia: MapLibre volvería a mandar todas sus opciones al código nativo en cada
  /// reconstrucción.
  late final ({LatLng centro, double zoom}) _arranque = (
    centro: _control._centro!,
    zoom: _control._zoom!,
  );
  String? _mapa;
  bool _buscando = true;
  bool _fuera = false;

  /// Los estilos claro y oscuro: con los dos leídos, el cambio de tema es inmediato.
  Map<Brightness, String>? _plantillas;

  @override
  void initState() {
    super.initState();
    _control
      .._centro ??= widget.centro
      .._zoom ??= widget.zoom;
    _fuera = !MapaCuba.cubre(_control._centro!);
    unawaited(_buscar());
  }

  @override
  void didUpdateWidget(MapaCuba anterior) {
    super.didUpdateWidget(anterior);
    final control = widget.control;
    if (control == null || control == _control) return;
    control
      .._centro ??= _control._centro
      .._zoom ??= _control._zoom
      .._mover = _control._mover;
    _control._mover = null;
    _control = control;
  }

  @override
  void dispose() {
    _control._mover = null;
    super.dispose();
  }

  Future<void> _buscar() async {
    final archivo = ref.read(archivoMapaProvider);
    final mapa = await archivo.buscar();
    final plantillas = mapa == null
        ? null
        : {
            Brightness.light: await rootBundle.loadString(
              'assets/mapa/claro.json',
            ),
            Brightness.dark: await rootBundle.loadString(
              'assets/mapa/oscuro.json',
            ),
          };
    if (!mounted) return;
    setState(() {
      _mapa = mapa;
      _plantillas = plantillas;
      _buscando = false;
    });
    if (mapa != null) unawaited(archivo.guardar());
  }

  /// El motor tarda en estar listo: si mientras tanto se pidió otro sitio, se va ahora.
  void _alCrear(void Function(LatLng, double) mover) {
    _control._mover = mover;
    final (centro, zoom) = (_control._centro!, _control._zoom!);
    if (centro != _arranque.centro || zoom != _arranque.zoom) {
      mover(centro, zoom);
    }
  }

  /// El último estilo hecho y con qué. Son 24 KB de texto: ni rehacerlo ni compararlo en cada reconstrucción.
  ({String plantilla, String mapa, double letra, String estilo})? _hecho;

  String _estilo(String plantilla, String mapa, double letra) {
    final h = _hecho;
    if (h != null &&
        identical(h.plantilla, plantilla) &&
        h.mapa == mapa &&
        h.letra == letra) {
      return h.estilo;
    }
    final estilo = prepararEstilo(plantilla, mapa: mapa, letra: letra);
    _hecho = (plantilla: plantilla, mapa: mapa, letra: letra, estilo: estilo);
    return estilo;
  }

  void _alMover(LatLng centro, double zoom, {required bool conGesto}) {
    _control._movido(centro, zoom);
    final fuera = !MapaCuba.cubre(centro);
    if (fuera != _fuera) setState(() => _fuera = fuera);
    widget.alMover?.call(centro, conGesto: conGesto);
  }

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    if (_buscando) return ColoredBox(color: p.manzana);
    final mapa = _mapa;
    final plantilla = _plantillas?[Theme.of(context).brightness];
    if (mapa == null || plantilla == null) return const _SinMapa();
    return ColoredBox(
      color: p.manzana,
      child: Stack(
        fit: StackFit.expand,
        children: [
          ref.watch(motorMapaProvider)(
            DatosMotor(
              estilo: _estilo(
                plantilla,
                mapa,
                MediaQuery.textScalerOf(context).scale(100) / 100,
              ),
              fondo: p.manzana,
              centro: _arranque.centro,
              zoom: _arranque.zoom,
              marcadores: widget.marcadores,
              marcadoresTocables: widget.marcadoresTocables,
              alCrear: _alCrear,
              alTocar: (punto, {sitio}) =>
                  widget.alTocar?.call(punto, sitio: sitio),
              alMover: _alMover,
              alParar: () => widget.alParar?.call(_control._centro!),
              trazo: widget.trazo,
            ),
          ),
          if (_fuera)
            const Align(
              alignment: Alignment(0, 0.4),
              child: IgnorePointer(child: _FueraDeCuba()),
            ),
          if (widget.enCentro case final centro?)
            Center(child: IgnorePointer(child: centro)),
          if (widget.atribucion)
            const Positioned(
              left: Medidas.s,
              bottom: Medidas.s,
              child: AtribucionOsm(),
            ),
        ],
      ),
    );
  }
}

class _FueraDeCuba extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    return Container(
      key: const Key('fuera-de-cuba'),
      margin: const EdgeInsets.symmetric(horizontal: Medidas.l),
      padding: const EdgeInsets.symmetric(
        horizontal: Medidas.sm,
        vertical: Medidas.s,
      ),
      decoration: BoxDecoration(
        color: p.superficie,
        borderRadius: BorderRadius.circular(Medidas.radioS),
      ),
      child: Text(
        'El mapa solo cubre Cuba',
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: Letra.pequeno, color: p.texto),
      ),
    );
  }
}

/// Pone en la plantilla dónde está el mapa y el tamaño de letra. Crece la mitad que la del teléfono: con toda, un nombre quita
/// el sitio a otros dos y se ven menos cosas.
@visibleForTesting
String prepararEstilo(
  String plantilla, {
  required String mapa,
  required double letra,
}) {
  final escala = letra <= 1
      ? letra.clamp(0.85, 1.0)
      : 1 + (letra.clamp(1.0, 2.0) - 1) / 2;
  return plantilla
      .replaceAllMapped(
        RegExp(r'\["\*","LETRA",([\d.]+)\]'),
        (m) => (double.parse(m[1]!) * escala).toStringAsFixed(2),
      )
      .replaceFirst('CUBA_PMTILES', mapa);
}

/// Atribución obligatoria de los datos del mapa. Al tocarla se abren las licencias.
class AtribucionOsm extends StatelessWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    return Semantics(
      button: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => showLicensePage(context: context),
        child: Container(
          padding: const EdgeInsets.symmetric(
            horizontal: Medidas.s,
            vertical: Medidas.xs,
          ),
          decoration: BoxDecoration(
            color: p.vidrio,
            borderRadius: BorderRadius.circular(Medidas.radioS),
          ),
          // Siempre en una línea: con letra muy grande se ajusta al ancho en vez de tapar el mapa.
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              '© OpenStreetMap',
              maxLines: 1,
              style: TextStyle(fontSize: Letra.mini, color: p.tenue),
            ),
          ),
        ),
      ),
    );
  }
}

/// Este APK se compiló sin mapa y el teléfono tampoco tiene una copia.
class _SinMapa extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    return ColoredBox(
      color: p.mapa,
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(Medidas.l),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.map_outlined, size: 40, color: p.tenue),
              const SizedBox(height: Medidas.sm),
              Text(
                'Esta versión no trae el mapa',
                key: const Key('sin-mapa'),
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: Medidas.xs),
              Text(
                'Lo demás funciona igual. Para ver el mapa, instala la versión completa de la app.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: Letra.cuerpo, color: p.tenue),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
