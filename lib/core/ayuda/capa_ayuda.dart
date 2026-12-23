import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:soliciviajemoto/core/ayuda/buscar_parte.dart';
import 'package:soliciviajemoto/core/ayuda/pasos.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';

/// Enseña el recorrido de [guia] encima de la pantalla de [context]. Es una ruta aparte: «Atrás» cierra el recorrido y no
/// la pantalla, y lo de debajo no se puede tocar. Al cerrarlo, las listas vuelven a donde estaban.
///
/// false si no hay en pantalla ninguna de sus partes. Con [cerrarSi] se quita solo cuando pase a ser verdad.
Future<bool> mostrarAyuda(
  BuildContext context,
  GuiaAyuda guia, {
  bool Function()? cerrarSi,
}) async {
  final raiz = ModalRoute.of(context)?.subtreeContext;
  if (raiz == null) return false;
  final pasos = [
    for (final paso in guia.pasos)
      if (buscarParte(raiz, paso.parte) != null) paso,
  ];
  if (pasos.isEmpty) return false;
  final antes = <ScrollPosition, double>{};
  final duracion = MediaQuery.disableAnimationsOf(context)
      ? Duration.zero
      : const Duration(milliseconds: 150);
  // Ruta emergente: las pantallas que se van solas cierran antes lo que tengan encima («popUntil»), también esto.
  await Navigator.of(context, rootNavigator: true).push<void>(
    RawDialogRoute(
      barrierDismissible: false,
      barrierColor: null,
      transitionDuration: duracion,
      pageBuilder: (_, _, _) => _CapaAyuda(
        raiz: raiz,
        pasos: pasos,
        antes: antes,
        cerrarSi: cerrarSi,
      ),
      transitionBuilder: (_, animacion, _, hijo) =>
          FadeTransition(opacity: animacion, child: hijo),
    ),
  );
  for (final MapEntry(key: lista, value: sitio) in antes.entries) {
    if (lista.context.notificationContext?.mounted ?? false) {
      lista.jumpTo(sitio);
    }
  }
  return true;
}

class _CapaAyuda extends StatefulWidget {
  const new({
    required this.raiz,
    required this.pasos,
    required this.antes,
    required this.cerrarSi,
  });

  final BuildContext raiz;

  /// Los que tenían su parte en pantalla al abrirlo.
  final List<PasoAyuda> pasos;

  /// Dónde estaba cada lista que hubo que desplazar.
  final Map<ScrollPosition, double> antes;
  final bool Function()? cerrarSi;

  @override
  State<_CapaAyuda> createState() => _CapaAyudaState();
}

class _CapaAyudaState extends State<_CapaAyuda> {
  late final List<PasoAyuda> _pasos = [...widget.pasos];
  int _i = 0;

