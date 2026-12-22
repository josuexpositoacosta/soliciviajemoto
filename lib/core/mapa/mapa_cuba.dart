import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/core/mapa/archivo_mapa.dart';
import 'package:soliciviajemoto/core/mapa/motor_mapa.dart';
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

/// Mueve el mapa desde fuera y dice dónde está. Se puede usar antes de que el mapa esté listo.
class ControlMapa {
  LatLng? _centro;
  double? _zoom;
  void Function(LatLng, double)? _mover;

  LatLng? get centro => _centro;
  double? get zoom => _zoom;

  void mover(LatLng punto, {double? zoom}) {
    _centro = punto;
    _zoom = zoom ?? _zoom ?? MapaCuba.zoomInicial;
    _mover?.call(punto, _zoom!);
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
    this.alTocar,
    this.alMover,
    this.alParar,
    this.margenAtribucion = const EdgeInsets.all(Medidas.s),
  });

  static const zoomInicial = 16.0;
  static const zoomMinimo = 5.0;
  static const zoomMaximo = 19.0;

  final LatLng centro;
  final double zoom;
  final ControlMapa? control;
  final List<MarcadorMapa> marcadores;
  final void Function(LatLng punto)? alTocar;

  /// Mientras se mueve. `conGesto` es false si lo movió la app.
  final void Function(LatLng centro, {required bool conGesto})? alMover;

  /// Al quedarse quieto después de moverse.
  final void Function(LatLng centro)? alParar;

  /// Separación de «© OpenStreetMap» a los bordes, por si algo tapa la esquina.
  final EdgeInsets margenAtribucion;

  @override
  ConsumerState<MapaCuba> createState() => _MapaCubaState();
}

class _MapaCubaState extends ConsumerState<MapaCuba> {
  late ControlMapa _control = widget.control ?? ControlMapa();
  String? _mapa;
  bool _buscando = true;
  final Map<Brightness, String> _plantillas = {};

  /// La que se ve. Al cambiar de tema sigue la anterior hasta leer la nueva: así el mapa no se cierra y se abre.
  String? _plantilla;

  @override
  void initState() {
    super.initState();
    _control
      .._centro ??= widget.centro
      .._zoom ??= widget.zoom;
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
  void didChangeDependencies() {
    super.didChangeDependencies();
    unawaited(_leerPlantilla(Theme.of(context).brightness));
  }

  @override
  void dispose() {
    _control._mover = null;
    super.dispose();
  }

  Future<void> _buscar() async {
    final archivo = ref.read(archivoMapaProvider);
    final mapa = await archivo.buscar();
    if (!mounted) return;
    setState(() {
      _mapa = mapa;
      _buscando = false;
    });
    if (mapa != null) unawaited(archivo.guardar());
  }

  Future<void> _leerPlantilla(Brightness brillo) async {
    if (_plantillas.containsKey(brillo)) return;
    final nombre = brillo == Brightness.dark ? 'oscuro' : 'claro';
    final texto = await rootBundle.loadString('assets/mapa/$nombre.json');
    if (mounted) setState(() => _plantillas[brillo] = texto);
  }

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    final mapa = _mapa;
    final plantilla = _plantilla =
        _plantillas[Theme.of(context).brightness] ?? _plantilla;
    if (!_buscando && mapa == null) return const _SinMapa();
    if (mapa == null || plantilla == null) return ColoredBox(color: p.mapa);
    return ColoredBox(
      color: p.mapa,
      child: Stack(
        fit: StackFit.expand,
        children: [
          ref.watch(motorMapaProvider)(
            DatosMotor(
              estilo: prepararEstilo(
                plantilla,
                mapa: mapa,
                letra: MediaQuery.textScalerOf(context).scale(100) / 100,
              ),
              fondo: p.mapa,
              centro: _control._centro!,
              zoom: _control._zoom!,
              marcadores: widget.marcadores,
              alCrear: (mover) => _control._mover = mover,
              alTocar: (punto) => widget.alTocar?.call(punto),
              alMover: (centro, zoom, {required conGesto}) {
                _control
                  .._centro = centro
                  .._zoom = zoom;
                widget.alMover?.call(centro, conGesto: conGesto);
              },
              alParar: () => widget.alParar?.call(_control._centro!),
            ),
          ),
          Positioned(
            left: widget.margenAtribucion.left,
            bottom: widget.margenAtribucion.bottom,
            child: const AtribucionOsm(),
          ),
        ],
      ),
    );
  }
}

/// Pone en la plantilla dónde está el mapa y el tamaño de letra del teléfono (hasta el doble: más taparía las calles).
@visibleForTesting
String prepararEstilo(
  String plantilla, {
  required String mapa,
  required double letra,
}) {
  final escala = letra.clamp(0.85, 2.0);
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
          child: Text(
            '© OpenStreetMap',
            style: TextStyle(fontSize: Letra.mini, color: p.tenue),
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
