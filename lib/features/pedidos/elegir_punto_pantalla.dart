import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/viaje.dart';
import 'package:soliciviajemoto/features/ubicacion/ubicacion.dart';
import 'package:soliciviajemoto/features/ubicacion/ubicacion_pantalla.dart';

/// Un punto elegido en el mapa; [lugar] es null si no se pudo saber la dirección.
class PuntoElegido {
  const new(this.punto, this.lugar);

  final LatLng punto;
  final Lugar? lugar;
}

/// Elegir un punto moviendo el mapa. Solo se abre si el usuario lo pide: el mapa gasta datos. La dirección se busca
/// una vez, al confirmar.
class ElegirPuntoPantalla extends ConsumerStatefulWidget {
  const new({
    required this.titulo,
    required this.boton,
    super.key,
    this.inicial,
  });

  final String titulo;
  final String boton;

  /// Dónde empieza el mapa; sin él, se ve de lejos.
  final LatLng? inicial;

  /// Abre el mapa y devuelve el punto, o null si se vuelve atrás.
  static Future<PuntoElegido?> abrir(
    BuildContext context, {
    required String titulo,
    required String boton,
    LatLng? inicial,
  }) => Navigator.of(context).push<PuntoElegido>(
    MaterialPageRoute(
      builder: (_) =>
          ElegirPuntoPantalla(titulo: titulo, boton: boton, inicial: inicial),
    ),
  );

  @override
  ConsumerState<ElegirPuntoPantalla> createState() =>
      _ElegirPuntoPantallaState();
}

class _ElegirPuntoPantallaState extends ConsumerState<ElegirPuntoPantalla> {
  static const _lejos = LatLng(20, -40);

  /// Por debajo de este zoom el pin no señala una calle.
  static const _zoomMinimo = 13.0;

  late LatLng _centro = widget.inicial ?? _lejos;
  late double _zoom = widget.inicial == null ? 2 : 16;
  bool _confirmando = false;

  Future<void> _confirmar() async {
    setState(() => _confirmando = true);
    final punto = _centro;
    Lugar? lugar;
    try {
      lugar = await ref.read(geocodificadorProvider).inverso(punto);
    } on Exception {
      // Sin dirección el punto vale igual.
    }
    if (mounted) Navigator.of(context).pop(PuntoElegido(punto, lugar));
  }

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    final cerca = _zoom >= _zoomMinimo;
    return Scaffold(
      body: Column(
        children: [
          Expanded(
            flex: 3,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned(
                  left: 0,
                  right: 0,
                  top: 0,
                  bottom: -Medidas.radioHoja,
                  child: IgnorePointer(
                    // Mientras se busca la dirección, el punto no cambia.
                    ignoring: _confirmando,
                    child: Stack(
                      children: [
                        FlutterMap(
                          options: MapOptions(
                            initialCenter: _centro,
                            initialZoom: _zoom,
                            minZoom: 2,
                            maxZoom: 19,
                            backgroundColor: p.mapa,
                            interactionOptions: const InteractionOptions(
                              flags:
                                  InteractiveFlag.all & ~InteractiveFlag.rotate,
                            ),
                            onPositionChanged: (camara, conGesto) {
                              _centro = camara.center;
                              if (conGesto &&
                                  cerca != camara.zoom >= _zoomMinimo) {
                                setState(() => _zoom = camara.zoom);
                              }
                            },
                          ),
                          children: const [TeselasCarto()],
                        ),
                        Center(
                          child: Transform.translate(
                            offset: const Offset(0, -29),
                            child: const IgnorePointer(child: PinRecogida()),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                SafeArea(
                  bottom: false,
                  child: Padding(
                    padding: const EdgeInsets.all(Medidas.m),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        BotonRedondo(
                          icono: Icons.arrow_back,
                          descripcion: 'Volver',
                          tono: TonoRedondo.vidrio,
                          alPulsar: () => Navigator.of(context).pop(),
                        ),
                        const Spacer(),
                        const AtribucionMapa(),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          Flexible(
            flex: 2,
            child: SingleChildScrollView(
              child: Hoja(
                children: [
                  Text(
                    widget.titulo,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  Text(
                    cerca
                        ? 'Mueve el mapa hasta que el pin quede en el sitio.'
                        : 'Acerca el mapa hasta ver las calles.',
                    style: TextStyle(fontSize: Letra.pequeno, color: p.tenue),
                  ),
                  Boton(
                    key: const Key('boton-usar-punto'),
                    texto: widget.boton,
                    cargando: _confirmando,
                    alPulsar: cerca ? _confirmar : null,
                  ),
                  SizedBox(height: MediaQuery.paddingOf(context).bottom),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
