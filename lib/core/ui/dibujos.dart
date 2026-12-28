import 'package:flutter/material.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';

/// La «G» oficial de Google (4 colores, sin recolorear), para el botón «Continuar con Google».
class LogoGoogle extends StatelessWidget {
  const new({super.key, this.lado = 24});

  final double lado;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: CustomPaint(size: Size.square(lado), painter: _PintorG()),
  );
}

class _PintorG extends CustomPainter {
  static const _trazos = [
    (
      Color(0xFFEA4335),
      'M 12 4.75c 1.77 0 3.355 0.61 4.605 1.8l 3.425 -3.425C 17.95 1.19 15.235 0 12 0 7.31 0 3.255 2.69 1.28 6.61l 3.99 3.095C 6.215 6.86 8.87 4.75 12 4.75z',
    ),
    (
      Color(0xFF4285F4),
      'M 23.49 12.275c 0 -0.785 -0.075 -1.545 -0.19 -2.275H 12v 4.51h 6.47c -0.29 1.48 -1.13 2.74 -2.39 3.59l 3.865 3c 2.255 -2.09 3.545 -5.18 3.545 -8.825z',
    ),
    (
      Color(0xFFFBBC05),
      'M 5.265 14.295c -0.24 -0.725 -0.38 -1.495 -0.38 -2.295c 0 -0.8 0.135 -1.57 0.38 -2.295l -3.99 -3.095C 0.46 8.23 0 10.06 0 12c 0 1.94 0.46 3.77 1.28 5.39l 3.985 -3.095z',
    ),
    (
      Color(0xFF34A853),
      'M 12 24c 3.24 0 5.965 -1.065 7.945 -2.905l -3.865 -3c -1.075 0.725 -2.46 1.15 -4.08 1.15 -3.13 0 -5.785 -2.11 -6.735 -4.955l -3.99 3.095C 3.255 21.31 7.31 24 12 24z',
    ),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 24);
    for (final (color, d) in _trazos) {
      canvas.drawPath(trazadoSvg(d), Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Convierte un trazado SVG sencillo (M L H V C Q A Z, absolutos y relativos, con repetición implícita) en un [Path].
Path trazadoSvg(String d) {
  final path = Path();
  final fichas = RegExp(r'[MLHVCQAZmlhvcqaz]|-?\d*\.?\d+')
      .allMatches(d)
      .map((m) => m.group(0)!)
      .toList();
  var i = 0;
  var cmd = '';
  var x = 0.0;
  var y = 0.0;
  double n() => double.parse(fichas[i++]);
  while (i < fichas.length) {
    if (RegExp('[A-Za-z]').hasMatch(fichas[i])) cmd = fichas[i++];
    final rel = cmd == cmd.toLowerCase();
    final ox = rel ? x : 0.0;
    final oy = rel ? y : 0.0;
    switch (cmd.toUpperCase()) {
      case 'M':
        x = ox + n();
        y = oy + n();
        path.moveTo(x, y);
        cmd = rel ? 'l' : 'L';
      case 'L':
        x = ox + n();
        y = oy + n();
        path.lineTo(x, y);
      case 'H':
        x = ox + n();
        path.lineTo(x, y);
      case 'V':
        y = oy + n();
        path.lineTo(x, y);
      case 'C':
        final x1 = ox + n();
        final y1 = oy + n();
        final x2 = ox + n();
        final y2 = oy + n();
        x = ox + n();
        y = oy + n();
        path.cubicTo(x1, y1, x2, y2, x, y);
      case 'Q':
        final x1 = ox + n();
        final y1 = oy + n();
        x = ox + n();
        y = oy + n();
        path.quadraticBezierTo(x1, y1, x, y);
      case 'A':
        final radio = Radius.elliptical(n(), n());
        final giro = n();
        final largo = n() != 0;
        final horario = n() != 0;
        x = ox + n();
        y = oy + n();
        path.arcToPoint(
          Offset(x, y),
          radius: radio,
          rotation: giro,
          largeArc: largo,
          clockwise: horario,
        );
      case 'Z':
        path.close();
    }
  }
  return path;
}

/// Mapa dibujado (manzanas, parque, río y una carretera), con los colores del tema. Es el fondo ilustrado de la
/// entrada; en las pantallas con mapa real se usa `MapaCuba`.
class MapaIlustrado extends StatelessWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: CustomPaint(
      painter: _PintorMapa(Paleta.de(context)),
      size: Size.infinite,
    ),
  );
}

class _PintorMapa extends CustomPainter {
  new(this.p);

  final Paleta p;

  @override
  void paint(Canvas canvas, Size size) {
    // Diseñado a 360 × 760; se escala al ancho y se repite hacia abajo si hace falta.
    final escala = size.width / 360;
    canvas
      ..save()
      ..scale(escala)
      ..drawRect(
        Offset.zero & Size(360, size.height / escala),
        Paint()..color = p.via,
      );
    const cols = [(0, 62), (74, 164), (176, 256), (268, 312), (330, 360)];
    const filas = [
      (0, 82),
      (94, 204),
      (216, 314),
      (332, 442),
      (454, 560),
      (572, 680),
      (692, 800),
      (812, 920),
    ];
    final manzana = Paint()..color = p.manzana;
    final parque = Paint()..color = p.parque;
    for (final (i, (x0, x1)) in cols.indexed) {
      for (final (j, (y0, y1)) in filas.indexed) {
        if (i == 2 && (j == 1 || j == 2)) continue;
        canvas.drawRRect(
          RRect.fromLTRBR(
            x0.toDouble(),
            y0.toDouble(),
            x1.toDouble(),
            y1.toDouble(),
            const Radius.circular(4),
          ),
          i == 1 && j == 4 ? parque : manzana,
        );
      }
    }
    canvas
      ..drawRRect(
        RRect.fromLTRBR(176, 94, 256, 314, const Radius.circular(6)),
        parque,
      )
      ..drawPath(
        Path()
          ..moveTo(0, 600)
          ..cubicTo(90, 560, 150, 640, 230, 610)
          ..cubicTo(290, 588, 320, 620, 360, 600),
        Paint()
          ..color = p.agua
          ..style = PaintingStyle.stroke
          ..strokeWidth = 22,
      )
      ..drawLine(
        const Offset(0, 520),
        const Offset(360, 270),
        Paint()
          ..color = p.via
          ..strokeWidth = 12,
      )
      ..restore();
  }

  @override
  bool shouldRepaint(covariant _PintorMapa old) => old.p != p;
}
