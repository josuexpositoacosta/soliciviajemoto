import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/core/mapa/mapa_cuba.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/viaje.dart';
import 'package:soliciviajemoto/features/inicio/cercania.dart';
import 'package:soliciviajemoto/features/inicio/resumen_cerca.dart';

/// Mapa del inicio del cliente: él y los transportes libres. Solo se construye si lo ha pedido.
class MapaCerca extends StatefulWidget {
  const new({
    required this.yo,
    required this.transportes,
    required this.edad,
    required this.arriba,
    super.key,
  });

  /// null mientras no hay GPS: no se enseña un sitio que no es el suyo.
  final LatLng? yo;
  final List<TransporteEnMapa> transportes;

  /// Cuánto hace que se consultaron.
  final Duration edad;

  /// Lo que va encima del mapa (ciudad y perfil).
  final Widget arriba;

  @override
  State<MapaCerca> createState() => _MapaCercaState();
}

class _MapaCercaState extends State<MapaCerca> {
  final _mapa = ControlMapa();

  @override
  void didUpdateWidget(MapaCerca anterior) {
    super.didUpdateWidget(anterior);
    if (widget.yo == anterior.yo) return;
    // Mover el mapa avisa a otros widgets: no se puede mientras se construyen.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _centrar();
    });
  }

  void _centrar() {
    final yo = widget.yo;
    if (yo != null) _mapa.mover(yo, zoom: MapaCuba.zoomInicial);
  }

  /// Los que no se ven hace rato van atenuados: puede que ya no estén ahí.
  Widget _marcador(TransporteEnMapa t) {
    final visto = vistoTexto(t, widget.edad);
    return Semantics(
      // Cada uno se lee por separado, no todos seguidos.
      container: true,
      label: visto == null ? t.tipo.nombre : '${t.tipo.nombre}, $visto',
      child: Opacity(
        opacity: visto == null ? 1 : 0.55,
        child: MarcadorTransporte(icono: t.tipo.icono),
      ),
    );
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
              : MapaCuba(
                  centro: yo,
                  control: _mapa,
                  atribucion: false,
                  marcadores: [
                    for (final t in widget.transportes)
                      MarcadorMapa(punto: t.punto, hijo: _marcador(t)),
                    MarcadorMapa(
                      punto: yo,
                      tamano: const Size.square(64),
                      hijo: const MarcadorYo(),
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
                    const Expanded(
                      child: Align(
                        alignment: Alignment.bottomLeft,
                        child: AtribucionOsm(),
                      ),
                    ),
                    const SizedBox(width: Medidas.s),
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
