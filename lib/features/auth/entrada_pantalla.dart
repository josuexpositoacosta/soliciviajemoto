import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/features/auth/auth_repositorio.dart';

/// Primera pantalla: entrar con la cuenta de Google del teléfono.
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
    final tema = Theme.of(context);
    final p = Paleta.de(context);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(Medidas.l),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: Medidas.anchoMaximo),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const _Logo(),
                  const SizedBox(height: Medidas.l),
                  Text(
                    'SoliciViajeMoto',
                    textAlign: TextAlign.center,
                    style: tema.textTheme.headlineMedium?.copyWith(
                      color: Colores.primario,
                    ),
                  ),
                  const SizedBox(height: Medidas.s),
                  Text(
                    'Tu mototaxi más cercano',
                    textAlign: TextAlign.center,
                    style: tema.textTheme.bodyLarge?.copyWith(color: p.tenue),
                  ),
                  const SizedBox(height: Medidas.xl),
                  const _Ventajas(),
                  const SizedBox(height: Medidas.xl),
                  FilledButton.icon(
                    key: const Key('boton-google'),
                    onPressed: _entrando ? null : _entrar,
                    icon: _entrando
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.5,
                              color: Colores.sobrePrimario,
                            ),
                          )
                        : const _G(),
                    label: Text(
                      _entrando ? 'Entrando…' : 'Continuar con Google',
                    ),
                  ),
                  const SizedBox(height: Medidas.m),
                  Text(
                    'Usamos la cuenta de Google de este teléfono. '
                    'No vemos ni guardamos tu contraseña.',
                    textAlign: TextAlign.center,
                    style: tema.textTheme.bodySmall?.copyWith(color: p.tenue),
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

/// Círculo con la moto, como los avatares del diseño (borde amarillo).
class _Logo extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    return Center(
      child: Container(
        width: 112,
        height: 112,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: p.superficie,
          border: Border.all(color: Colores.primario, width: 3),
        ),
        child: const Icon(Icons.two_wheeler, size: 56, color: Colores.primario),
      ),
    );
  }
}

/// Tarjeta con lo que hace la app, en filas «icono + dato» como en el diseño.
class _Ventajas extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) {
    return const Card(
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: Medidas.s),
        child: Column(
          children: [
            _Fila(
              icono: Icons.near_me,
              color: Colores.acento,
              texto: 'Motoristas cerca de ti, por GPS',
            ),
            _Fila(
              icono: Icons.sell,
              color: Colores.primario,
              texto: 'Te ofrecen precio y tú eliges',
            ),
            _Fila(
              icono: Icons.call,
              color: Colores.exito,
              texto: 'Guarda a tus motoristas y llámalos otro día',
            ),
          ],
        ),
      ),
    );
  }
}

class _Fila extends StatelessWidget {
  const new({required this.icono, required this.color, required this.texto});

  final IconData icono;
  final Color color;
  final String texto;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: Medidas.m,
        vertical: Medidas.s + 2,
      ),
      child: Row(
        children: [
          Icon(icono, color: color, size: 22),
          const SizedBox(width: Medidas.m),
          Expanded(
            child: Text(texto, style: Theme.of(context).textTheme.bodyMedium),
          ),
        ],
      ),
    );
  }
}

/// «G» de Google dibujada con texto (sin usar el logotipo de Google).
class _G extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 22,
      height: 22,
      alignment: Alignment.center,
      decoration: const BoxDecoration(
        color: Colores.sobrePrimario,
        shape: BoxShape.circle,
      ),
      child: const Text(
        'G',
        style: TextStyle(
          color: Colores.primario,
          fontWeight: FontWeight.w800,
          fontSize: 14,
        ),
      ),
    );
  }
}
