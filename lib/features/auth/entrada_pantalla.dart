import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/dibujos.dart';
import 'package:soliciviajemoto/core/ui/viaje.dart';
import 'package:soliciviajemoto/features/auth/auth_repositorio.dart';

/// P01 · Entrada: el mapa con una ruta cuenta qué hace la app; un toque para entrar con Google.
class EntradaPantalla extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<EntradaPantalla> createState() => _EntradaPantallaState();
}

class _EntradaPantallaState extends ConsumerState<EntradaPantalla> {
  bool _entrando = false;

  Future<void> _entrar() async {
    setState(() => _entrando = true);
    try {
      await ref.read(authRepositorioProvider).entrarConGoogle();
      // La navegación la hace el router al cambiar la sesión.
    } on EntradaCancelada {
      // El usuario cerró el selector: no se dice nada.
    } on EntradaFallida catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.mensaje)));
      }
    } finally {
      if (mounted) setState(() => _entrando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    final tema = Theme.of(context);
    return Scaffold(
      body: Stack(
        children: [
          const Positioned.fill(child: _MapaConRuta()),
          LayoutBuilder(
            builder: (context, caja) => SingleChildScrollView(
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: caja.maxHeight),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    // Texto sobre un degradado que tapa el mapa: se lee aunque la letra grande lo suba.
                    DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          stops: const [0, 0.45],
                          colors: [p.fondo.withValues(alpha: 0), p.fondo],
                        ),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(
                          Medidas.m,
                          Medidas.xxl,
                          Medidas.m,
                          Medidas.s,
                        ),
                        child: _Contenido(tema: tema, p: p),
                      ),
                    ),
                    ColoredBox(
                      color: p.fondo,
                      child: SafeArea(
                        top: false,
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(
                            Medidas.m,
                            Medidas.sm,
                            Medidas.m,
                            Medidas.m,
                          ),
                          child: Center(
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(
                                maxWidth: Medidas.anchoMaximo,
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Boton(
                                    key: const Key('boton-google'),
                                    texto: _entrando
                                        ? 'Entrando…'
                                        : 'Continuar con Google',
                                    tipo: TipoBoton.claro,
                                    inicio: const LogoGoogle(),
                                    cargando: _entrando,
                                    alPulsar: _entrar,
                                  ),
                                  const SizedBox(height: Medidas.sm),
                                  Text(
                                    'Sin contraseñas: usamos tu cuenta de Google del teléfono.',
                                    textAlign: TextAlign.center,
                                    style: tema.textTheme.bodySmall?.copyWith(
                                      color: p.tenue,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Contenido extends StatelessWidget {
  const new({required this.tema, required this.p});

  final ThemeData tema;
  final Paleta p;

  @override
  Widget build(BuildContext context) => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: Medidas.anchoMaximo),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  gradient: Colores.degradado,
                  borderRadius: BorderRadius.circular(Medidas.radioS),
                ),
                child: const Icon(
                  Icons.two_wheeler,
                  color: Colores.sobrePrimario,
                  size: 26,
                ),
              ),
              const SizedBox(width: Medidas.sm),
              Flexible(
                child: Text(
                  'SoliciViajeMoto',
                  style: Letra.titular(Letra.grande, color: p.texto),
                ),
              ),
            ],
          ),
          const SizedBox(height: Medidas.sm),
          Text(
            'Tu transporte, en minutos.',
            style: tema.textTheme.displaySmall?.copyWith(color: p.texto),
          ),
          const SizedBox(height: Medidas.s),
          Text(
            'Pide, compara precios y viaja con conductores de tu ciudad.',
            style: tema.textTheme.bodyLarge?.copyWith(color: p.tenue),
          ),
        ],
      ),
    ),
  );
}

/// Mapa ilustrado con dos transportes cerca: uno va a buscar al cliente.
class _MapaConRuta extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, caja) {
      // Coordenadas del diseño (360 dp de ancho), escaladas al ancho real.
      final k = caja.maxWidth / 360;
      return Opacity(
        opacity: 0.9,
        child: Stack(
          children: [
            const Positioned.fill(child: MapaIlustrado()),
            Positioned.fill(child: CustomPaint(painter: _PintorRuta(k))),
            Positioned(
              left: 50 * k,
              top: 110 * k,
              child: const MarcadorTransporte(),
            ),
            Positioned(
              left: 184 * k - 12,
              top: 298 * k - 12,
              child: const MarcadorYo(),
            ),
            Positioned(
              left: 290 * k,
              top: 150 * k,
              child: const Opacity(
                opacity: 0.7,
                child: MarcadorTransporte(icono: Icons.directions_car),
              ),
            ),
          ],
        ),
      );
    },
  );
}

class _PintorRuta extends CustomPainter {
  new(this.k);

  final double k;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawPath(
      Path()
        ..moveTo(70 * k, 130 * k)
        ..lineTo(70 * k, 210 * k)
        ..lineTo(216 * k, 210 * k)
        ..lineTo(216 * k, 330 * k),
      Paint()
        ..color = Colores.primario
        ..style = PaintingStyle.stroke
        ..strokeWidth = 5
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(covariant _PintorRuta old) => old.k != k;
}
