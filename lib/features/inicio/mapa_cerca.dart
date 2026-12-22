import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/viaje.dart';
import 'package:soliciviajemoto/features/inicio/cercania.dart';
import 'package:soliciviajemoto/features/ubicacion/ubicacion_pantalla.dart';

/// Mapa del inicio del cliente: él y las motos libres. Solo se construye si lo ha pedido.
class MapaCerca extends StatefulWidget {
  const new({
    required this.yo,
    required this.motos,
    required this.arriba,
    super.key,
  });

  /// null mientras no hay GPS: no se bajan imágenes de un sitio que no es el suyo.
  final LatLng? yo;
  final List<MotoEnMapa> motos;

  /// Lo que va encima del mapa (ciudad y perfil).
  final Widget arriba;

  @override
  State<MapaCerca> createState() => _MapaCercaState();
}

class _MapaCercaState extends State<MapaCerca> {
  static const _zoom = 16.0;

  final _mapa = MapController();
  bool _listo = false;

  @override
  void didUpdateWidget(MapaCerca anterior) {
    super.didUpdateWidget(anterior);
    if (anterior.yo != null && widget.yo != anterior.yo) _centrar();
  }

  @override
  void dispose() {
    _mapa.dispose();
    super.dispose();
  }

  void _centrar() {
    final yo = widget.yo;
    if (_listo && yo != null) _mapa.move(yo, _zoom);
  }

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    final yo = widget.yo;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        // El mapa sigue por debajo de la hoja (sus esquinas redondas dejan verlo).
        Positioned(
          left: 0,
          right: 0,
          top: 0,
          bottom: -Medidas.radioHoja,
          child: yo == null
              ? ColoredBox(color: p.mapa)
              : FlutterMap(
                  mapController: _mapa,
                  options: MapOptions(
                    initialCenter: yo,
                    initialZoom: _zoom,
                    minZoom: 2,
                    maxZoom: 19,
                    backgroundColor: p.mapa,
                    interactionOptions: const InteractionOptions(
                      flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
                    ),
                    onMapReady: () => _listo = true,
                  ),
                  children: [
                    const TeselasCarto(),
                    MarkerLayer(
                      markers: [
                        for (final m in widget.motos)
                          Marker(
                            point: m.punto,
                            width: 40,
                            height: 40,
                            child: const MarcadorMoto(),
                          ),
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
                widget.arriba,
                const Spacer(),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    const Flexible(child: AtribucionMapa()),
                    const SizedBox(width: Medidas.s),
                    const Spacer(),
                    BotonRedondo(
                      icono: Icons.my_location,
                      descripcion: 'Centrar en mi ubicación',
                      tono: TonoRedondo.vidrio,
                      alPulsar: yo == null ? null : _centrar,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
