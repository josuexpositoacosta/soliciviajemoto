import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';

/// Tonos de las piezas pequeñas (etiqueta, icono en círculo).
enum Tono { exito, acento, primario, neutro, peligro, solido }

(Color fondo, Color frente) _colores(Paleta p, Tono tono) => switch (tono) {
  Tono.exito => (p.exitoSuave, p.exito),
  Tono.acento => (p.acentoSuave, p.acento),
  Tono.primario => (p.primarioSuave, p.primarioTexto),
  Tono.neutro => (p.superficieAlta, p.tenue),
  Tono.peligro => (p.peligroSuave, p.peligro),
  Tono.solido => (Colores.primario, Colores.sobrePrimario),
};

/// «Etiqueta» del diseño: solo informa (no se toca). Icono + texto: el estado no depende solo del color.
class Etiqueta extends StatelessWidget {
  const new({
    required this.texto,
    super.key,
    this.icono,
    this.dibujo,
    this.tono = Tono.exito,
  });

  final String texto;
  final IconData? icono;

  /// En lugar de [icono], un dibujo propio.
  final Widget? dibujo;
  final Tono tono;

  @override
  Widget build(BuildContext context) {
    final (fondo, frente) = _colores(Paleta.de(context), tono);
    final textoColor = tono == Tono.neutro ? Paleta.de(context).texto : frente;
    return Container(
      constraints: const BoxConstraints(minHeight: 28),
      padding: const EdgeInsets.symmetric(horizontal: Medidas.sm, vertical: 4),
      decoration: BoxDecoration(
        color: fondo,
        borderRadius: BorderRadius.circular(Medidas.radioPildora),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icono != null) ...[
            Icon(icono, size: 16, color: frente),
            const SizedBox(width: Medidas.xs),
          ] else if (dibujo case final dibujo?) ...[
            IconTheme(
              data: IconThemeData(color: frente, size: 16),
              child: dibujo,
            ),
            const SizedBox(width: Medidas.xs),
          ],
          Flexible(
            child: Text(
              texto,
              style: TextStyle(
                fontSize: Letra.pequeno,
                fontWeight: FontWeight.w600,
                color: textoColor,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Icono decorativo en un círculo de color suave (44 dp, o 56 con [grande]).
class IconoCirculo extends StatelessWidget {
  const new({
    this.icono,
    super.key,
    this.dibujo,
    this.tono = Tono.primario,
    this.grande = false,
  }) : assert(icono != null || dibujo != null);

  final IconData? icono;

  /// En lugar de [icono], un dibujo propio (`DibujoPropio`): toma el color y el tamaño de aquí.
  final Widget? dibujo;
  final Tono tono;
  final bool grande;

  @override
  Widget build(BuildContext context) {
    final (fondo, frente) = _colores(Paleta.de(context), tono);
    final lado = grande ? 56.0 : 44.0;
    return ExcludeSemantics(
      child: Container(
        width: lado,
        height: lado,
        decoration: BoxDecoration(color: fondo, shape: BoxShape.circle),
        child: dibujo == null
            ? Icon(icono, color: frente, size: grande ? 28 : 22)
            : Center(
                child: IconTheme(
                  data: IconThemeData(color: frente, size: grande ? 28 : 22),
                  child: dibujo!,
                ),
              ),
      ),
    );
  }
}

/// Avatar: iniciales sobre el degradado de la marca. La foto gasta datos en cada arranque: solo se baja con [conFoto].
class Avatar extends StatelessWidget {
  const new({
    required this.iniciales,
    super.key,
    this.fotoUrl,
    this.conFoto = false,
    this.grande = false,
  });

  final String iniciales;
  final String? fotoUrl;
  final bool conFoto;
  final bool grande;

  @override
  Widget build(BuildContext context) {
    final lado = grande ? 64.0 : 48.0;
    final foto = fotoUrl;
    return Container(
      width: lado,
      height: lado,
      clipBehavior: Clip.antiAlias,
      decoration: const BoxDecoration(
        shape: BoxShape.circle,
        gradient: Colores.degradado,
      ),
      alignment: Alignment.center,
      child: conFoto && foto != null && foto.isNotEmpty
          ? Image.network(
              foto,
              width: lado,
              height: lado,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => _Iniciales(iniciales, grande: grande),
            )
          : _Iniciales(iniciales, grande: grande),
    );
  }
}

class _Iniciales extends StatelessWidget {
  const new(this.texto, {required this.grande});

  final String texto;
  final bool grande;

  @override
  Widget build(BuildContext context) => Text(
    texto,
    // Las iniciales son decorativas: el nombre se lee al lado.
    semanticsLabel: '',
    textScaler: TextScaler.noScaling,
    style: Letra.titular(
      grande ? Letra.subtitulo : Letra.grande,
      color: Colores.sobrePrimario,
      espaciado: 0,
    ),
  );
}

/// Chip que se toca (48 dp). Seleccionado = relleno amarillo y texto oscuro.
class ChipOpcion extends StatelessWidget {
  const new({
    required this.texto,
    required this.seleccionado,
    required this.alPulsar,
    super.key,
    this.icono,
    this.muestra,
    this.descripcion,
    this.margen = Medidas.m,
  });

  final String texto;

  /// Hueco a cada lado.
  final double margen;

  /// Para el lector de pantalla, si [texto] se queda corto.
  final String? descripcion;
  final bool seleccionado;
  final VoidCallback? alPulsar;
  final IconData? icono;

  /// Círculo de color delante del texto (color del transporte).
  final Color? muestra;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    final fondo = seleccionado ? Colores.primario : p.superficieAlta;
    final frente = seleccionado ? Colores.sobrePrimario : p.texto;
    final radio = BorderRadius.circular(Medidas.radioPildora);
    return Semantics(
      selected: seleccionado,
      button: true,
      child: Material(
        color: fondo,
        borderRadius: radio,
        child: InkWell(
          borderRadius: radio,
          onTap: alPulsar,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: Medidas.altoToque),
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: margen,
                vertical: Medidas.s,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (icono != null) ...[
                    Icon(icono, size: 18, color: frente),
                    const SizedBox(width: Medidas.s),
                  ],
                  if (muestra != null) ...[
                    Container(
                      width: 16,
                      height: 16,
                      decoration: BoxDecoration(
                        color: muestra,
                        shape: BoxShape.circle,
                        border: Border.all(color: p.borde),
                      ),
                    ),
                    const SizedBox(width: Medidas.s),
                  ],
                  Flexible(
                    child: Text(
                      texto,
                      semanticsLabel: descripcion,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: frente,
                        fontSize: Letra.cuerpo,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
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

/// Control segmentado: varias [ChipOpcion] a partes iguales dentro de una pista. Si con la letra grande alguna palabra no
/// cabe entera en su parte, van una debajo de otra: ninguna se parte por la mitad.
class Segmentado<T> extends StatelessWidget {
  const new({
    required this.opciones,
    required this.valor,
    required this.alCambiar,
    super.key,
  });

  final List<({T valor, String texto, IconData? icono})> opciones;
  final T valor;
  final ValueChanged<T> alCambiar;

  /// Lo que pide la opción con la palabra más larga para no partirla: su icono y sus huecos incluidos.
  double _minimo(BuildContext context) {
    final base = Theme.of(context).textTheme.bodyMedium ?? const TextStyle();
    final medidor = TextPainter(
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    );
    var minimo = 0.0;
    for (final o in opciones) {
      // El icono mide 18 y lleva un hueco detrás.
      final icono = o.icono == null ? 0.0 : 18 + Medidas.s;
      for (final palabra in o.texto.split(' ')) {
        medidor
          ..text = TextSpan(
            text: palabra,
            style: base.copyWith(
              fontSize: Letra.cuerpo,
              fontWeight: FontWeight.w600,
            ),
          )
          ..layout();
        minimo = math.max(minimo, medidor.width + icono + 2 * Medidas.s);
      }
    }
    medidor.dispose();
    return minimo;
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, hueco) {
      final parte =
          (hueco.maxWidth - Medidas.xs * (opciones.length + 1)) /
          opciones.length;
      final apiladas = _minimo(context) > parte;
      final chips = [
        for (final o in opciones)
          ChipOpcion(
            texto: o.texto,
            icono: o.icono,
            margen: Medidas.s,
            seleccionado: o.valor == valor,
            alPulsar: () => alCambiar(o.valor),
          ),
      ];
      return Container(
        padding: const EdgeInsets.all(Medidas.xs),
        decoration: BoxDecoration(
          color: Paleta.de(context).superficie,
          borderRadius: BorderRadius.circular(
            apiladas ? Medidas.radioHoja : Medidas.radioPildora,
          ),
        ),
        child: Flex(
          direction: apiladas ? Axis.vertical : Axis.horizontal,
          mainAxisSize: apiladas ? MainAxisSize.min : MainAxisSize.max,
          crossAxisAlignment: apiladas
              ? CrossAxisAlignment.stretch
              : CrossAxisAlignment.center,
          children: [
            for (final (i, chip) in chips.indexed) ...[
              if (i > 0) const SizedBox(width: Medidas.xs, height: Medidas.xs),
              if (apiladas) chip else Expanded(child: chip),
            ],
          ],
        ),
      );
    },
  );
}

/// Campo de texto del diseño: etiqueta SIEMPRE visible encima, caja gris que crece con la letra, error debajo.
class Campo extends StatelessWidget {
  const new({
    required this.etiqueta,
    required this.controlador,
    super.key,
    this.icono,
    this.pista,
    this.error,
    this.teclado,
    this.mayusculas = TextCapitalization.none,
    this.alCambiar,
    this.claveCampo,
    this.foco,
    this.conFoco = false,
    this.accion,
    this.alEnviar,
    this.alFinal,
    this.autorrelleno,
    this.lineas = 1,
  });

  final String etiqueta;
  final TextEditingController controlador;
  final IconData? icono;
  final String? pista;
  final String? error;
  final TextInputType? teclado;
  final TextCapitalization mayusculas;
  final ValueChanged<String>? alCambiar;
  final Key? claveCampo;

  /// Para llevar el cursor aquí desde fuera.
  final FocusNode? foco;

  /// Se abre con el teclado puesto.
  final bool conFoco;
  final TextInputAction? accion;

  /// Lo que el teléfono puede proponer ([AutofillHints]).
  final List<String>? autorrelleno;

  /// Al pulsar la tecla de [accion].
  final VoidCallback? alEnviar;

  /// Hasta cuántas líneas crece: con más de una, lo pegado conserva sus saltos.
  final int lineas;

  /// Botón dentro del campo, a la derecha (p. ej. borrar).
  final Widget? alFinal;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    OutlineInputBorder borde(Color c, double ancho) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(Medidas.radioControl),
      borderSide: BorderSide(color: c, width: ancho),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          etiqueta,
          style: TextStyle(
            fontSize: Letra.pequeno,
            fontWeight: FontWeight.w600,
            color: p.tenue,
          ),
        ),
        const SizedBox(height: Medidas.s),
        TextField(
          key: claveCampo,
          controller: controlador,
          focusNode: foco,
          minLines: 1,
          maxLines: lineas,
          keyboardType: teclado,
          textCapitalization: mayusculas,
          onChanged: alCambiar,
          autofocus: conFoco,
          textInputAction: accion,
          autofillHints: autorrelleno,
          onSubmitted: alEnviar == null ? null : (_) => alEnviar!(),
          style: TextStyle(
            fontSize: Letra.grande,
            fontWeight: FontWeight.w500,
            color: p.texto,
          ),
          decoration: InputDecoration(
            filled: true,
            fillColor: p.superficieAlta,
            hintText: pista,
            hintStyle: TextStyle(color: p.tenue, fontWeight: FontWeight.w400),
            prefixIcon: icono == null ? null : Icon(icono, color: p.tenue),
            suffixIcon: alFinal,
            errorText: error,
            errorMaxLines: 3,
            contentPadding: const EdgeInsets.all(Medidas.m),
            enabledBorder: borde(p.borde, 1),
            focusedBorder: borde(Colores.primario, 2),
            errorBorder: borde(p.peligro, 2),
            focusedErrorBorder: borde(p.peligro, 2),
          ),
        ),
      ],
    );
  }
}

/// Barra de progreso de pasos (P02, P03).
class ProgresoPasos extends StatelessWidget {
  const new({
    required this.paso,
    super.key,
    this.total = 3,
    this.hechosEnVerde = false,
  });

  final int paso;
  final int total;

  /// Los anteriores en verde y solo el de ahora en amarillo.
  final bool hechosEnVerde;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    return Semantics(
      label: 'Paso $paso de $total',
      child: Row(
        children: [
          for (var i = 1; i <= total; i++) ...[
            if (i > 1) const SizedBox(width: Medidas.xs),
            Expanded(
              child: Container(
                height: 4,
                decoration: BoxDecoration(
                  color: i > paso
                      ? p.superficieAlta
                      : hechosEnVerde && i < paso
                      ? p.exito
                      : Colores.primario,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Casilla de una fila entera tocable (consentimientos).
class Casilla extends StatelessWidget {
  const new({
    required this.texto,
    required this.valor,
    required this.alCambiar,
    super.key,
  });

  final String texto;
  final bool valor;
  final ValueChanged<bool> alCambiar;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    return Semantics(
      checked: valor,
      child: InkWell(
        borderRadius: BorderRadius.circular(Medidas.radioS),
        onTap: () => alCambiar(!valor),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: Medidas.altoToque),
          child: Row(
            children: [
              Icon(
                valor ? Icons.check_box : Icons.check_box_outline_blank,
                color: valor ? Colores.primario : p.tenue,
                size: 26,
              ),
              const SizedBox(width: Medidas.sm),
              Expanded(
                child: Text(
                  texto,
                  style: const TextStyle(
                    fontSize: Letra.cuerpo,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Ajuste que se enciende y se apaga: se toca la fila entera. El [detalle] dice qué pasa ahora mismo.
class FilaInterruptor extends StatelessWidget {
  const new({
    required this.titulo,
    required this.detalle,
    required this.valor,
    required this.alCambiar,
    super.key,
    this.icono,
    this.cambiando = false,
    this.relleno = const EdgeInsets.all(Medidas.m),
  });

  final String titulo;

  /// null = con el título basta.
  final String? detalle;
  final IconData? icono;
  final bool valor;
  final bool cambiando;
  final ValueChanged<bool> alCambiar;

  /// Dentro de una tarjeta con más filas, menos.
  final EdgeInsets relleno;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    final radio = BorderRadius.circular(Medidas.radioTarjeta);
    return MergeSemantics(
      child: Material(
        color: p.superficie,
        borderRadius: radio,
        child: InkWell(
          borderRadius: radio,
          // El lector ya tiene el interruptor.
          excludeFromSemantics: true,
          onTap: cambiando ? null : () => alCambiar(!valor),
          child: Padding(
            padding: relleno,
            child: Row(
              children: [
                if (icono != null) ...[
                  Icon(icono, size: 22, color: p.tenue),
                  const SizedBox(width: Medidas.sm),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        titulo,
                        style: const TextStyle(
                          fontSize: Letra.cuerpo,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (detalle case final detalle?) ...[
                        const SizedBox(height: Medidas.xxs),
                        Text(
                          detalle,
                          style: TextStyle(
                            fontSize: Letra.pequeno,
                            color: p.tenue,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: Medidas.sm),
                if (cambiando)
                  const SizedBox(
                    width: 48,
                    height: 48,
                    child: Padding(
                      padding: EdgeInsets.all(Medidas.sm),
                      child: CircularProgressIndicator(strokeWidth: 3),
                    ),
                  )
                else
                  Switch(
                    value: valor,
                    onChanged: alCambiar,
                    activeThumbColor: Colores.blanco,
                    activeTrackColor: p.exito,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Tarjeta del diseño (superficie, radio 20, relleno 16).
class Tarjeta extends StatelessWidget {
  const new({
    required this.child,
    super.key,
    this.color,
    this.borde,
    this.relleno = const EdgeInsets.all(Medidas.m),
  });

  final Widget child;
  final Color? color;
  final Color? borde;
  final EdgeInsets relleno;

  @override
  Widget build(BuildContext context) => Container(
    padding: relleno,
    decoration: BoxDecoration(
      color: color ?? Paleta.de(context).superficie,
      borderRadius: BorderRadius.circular(Medidas.radioTarjeta),
      border: borde == null ? null : Border.all(color: borde!),
    ),
    child: child,
  );
}
