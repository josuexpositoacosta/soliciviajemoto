import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/core/fallos.dart';
import 'package:soliciviajemoto/core/router/rutas.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/core/ui/viaje.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart' show Nota;
import 'package:soliciviajemoto/features/perfil/perfil.dart';
import 'package:soliciviajemoto/features/ubicacion/correccion.dart';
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
          'https://{s}.basemaps.cartocdn.com/${oscuro ? 'dark_all' : 'light_all'}/{z}/{x}/{y}.png',
      subdomains: const ['a', 'b', 'c', 'd'],
      // Resolución normal y sin el anillo de imágenes de alrededor: menos datos.
      retinaMode: false,
      panBuffer: 0,
      tileProvider: ref.watch(teselasProvider),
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

/// P04 · Confirma tu ubicación con el GPS y la dirección en texto. El mapa solo se abre para corregir el punto: el pin
/// se queda en el centro y se mueve el mapa.
class UbicacionPantalla extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<UbicacionPantalla> createState() => _UbicacionPantallaState();
}

class _UbicacionPantallaState extends ConsumerState<UbicacionPantalla> {
  /// Sin GPS, el mapa empieza viendo el mundo y el usuario busca su calle.
  static const _sinGps = LatLng(20, -40);

  final _mapa = MapController();
  bool _verMapa = false;
  bool _mapaListo = false;
  LatLng _centro = _sinGps;
  LecturaGps? _gps;
  bool _enGps = false;
  bool _buscandoGps = true;
  GpsNoDisponible? _errorGps;
  Lugar? _lugar;
  bool _buscandoLugar = false;
  Fallo? _fallo;
  String? _errorGuardar;
  bool _guardando = false;
  Timer? _espera;
  int _consulta = 0;
  late final AppLifecycleListener _ciclo;

  @override
  void initState() {
    super.initState();
    _ciclo = AppLifecycleListener(onResume: _alVolver);
    unawaited(_irAMiPosicion());
  }

  @override
  void dispose() {
    _ciclo.dispose();
    _espera?.cancel();
    _mapa.dispose();
    super.dispose();
  }

  /// Al volver de los ajustes se comprueba el GPS, salvo que ya haya elegido un punto a mano.
  void _alVolver() {
    final error = _errorGps;
    if (error == null || error.ajustes == AjustesGps.ninguno) return;
    if (_buscandoGps || _lugar != null || _buscandoLugar) return;
    unawaited(_irAMiPosicion());
  }

