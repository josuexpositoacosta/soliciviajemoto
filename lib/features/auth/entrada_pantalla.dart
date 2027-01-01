import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/core/ayuda/boton_ayuda.dart';
import 'package:soliciviajemoto/core/ayuda/pasos.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/dibujos.dart';
import 'package:soliciviajemoto/core/ui/viaje.dart';
import 'package:soliciviajemoto/features/auth/auth_repositorio.dart';
import 'package:soliciviajemoto/features/auth/privacidad_pantalla.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart'
    show Nota, TonoNota;

/// P01 · Entrada: el mapa con una ruta cuenta qué hace la app; un toque para entrar con Google.
class EntradaPantalla extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<EntradaPantalla> createState() => _EntradaPantallaState();
}

class _EntradaPantallaState extends ConsumerState<EntradaPantalla> {
  bool _entrando = false;
  String? _fallo;

  Future<void> _entrar() async {
    setState(() {
      _entrando = true;
      _fallo = null;
    });
    try {
      await ref.read(authRepositorioProvider).entrarConGoogle();
      // La navegación la hace el router al cambiar la sesión.
    } on EntradaCancelada {
      // El usuario cerró el selector: no se dice nada.
    } on EntradaFallida catch (e) {
      if (mounted) setState(() => _fallo = e.mensaje);
    } finally {
      if (mounted) setState(() => _entrando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    final fallo = _fallo;
    return Scaffold(
      body: Stack(
        children: [
          const Positioned.fill(child: _MapaConRuta()),
          LayoutBuilder(
            builder: (context, caja) => SingleChildScrollView(
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: caja.maxHeight),
                child: Align(
                  alignment: Alignment.bottomCenter,
                  heightFactor: 1,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      maxWidth: Medidas.anchoMaximo,
                    ),
                    child: Hoja(
                      separacion: Medidas.sm,
                      children: [
                        const Row(
                          children: [
                            Expanded(child: _Marca()),
                            SizedBox(width: Medidas.s),
                            BotonAyuda(guia: guiaEntrada, vidrio: false),
                          ],
                        ),
                        Semantics(
                          header: true,
                          child: Text(
                            'Tu transporte, en minutos.',
                            style: Theme.of(context).textTheme.headlineSmall,
                          ),
                        ),
                        if (fallo == null)
                          Text(
                            'Pide, compara precios y viaja con conductores de tu ciudad.',
                            style: TextStyle(
                              fontSize: Letra.cuerpo,
                              fontWeight: FontWeight.w500,
                              color: p.tenue,
                            ),
                          )
                        else
                          Nota(
                            key: const Key('fallo-entrar'),
                            texto: fallo,
                            icono: Icons.error,
                            tono: TonoNota.error,
                          ),
                        Boton(
                          key: const Key('boton-google'),
                          texto: _entrando
                              ? 'Entrando…'
                              : fallo == null
                              ? 'Continuar con Google'
                              : 'Reintentar con Google',
                          tipo: TipoBoton.claro,
                          inicio: const LogoGoogle(),
                          cargando: _entrando,
                          alPulsar: _entrar,
                        ),
                        Wrap(
                          alignment: WrapAlignment.center,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              'Solo para mayores de 18 años.',
                              style: TextStyle(
                                fontSize: Letra.pequeno,
                                color: p.tenue,
                              ),
                            ),
                            TextButton(
                              key: const Key('ver-privacidad'),
                              style: TextButton.styleFrom(
                                minimumSize: const Size(48, 48),
                              ),
                              onPressed: () =>
                                  PrivacidadPantalla.abrir(context),
                              child: const Text('Privacidad'),
                            ),
                          ],
                        ),
                        const Nota(
                          key: Key('sin-contrasenas'),
                          texto: 'Sin contraseñas: usamos la cuenta de Google del teléfono.',
                          icono: Icons.lock,
                        ),
                        SizedBox(height: MediaQuery.paddingOf(context).bottom),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Marca extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Container(
        width: 32,
        height: 32,
        decoration: BoxDecoration(
          gradient: Colores.degradado,
          borderRadius: BorderRadius.circular(Medidas.radioS),
        ),
        child: const Icon(
          Icons.two_wheeler,
          color: Colores.sobrePrimario,
          size: 20,
        ),
      ),
      const SizedBox(width: Medidas.s),
      Flexible(
        child: Text(
          'SoliciViajeMoto',
          style: Letra.titular(Letra.grande, color: Paleta.de(context).texto),
        ),
      ),
    ],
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
