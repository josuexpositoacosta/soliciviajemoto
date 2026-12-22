import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/core/router/rutas.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/core/ui/viaje.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';
import 'package:soliciviajemoto/features/ubicacion/ubicacion.dart';

/// Teselas CARTO (sobre OpenStreetMap), oscuras o claras según el tema.
class TeselasCarto extends ConsumerWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(teselasEnRedProvider)) return const SizedBox.shrink();
    final oscuro = Theme.of(context).brightness == Brightness.dark;
    return TileLayer(
      urlTemplate:
          'https://{s}.basemaps.cartocdn.com/${oscuro ? 'dark_all' : 'light_all'}/{z}/{x}/{y}{r}.png',
      subdomains: const ['a', 'b', 'c', 'd'],
      retinaMode: RetinaMode.isHighDensity(context),
      userAgentPackageName: 'com.josuexpositoacosta.soliciviajemoto',
    );
  }
}

/// Atribución obligatoria de los datos del mapa.
class AtribucionMapa extends StatelessWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: Medidas.s, vertical: 2),
      decoration: BoxDecoration(
        color: p.vidrio,
        borderRadius: BorderRadius.circular(Medidas.radioS),
      ),
      child: Text(
        '© OpenStreetMap · © CARTO',
        textScaler: TextScaler.noScaling,
        style: TextStyle(fontSize: 11, color: p.tenue),
      ),
    );
  }
}

/// P04 · Confirma tu ubicación: el pin se queda en el centro y se mueve el mapa.
class UbicacionPantalla extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<UbicacionPantalla> createState() => _UbicacionPantallaState();
}

class _UbicacionPantallaState extends ConsumerState<UbicacionPantalla> {
  /// Sin GPS, el mapa empieza viendo el mundo y el usuario busca su calle.
  static const _sinGps = LatLng(20, -40);

