import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/features/auth/auth_repositorio.dart';
import 'package:soliciviajemoto/features/auth/confirmar_salir.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';

/// Mientras se lee el perfil tras entrar. Si falla (sin red), lo dice y deja reintentar o salir.
class CargandoPantalla extends ConsumerWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = Paleta.de(context);
    final perfil = ref.watch(perfilProvider);
    final fallo = perfil.hasError && !perfil.isLoading;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(Medidas.l),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: Medidas.anchoMaximo),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 64,
                      height: 64,
                      decoration: BoxDecoration(
                        gradient: Colores.degradado,
                        borderRadius: BorderRadius.circular(
                          Medidas.radioTarjeta,
                        ),
                      ),
                      child: const Icon(
                        Icons.two_wheeler,
                        color: Colores.sobrePrimario,
                        size: 36,
                      ),
                    ),
                  ),
                  const SizedBox(height: Medidas.l),
                  if (!fallo)
                    const Center(child: CircularProgressIndicator())
                  else ...[
                    Text(
                      'No pudimos cargar tu perfil',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: Medidas.s),
                    Text(
                      'Revisa la conexión a internet y vuelve a intentarlo.',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: Letra.cuerpo, color: p.tenue),
                    ),
                    const SizedBox(height: Medidas.l),
                    Boton(
                      key: const Key('boton-reintentar'),
                      texto: 'Reintentar',
                      icono: Icons.refresh,
                      alPulsar: () => ref.invalidate(perfilProvider),
                    ),
                    const SizedBox(height: Medidas.s),
                    Boton(
                      texto: 'Salir',
                      tipo: TipoBoton.tonal,
                      alPulsar: () async {
                        final auth = ref.read(authRepositorioProvider);
                        if (await confirmarSalir(context, ref)) {
                          await auth.salir();
                        }
                      },
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
