import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/core/ayuda/boton_ayuda.dart';
import 'package:soliciviajemoto/core/ayuda/pasos.dart';
import 'package:soliciviajemoto/core/mapa/archivo_mapa.dart';
import 'package:soliciviajemoto/core/mapa/mapa_cuba.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/viaje.dart';
import 'package:soliciviajemoto/features/lugares/lugar.dart';
import 'package:soliciviajemoto/features/lugares/mis_lugares.dart';
import 'package:soliciviajemoto/features/ubicacion/boton_ubicarse.dart';
import 'package:soliciviajemoto/features/ubicacion/busqueda_gps.dart';
import 'package:soliciviajemoto/features/ubicacion/sitio_sabido.dart';
import 'package:soliciviajemoto/features/ubicacion/ubicacion.dart';

/// Un punto elegido en el mapa; [lugar] es null si no se pudo saber la dirección.
class PuntoElegido {
  const new(this.punto, this.lugar);

  final LatLng punto;
  final Lugar? lugar;
}

/// Elegir un punto moviendo el mapa. El mapa no gasta datos y lo que hay cerca sale del índice del teléfono; la dirección se
/// busca una vez, al confirmar.
class ElegirPuntoPantalla extends ConsumerStatefulWidget {
  const new({
    required this.titulo,
    required this.boton,
    super.key,
    this.inicial,
    this.recogida,
  });

  final String titulo;
  final String boton;

  /// Dónde empieza el mapa; sin él, en su punto confirmado o en su ciudad.
  final LatLng? inicial;

  /// Si se elige a dónde va: no vale el mismo sitio del que sale.
  final LatLng? recogida;

  /// Abre el mapa y devuelve el punto, o null si se vuelve atrás.
  static Future<PuntoElegido?> abrir(
    BuildContext context, {
    required String titulo,
    required String boton,
    LatLng? inicial,
    LatLng? recogida,
  }) => Navigator.of(context).push<PuntoElegido>(
    MaterialPageRoute(
      builder: (_) => ElegirPuntoPantalla(
        titulo: titulo,
        boton: boton,
        inicial: inicial,
        recogida: recogida,
      ),
    ),
  );

  @override
  ConsumerState<ElegirPuntoPantalla> createState() =>
      _ElegirPuntoPantallaState();
}

class _ElegirPuntoPantallaState extends ConsumerState<ElegirPuntoPantalla> {
  /// Por debajo de este zoom el pin no señala una calle.
  static const _zoomMinimo = 13.0;

  late LatLng _centro = widget.inicial ?? MapaCuba.cuba;
  late double _zoom = widget.inicial == null
      ? MapaCuba.zoomCuba
      : MapaCuba.zoomInicial;
  final _mapa = ControlMapa();
  bool _confirmando = false;
  bool _centrando = false;

  /// Tocó «Centrar» y se sigue buscando la posición; mover el mapa a mano lo olvida.
  bool _esperaGps = false;

  /// El pin está donde dijo el GPS.
  bool _enGps = false;

  /// Falta saber dónde empieza: el mapa se crea una vez, ya en su sitio.
  late bool _porSaber = widget.inicial == null;

  /// Lo que hay bajo el pin, según el índice del teléfono.
  LugarMapa? _aqui;

  /// Se busca al parar el mapa, no mientras se arrastra.
  static const _pausa = Duration(milliseconds: 300);
  Timer? _espera;

  bool get _cerca => _zoom >= _zoomMinimo;

  /// Hay que elegir a dónde va y no hay mapa que mover: el pin no saldría de la recogida.
  bool _sinMapa = false;

  /// Por qué no vale el punto que marca el pin; null si vale.
  String? get _noVale => _sinMapa
      ? 'Este teléfono no tiene el mapa. Vuelve y elige un sitio de la lista.'
      : !_cerca
      ? 'Acerca el mapa hasta ver las calles.'
      : !MapaCuba.cubre(_centro)
      ? 'Ese punto está fuera de Cuba.'
      : mismoSitio(widget.recogida, _centro)
      ? 'Ahora marca la recogida. Mueve el mapa hasta el destino.'
      : null;

  @override
  void initState() {
    super.initState();
    quitarAvisoAnterior(context);
    unawaited(widget.inicial == null ? _empezar() : _mirarAqui());
    if (widget.recogida != null) unawaited(_mirarMapa());
  }

  Future<void> _mirarMapa() async {
    final hay = await ref.read(archivoMapaProvider).buscar() != null;
    if (mounted && !hay) setState(() => _sinMapa = true);
  }

  Future<void> _empezar() async {
    final sitio = await ref.read(sitioSabidoProvider.future);
    // El GPS llegó antes.
    if (!mounted || !_porSaber) return;
    setState(() {
      _porSaber = false;
      _centro = sitio.centro;
      _zoom = sitio.zoom;
    });
    await _mirarAqui();
  }

  @override
  void dispose() {
    _espera?.cancel();
    super.dispose();
  }

  Future<void> _mirarAqui() async {
    final punto = _centro;
    LugarMapa? lugar;
    if (_cerca) {
      try {
        lugar = await ref.read(buscadorLugaresProvider).masCercano(punto);
      } on Object {
        // Sin nombre el punto vale igual.
      }
    }
    // Ya se movió otra vez.
    if (!mounted || punto != _centro) return;
    setState(() => _aqui = lugar);
  }

