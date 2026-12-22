import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/core/mapa/mapa_cuba.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/viaje.dart';
import 'package:soliciviajemoto/features/inicio/cercania.dart';
import 'package:soliciviajemoto/features/inicio/resumen_cerca.dart';

/// Mapa del inicio del cliente: él, los transportes libres y el punto que toque. Solo se construye si se ve.
class MapaCerca extends StatefulWidget {
  const new({
    required this.yo,
    required this.transportes,
    required this.edad,
    required this.control,
    required this.alTocar,
    required this.alElegir,
    super.key,
    this.punto,
    this.elegido,
    this.sinGps = false,
  });

  /// null mientras no hay GPS: no se enseña un sitio que no es el suyo.
  final LatLng? yo;
  final List<TransporteEnMapa> transportes;

  /// Cuánto hace que se consultaron.
  final Duration edad;
  final ControlMapa control;

  /// Tocó el mapa fuera de los marcadores.
  final ValueChanged<LatLng> alTocar;
  final ValueChanged<TransporteEnMapa> alElegir;

  /// El punto que tocó, con su pin.
  final LatLng? punto;
  final TransporteEnMapa? elegido;

  /// No se pudo saber dónde está (si no, se está buscando).
  final bool sinGps;

  @override
  State<MapaCerca> createState() => _MapaCercaState();
}

class _MapaCercaState extends State<MapaCerca> {
  @override
  void didUpdateWidget(MapaCerca anterior) {
    super.didUpdateWidget(anterior);
    // Con algo elegido, moverlo lo sacaría de la vista.
    if (widget.yo == anterior.yo ||
        widget.punto != null ||
        widget.elegido != null) {
      return;
    }
    // Mover el mapa avisa a otros widgets: no se puede mientras se construyen.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final yo = widget.yo;
      if (mounted && yo != null) {
        widget.control.mover(yo, zoom: MapaCuba.zoomInicial);
      }
    });
  }

  /// Los que no se ven hace rato van atenuados: puede que ya no estén ahí.
  MarcadorMapa _marcador(TransporteEnMapa t) {
    final visto = vistoTexto(t, widget.edad);
    final elegido = identical(t, widget.elegido);
    final marcador = MarcadorTransporte(icono: t.tipo.icono);
    return MarcadorMapa(
      punto: t.punto,
      tamano: Size.square(elegido ? 60 : Medidas.altoToque),
      hijo: Semantics(
        // Cada uno se lee por separado, no todos seguidos.
        container: true,
        button: true,
        selected: elegido,
        label: [t.tipo.nombre, aUnos(t.distancia), ?visto].join(', '),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => widget.alElegir(t),
          child: Center(
            child: elegido
                ? _Anillo(child: marcador)
                : Opacity(opacity: visto == null ? 1 : 0.55, child: marcador),
          ),
        ),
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
      marcadoresTocables: true,
      alTocar: widget.alTocar,
      marcadores: [
        for (final t in widget.transportes)
          if (!identical(t, widget.elegido)) _marcador(t),
        // El elegido, por encima de los demás.
        if (widget.elegido case final t?) _marcador(t),
        // Tocar aquí es tocar lo que hay debajo.
        MarcadorMapa(
          punto: yo,
          tamano: const Size(72, 112),
          hijo: const IgnorePointer(child: _Tu()),
        ),
        if (widget.punto case final punto?)
          MarcadorMapa(
            punto: punto,
            tamano: const Size(40, 64),
            alineacion: Alignment.bottomCenter,
            hijo: IgnorePointer(
              child: Semantics(
                container: true,
                label: 'Punto elegido',
                child: const PinRecogida(key: Key('pin-punto')),
              ),
            ),
          ),
      ],
    );
  }
}

/// «Tú» con su nombre: no se confunde con un conductor. El punto queda en el centro.
class _Tu extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    return Semantics(
      container: true,
      label: 'Tú estás aquí',
      excludeSemantics: true,
      child: Stack(
        alignment: Alignment.center,
        children: [
          const MarcadorYo(),
          Align(
            alignment: Alignment.bottomCenter,
            child: SizedBox(
              height: 32,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.topCenter,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: Medidas.s,
                    vertical: Medidas.xxs,
                  ),
                  decoration: BoxDecoration(
                    color: p.superficie,
                    borderRadius: BorderRadius.circular(Medidas.radioPildora),
                    boxShadow: p.sombraElevada,
                  ),
                  child: Text(
                    'Tú',
                    style: TextStyle(
                      fontSize: Letra.pequeno,
                      fontWeight: FontWeight.w700,
                      color: p.acento,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Alrededor del transporte elegido: se nota por el tamaño, no solo por el color.
class _Anillo extends StatelessWidget {
  const new({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    return Container(
      key: const Key('transporte-elegido'),
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: p.superficie,
        border: Border.all(color: p.acento, width: 4),
      ),
      child: child,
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

/// Una línea sobre el mapa que se toca: quién hay cerca, o la pista de la primera vez.
class PildoraMapa extends StatelessWidget {
  const new({
    required this.texto,
    required this.icono,
    required this.alPulsar,
    required this.ayuda,
    super.key,
    this.cerrable = false,
  });

  final String texto;
  final IconData icono;
  final VoidCallback alPulsar;

  /// Qué pasa al tocarla, para el lector de pantalla.
  final String ayuda;

  /// Con una X: tocarla la quita.
  final bool cerrable;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    final radio = BorderRadius.circular(Medidas.radioPildora);
    return Semantics(
      button: true,
      hint: ayuda,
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
                    if (cerrable) ...[
                      const SizedBox(width: Medidas.s),
                      Icon(Icons.close, size: 20, color: p.tenue),
                    ],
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
