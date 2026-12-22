import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/barra.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/core/ui/viaje.dart';
import 'package:soliciviajemoto/features/auth/auth_repositorio.dart';
import 'package:soliciviajemoto/features/inicio/cercania.dart';
import 'package:soliciviajemoto/features/licencia/licencia_pantalla.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';
import 'package:soliciviajemoto/features/ubicacion/ubicacion.dart';
import 'package:soliciviajemoto/features/ubicacion/ubicacion_pantalla.dart';

/// P05 · Inicio del cliente: su posición, las motos libres cerca y pedir moto.
class ClienteInicio extends ConsumerStatefulWidget {
  const new({required this.alAbrirPerfil, super.key});

  final VoidCallback alAbrirPerfil;

  @override
  ConsumerState<ClienteInicio> createState() => _ClienteInicioState();
}

class _ClienteInicioState extends ConsumerState<ClienteInicio> {
  final _mapa = MapController();
  bool _mapaListo = false;
  LatLng? _yo;
  GpsNoDisponible? _errorGps;
  List<MotoEnMapa>? _motos;
  bool _errorMotos = false;
  Timer? _refresco;

  @override
  void initState() {
    super.initState();
    unawaited(_localizar());
    // Las motos se mueven: se vuelven a pedir cada 30 s mientras se ve el inicio.
    _refresco = Timer.periodic(
      const Duration(seconds: 30),
      (_) => unawaited(_cargarMotos()),
    );
  }

  @override
  void dispose() {
    _refresco?.cancel();
    _mapa.dispose();
    super.dispose();
  }

  Future<void> _localizar() async {
    setState(() => _errorGps = null);
    try {
      final l = await ref.read(gpsProvider).leer();
      if (!mounted) return;
      setState(() => _yo = l.punto);
      if (_mapaListo) _mapa.move(l.punto, 16);
      unawaited(_guardarPosicion(l.punto));
      await _cargarMotos();
    } on GpsNoDisponible catch (e) {
      if (mounted) setState(() => _errorGps = e);
    }
  }

  Future<void> _guardarPosicion(LatLng punto) async {
    try {
      await ref.read(perfilRepositorioProvider).actualizarPosicion(punto);
    } on Exception {
      // No es imprescindible: la búsqueda usa la posición que se manda al pedir.
    }
  }

  Future<void> _cargarMotos() async {
    final yo = _yo;
    final ciudad = ref.read(perfilProvider).value?.ciudad;
    if (yo == null || ciudad == null) return;
    try {
      final motos = await ref.read(cercaniaProvider).motosEnMapa(yo, ciudad);
      if (mounted) {
        setState(() {
          _motos = motos;
          _errorMotos = false;
        });
      }
    } on Exception {
      if (mounted) setState(() => _errorMotos = true);
    }
  }