  /// Con [soloGps] se olvida el punto que se hubiera corregido a mano.
  Future<void> _irAMiPosicion({bool soloGps = false}) async {
    setState(() {
      _buscandoGps = true;
      _errorGps = null;
    });
    try {
      final lectura = await ref.read(gpsProvider).leer();
      if (!mounted) return;
      final usuario = ref.read(perfilProvider).value?.id;
      final corregido = soloGps || usuario == null
          ? null
          : await ref
                .read(correccionProvider.notifier)
                .puntoPara(usuario, lectura.punto);
      if (!mounted) return;
      _espera?.cancel();
      setState(() {
        _gps = lectura;
        _enGps = corregido == null;
        _buscandoGps = false;
        _centro = corregido ?? lectura.punto;
      });
      if (_mapaListo) _mapa.move(_centro, 17);
      unawaited(_buscarLugar(_centro));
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
    // El punto ya es otro: ni la ciudad de antes ni una respuesta en camino valen.
    _consulta++;
    if (_enGps || !_buscandoLugar) {
      setState(() {
        _enGps = false;
        _buscandoLugar = true;
      });
    }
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
      _fallo = null;
    });
    Lugar? lugar;
    Fallo? fallo;
    try {
      lugar = await ref.read(geocodificadorProvider).inverso(punto);
    } on Exception catch (e) {
      fallo = Fallo.de(e);
    }
    // Si el mapa se movió otra vez mientras tanto, esta respuesta ya no vale.
    if (!mounted || consulta != _consulta) return;
    setState(() {
      _lugar = lugar;
      _fallo = fallo;
      _buscandoLugar = false;
    });
  }

  Future<void> _confirmar() async {
    final lugar = _lugar;
    if (lugar == null) return;
    final usuario = ref.read(perfilProvider).value?.id;
    final correccion = ref.read(correccionProvider.notifier);
    setState(() {
      _guardando = true;
      _errorGuardar = null;
    });
    try {
      // Antes que el perfil: al guardarlo puede abrirse el inicio, que ya la necesita.
      if (_enGps || usuario == null) {
        await correccion.borrar();
      } else {
        await correccion.guardar(
          usuario: usuario,
          punto: _centro,
          gps: _gps?.punto,
        );
      }
      if (!mounted) return;
      await ref
          .read(perfilProvider.notifier)
          .guardarUbicacion(_centro, lugar.ciudad);
      correccion.avisar();
      // En el alta el router sigue solo; si se vino a corregirla, se vuelve.
      if (!mounted) return;
      if (context.canPop()) {
        context.pop();
      } else {
        context.go(Rutas.inicio);
      }
    } on RegistroFallido catch (e) {
      await correccion.borrar();
      if (mounted) setState(() => _errorGuardar = e.mensaje);
    } finally {
      if (mounted) setState(() => _guardando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    if (!_verMapa) return _sinMapa(context);
    return Scaffold(
      body: MapaConHoja(
        mapa: Stack(
          clipBehavior: Clip.none,
          children: [
            // El mapa sigue 28 dp por debajo de la hoja (sus esquinas redondas dejan verlo).
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              bottom: -Medidas.radioHoja,
              child: Stack(
                // El mapa ocupa todo el hueco aunque no haya imágenes que pintar.
                fit: StackFit.expand,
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
                        flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
                      ),
                      onMapReady: () {
                        _mapaListo = true;
                        if (_gps != null) _mapa.move(_centro, 17);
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
                          alPulsar: _buscandoGps
                              ? null
                              : () => _irAMiPosicion(soloGps: true),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        hoja: Hoja(
          children: [
            _estadoGps(),
            _textoLugar(context),
            _nota('Si el pin no está bien, arrastra el mapa.'),
            _botonConfirmar(),
            // El botón queda por encima de la barra de gestos del sistema.
            SizedBox(height: MediaQuery.paddingOf(context).bottom),
          ],
        ),
      ),
    );
  }

  /// Sin abrir el mapa: GPS, dirección en texto y qué hacer si algo falla.
  Widget _sinMapa(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: Medidas.anchoMaximo),
          child: Column(
            children: [
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.all(Medidas.m),
                  children: [
                    if (context.canPop()) ...[
                      Align(
                        alignment: Alignment.centerLeft,
                        child: BotonRedondo(
                          icono: Icons.arrow_back,
                          descripcion: 'Volver',
                          alPulsar: () => context.pop(),
                        ),
                      ),
                      const SizedBox(height: Medidas.l),
                    ],
                    _estadoGps(),
                    const SizedBox(height: Medidas.m),
                    _textoLugar(context),
                    const SizedBox(height: Medidas.m),
                    _nota('Si el punto no está bien, corrígelo en el mapa.'),
                    const SizedBox(height: Medidas.m),
                    Wrap(
                      spacing: Medidas.s,
                      runSpacing: Medidas.s,
                      children: [
                        ChipOpcion(
                          key: const Key('boton-corregir-mapa'),
                          texto: 'Corregir en el mapa',
                          icono: Icons.map,
                          seleccionado: false,
                          alPulsar: () => setState(() => _verMapa = true),
                        ),
                        if (!_enGps && !_buscandoGps && _gps != null)
                          ChipOpcion(
                            key: const Key('boton-usar-gps'),
                            texto: 'Usar mi GPS',
                            icono: Icons.my_location,
                            seleccionado: false,
                            alPulsar: () => _irAMiPosicion(soloGps: true),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(Medidas.m),
                child: _botonConfirmar(),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  Widget _nota(String como) => Text(
    'Solo verás conductores de tu ciudad. $como',
    style: TextStyle(fontSize: Letra.mini, color: Paleta.de(context).tenue),
  );

  Widget _botonConfirmar() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (_errorGuardar case final error?) ...[
        Nota(
          key: const Key('error-guardar-ubicacion'),
          texto: error,
          icono: Icons.error,
          error: true,
        ),
        const SizedBox(height: Medidas.s),
      ],
      Boton(
        key: const Key('boton-confirmar-ubicacion'),
        texto: 'Confirmar ubicación',
        cargando: _guardando,
        alPulsar: _lugar == null || _buscandoLugar ? null : _confirmar,
      ),
    ],
  );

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
        : _fallo == Fallo.servidor
        ? (
            'No podemos saber tu ciudad',
            'El servicio de direcciones no responde. No es tu conexión: toca «Reintentar» dentro de un rato.',
          )
        : _fallo == Fallo.red
        ? (
            'Sin conexión',
            '${_enGps ? 'El GPS ya tiene tu posición, pero' : 'El punto ya está elegido, pero'} hace falta internet '
                'un momento para saber tu ciudad y guardarla. Activa los datos o el Wi-Fi y toca «Reintentar».',
          )
        : lugar != null
        ? ('Estás en ${lugar.ciudad}', lugar.direccion)
        : _buscandoGps
        ? ('Buscando dónde estás…', 'Tarda unos segundos.')
        : _gps == null
        ? (
            '¿Dónde estás?',
            _verMapa
                ? 'Acerca el mapa hasta tu calle.'
                : 'Arregla el GPS o busca tu calle con «Corregir en el mapa».',
          )
        : (
            'Aquí no hay una ciudad',
            _verMapa
                ? 'Mueve el mapa hasta tu calle.'
                : 'Busca tu calle con «Corregir en el mapa».',
          );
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
          if (_fallo != null && !_buscandoLugar) ...[
            const SizedBox(height: Medidas.sm),
            ChipOpcion(
              key: const Key('boton-reintentar-direccion'),
              texto: 'Reintentar',
              icono: Icons.refresh,
              seleccionado: false,
              alPulsar: () => _buscarLugar(_centro),
            ),
          ],
        ],
      ),
    );
  }
}
