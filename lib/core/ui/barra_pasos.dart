import 'package:flutter/material.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';

/// Barra para elegir uno de varios pasos (una distancia, un precio…). Se arrastra o se toca, y a los lados lleva un botón
/// de menos y otro de más: sirven a quien no acierta arrastrando. El valor se lee siempre encima.
class BarraPasos extends StatelessWidget {
  const new({
    required this.etiqueta,
    required this.textos,
    required this.paso,
    required this.alCambiar,
    super.key,
    this.menos = 'Menos',
    this.mas = 'Más',
  });

  /// Qué se elige: «Distancia».
  final String etiqueta;

  /// Lo que se lee en cada paso, de menos a más. Dos como mínimo.
  final List<String> textos;

  /// Cuál está puesto, desde 0.
  final int paso;
  final ValueChanged<int> alCambiar;

  /// Lo que hacen los botones, para el lector de pantalla.
  final String menos;
  final String mas;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    final ultimo = textos.length - 1;
    Widget boton(IconData icono, String que, int a, String clave) {
      final puede = a >= 0 && a <= ultimo;
      return Opacity(
        opacity: puede ? 1 : 0.4,
        child: BotonRedondo(
          key: Key(clave),
          icono: icono,
          descripcion: puede ? '$que: ${textos[a]}' : que,
          alPulsar: puede ? () => alCambiar(a) : null,
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // La barra ya lo dice.
        ExcludeSemantics(
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: Medidas.s,
            children: [
              Text(
                etiqueta,
                style: TextStyle(
                  fontSize: Letra.pequeno,
                  fontWeight: FontWeight.w600,
                  color: p.tenue,
                ),
              ),
              Text(
                textos[paso],
                key: const Key('valor-barra'),
                style: Letra.titular(Letra.grande, color: p.texto),
              ),
            ],
          ),
        ),
        const SizedBox(height: Medidas.xs),
        Row(
          children: [
            boton(Icons.remove, menos, paso - 1, 'barra-menos'),
            Expanded(
              child: SliderTheme(
                data: SliderThemeData(
                  trackHeight: 8,
                  activeTrackColor: p.acento,
                  inactiveTrackColor: p.superficieAlta,
                  thumbColor: p.acento,
                  overlayColor: p.acentoSuave,
                  activeTickMarkColor: p.superficie,
                  inactiveTickMarkColor: p.tenue,
                  // Con el halo, 56 dp que se pueden coger.
                  thumbShape: const RoundSliderThumbShape(
                    enabledThumbRadius: 14,
                  ),
                  overlayShape: const RoundSliderOverlayShape(
                    overlayRadius: 28,
                  ),
                  showValueIndicator: ShowValueIndicator.never,
                ),
                child: MergeSemantics(
                  child: Semantics(
                    label: etiqueta,
                    child: Slider(
                      max: ultimo.toDouble(),
                      divisions: ultimo,
                      value: paso.toDouble(),
                      semanticFormatterCallback: (v) => textos[v.round()],
                      onChanged: (v) {
                        if (v.round() != paso) alCambiar(v.round());
                      },
                    ),
                  ),
                ),
              ),
            ),
            boton(Icons.add, mas, paso + 1, 'barra-mas'),
          ],
        ),
      ],
    );
  }
}
