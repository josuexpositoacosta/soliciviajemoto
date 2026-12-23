import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/core/mapa/mapa_cuba.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/viaje.dart';
import 'package:soliciviajemoto/features/ubicacion/ubicacion.dart';

/// Un punto elegido en el mapa; [lugar] es null si no se pudo saber la dirección.
class PuntoElegido {
  const new(this.punto, this.lugar);

  final LatLng punto;
  final Lugar? lugar;
}

/// Elegir un punto moviendo el mapa. El mapa no gasta datos; la dirección se busca una vez, al confirmar.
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
  /// Por debajo de este zoom el pin no señala una calle.
  static const _zoomMinimo = 13.0;

  late LatLng _centro = widget.inicial ?? MapaCuba.cuba;
  late double _zoom = widget.inicial == null
      ? MapaCuba.zoomCuba
      : MapaCuba.zoomInicial;
  final _mapa = ControlMapa();
  bool _confirmando = false;

  void _alMover(LatLng centro, {required bool conGesto}) {
    if (!conGesto) return;
    _centro = centro;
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
    if (mounted) Navigator.of(context).pop(PuntoElegido(punto, lugar));
  }

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    final cerca = _zoom >= _zoomMinimo;
    return Scaffold(
      body: MapaConHoja(
        altoPin: PinRecogida.alto,
        mapa: IgnorePointer(
          // Mientras se busca la dirección, el punto no cambia.
          ignoring: _confirmando,
          child: MapaCuba(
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
          child: Align(
            alignment: Alignment.topLeft,
            child: BotonRedondo(
              icono: Icons.arrow_back,
              descripcion: 'Volver',
              tono: TonoRedondo.vidrio,
              alPulsar: () => Navigator.of(context).pop(),
            ),
          ),
        ),
        abajo: const Padding(
          padding: EdgeInsets.symmetric(horizontal: Medidas.m),
          child: Align(alignment: Alignment.bottomLeft, child: AtribucionOsm()),
        ),
        hoja: Hoja(
          separacion: Medidas.sm,
          recogidos: 3,
          children: [
            Text(widget.titulo, style: Theme.of(context).textTheme.titleLarge),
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
          ],
        ),
      ),
    );
  }
}
