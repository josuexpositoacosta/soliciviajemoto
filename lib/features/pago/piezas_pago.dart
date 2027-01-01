/// Las piezas de «Tu pago»: el aviso grande, los datos y los pasos numerados. Las que guían al pagar, en `piezas_guia.dart`.
library;

import 'package:flutter/material.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/fila.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart'
    show TonoNota;

const huecoPago = SizedBox(height: Medidas.sm);

/// Cómo está el pago, en grande: icono, título y una frase. El lector de pantalla lo dice al cambiar.
class EstadoPago extends StatelessWidget {
  const new({
    required this.icono,
    required this.titulo,
    required this.texto,
    super.key,
    this.tono = TonoNota.exito,
    this.centrado = false,
  });

  final IconData icono;
  final String titulo;
  final String texto;
  final TonoNota tono;

  /// Ocupa la pantalla: no hay nada más que hacer.
  final bool centrado;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    final (fondo, frente) = switch (tono) {
      TonoNota.exito => (p.exitoSuave, p.exito),
      TonoNota.aviso => (p.primarioSuave, p.primarioTexto),
      TonoNota.error => (p.peligroSuave, p.peligro),
    };
    if (centrado) {
      return Semantics(
        container: true,
        liveRegion: true,
        child: MensajeCentrado(
          key: const Key('estado-pago'),
          icono: icono,
          titulo: titulo,
          detalle: texto,
          tono: switch (tono) {
            TonoNota.exito => Tono.exito,
            TonoNota.aviso => Tono.primario,
            TonoNota.error => Tono.peligro,
          },
          claveTitulo: const Key('titulo-pago'),
        ),
      );
    }
    return Semantics(
      container: true,
      liveRegion: true,
      child: Tarjeta(
        key: const Key('estado-pago'),
        color: fondo,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icono, size: 28, color: frente),
            const SizedBox(width: Medidas.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Semantics(
                    header: true,
                    child: Text(
                      titulo,
                      key: const Key('titulo-pago'),
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  const SizedBox(height: Medidas.xs),
                  Text(
                    texto,
                    style: const TextStyle(
                      fontSize: Letra.cuerpo,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Un dato con su nombre. Con la letra grande, el valor baja a otra línea.
class DatoPago extends StatelessWidget {
  const new(this.nombre, this.valor, {super.key, this.grande = false});

  final String nombre;
  final String valor;
  final bool grande;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: Medidas.s),
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: Medidas.sm,
          children: [
            Text(
              nombre,
              style: TextStyle(fontSize: Letra.cuerpo, color: p.tenue),
            ),
            Text(
              valor,
              style: grande
                  ? Letra.titular(Letra.titulo, color: p.primarioTexto)
                  : const TextStyle(
                      fontSize: Letra.cuerpo,
                      fontWeight: FontWeight.w700,
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Varios [DatoPago] en una tarjeta.
class DatosDelPago extends StatelessWidget {
  const new(this.datos, {super.key});

  final List<DatoPago> datos;

  @override
  Widget build(BuildContext context) => Tarjeta(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, d) in datos.indexed) ...[
          if (i > 0)
            Divider(height: 1, thickness: 1, color: Paleta.de(context).borde),
          d,
        ],
      ],
    ),
  );
}

/// Un paso o un dato de una lista en orden. Con [copiar], lleva su botón; [hecho] cambia el número por una marca.
class PasoNumerado extends StatelessWidget {
  const new({
    required this.numero,
    required this.titulo,
    required this.detalle,
    super.key,
    this.masDetalle,
    this.hecho = false,
    this.ahora = false,
    this.copiar,
    this.claveCopiar,
  });

  final int numero;
  final String titulo;
  final String detalle;
  final String? masDetalle;
  final bool hecho;

  /// Es el que toca: en amarillo.
  final bool ahora;
  final VoidCallback? copiar;
  final Key? claveCopiar;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    final (fondo, frente) = hecho
        ? (p.exitoSuave, p.exito)
        : ahora
        ? (Colores.primario, Colores.sobrePrimario)
        : (p.superficieAlta, p.texto);
    final tenue = TextStyle(
      fontSize: Letra.pequeno,
      fontWeight: FontWeight.w500,
      color: p.tenue,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: Medidas.xs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 28,
            height: 28,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: fondo, shape: BoxShape.circle),
            child: hecho
                ? Icon(
                    Icons.check,
                    size: 18,
                    color: frente,
                    semanticLabel: 'Hecho',
                  )
                : Text(
                    '$numero',
                    textScaler: TextScaler.noScaling,
                    style: TextStyle(
                      fontSize: Letra.pequeno,
                      fontWeight: FontWeight.w700,
                      color: frente,
                    ),
                  ),
          ),
          const SizedBox(width: Medidas.sm),
          Expanded(
            child: MergeSemantics(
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
                  const SizedBox(height: Medidas.xxs),
                  Semantics(
                    liveRegion: copiar != null && hecho,
                    child: Text(detalle, style: tenue),
                  ),
                  if (masDetalle case final mas?) Text(mas, style: tenue),
                ],
              ),
            ),
          ),
          if (copiar != null) ...[
            const SizedBox(width: Medidas.s),
            BotonRedondo(
              key: claveCopiar,
              icono: Icons.copy,
              descripcion: 'Copiar: $titulo',
              alPulsar: copiar,
            ),
          ],
        ],
      ),
    );
  }
}

/// Un título corto encima de una lista.
class TituloPago extends StatelessWidget {
  const new(this.texto, {super.key, this.grande = false});

  final String texto;

  /// La pregunta o el paso de la pantalla, y no el título de una lista.
  final bool grande;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: Medidas.s),
    child: Semantics(
      header: true,
      child: Text(
        texto,
        style: grande
            ? Letra.titular(Letra.subtitulo)
            : const TextStyle(
                fontSize: Letra.grande,
                fontWeight: FontWeight.w700,
              ),
      ),
    ),
  );
}
