import 'package:flutter/material.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart';

/// Las filas de una lista que puede crecer. Es un sliver: va en un [CustomScrollView] (o en `PantallaConPie.porPartes`),
/// con lo de arriba y lo de abajo en otros slivers. Nunca dentro de otra lista.
///
/// - Solo construye las filas que se ven y unas pocas más.
/// - Al acercarse al final pide [pedirMas] con la última fila («lo que sigue a esta»), una vez por fila y solo con la
///   pantalla delante. Si falla, [fallo] deja «Reintentar» debajo de lo ya cargado y no vuelve a pedir solo.
/// - Sin [filas] enseña [mientras]; sin ninguna, [vacio]; cuando no hay más, [fin].
/// - La posición la guarda quien desplaza: mientras siga en el árbol (otra pestaña, otra pantalla encima), no se pierde.
class ListaPorPartes<T> extends StatefulWidget {
  const new({
    required this.filas,
    required this.fila,
    super.key,
    this.clave,
    this.separador,
    this.tarjeta,
    this.hayMas = false,
    this.pedirMas,
    this.pidiendoMas = false,
    this.refrescando = false,
    this.fallo,
    this.mientras,
    this.vacio,
    this.fin,
  });

  /// null = aún no se saben.
  final List<T>? filas;
  final Widget Function(BuildContext context, T fila, int i) fila;

  /// Lo que identifica a una fila, sin repetirse: con ella no pierde su estado si entra otra delante.
  final Object Function(T fila)? clave;

  /// Entre una fila y la siguiente.
  final Widget? separador;

  /// Con él, las filas van dentro de una tarjeta, con este margen por dentro.
  final EdgeInsets? tarjeta;

  /// Quedan otras después de la última.
  final bool hayMas;

  /// Pide las que siguen a [ultima].
  final void Function(T ultima)? pedirMas;

  /// Se están pidiendo las siguientes.
  final bool pidiendoMas;

  /// Se está volviendo a pedir desde el principio: mientras, no se piden las siguientes.
  final bool refrescando;

  /// Por qué no llegaron las siguientes.
  final String? fallo;

  final Widget? mientras;
  final Widget? vacio;

  /// Debajo de la última, cuando no hay más.
  final Widget? fin;

  /// Cuántas antes del final se piden las siguientes.
  static const cerca = 3;

  @override
  State<ListaPorPartes<T>> createState() => _ListaPorPartesState<T>();
}

class _ListaPorPartesState<T> extends State<ListaPorPartes<T>> {
  /// La fila tras la que ya se pidió.
  Object? _pedidaTras;

  @override
  void didUpdateWidget(ListaPorPartes<T> antes) {
    super.didUpdateWidget(antes);
    // Lo de antes pudo quedarse sin atender mientras se refrescaba.
    if (antes.refrescando && !widget.refrescando) _pedidaTras = null;
  }

  void _quizaPedir(T ultima) {
    final w = widget;
    if (!w.hayMas || w.pedirMas == null || w.fallo != null) return;
    if (w.pidiendoMas || w.refrescando) return;
    final marca = w.clave?.call(ultima) ?? ultima as Object;
    if (marca == _pedidaTras) return;
    _pedidaTras = marca;
    // Fuera de la construcción: cambia el estado.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.pedirMas?.call(ultima);
    });
  }

  @override
  Widget build(BuildContext context) {
    final filas = widget.filas;
    if (filas == null) return SliverToBoxAdapter(child: widget.mientras);
    if (filas.isEmpty) return SliverToBoxAdapter(child: widget.vacio);
    // Tapada por otra pestaña (IndexedStack) o por otra pantalla encima no pide nada.
    final delante =
        Visibility.of(context) && TickerMode.valuesOf(context).enabled;
    final clave = widget.clave;
    Widget lista = SliverList(
      delegate: SliverChildBuilderDelegate(
        (context, i) {
          if (delante && i >= filas.length - ListaPorPartes.cerca) {
            _quizaPedir(filas.last);
          }
          var hijo = widget.fila(context, filas[i], i);
          // La tinta del toque, encima de la tarjeta y no debajo.
          if (widget.tarjeta != null) {
            hijo = Material(type: MaterialType.transparency, child: hijo);
          }
          if (widget.separador case final separador? when i > 0) {
            hijo = Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [separador, hijo],
            );
          }
          return clave == null
              ? hijo
              : KeyedSubtree(
                  key: ValueKey<Object>(clave(filas[i])),
                  child: hijo,
                );
        },
        childCount: filas.length,
        findChildIndexCallback: clave == null
            ? null
            : (k) {
                final valor = (k as ValueKey<Object>).value;
                final i = filas.indexWhere((f) => clave(f) == valor);
                return i < 0 ? null : i;
              },
      ),
    );
    if (widget.tarjeta case final relleno?) {
      lista = DecoratedSliver(
        decoration: BoxDecoration(
          color: Paleta.de(context).superficie,
          borderRadius: BorderRadius.circular(Medidas.radioTarjeta),
        ),
        sliver: SliverPadding(padding: relleno, sliver: lista),
      );
    }
    return SliverMainAxisGroup(
      slivers: [
        lista,
        SliverToBoxAdapter(child: _cola(filas.last)),
      ],
    );
  }

  Widget? _cola(T ultima) {
    if (widget.fallo case final fallo?) {
      return Padding(
        padding: const EdgeInsets.only(top: Medidas.sm, bottom: Medidas.sm),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Nota(
              key: const Key('fallo-mas'),
              texto: fallo,
              icono: Icons.error,
              tono: TonoNota.aviso,
            ),
            const SizedBox(height: Medidas.s),
            Align(
              alignment: Alignment.centerLeft,
              child: ChipOpcion(
                key: const Key('reintentar-mas'),
                texto: 'Reintentar',
                icono: Icons.refresh,
                seleccionado: false,
                alPulsar: () => widget.pedirMas?.call(ultima),
              ),
            ),
          ],
        ),
      );
    }
    if (widget.pidiendoMas) {
      return const Padding(
        padding: EdgeInsets.all(Medidas.m),
        child: Center(
          child: CircularProgressIndicator(semanticsLabel: 'Buscando más'),
        ),
      );
    }
    return widget.hayMas ? null : widget.fin;
  }
}