  /// Lo que se deja ver; null mientras se mide.
  Rect? _hueco;
  bool _cerrando = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _ir(0);
      _vigilar();
    });
  }

  /// Tras cada dibujado, porque la pantalla de debajo puede cambiar. No pide dibujar: no gasta nada en reposo.
  void _vigilar() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!mounted || _cerrando) return;
    if (widget.cerrarSi?.call() ?? false) return _cerrar();
    _medir();
    _vigilar();
  });

  void _cerrar() {
    if (_cerrando) return;
    _cerrando = true;
    Navigator.of(context).pop();
  }

  /// Va al paso [i] y lo pone a la vista. El que ya no tiene su parte se quita.
  void _ir(int i, {int sentido = 1}) {
    var n = i;
    Element? parte;
    while (_pasos.isNotEmpty) {
      n = n.clamp(0, _pasos.length - 1);
      parte = widget.raiz.mounted
          ? buscarParte(widget.raiz, _pasos[n].parte)
          : null;
      if (parte != null) break;
      _pasos.removeAt(n);
      if (sentido < 0) n--;
    }
    if (parte == null) return _cerrar();
    _aLaVista(parte);
    setState(() {
      _i = n;
      _hueco = null;
    });
  }

  void _aLaVista(Element parte) {
    for (
      var lista = Scrollable.maybeOf(parte);
      lista != null;
      lista = Scrollable.maybeOf(lista.context)
    ) {
      widget.antes.putIfAbsent(lista.position, () => lista!.position.pixels);
    }
    // Las dos: solo se mueve si queda por debajo o por encima.
    for (final regla in [
      ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      ScrollPositionAlignmentPolicy.keepVisibleAtStart,
    ]) {
      Scrollable.ensureVisible(parte, alignmentPolicy: regla).ignore();
    }
  }

  void _medir() {
    if (_pasos.isEmpty) return;
    // La pantalla que explicaba ya no está.
    if (!widget.raiz.mounted) return _cerrar();
    final parte = buscarParte(widget.raiz, _pasos[_i].parte);
    final caja = parte?.findRenderObject();
    final yo = context.findRenderObject();
    if (caja is! RenderBox || yo is! RenderBox) {
      return _ir(_i);
    }
    final entero = MatrixUtils.transformRect(
      caja.getTransformTo(null),
      Offset.zero & caja.size,
    ).shift(-yo.localToGlobal(Offset.zero));
    final visto = entero.inflate(6).intersect(Offset.zero & yo.size);
    final hueco = visto.isEmpty ? null : visto;
    if (hueco != _hueco) setState(() => _hueco = hueco);
  }

  @override
  Widget build(BuildContext context) {
    if (_pasos.isEmpty) return const SizedBox.shrink();
    final margen = MediaQuery.paddingOf(context);
    return Semantics(
      scopesRoute: true,
      namesRoute: true,
      explicitChildNodes: true,
      label: 'Ayuda',
      child: Material(
        type: MaterialType.transparency,
        child: Stack(
          children: [
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                // Tocar fuera no hace nada: ni se cierra ni llega abajo.
                onTap: () {},
                excludeFromSemantics: true,
                child: CustomPaint(painter: _Sombra(_hueco)),
              ),
            ),
            Positioned.fill(
              child: CustomSingleChildLayout(
                delegate: _Sitio(
                  _hueco,
                  margen,
                  MediaQuery.textScalerOf(context).scale(10) / 10,
                ),
                child: _Globo(
                  paso: _pasos[_i],
                  numero: _i + 1,
                  total: _pasos.length,
                  alSeguir: _i + 1 < _pasos.length
                      ? () => _ir(_i + 1)
                      : _cerrar,
                  alVolver: _i > 0 ? () => _ir(_i - 1, sentido: -1) : null,
                  alSalir: _cerrar,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Oscurece todo menos [hueco], que lleva un borde de marca.
class _Sombra extends CustomPainter {
  const new(this.hueco);

  final Rect? hueco;

  @override
  void paint(Canvas canvas, Size size) {
    final velo = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & size);
    final claro = switch (hueco) {
      final h? => RRect.fromRectAndRadius(
        h,
        const Radius.circular(Medidas.radioControl),
      ),
      null => null,
    };
    if (claro != null) velo.addRRect(claro);
    canvas.drawPath(velo, Paint()..color = const Color(0xB8000000));
    if (claro != null) {
      canvas.drawRRect(
        claro,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..color = Colores.primario,
      );
    }
  }

  @override
  bool shouldRepaint(_Sombra anterior) => anterior.hueco != hueco;
}

/// Pone el globo debajo de la parte señalada, encima o, si no cabe en ninguno, en el borde con más sitio.
class _Sitio extends SingleChildLayoutDelegate {
  const new(this.hueco, this.margen, this.escala);

  final Rect? hueco;
  final EdgeInsets margen;
  final double escala;

  static const _aire = Medidas.sm;

  double _arriba(Rect h) => h.top - _aire - margen.top - _aire;

  double _abajo(Rect h, double alto) =>
      alto - margen.bottom - _aire - h.bottom - _aire;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    final ancho = math.min(
      constraints.maxWidth - margen.horizontal - 2 * Medidas.m,
      Medidas.anchoMaximo,
    );
    final todo = constraints.maxHeight - margen.vertical - 2 * _aire;
    final h = hueco;
    // Con muy poco sitio se prefiere tapar algo de la parte a no poder leer.
    final minimo = math.min(todo, 200 + 90 * escala);
    return BoxConstraints(
      minWidth: ancho,
      maxWidth: ancho,
      maxHeight: h == null
          ? todo
          : math.max(
              minimo,
              math.max(_arriba(h), _abajo(h, constraints.maxHeight)),
            ),
    );
  }

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final x = (size.width - childSize.width) / 2;
    final primero = margen.top + _aire;
    final ultimo = size.height - margen.bottom - _aire - childSize.height;
    final h = hueco;
    if (h == null) return Offset(x, (size.height - childSize.height) / 2);
    final y = childSize.height <= _abajo(h, size.height)
        ? h.bottom + _aire
        : childSize.height <= _arriba(h)
        ? h.top - _aire - childSize.height
        : _abajo(h, size.height) >= _arriba(h)
        ? ultimo
        : primero;
    return Offset(x, y);
  }

  @override
  bool shouldRelayout(_Sitio anterior) =>
      anterior.hueco != hueco ||
      anterior.margen != margen ||
      anterior.escala != escala;
}

class _Globo extends StatelessWidget {
  const new({
    required this.paso,
    required this.numero,
    required this.total,
    required this.alSeguir,
    required this.alVolver,
    required this.alSalir,
  });

  final PasoAyuda paso;
  final int numero;
  final int total;
  final VoidCallback alSeguir;

  /// null en el primero.
  final VoidCallback? alVolver;
  final VoidCallback alSalir;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    final escala = MediaQuery.textScalerOf(context).scale(10) / 10;
    final cabeza = Row(
      children: [
        Expanded(
          // Lo dice el paso entero.
          child: ExcludeSemantics(
            child: Text(
              '$numero de $total',
              style: TextStyle(fontSize: Letra.pequeno, color: p.tenue),
            ),
          ),
        ),
        TextButton(
          key: const Key('ayuda-salir'),
          style: TextButton.styleFrom(
            minimumSize: const Size.square(Medidas.altoToque),
          ),
          onPressed: alSalir,
          child: const Text('Salir'),
        ),
      ],
    );
    final dicho = Semantics(
      key: const Key('ayuda-paso'),
      container: true,
      liveRegion: true,
      label: 'Paso $numero de $total. ${paso.titulo}. ${paso.texto}',
      child: ExcludeSemantics(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(paso.titulo, style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: Medidas.xs),
            Text(
              paso.texto,
              style: TextStyle(fontSize: Letra.cuerpo, color: p.texto),
            ),
          ],
        ),
      ),
    );
    final seguir = Boton(
      key: const Key('ayuda-siguiente'),
      texto: numero < total ? 'Siguiente' : 'Listo',
      alto: Medidas.altoToque,
      alPulsar: alSeguir,
    );
    final atras = alVolver == null
        ? null
        : Boton(
            key: const Key('ayuda-atras'),
            texto: 'Atrás',
            tipo: TipoBoton.tonal,
            alto: Medidas.altoToque,
            alPulsar: alVolver,
          );
    // Con la letra grande, uno encima del otro: al lado se partirían las palabras.
    final pie = escala > 1.15
        ? Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              seguir,
              if (atras != null) ...[const SizedBox(height: Medidas.s), atras],
            ],
          )
        : Row(
            children: [
              if (atras != null) ...[
                Expanded(child: atras),
                const SizedBox(width: Medidas.s),
              ],
              Expanded(child: seguir),
            ],
          );
    return DecoratedBox(
      key: const Key('ayuda-globo'),
      decoration: BoxDecoration(
        color: p.superficie,
        borderRadius: BorderRadius.circular(Medidas.radioTarjeta),
        border: Border.all(color: p.borde),
        boxShadow: p.sombraElevada,
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          Medidas.m,
          Medidas.xs,
          Medidas.m,
          Medidas.m,
        ),
        child: LayoutBuilder(
          builder: (context, caja) {
            const hueco = SizedBox(height: Medidas.sm);
            // Si ni los botones caben (teléfono tumbado), se desplaza todo.
            if (caja.maxHeight < 170 * escala) {
              return SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [cabeza, dicho, hueco, pie],
                ),
              );
            }
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                cabeza,
                Flexible(child: SingleChildScrollView(child: dicho)),
                hueco,
                pie,
              ],
            );
          },
        ),
      ),
    );
  }
}
