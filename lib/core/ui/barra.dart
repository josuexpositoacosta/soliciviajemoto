import 'package:flutter/material.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';

/// Un destino de la barra inferior.
class Destino {
  const new(this.icono, this.texto);

  final IconData icono;
  final String texto;
}

/// «Barra inferior» del diseño: 3 destinos, el elegido con píldora amarilla detrás del icono.
class BarraInferior extends StatelessWidget {
  const new({
    required this.destinos,
    required this.elegido,
    required this.alElegir,
    super.key,
  });

  final List<Destino> destinos;
  final int elegido;
  final ValueChanged<int> alElegir;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: p.superficie,
        border: Border(top: BorderSide(color: p.borde)),
      ),
      child: SafeArea(
        top: false,
        child: Row(
          children: [
            for (final (i, d) in destinos.indexed)
              Expanded(
                child: Semantics(
                  selected: i == elegido,
                  button: true,
                  child: InkWell(
                    key: Key('destino-$i'),
                    onTap: () => alElegir(i),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 64),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          vertical: Medidas.s,
                        ),
                        child: Column(
                          // Solo lo que mide: si no, la barra se come toda la pantalla.
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            AnimatedContainer(
                              duration: const Duration(milliseconds: 180),
                              width: 60,
                              height: 32,
                              decoration: BoxDecoration(
                                color: i == elegido
                                    ? Colores.primario
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(
                                  Medidas.radioPildora,
                                ),
                              ),
                              child: Icon(
                                d.icono,
                                size: 22,
                                color: i == elegido
                                    ? Colores.sobrePrimario
                                    : p.tenue,
                              ),
                            ),
                            const SizedBox(height: Medidas.xs),
                            Text(
                              d.texto,
                              textAlign: TextAlign.center,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: Letra.mini,
                                fontWeight: i == elegido
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                                color: i == elegido ? p.texto : p.tenue,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// «Indicador» del diseño: cifra grande y qué es.
class Indicador extends StatelessWidget {
  const new({required this.valor, required this.etiqueta, super.key});

  final String valor;
  final String etiqueta;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    return Container(
      padding: const EdgeInsets.all(Medidas.m),
      decoration: BoxDecoration(
        color: p.superficie,
        borderRadius: BorderRadius.circular(Medidas.radioTarjeta),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            valor,
            style: Letra.titular(Letra.subtitulo, color: p.texto, espaciado: 0),
          ),
          const SizedBox(height: Medidas.xs),
          Text(
            etiqueta,
            style: TextStyle(fontSize: Letra.mini, color: p.tenue),
          ),
        ],
      ),
    );
  }
}

/// Saludo según la hora del teléfono.
String saludo([DateTime? ahora]) {
  final h = (ahora ?? DateTime.now()).hour;
  return h < 6
      ? 'Buenas noches'
      : h < 12
      ? 'Buenos días'
      : h < 20
      ? 'Buenas tardes'
      : 'Buenas noches';
}
