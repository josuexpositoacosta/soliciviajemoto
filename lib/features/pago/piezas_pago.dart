/// Las piezas de «Tu pago»: la barra de los 4 pasos, el aviso grande, los datos, y los pasos numerados con su «Copiar».
library;

import 'package:flutter/material.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart'
    show TonoNota;

const huecoPago = SizedBox(height: Medidas.sm);

/// «Paso 2 de 4: rellena» y su barra. [paso] 5: los cuatro, hechos.
class BarraPago extends StatelessWidget {
  const new(this.paso, {super.key});

  final int paso;

  static const _nombres = ['prepara', 'rellena', 'avisa', 'confirma'];

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: Medidas.sm),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          paso > _nombres.length
              ? 'Los 4 pasos, hechos'
              : 'Paso $paso de 4: ${_nombres[paso - 1]}',
          key: const Key('paso-pago'),
          style: const TextStyle(
            fontSize: Letra.pequeno,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: Medidas.s),
        ExcludeSemantics(
          child: ProgresoPasos(paso: paso, total: 4, hechosEnVerde: true),
        ),
      ],
    ),
  );
}

/// Cómo está el pago, en grande: icono, título y una frase. El lector de pantalla lo dice al cambiar.
class EstadoPago extends StatelessWidget {
  const new({
    required this.icono,
    required this.titulo,
    required this.texto,
    super.key,
    this.tono = TonoNota.exito,
  });

  final IconData icono;
  final String titulo;
  final String texto;
  final TonoNota tono;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    final (fondo, frente) = switch (tono) {
      TonoNota.exito => (p.exitoSuave, p.exito),
      TonoNota.aviso => (p.primarioSuave, p.primarioTexto),
      TonoNota.error => (p.peligroSuave, p.peligro),
    };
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
      children: datos,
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

/// Una casilla de Transfermóvil que hay que marcar allí; aquí se apunta para no olvidarla. Se toca la fila entera.
class CasillaPago extends StatelessWidget {
  const new({
    required this.titulo,
    required this.detalle,
    required this.marcada,
    required this.alCambiar,
    super.key,
  });

  final String titulo;
  final String detalle;
  final bool marcada;
  final VoidCallback alCambiar;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    return MergeSemantics(
      child: Semantics(
        checked: marcada,
        child: InkWell(
          borderRadius: BorderRadius.circular(Medidas.radioS),
          onTap: alCambiar,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: Medidas.altoToque),
            child: Row(
              children: [
                SizedBox(
                  width: 28,
                  child: Icon(
                    marcada ? Icons.check_box : Icons.check_box_outline_blank,
                    color: marcada ? p.exito : p.tenue,
                    size: 26,
                  ),
                ),
                const SizedBox(width: Medidas.sm),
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
                      Text(
                        detalle,
                        style: TextStyle(
                          fontSize: Letra.pequeno,
                          fontWeight: FontWeight.w500,
                          color: p.tenue,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Un título corto encima de una lista.
class TituloPago extends StatelessWidget {
  const new(this.texto, {super.key, this.icono});

  final String texto;
  final IconData? icono;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: Medidas.s),
    child: Row(
      children: [
        if (icono != null) ...[
          Icon(icono, size: 22, color: Paleta.de(context).primarioTexto),
          const SizedBox(width: Medidas.s),
        ],
        Expanded(
          child: Semantics(
            header: true,
            child: Text(
              texto,
              style: const TextStyle(
                fontSize: Letra.cuerpo,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
      ],
    ),
  );
}