  void _pedir() {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Pedir moto llega en la próxima versión de la app.'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    final usuario = ref.watch(usuarioProvider).value;
    final ciudad = ref.watch(perfilProvider).value?.ciudad ?? '';
    final nombre = usuario?.nombre.trim().split(RegExp(r'\s+')).first ?? '';
    final yo = _yo;
    return Column(
      children: [
        Expanded(
          flex: 2,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                bottom: -Medidas.radioHoja,
                child: FlutterMap(
                  mapController: _mapa,
                  options: MapOptions(
                    initialCenter: yo ?? const LatLng(20, -40),
                    initialZoom: yo == null ? 2 : 16,
                    minZoom: 2,
                    maxZoom: 19,
                    backgroundColor: p.mapa,
                    interactionOptions: const InteractionOptions(
                      flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
                    ),
                    onMapReady: () {
                      _mapaListo = true;
                      if (_yo != null) _mapa.move(_yo!, 16);
                    },
                  ),
                  children: [
                    const TeselasCarto(),
                    MarkerLayer(
                      markers: [
                        for (final m in _motos ?? const <MotoEnMapa>[])
                          Marker(
                            point: m.punto,
                            width: 40,
                            height: 40,
                            child: const MarcadorMoto(),
                          ),
                        if (yo != null)
                          Marker(
                            point: yo,
                            width: 64,
                            height: 64,
                            child: const MarcadorYo(),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              SafeArea(
                bottom: false,
                child: Padding(
                  padding: const EdgeInsets.all(Medidas.m),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          Flexible(child: _ChipCiudad(ciudad: ciudad)),
                          const Spacer(),
                          Semantics(
                            button: true,
                            label: 'Tu perfil',
                            child: GestureDetector(
                              onTap: widget.alAbrirPerfil,
                              child: Avatar(
                                iniciales: usuario?.iniciales ?? '?',
                                fotoUrl: usuario?.fotoUrl,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const Spacer(),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          const Flexible(child: AtribucionMapa()),
                          const SizedBox(width: Medidas.s),
                          const Spacer(),
                          BotonRedondo(
                            icono: Icons.my_location,
                            descripcion: 'Ir a mi ubicación',
                            tono: TonoRedondo.vidrio,
                            alPulsar: _localizar,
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
        Flexible(
          flex: 3,
          child: SingleChildScrollView(
            child: Hoja(
              children: [
                const AvisoLicencia(),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      nombre.isEmpty ? saludo() : '${saludo()}, $nombre',
                      style: TextStyle(
                        fontSize: Letra.pequeno,
                        fontWeight: FontWeight.w600,
                        color: p.tenue,
                      ),
                    ),
                    const SizedBox(height: Medidas.xs),
                    Semantics(
                      header: true,
                      child: Text(
                        '¿A dónde vas?',
                        style: Theme.of(context).textTheme.headlineSmall,
                      ),
                    ),
                  ],
                ),
                Boton(
                  key: const Key('boton-pedir-moto'),
                  texto: 'Pedir moto aquí',
                  icono: Icons.two_wheeler,
                  alPulsar: _pedir,
                ),
                _lineaMotos(p),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _lineaMotos(Paleta p) {
    final error = _errorGps;
    if (error != null) {
      return Row(
        children: [
          Icon(Icons.gps_off, size: 18, color: p.peligro),
          const SizedBox(width: Medidas.s),
          Expanded(
            child: Text(
              error.mensaje,
              style: const TextStyle(fontSize: Letra.mini),
            ),
          ),
          TextButton(onPressed: _localizar, child: const Text('Reintentar')),
        ],
      );
    }
    final motos = _motos;
    final (color, texto) = _errorMotos
        ? (p.peligro, 'Sin conexión: no podemos ver las motos cerca.')
        : motos == null
        ? (p.tenue, 'Buscando motoristas cerca…')
        : motos.isEmpty
        ? (p.tenue, 'Ahora no hay motoristas libres cerca. Puedes pedir igual.')
        : (
            p.exito,
            '${motos.length == 1 ? '1 motorista libre' : '${motos.length} motoristas libres'} cerca'
                ' · el más cercano a ${motos.first.minutos} min',
          );
    return Semantics(
      liveRegion: true,
      child: Row(
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: Medidas.s),
          Expanded(
            child: Text(
              texto,
              key: const Key('linea-motos'),
              style: TextStyle(fontSize: Letra.mini, color: p.tenue),
            ),
          ),
        ],
      ),
    );
  }
}

class _ChipCiudad extends StatelessWidget {
  const new({required this.ciudad});

  final String ciudad;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    return Container(
      constraints: const BoxConstraints(minHeight: 48),
      padding: const EdgeInsets.symmetric(horizontal: Medidas.m),
      decoration: BoxDecoration(
        color: p.vidrio,
        borderRadius: BorderRadius.circular(Medidas.radioPildora),
        border: Border.all(color: p.borde),
        boxShadow: p.sombraElevada,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.location_on, size: 20, color: p.acento),
          const SizedBox(width: Medidas.s),
          Flexible(
            child: Text(
              ciudad,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: Letra.cuerpo,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