  Future<void> _centrar() async {
    if (_confirmando) return;
    if (_centrando) {
      return explicarBusqueda(context, ref.read(busquedaGpsProvider));
    }
    setState(() => _centrando = true);
    try {
      final l = await ref.read(busquedaGpsProvider.notifier).leer(pedir: true);
      if (mounted) _ponerEn(l.punto);
    } on GpsNoDisponible catch (e) {
      if (!mounted) return;
      _esperaGps = e.sinLectura;
      final busqueda = ref.read(busquedaGpsProvider);
      if (!e.sinLectura || busqueda.apagada) {
        final arreglar = e.sinLectura ? gpsApagado : e;
        avisarSinGps(context, ref, arreglar);
      } else {
        explicarBusqueda(context, busqueda);
      }
    } finally {
      if (mounted) setState(() => _centrando = false);
    }
  }

  void _ponerEn(LatLng punto) {
    if (_confirmando) return;
    _esperaGps = false;
    _centro = punto;
    _mapa.mover(punto, zoom: MapaCuba.zoomInicial);
    setState(() {
      _enGps = true;
      _zoom = MapaCuba.zoomInicial;
      _porSaber = false;
    });
    unawaited(_mirarAqui());
  }

  void _alMover(LatLng centro, {required bool conGesto}) {
    if (!conGesto) return;
    _esperaGps = false;
    if (_enGps) setState(() => _enGps = false);
    _centro = centro;
    _espera?.cancel();
    _espera = Timer(_pausa, _mirarAqui);
    final zoom = _mapa.zoom ?? _zoom;
    if ((zoom >= _zoomMinimo) != (_zoom >= _zoomMinimo)) {
      setState(() => _zoom = zoom);
    }
  }

  Future<void> _confirmar() async {
    setState(() => _confirmando = true);
    final punto = _centro;
    Lugar? lugar;
    try {
      lugar = await ref.read(geocodificadorProvider).inverso(punto);
    } on Exception {
      // Sin dirección el punto vale igual.
    }
    // Pudo cerrarla quien la abrió mientras se buscaba la dirección.
    if (!mounted || !(ModalRoute.of(context)?.isCurrent ?? true)) return;
    Navigator.of(context).pop(PuntoElegido(punto, lugar));
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(busquedaGpsProvider, (_, b) {
      if (b.encontrada case final l? when _esperaGps) _ponerEn(l.punto);
    });
    final p = Paleta.de(context);
    final cerca = _cerca;
    final aqui = _aqui;
    final noVale = _noVale;
    return Scaffold(
      body: MapaConHoja(
        altoPin: PinRecogida.alto,
        mapa: IgnorePointer(
          // Mientras se busca la dirección, el punto no cambia.
          ignoring: _confirmando,
          child: _porSaber
              ? ColoredBox(color: p.mapa, child: const SizedBox.expand())
              : MapaCuba(
                  centro: _centro,
                  zoom: _zoom,
                  control: _mapa,
                  atribucion: false,
                  alMover: _alMover,
                  // La punta del pin marca el centro del mapa.
                  enCentro: Transform.translate(
                    offset: const Offset(0, -29),
                    child: const PinRecogida(),
                  ),
                ),
        ),
        arriba: Padding(
          padding: const EdgeInsets.all(Medidas.m),
          child: Row(
            children: [
              BotonRedondo(
                icono: Icons.arrow_back,
                descripcion: 'Volver',
                tono: TonoRedondo.vidrio,
                alPulsar: () => Navigator.of(context).pop(),
              ),
              const SizedBox(width: Medidas.s),
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: _Pildora(
                    texto: cerca ? 'Mueve el mapa' : 'Acerca el mapa',
                    icono: cerca ? Icons.map : Icons.zoom_in,
                  ),
                ),
              ),
              const SizedBox(width: Medidas.s),
              const BotonAyuda(guia: guiaElegirPunto),
            ],
          ),
        ),
        abajo: Padding(
          padding: const EdgeInsets.symmetric(horizontal: Medidas.m),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              const Expanded(
                child: Align(
                  alignment: Alignment.bottomLeft,
                  child: AtribucionOsm(),
                ),
              ),
              BotonUbicarse(
                key: const Key('centrar-punto'),
                ubicado: _enGps,
                buscando: _centrando ? true : null,
                alPulsar: _centrar,
              ),
            ],
          ),
        ),
        hoja: Hoja(
          separacion: Medidas.sm,
          recogidos: 3,
          children: [
            Text(
              widget.titulo,
              style: TextStyle(fontSize: Letra.pequeno, color: p.tenue),
            ),
            Text(
              noVale ??
                  (aqui == null
                      ? 'Mueve el mapa hasta que el pin quede en el sitio.'
                      : 'Cerca de ${aqui.completo}'),
              key: const Key('sitio-punto'),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            Boton(
              key: const Key('boton-usar-punto'),
              texto: widget.boton,
              icono: Icons.check,
              cargando: _confirmando,
              alPulsar: noVale == null ? _confirmar : null,
            ),
          ],
        ),
      ),
    );
  }
}

/// Qué hay que hacer, junto a «Volver».
class _Pildora extends StatelessWidget {
  const new({required this.texto, required this.icono});

  final String texto;
  final IconData icono;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    return IgnorePointer(
      child: Container(
        constraints: const BoxConstraints(minHeight: Medidas.altoToque),
        padding: const EdgeInsets.symmetric(
          horizontal: Medidas.m,
          vertical: Medidas.s,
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
            Icon(icono, size: 20, color: p.texto),
            const SizedBox(width: Medidas.s),
            Flexible(
              child: Text(
                texto,
                style: const TextStyle(
                  fontSize: Letra.cuerpo,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
