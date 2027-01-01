import 'package:flutter/material.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';

/// Fila que lleva a otro sitio o hace algo: icono, título, detalle y flecha. Se toca entera.
class FilaAccion extends StatelessWidget {
  const new({
    required this.titulo,
    required this.alPulsar,
    super.key,
    this.icono,
    this.dibujo,
    this.detalle,
    this.tono = Tono.neutro,
    this.cargando = false,
    this.suelta = false,
    this.flecha = true,
  }) : assert(icono != null || dibujo != null);

  final IconData? icono;

  /// En lugar de [icono], un dibujo propio.
  final Widget? dibujo;
  final String titulo;
  final String? detalle;
  final Tono tono;

  /// null = no se puede tocar ahora.
  final VoidCallback? alPulsar;
  final bool cargando;

  /// En una hoja o en una tarjeta que ya pone su margen, en vez de dentro de [ListaFilas].
  final bool suelta;

  /// Sin ella, para lo que ahora no lleva a ningún sitio.
  final bool flecha;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    return Semantics(
      container: true,
      button: true,
      enabled: alPulsar != null && !cargando,
      child: InkWell(
        borderRadius: suelta ? BorderRadius.circular(Medidas.radioS) : null,
        onTap: cargando ? null : alPulsar,
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: suelta ? 0 : Medidas.m,
            vertical: Medidas.s,
          ),
          child: Row(
            children: [
              IconoCirculo(icono: icono, dibujo: dibujo, tono: tono),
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
                    if (detalle case final detalle?) ...[
                      const SizedBox(height: Medidas.xxs),
                      Text(
                        detalle,
                        style: TextStyle(
                          fontSize: Letra.pequeno,
                          fontWeight: suelta ? null : FontWeight.w500,
                          color: p.tenue,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (!suelta) const SizedBox(width: Medidas.s),
              if (cargando)
                const SizedBox(
                  width: 24,
                  height: 24,
                  child: CircularProgressIndicator(strokeWidth: 3),
                )
              // Con la letra muy grande, el sitio es para el texto.
              else if (flecha && MediaQuery.textScalerOf(context).scale(10) < 18)
                Icon(Icons.chevron_right, color: p.tenue),
            ],
          ),
        ),
      ),
    );
  }
}

/// Varias [FilaAccion] en una tarjeta, con una línea entre ellas.
class ListaFilas extends StatelessWidget {
  const new({required this.filas, super.key, this.titulo});

  final List<Widget> filas;

  /// Cómo se llama el grupo, encima de la primera.
  final String? titulo;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    return Material(
      color: p.superficie,
      borderRadius: BorderRadius.circular(Medidas.radioTarjeta),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: Medidas.xs),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (titulo case final titulo?)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  Medidas.m,
                  Medidas.s,
                  Medidas.m,
                  Medidas.xs,
                ),
                child: Semantics(
                  header: true,
                  child: Text(
                    titulo,
                    style: const TextStyle(
                      fontSize: Letra.grande,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            for (final (i, fila) in filas.indexed) ...[
              if (i > 0)
                Divider(
                  height: 1,
                  thickness: 1,
                  indent: Medidas.m,
                  endIndent: Medidas.m,
                  color: p.borde,
                ),
              fila,
            ],
          ],
        ),
      ),
    );
  }
}

/// Una pantalla o una lista sin nada que enseñar: qué pasa y qué se puede hacer, centrado.
class MensajeCentrado extends StatelessWidget {
  const new({
    required this.titulo,
    super.key,
    this.icono,
    this.dibujo,
    this.detalle,
    this.tono = Tono.neutro,
    this.claveTitulo,
  }) : assert(icono != null || dibujo != null);

  final IconData? icono;

  /// En lugar de [icono], un dibujo propio.
  final Widget? dibujo;
  final String titulo;
  final String? detalle;
  final Tono tono;
  final Key? claveTitulo;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(
      horizontal: Medidas.m,
      vertical: Medidas.l,
    ),
    child: Column(
      children: [
        IconoCirculo(icono: icono, dibujo: dibujo, tono: tono, grande: true),
        const SizedBox(height: Medidas.sm),
        Semantics(
          header: true,
          child: Text(
            titulo,
            key: claveTitulo,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleLarge,
          ),
        ),
        if (detalle case final detalle? when detalle.isNotEmpty) ...[
          const SizedBox(height: Medidas.sm),
          Text(
            detalle,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: Letra.cuerpo,
              fontWeight: FontWeight.w500,
              color: Paleta.de(context).tenue,
            ),
          ),
        ],
      ],
    ),
  );
}
