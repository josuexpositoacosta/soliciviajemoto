import 'package:flutter/material.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';

/// Algo ya puesto en el pedido: qué es y su valor. Se toca entera para cambiarlo.
class FilaPuesta extends StatelessWidget {
  const new({
    required this.icono,
    required this.etiqueta,
    required this.valor,
    required this.alPulsar,
    super.key,
    this.color,
    this.debajo,
    this.lineas,
  });

  final IconData icono;
  final String etiqueta;
  final String valor;

  /// null: solo se lee; sin flecha ni alto de botón.
  final VoidCallback? alPulsar;

  /// El del icono; si no, el amarillo.
  final Color? color;
  final Widget? debajo;

  /// Tope de líneas de [valor]; sin él, las que ocupe.
  final int? lineas;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    return Semantics(
      button: alPulsar != null,
      child: InkWell(
        borderRadius: BorderRadius.circular(Medidas.radioS),
        onTap: alPulsar,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minHeight: alPulsar == null ? 0 : Medidas.altoToque,
          ),
          child: Row(
            children: [
              Icon(icono, size: 24, color: color ?? p.primarioTexto),
              const SizedBox(width: Medidas.sm),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      etiqueta,
                      style: TextStyle(
                        fontSize: Letra.mini,
                        fontWeight: FontWeight.w600,
                        color: p.tenue,
                      ),
                    ),
                    Text(
                      valor,
                      maxLines: lineas,
                      overflow: lineas == null ? null : TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: Letra.cuerpo,
                        fontWeight: FontWeight.w700,
                        color: p.texto,
                      ),
                    ),
                    ?debajo,
                  ],
                ),
              ),
              if (alPulsar != null) ...[
                const SizedBox(width: Medidas.s),
                Icon(Icons.chevron_right, color: p.tenue),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Un cuadro de [Cuadros]. [descripcion] es lo que oye el lector; [suyo], que [texto] lo escribió la persona y puede ser largo.
typedef Cuadro = ({
  String clave,
  IconData icono,
  String texto,
  String? descripcion,
  bool suyo,
  VoidCallback alPulsar,
});

/// Cuadros iguales, con lo elegido a la vista. Si con la letra grande no cabe una palabra, van menos por fila; al 200 %, uno
/// debajo de otro.
class Cuadros extends StatelessWidget {
  const new(this.cuadros, {super.key});

  final List<Cuadro> cuadros;

  static const _estilo = TextStyle(
    fontSize: Letra.pequeno,
    fontWeight: FontWeight.w600,
  );

  int _porFila(BuildContext context, double ancho) {
    final escala = MediaQuery.textScalerOf(context);
    if (escala.scale(10) >= 19) return 1;
    final medidor = TextPainter(
      textDirection: TextDirection.ltr,
      textScaler: escala,
    );
    var palabra = 0.0;
    for (final c in cuadros) {
      if (c.suyo) continue;
      for (final t in c.texto.split(' ')) {
        medidor
          ..text = TextSpan(
            text: t,
            style: DefaultTextStyle.of(context).style.merge(_estilo),
          )
          ..layout();
        if (medidor.width > palabra) palabra = medidor.width;
      }
    }
    medidor.dispose();
    final n = cuadros.length;
    return [if (n <= 4) n else 3, 2].firstWhere(
      (k) => (ancho - Medidas.s * (k - 1)) / k >= palabra + 2 * Medidas.xs + 1,
      orElse: () => 1,
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, hueco) {
      final n = _porFila(context, hueco.maxWidth);
      return Column(
        mainAxisSize: MainAxisSize.min,
        spacing: Medidas.s,
        children: [
          for (var i = 0; i < cuadros.length; i += n)
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: Medidas.s,
                children: [
                  for (final c in cuadros.skip(i).take(n))
                    Expanded(child: _cuadro(context, c, enFila: n == 1)),
                ],
              ),
            ),
        ],
      );
    },
  );

  Widget _cuadro(BuildContext context, Cuadro c, {required bool enFila}) {
    final p = Paleta.de(context);
    final radio = BorderRadius.circular(Medidas.radioControl);
    final icono = Icon(c.icono, size: 22, color: p.primarioTexto);
    final texto = Text(
      c.texto,
      semanticsLabel: c.descripcion,
      textAlign: enFila ? TextAlign.start : TextAlign.center,
      maxLines: c.suyo ? 2 : null,
      overflow: c.suyo ? TextOverflow.ellipsis : null,
      style: _estilo.copyWith(color: p.texto),
    );
    return Semantics(
      key: Key(c.clave),
      button: true,
      child: Material(
        color: p.superficieAlta,
        borderRadius: radio,
        child: InkWell(
          borderRadius: radio,
          onTap: c.alPulsar,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: Medidas.altoControl),
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: enFila ? Medidas.m : Medidas.xs,
                vertical: Medidas.s,
              ),
              child: enFila
                  ? Row(
                      children: [
                        icono,
                        const SizedBox(width: Medidas.sm),
                        Expanded(child: texto),
                      ],
                    )
                  : Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      spacing: Medidas.xs,
                      children: [icono, texto],
                    ),
            ),
          ),
        ),
      ),
    );
  }
}
