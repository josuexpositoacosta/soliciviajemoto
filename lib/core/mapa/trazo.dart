import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';
import 'package:maplibre/maplibre.dart' as ml;
import 'package:soliciviajemoto/core/theme/tema.dart';

/// Un camino pintado en el mapa: lo recorrido, apagado; lo que falta, en turquesa.
@immutable
class TrazoMapa {
  const new({required this.todo, required this.falta, this.recta = false});

  /// El camino entero. La misma lista mientras no cambie el camino: así no se vuelve a mandar al mapa.
  final List<LatLng> todo;

  /// Desde donde va hasta el final.
  final List<LatLng> falta;

  /// No es un camino, es la línea recta: va a trazos.
  final bool recta;

  static const ancho = 6.0;
  static const anchoBorde = 10.0;
}

/// El [trazo] dentro de MapLibre, bajo los nombres de las calles. Lo pinta el mapa, no Flutter: moverlo no cuesta nada, y
/// al avanzar solo se cambia la línea.
class CapaTrazo extends StatefulWidget {
  const new(this.trazo, {super.key});

  final ValueListenable<TrazoMapa?> trazo;

  @override
  State<CapaTrazo> createState() => _CapaTrazoState();
}

class _CapaTrazoState extends State<CapaTrazo> {
  List<LatLng>? _todo;
  List<ml.Feature<ml.LineString>> _linea = const [];

  static List<ml.Feature<ml.LineString>> _de(List<LatLng> puntos) => [
    if (puntos.length > 1)
      ml.Feature(
        geometry: ml.LineString.from([
          for (final p in puntos)
            ml.Geographic(lon: p.longitude, lat: p.latitude),
        ]),
      ),
  ];

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    return ValueListenableBuilder(
      valueListenable: widget.trazo,
      builder: (context, t, _) {
        if (t == null) return const ml.MapChild();
        if (!identical(t.todo, _todo)) {
          _todo = t.todo;
          _linea = _de(t.todo);
        }
        final falta = _de(t.falta);
        const bajoLosNombres = ml.LayerAnchor.belowLabels();
        return ml.MapChild(
          layers: [
            if (t.recta)
              ml.PolylineLayer(
                id: 'camino-recta',
                anchor: bajoLosNombres,
                polylines: falta,
                color: ml.Expression.literal(p.acento),
                width: const ml.Expression.literal(4),
                dashArray: const ml.Expression.literal([2, 1.5]),
              )
            else ...[
              ml.PolylineLayer(
                id: 'camino-hecho',
                anchor: bajoLosNombres,
                polylines: _linea,
                color: ml.Expression.literal(p.tenue),
                opacity: const ml.Expression.literal(0.6),
                width: const ml.Expression.literal(TrazoMapa.ancho),
              ),
              ml.PolylineLayer(
                id: 'camino-borde',
                anchor: bajoLosNombres,
                polylines: falta,
                color: const ml.Expression.literal(Colores.blanco),
                width: const ml.Expression.literal(TrazoMapa.anchoBorde),
              ),
              ml.PolylineLayer(
                id: 'camino',
                anchor: bajoLosNombres,
                polylines: falta,
                color: ml.Expression.literal(p.acento),
                width: const ml.Expression.literal(TrazoMapa.ancho),
              ),
            ],
          ],
        );
      },
    );
  }
}
