import 'package:flutter/material.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';

/// Por dónde va una línea de estado.
enum Avance { hecho, ahora, falta }

(IconData, Color) _marca(Avance avance, Paleta p) => switch (avance) {
  Avance.hecho => (Icons.check_circle, p.exito),
  Avance.ahora => (Icons.radio_button_checked, p.primarioTexto),
  Avance.falta => (Icons.radio_button_unchecked, p.tenue),
};

const _enPalabras = {
  Avance.hecho: 'hecho',
  Avance.ahora: 'ahora',
  Avance.falta: 'falta',
};

/// Los pasos del viaje, iguales para el cliente y el conductor. No hay «En viaje»: el servidor no lo distingue.
class PasosViaje extends StatelessWidget {
  const new({
    required this.paso,
    super.key,
    this.pasos = const ['En camino', 'Llegó', 'Terminado'],
  });

  /// El paso de ahora, desde 0. Con `pasos.length`, todos hechos.
  final int paso;
  final List<String> pasos;

  Avance _de(int i) => i < paso
      ? Avance.hecho
      : i == paso
      ? Avance.ahora
      : Avance.falta;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (i, texto) in pasos.indexed) ...[
          if (i > 0) const SizedBox(width: Medidas.s),
          Expanded(
            child: Semantics(
              label:
                  'Paso ${i + 1} de ${pasos.length}: $texto, '
                  '${_enPalabras[_de(i)]}',
              excludeSemantics: true,
              child: Column(
                children: [
                  Icon(
                    _marca(_de(i), p).$1,
                    size: 20,
                    color: _marca(_de(i), p).$2,
                  ),
                  const SizedBox(height: Medidas.xxs),
                  // Con la letra grande encoge lo justo: no se parte la palabra.
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      texto,
                      style: TextStyle(
                        fontSize: Letra.mini,
                        fontWeight: i == paso
                            ? FontWeight.w700
                            : FontWeight.w600,
                        color: i > paso ? p.tenue : p.texto,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// Una línea de lo que ya pasó, lo que pasa ahora o lo que falta (la espera de ofertas).
class LineaEstado extends StatelessWidget {
  const new({required this.texto, required this.avance, super.key});

  final String texto;
  final Avance avance;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    final (icono, color) = _marca(avance, p);
    return Semantics(
      label: '$texto, ${_enPalabras[avance]}',
      excludeSemantics: true,
      child: Row(
        children: [
          Icon(icono, size: 22, color: color),
          const SizedBox(width: Medidas.sm),
          Expanded(
            child: Text(
              texto,
              style: TextStyle(
                fontSize: Letra.cuerpo,
                fontWeight: avance == Avance.ahora
                    ? FontWeight.w700
                    : FontWeight.w600,
                color: avance == Avance.falta ? p.tenue : p.texto,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Con las horas de 12 sin partir: «2:24 p. m.» pasa entero a la línea de abajo. Es solo para pintar; lo que se manda por
/// SMS sigue con espacios normales, que caben en un mensaje más largo.
String horaEntera(String texto) => texto.replaceAllMapped(
  RegExp(r'(\d) ([ap])\. m\.'),
  (m) => '${m[1]}\u00A0${m[2]}.\u00A0m.',
);

/// Lo siguiente que pasa, en una tarjeta sobre el mapa: «Yunior va por ti», «Visto hace 1 min».
class TarjetaSiguiente extends StatelessWidget {
  const new({
    required this.titulo,
    super.key,
    this.detalle,
    this.icono = Icons.route,
  });

  final String titulo;
  final String? detalle;
  final IconData icono;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    return Semantics(
      container: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: p.superficie,
          border: Border.all(color: p.borde),
          borderRadius: BorderRadius.circular(Medidas.radioTarjeta),
          boxShadow: p.sombraElevada,
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: Medidas.m,
            vertical: Medidas.sm,
          ),
          child: Row(
            children: [
              Icon(icono, size: 24, color: p.acento),
              const SizedBox(width: Medidas.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Solo el título avisa: el detalle («Visto hace 1 min») cambia a menudo.
                    Semantics(
                      container: true,
                      liveRegion: true,
                      child: Text(
                        horaEntera(titulo),
                        style: TextStyle(
                          fontSize: Letra.grande,
                          fontWeight: FontWeight.w700,
                          color: p.texto,
                        ),
                      ),
                    ),
                    if (detalle case final detalle?) ...[
                      const SizedBox(height: Medidas.xxs),
                      Text(
                        horaEntera(detalle),
                        // Más líneas taparían el mapa.
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: Letra.pequeno,
                          fontWeight: FontWeight.w500,
                          color: p.tenue,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Una acción de la fila «Llamar · SMS · Compartir · Más»: botón redondo con su nombre debajo.
class AccionRedonda {
  const new({
    required this.icono,
    required this.texto,
    required this.alPulsar,
    this.clave,
    this.descripcion,
    this.tono = TonoRedondo.tonal,
  });

  final IconData icono;
  final String texto;
  final VoidCallback? alPulsar;
  final Key? clave;

  /// Para el lector de pantalla, si [texto] se queda corto: «Llamar a Yunior».
  final String? descripcion;
  final TonoRedondo tono;
}

/// Fila de acciones redondas, repartidas por igual. Con la letra grande el nombre encoge lo justo para no partirse.
class FilaAcciones extends StatelessWidget {
  const new({required this.acciones, super.key});

  final List<AccionRedonda> acciones;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final a in acciones)
          Expanded(
            child: Opacity(
              opacity: a.alPulsar == null ? 0.4 : 1,
              child: Column(
                children: [
                  BotonRedondo(
                    key: a.clave,
                    icono: a.icono,
                    descripcion: a.descripcion ?? a.texto,
                    alPulsar: a.alPulsar,
                    tono: a.tono,
                  ),
                  const SizedBox(height: Medidas.xs),
                  // El botón ya lo dice.
                  ExcludeSemantics(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: Medidas.xxs,
                      ),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          a.texto,
                          style: TextStyle(
                            fontSize: Letra.mini,
                            fontWeight: FontWeight.w600,
                            color: p.texto,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