  final _mapa = MapController();
  bool _mapaListo = false;
  LatLng _centro = _sinGps;
  LecturaGps? _gps;
  bool _enGps = false;
  bool _buscandoGps = true;
  GpsNoDisponible? _errorGps;
  Lugar? _lugar;
  bool _buscandoLugar = false;
  bool _sinRed = false;
  bool _guardando = false;
  Timer? _espera;
  int _consulta = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_irAMiPosicion());
  }

  @override
  void dispose() {
    _espera?.cancel();
    _mapa.dispose();
    super.dispose();
  }

  Future<void> _irAMiPosicion() async {
    setState(() {
      _buscandoGps = true;
      _errorGps = null;
    });
    try {
      final lectura = await ref.read(gpsProvider).leer();
      if (!mounted) return;
      setState(() {
        _gps = lectura;
        _enGps = true;
        _buscandoGps = false;
        _centro = lectura.punto;
      });
      if (_mapaListo) _mapa.move(lectura.punto, 17);
      unawaited(_buscarLugar(lectura.punto));
    } on GpsNoDisponible catch (e) {
      if (mounted) {
        setState(() {
          _errorGps = e;
          _buscandoGps = false;
        });
      }
    }
  }

  /// Al moverse el mapa: espera a que se quede quieto (Nominatim admite 1 consulta por segundo).
  void _alMover(MapCamera camara, bool conGesto) {
    _centro = camara.center;
    if (!conGesto) return;
    if (_enGps) setState(() => _enGps = false);
    _espera?.cancel();
    _espera = Timer(
      const Duration(milliseconds: 900),
      () => unawaited(_buscarLugar(camara.center)),
    );
  }

  Future<void> _buscarLugar(LatLng punto) async {
    final consulta = ++_consulta;
    setState(() {
      _buscandoLugar = true;
      _sinRed = false;
    });
    Lugar? lugar;
    var sinRed = false;
    try {
      lugar = await ref.read(geocodificadorProvider).inverso(punto);
    } on Exception {
      sinRed = true;
    }
    // Si el mapa se movió otra vez mientras tanto, esta respuesta ya no vale.
    if (!mounted || consulta != _consulta) return;
    setState(() {
      _lugar = lugar;
      _sinRed = sinRed;
      _buscandoLugar = false;
    });
  }

  Future<void> _confirmar() async {
    final lugar = _lugar;
    if (lugar == null) return;
    setState(() => _guardando = true);
    try {
      await ref
          .read(perfilProvider.notifier)
          .guardarUbicacion(_centro, lugar.ciudad);
      // En el alta el router sigue solo; si se vino a corregirla, se vuelve.
      if (!mounted) return;
      if (context.canPop()) {
        context.pop();
      } else {
        context.go(Rutas.inicio);
      }
    } on RegistroFallido catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.mensaje)));
      }
    } finally {
      if (mounted) setState(() => _guardando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    return Scaffold(
      body: Column(
        children: [
          Expanded(
            flex: 2,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                // El mapa sigue 28 dp por debajo de la hoja (sus esquinas redondas dejan verlo).
                Positioned(
                  left: 0,
                  right: 0,
                  top: 0,
                  bottom: -Medidas.radioHoja,
                  child: Stack(
                    children: [
                      FlutterMap(
                        mapController: _mapa,
                        options: MapOptions(
                          initialCenter: _centro,
                          initialZoom: _gps == null ? 2 : 17,
                          minZoom: 2,
                          maxZoom: 19,
                          backgroundColor: p.mapa,
                          interactionOptions: const InteractionOptions(
                            flags:
                                InteractiveFlag.all & ~InteractiveFlag.rotate,
                          ),
                          onMapReady: () {
                            _mapaListo = true;
                            if (_gps != null) _mapa.move(_gps!.punto, 17);
                          },
                          onPositionChanged: _alMover,
                        ),
                        children: const [TeselasCarto()],
                      ),
                      // La punta del pin marca el centro del mapa.
                      Center(
                        child: Transform.translate(
                          offset: const Offset(0, -29),
                          child: const IgnorePointer(child: PinRecogida()),
                        ),
                      ),
                    ],
                  ),
                ),
                SafeArea(
                  bottom: false,
                  child: Padding(
                    padding: const EdgeInsets.all(Medidas.m),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (context.canPop())
                          BotonRedondo(
                            icono: Icons.arrow_back,
                            descripcion: 'Volver',
                            tono: TonoRedondo.vidrio,
                            alPulsar: () => context.pop(),
                          ),
                        const Spacer(),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            const Flexible(child: AtribucionMapa()),
                            const SizedBox(width: Medidas.s),
                            const Spacer(),
                            BotonRedondo(
                              key: const Key('boton-mi-ubicacion'),
                              icono: Icons.my_location,
                              descripcion: 'Ir a mi ubicación',
                              tono: TonoRedondo.vidrio,
                              alPulsar: _buscandoGps ? null : _irAMiPosicion,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          // Con letra muy grande la hoja se desplaza en vez de tapar el mapa entero.
          Flexible(
            flex: 3,
            child: SingleChildScrollView(
              child: Hoja(
                children: [
                  _estadoGps(),
                  _textoLugar(context),
                  Text(
                    'Solo verás motoristas de tu ciudad. Si el pin no está bien, arrastra el mapa.',
                    style: TextStyle(fontSize: Letra.mini, color: p.tenue),
                  ),
                  Boton(
                    key: const Key('boton-confirmar-ubicacion'),
                    texto: 'Confirmar ubicación',
                    cargando: _guardando,
                    alPulsar: _lugar == null || _buscandoLugar
                        ? null
                        : _confirmar,
                  ),
                  // El botón queda por encima de la barra de gestos del sistema.
                  SizedBox(height: MediaQuery.paddingOf(context).bottom),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _estadoGps() {
    final error = _errorGps;
    if (error != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Etiqueta(
            texto: 'Sin GPS',
            icono: Icons.gps_off,
            tono: Tono.peligro,
          ),
          const SizedBox(height: Medidas.s),
          Text(
            error.mensaje,
            key: const Key('error-gps'),
            style: const TextStyle(fontSize: Letra.cuerpo),
          ),
          const SizedBox(height: Medidas.s),
          Wrap(
            spacing: Medidas.s,
            runSpacing: Medidas.s,
            children: [
              if (error.ajustes != AjustesGps.ninguno)
                ChipOpcion(
                  texto: error.ajustes == AjustesGps.ubicacion
                      ? 'Activar ubicación'
                      : 'Abrir ajustes',
                  icono: Icons.settings,
                  seleccionado: false,
                  alPulsar: () =>
                      ref.read(gpsProvider).abrirAjustes(error.ajustes),
                ),
              ChipOpcion(
                key: const Key('boton-reintentar-gps'),
                texto: 'Reintentar',
                icono: Icons.refresh,
                seleccionado: false,
                alPulsar: _irAMiPosicion,
              ),
            ],
          ),
        ],
      );
    }
    final gps = _gps;
    return Align(
      alignment: Alignment.centerLeft,
      child: _buscandoGps
          ? const Etiqueta(
              texto: 'Buscando tu posición…',
              icono: Icons.gps_not_fixed,
              tono: Tono.neutro,
            )
          : _enGps && gps != null
          ? Etiqueta(
              texto: 'GPS activo · precisión ${gps.precision.round()} m',
              icono: Icons.gps_fixed,
              tono: Tono.acento,
            )
          : const Etiqueta(
              texto: 'Punto elegido en el mapa',
              icono: Icons.touch_app,
              tono: Tono.neutro,
            ),
    );
  }

  Widget _textoLugar(BuildContext context) {
    final p = Paleta.de(context);
    final lugar = _lugar;
    final (titulo, detalle) = _buscandoLugar
        ? ('Buscando la dirección…', ' ')
        : _sinRed
        ? (
            'Sin conexión',
            'No podemos saber la ciudad. Revisa internet y mueve el mapa.',
          )
        : lugar != null
        ? ('Estás en ${lugar.ciudad}', lugar.direccion)
        : _gps == null && _errorGps != null
        ? ('¿Dónde estás?', 'Acerca el mapa hasta tu calle.')
        : ('Aquí no hay una ciudad', 'Mueve el mapa hasta tu calle.');
    return Semantics(
      liveRegion: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            titulo,
            key: const Key('titulo-lugar'),
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: Medidas.xs),
          Text(
            detalle,
            style: TextStyle(fontSize: Letra.cuerpo, color: p.tenue),
          ),
        ],
      ),
    );
  }
}
