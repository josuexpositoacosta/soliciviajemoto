import 'package:flutter/material.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';

/// Tipos del componente «Botón» del diseño.
enum TipoBoton {
  /// Amarillo con brillo: UNA acción principal por pantalla.
  primario,

  /// Gris: acciones secundarias.
  tonal,

  /// Blanco: «Continuar con Google» (guía de marca de Google).
  claro,

  /// Rojo suave: cancelar.
  peligro,
}

/// Botón del diseño: 56 dp de alto (o [alto]), a todo el ancho que le den, texto que se parte en dos líneas con la
/// letra grande en vez de cortarse.
class Boton extends StatelessWidget {
  const new({
    required this.texto,
    required this.alPulsar,
    super.key,
    this.tipo = TipoBoton.primario,
    this.icono,
    this.inicio,
    this.cargando = false,
    this.alto = Medidas.altoControl,
    this.margen = Medidas.l,
    this.encoger = false,
  });

  final String texto;
  final VoidCallback? alPulsar;
  final TipoBoton tipo;
  final IconData? icono;

  /// Widget antes del texto en lugar de [icono] (p. ej. el logo de Google).
  final Widget? inicio;
  final bool cargando;
  final double alto;

  /// Hueco a cada lado del texto.
  final double margen;

  /// En un botón estrecho: el texto encoge en una línea en vez de partirse, y el botón no cambia de alto.
  final bool encoger;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    final (fondo, frente, sombra) = switch (tipo) {
      TipoBoton.primario => (
        Colores.primario,
        Colores.sobrePrimario,
        Paleta.brillo,
      ),
      TipoBoton.tonal => (p.superficieAlta, p.texto, const <BoxShadow>[]),
      TipoBoton.claro => (
        Colores.blanco,
        Colores.sobrePrimario,
        p.sombraElevada,
      ),
      TipoBoton.peligro => (p.peligroSuave, p.peligro, const <BoxShadow>[]),
    };
    final activo = alPulsar != null && !cargando;
    final radio = BorderRadius.circular(Medidas.radioControl);
    final delante = cargando
        ? SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(strokeWidth: 2.5, color: frente),
          )
        : inicio ?? (icono == null ? null : Icon(icono, size: 22));
    final rotulo = Text(
      texto,
      textAlign: TextAlign.center,
      style: TextStyle(
        color: frente,
        fontSize: Letra.grande,
        fontWeight: FontWeight.w700,
      ),
    );
    return Semantics(
      button: true,
      enabled: activo,
      child: Opacity(
        opacity: alPulsar == null ? 0.4 : 1,
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: radio,
            boxShadow: activo ? sombra : null,
          ),
          child: Material(
            color: fondo,
            borderRadius: radio,
            child: InkWell(
              borderRadius: radio,
              onTap: activo ? alPulsar : null,
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: alto),
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: margen,
                    vertical: Medidas.s,
                  ),
                  child: IconTheme(
                    data: IconThemeData(color: frente, size: 22),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        if (delante != null) ...[
                          delante,
                          const SizedBox(width: Medidas.s),
                        ],
                        Flexible(
                          child: encoger
                              ? FittedBox(fit: BoxFit.scaleDown, child: rotulo)
                              : rotulo,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Tonos del botón redondo.
enum TonoRedondo { tonal, vidrio, exito, primario, peligro }

/// Botón de solo icono (48 dp, o 56 con [grande]). Siempre con [descripcion] para el lector de pantalla.
class BotonRedondo extends StatelessWidget {
  const new({
    required this.icono,
    required this.descripcion,
    required this.alPulsar,
    super.key,
    this.tono = TonoRedondo.tonal,
    this.grande = false,
  });

  final IconData icono;
  final String descripcion;
  final VoidCallback? alPulsar;
  final TonoRedondo tono;
  final bool grande;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    final (fondo, frente) = switch (tono) {
      TonoRedondo.tonal => (p.superficieAlta, p.texto),
      TonoRedondo.vidrio => (p.vidrio, p.texto),
      TonoRedondo.exito => (p.exito, Colores.blanco),
      TonoRedondo.primario => (Colores.primario, Colores.sobrePrimario),
      TonoRedondo.peligro => (p.peligroSuave, p.peligro),
    };
    final lado = grande ? 56.0 : 48.0;
    return Tooltip(
      message: descripcion,
      // El nombre ya lo da Semantics: si no, el lector lo dice dos veces.
      excludeFromSemantics: true,
      child: Semantics(
        button: true,
        label: descripcion,
        child: DecoratedBox(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: tono == TonoRedondo.vidrio
                ? Border.all(color: p.borde)
                : null,
            boxShadow: tono == TonoRedondo.vidrio ? p.sombraElevada : null,
          ),
          child: Material(
            color: fondo,
            shape: const CircleBorder(),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: alPulsar,
              child: SizedBox(
                width: lado,
                height: lado,
                child: Icon(icono, color: frente, size: 24),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
