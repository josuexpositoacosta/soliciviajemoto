import 'package:flutter/material.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/lista_por_partes.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/features/cerca/cerca.dart';
import 'package:soliciviajemoto/features/inicio/resumen_cerca.dart';

/// Los conductores cerca, en filas. Es un sliver: va en unas `FilasDeHoja`. Tocar una lleva a él en el mapa; la del último que se eligió queda marcada.
class ListaCerca extends StatefulWidget {
  const new({
    required this.conductores,
    required this.elegido,
    required this.alElegir,
    super.key,
    this.claveElegido,
  });

  final List<ConductorCerca> conductores;
  final ConductorCerca? elegido;
  final ValueChanged<ConductorCerca> alElegir;

  /// La lleva la fila marcada, para poder desplazarse hasta ella.
  final GlobalKey? claveElegido;

  @override
  State<ListaCerca> createState() => _ListaCercaState();
}

class _ListaCercaState extends State<ListaCerca> {
  /// En una ciudad puede haber 60: de entrada, los primeros.
  static const _tanda = 10;
  int _tope = _tanda;

  @override
  Widget build(BuildContext context) {
    final todos = widget.conductores;
    final marcada = todos.indexWhere((c) => c.indice == widget.elegido?.indice);
    final n = [
      todos.length,
      if (marcada < _tope) _tope else marcada + 1,
    ].reduce((a, b) => a < b ? a : b);
    return ListaPorPartes<ConductorCerca>(
      filas: todos.sublist(0, n),
      clave: (c) => c.indice,
      separador: const Divider(height: 1),
      fila: (context, c, i) => i == marcada
          ? KeyedSubtree(
              key: widget.claveElegido,
              child: _fila(context, i, c, marcada: true),
            )
          : _fila(context, i, c, marcada: false),
      fin: n == todos.length
          ? null
          : Padding(
              padding: const EdgeInsets.only(top: Medidas.s),
              child: Boton(
                key: const Key('ver-mas'),
                texto: 'Ver ${todos.length - n} más',
                tipo: TipoBoton.tonal,
                alto: Medidas.altoToque,
                alPulsar: () => setState(() => _tope = n + _tanda),
              ),
            ),
    );
  }

  Widget _fila(
    BuildContext context,
    int i,
    ConductorCerca c, {
    required bool marcada,
  }) {
    final p = Paleta.de(context);
    final t = c.transporte;
    final ficha = c.ficha;
    final haceRato = c.estado == EdadPosicion.haceRato;
    final radio = BorderRadius.circular(Medidas.radioControl);
    final tenue = TextStyle(fontSize: Letra.pequeno, color: p.tenue);
    return Material(
      key: marcada ? const Key('fila-marcada') : null,
      color: p.superficie,
      shape: RoundedRectangleBorder(
        borderRadius: radio,
        side: marcada ? BorderSide(color: p.acento, width: 2) : BorderSide.none,
      ),
      child: Semantics(
        button: true,
        selected: marcada,
        hint: 'Verlo en el mapa',
        child: InkWell(
          key: Key('cerca-$i'),
          borderRadius: radio,
          onTap: () => widget.alElegir(c),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: Medidas.altoControl),
            child: Padding(
              padding: const EdgeInsets.all(Medidas.s),
              child: Row(
                children: [
                  IconoCirculo(
                    icono: t.tipo.icono,
                    tono: haceRato ? Tono.neutro : Tono.exito,
                  ),
                  const SizedBox(width: Medidas.sm),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          ficha?.nombre ?? t.tipo.nombre,
                          style: TextStyle(
                            fontSize: Letra.cuerpo,
                            fontWeight: FontWeight.w700,
                            color: haceRato ? p.tenue : p.texto,
                          ),
                        ),
                        const SizedBox(height: Medidas.xxs),
                        if (ficha != null)
                          Text(
                            [
                              ficha.tipo.nombre,
                              ?ficha.marca,
                              ?ficha.color?.toLowerCase(),
                            ].join(' · '),
                            style: tenue,
                          ),
                        Text(
                          '${mayuscula(aUnos(t.distancia))} · ${haceVisto(c)}',
                          style: tenue,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: Medidas.s),
                  Icon(
                    marcada ? Icons.check_circle : Icons.chevron_right,
                    color: marcada ? p.acento : p.tenue,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
