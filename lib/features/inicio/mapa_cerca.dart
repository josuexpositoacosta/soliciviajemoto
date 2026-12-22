import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/core/mapa/mapa_cuba.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/viaje.dart';
import 'package:soliciviajemoto/features/inicio/cercania.dart';
import 'package:soliciviajemoto/features/inicio/resumen_cerca.dart';

/// Mapa del inicio del cliente: él y los transportes libres. Solo se construye si se ve.
class MapaCerca extends StatefulWidget {
  const new({
    required this.yo,
    required this.transportes,
    required this.edad,
    required this.control,
    super.key,
    this.sinGps = false,
  });

  /// null mientras no hay GPS: no se enseña un sitio que no es el suyo.
  final LatLng? yo;
  final List<TransporteEnMapa> transportes;

  /// Cuánto hace que se consultaron.
  final Duration edad;
  final ControlMapa control;

  /// No se pudo saber dónde está (si no, se está buscando).
  final bool sinGps;

  @override
  State<MapaCerca> createState() => _MapaCercaState();
}

class _MapaCercaState extends State<MapaCerca> {
  @override
  void didUpdateWidget(MapaCerca anterior) {
    super.didUpdateWidget(anterior);
    if (widget.yo == anterior.yo) return;
    // Mover el mapa avisa a otros widgets: no se puede mientras se construyen.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final yo = widget.yo;
      if (mounted && yo != null) {
        widget.control.mover(yo, zoom: MapaCuba.zoomInicial);
      }
    });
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
    final yo = widget.yo;
    if (yo == null) return _SinSitio(sinGps: widget.sinGps);
    return MapaCuba(
      centro: yo,
      control: widget.control,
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
    );
  }
}

/// Junto al borde de la hoja: la atribución y volver a «tú».
class PieMapa extends StatelessWidget {
  const new({required this.alCentrar, super.key});

  final VoidCallback? alCentrar;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: Medidas.m),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        const Expanded(
          child: Align(alignment: Alignment.bottomLeft, child: AtribucionOsm()),
        ),
        const SizedBox(width: Medidas.s),
        BotonRedondo(
          key: const Key('centrar-mapa'),
          icono: Icons.my_location,
          descripcion: 'Centrar en mi ubicación',
          tono: TonoRedondo.vidrio,
          alPulsar: alCentrar,
        ),
      ],
    ),
  );
}

/// Quién hay cerca, en una línea sobre el mapa. Al tocarla sube la hoja con los detalles.
class PildoraCerca extends StatelessWidget {
  const new({
    required this.texto,
    required this.icono,
    required this.alPulsar,
    super.key,
  });

  final String texto;
  final IconData icono;
  final VoidCallback alPulsar;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    final radio = BorderRadius.circular(Medidas.radioPildora);
    return Semantics(
      button: true,
      hint: 'Ver los detalles',
      child: Material(
        color: p.vidrio,
        shape: RoundedRectangleBorder(
          borderRadius: radio,
          side: BorderSide(color: p.borde),
        ),
        child: InkWell(
          borderRadius: radio,
          onTap: alPulsar,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: Medidas.altoToque),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: Medidas.m),
              // Una sola línea: con letra muy grande se ajusta al ancho en vez de tapar el mapa.
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(icono, size: 20, color: p.exito),
                    const SizedBox(width: Medidas.s),
                    Text(
                      texto,
                      maxLines: 1,
                      style: TextStyle(
                        fontSize: Letra.pequeno,
                        fontWeight: FontWeight.w600,
                        color: p.texto,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// En lugar del mapa, mientras no se sabe dónde está el usuario. El motivo lo cuenta la hoja.
class _SinSitio extends StatelessWidget {
  const new({required this.sinGps});

  final bool sinGps;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    return ColoredBox(
      color: p.mapa,
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: Medidas.l),
          child: Column(
            children: [
              Icon(
                sinGps ? Icons.gps_off : Icons.my_location,
                size: 40,
                color: p.tenue,
              ),
              const SizedBox(height: Medidas.s),
              Text(
                sinGps
                    ? 'Sin tu ubicación no podemos centrar el mapa'
                    : 'Buscando dónde estás…',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: Letra.cuerpo,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
