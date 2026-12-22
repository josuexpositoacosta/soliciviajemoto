import 'package:flutter/material.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/features/inicio/cercania.dart';
import 'package:soliciviajemoto/features/inicio/resumen_cerca.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart';

/// Los transportes cerca, en filas. Tocar una la resalta y enseña lo que se sabe de él.
class ListaCerca extends StatelessWidget {
  const new({
    required this.transportes,
    required this.edad,
    required this.elegido,
    required this.alElegir,
    required this.alVerEnMapa,
    super.key,
  });

  final List<TransporteEnMapa> transportes;

  /// Cuánto hace que se consultaron.
  final Duration edad;
  final TransporteEnMapa? elegido;

  /// null al volver a tocar el elegido.
  final ValueChanged<TransporteEnMapa?> alElegir;
  final VoidCallback alVerEnMapa;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final (i, t) in transportes.indexed) ...[
        if (i > 0) const SizedBox(height: Medidas.s),
        _fila(context, i, t),
      ],
    ],
  );

  Widget _fila(BuildContext context, int i, TransporteEnMapa t) {
    final p = Paleta.de(context);
    final abierta = identical(t, elegido);
    final radio = BorderRadius.circular(Medidas.radioControl);
    return Material(
      color: p.superficieAlta,
      shape: RoundedRectangleBorder(
        borderRadius: radio,
        side: BorderSide(
          color: abierta ? p.acento : p.superficieAlta,
          width: 2,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            button: true,
            selected: abierta,
            child: InkWell(
              key: Key('cerca-$i'),
              borderRadius: radio,
              onTap: () => alElegir(abierta ? null : t),
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  minHeight: Medidas.altoControl,
                ),
                child: Padding(
                  padding: const EdgeInsets.all(Medidas.s),
                  child: Row(
                    children: [
                      IconoCirculo(icono: t.tipo.icono, tono: Tono.exito),
                      const SizedBox(width: Medidas.sm),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              t.tipo.nombre,
                              style: const TextStyle(
                                fontSize: Letra.cuerpo,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: Medidas.xxs),
                            Text(
                              '${mayuscula(aUnos(t.distancia))} · ${haceVisto(t, edad)}',
                              style: TextStyle(
                                fontSize: Letra.pequeno,
                                color: p.tenue,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Icon(
                        abierta ? Icons.expand_less : Icons.expand_more,
                        color: p.tenue,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (abierta)
            Padding(
              key: const Key('detalle-fila'),
              padding: const EdgeInsets.fromLTRB(
                Medidas.sm,
                Medidas.xs,
                Medidas.sm,
                Medidas.s,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Nota(
                    texto:
                        'Tardaría unos ${t.minutos} min en llegar. Sabrás quién es cuando te mande su precio.',
                    icono: Icons.schedule,
                  ),
                  EnlaceAccion(
                    key: const Key('ver-en-mapa'),
                    texto: 'Verlo en el mapa',
                    icono: Icons.map,
                    alPulsar: alVerEnMapa,
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
