import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';

/// Ruta como línea de tiempo: recogida (círculo turquesa) → destino (pin amarillo).
class Ruta extends StatelessWidget {
  const new({
    required this.recogida,
    super.key,
    this.recogidaEtiqueta = 'Recogida',
    this.destino,
    this.destinoEtiqueta = 'Destino',
  });

  final String recogida;
  final String recogidaEtiqueta;

  /// Sin destino, solo se ve la recogida.
  final String? destino;
  final String destinoEtiqueta;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    final destino = this.destino;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 20,
              child: Column(
                children: [
                  const SizedBox(height: 4),
                  Container(
                    width: 14,
                    height: 14,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(color: p.acento, width: 4),
                    ),
                  ),
                  if (destino != null) ...[
                    const SizedBox(height: 4),
                    Container(width: 2, height: 28, color: p.borde),
                  ],
                ],
              ),
            ),
            const SizedBox(width: Medidas.sm),
            Expanded(
              child: Padding(
                padding: EdgeInsets.only(
                  bottom: destino != null ? Medidas.m : 0,
                ),
                child: _Parada(etiqueta: recogidaEtiqueta, valor: recogida),
              ),
            ),
          ],
        ),
        if (destino != null)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(Icons.location_on, color: Colores.primario, size: 20),
              const SizedBox(width: Medidas.sm),
              Expanded(
                child: _Parada(etiqueta: destinoEtiqueta, valor: destino),
              ),
            ],
          ),
      ],
    );
  }
}

class _Parada extends StatelessWidget {
  const new({required this.etiqueta, required this.valor});

  final String etiqueta;
  final String valor;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        etiqueta,
        style: TextStyle(
          fontSize: Letra.mini,
          fontWeight: FontWeight.w600,
          color: Paleta.de(context).tenue,
        ),
      ),
      const SizedBox(height: Medidas.xxs),
      Text(
        valor,
        style: const TextStyle(
          fontSize: Letra.cuerpo,
          fontWeight: FontWeight.w600,
        ),
      ),
    ],
  );
}

/// Hoja inferior (sobre el mapa): esquinas de 28 dp arriba, asa y sombra hacia arriba.
class Hoja extends StatelessWidget {
  const new({required this.children, super.key, this.separacion = Medidas.m});

  final List<Widget> children;
  final double separacion;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    return Container(
      decoration: BoxDecoration(
        color: p.superficie,
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(Medidas.radioHoja),
        ),
        boxShadow: p.sombraHoja,
      ),
      padding: const EdgeInsets.fromLTRB(Medidas.m, 0, Medidas.m, Medidas.m),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              margin: const EdgeInsets.symmetric(vertical: Medidas.s),
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: p.borde,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          for (final (i, hijo) in children.indexed) ...[
            if (i > 0) SizedBox(height: separacion),
            hijo,
          ],
        ],
      ),
    );
  }
}

/// Mapa con su hoja debajo o, en horizontal, al lado. La hoja ocupa lo que mide (como mucho el 60 % del alto) y se
/// desplaza; el resto es para el mapa, sin huecos.
class MapaConHoja extends StatelessWidget {
  const new({required this.mapa, required this.hoja, super.key});

  /// En vertical puede seguir [Medidas.radioHoja] por debajo de la hoja: sus esquinas redondas dejan verlo.
  final Widget mapa;
  final Widget hoja;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, caja) {
      final alLado = caja.maxWidth > caja.maxHeight;
      return Flex(
        direction: alLado ? Axis.horizontal : Axis.vertical,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: ClipRect(
              clipBehavior: alLado ? Clip.hardEdge : Clip.none,
              child: mapa,
            ),
          ),
          ConstrainedBox(
            constraints: alLado
                ? BoxConstraints.tightFor(
                    width: math.min(Medidas.anchoMaximo, caja.maxWidth * 0.55),
                  )
                : BoxConstraints(maxHeight: caja.maxHeight * 0.6),
            child: ColoredBox(
              color: alLado
                  ? Paleta.de(context).superficie
                  : Colors.transparent,
              child: SafeArea(
                top: alLado,
                left: false,
                right: alLado,
                bottom: false,
                child: SingleChildScrollView(child: hoja),
              ),
            ),
          ),
        ],
      );
    },
  );
}

/// Marcador de transporte libre en el mapa, con el icono de su tipo (sin nombre: privacidad hasta aceptar).
class MarcadorTransporte extends StatelessWidget {
  const new({super.key, this.icono = Icons.two_wheeler});

  final IconData icono;

  @override
  Widget build(BuildContext context) => Container(
    width: 40,
    height: 40,
    decoration: BoxDecoration(
      color: Colores.primario,
      shape: BoxShape.circle,
      border: Border.all(color: Colores.blanco, width: 3),
      boxShadow: Paleta.de(context).sombraElevada,
    ),
    child: Icon(icono, size: 20, color: Colores.sobrePrimario),
  );
}

/// Marcador de «tú» (turquesa con halo).
class MarcadorYo extends StatelessWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    return SizedBox(
      width: 64,
      height: 64,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Container(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: p.acento.withValues(alpha: 0.18),
            ),
          ),
          Container(
            width: 20,
            height: 20,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: p.acento,
              border: Border.all(color: Colores.blanco, width: 3),
              boxShadow: p.sombraElevada,
            ),
          ),
        ],
      ),
    );
  }
}

/// Pin de recogida (fijo en el centro del mapa; se arrastra el mapa, no el pin).
class PinRecogida extends StatelessWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 40,
        height: 40,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: Colores.primario,
          shape: BoxShape.circle,
          border: Border.all(color: Colores.blanco, width: 3),
          boxShadow: Paleta.de(context).sombraElevada,
        ),
        child: Container(
          width: 14,
          height: 14,
          decoration: const BoxDecoration(
            color: Colores.sobrePrimario,
            shape: BoxShape.circle,
          ),
        ),
      ),
      Container(
        width: 4,
        height: 18,
        decoration: BoxDecoration(
          color: Colores.primario,
          borderRadius: BorderRadius.circular(2),
        ),
      ),
      Container(
        width: 14,
        height: 6,
        decoration: const BoxDecoration(
          color: Color(0x66000000),
          borderRadius: BorderRadius.all(Radius.elliptical(7, 3)),
        ),
      ),
    ],
  );
}
