import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:soliciviajemoto/core/router/rutas.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/features/auth/auth_repositorio.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';

/// Inicio provisional tras entrar: quién eres y salir.
/// En la fase 1 se sustituye por la elección de tipo de usuario (cliente o motorista) y la ubicación.
class InicioPantalla extends ConsumerWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final usuario = ref.watch(usuarioProvider).value;
    final rol = ref.watch(perfilProvider).value?.rol;
    final tema = Theme.of(context);
    final p = Paleta.de(context);
    if (usuario == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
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
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(Medidas.l),
                      child: Column(
                        children: [
                          _Avatar(usuario: usuario),
                          const SizedBox(height: Medidas.m),
                          Text(
                            'Hola, ${usuario.nombre.split(' ').first}',
                            textAlign: TextAlign.center,
                            style: tema.textTheme.titleLarge,
                          ),
                          const SizedBox(height: Medidas.xs),
                          // El correo no tiene espacios donde partirse: se encoge si no cabe.
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              usuario.email,
                              textAlign: TextAlign.center,
                              style: tema.textTheme.bodySmall?.copyWith(
                                color: p.tenue,
                              ),
                            ),
                          ),
                          const SizedBox(height: Medidas.m),
                          _Pildora(
                            texto: rol == Rol.motorista
                                ? 'Registrado como motorista'
                                : 'Registrado como cliente',
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: Medidas.m),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(Medidas.m),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.construction,
                            color: Colores.primario,
                          ),
                          const SizedBox(width: Medidas.m),
                          Expanded(
                            child: Text(
                              'Pronto: confirmar tu ubicación y, después, pedir o recibir viajes.',
                              style: tema.textTheme.bodyMedium,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: Medidas.xl),
                  Boton(
                    key: const Key('boton-cambiar-ubicacion'),
                    texto:
                        'En ${ref.watch(perfilProvider).value?.ciudad ?? '…'} · cambiar',
                    tipo: TipoBoton.tonal,
                    icono: Icons.location_on,
                    alPulsar: () => context.push(Rutas.ubicacion),
                  ),
                  const SizedBox(height: Medidas.s),
                  Boton(
                    key: const Key('boton-salir'),
                    texto: 'Salir',
                    tipo: TipoBoton.tonal,
                    icono: Icons.logout,
                    alPulsar: () => ref.read(authRepositorioProvider).salir(),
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

/// Foto de Google o, si no hay, iniciales en un círculo con borde amarillo (como en el diseño).
class _Avatar extends StatelessWidget {
  const new({required this.usuario});

  final Usuario usuario;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    final foto = usuario.fotoUrl;
    return Center(
      child: Container(
        width: 96,
        height: 96,
        padding: const EdgeInsets.all(3),
        decoration: const BoxDecoration(
          shape: BoxShape.circle,
          color: Colores.primario,
        ),
        child: CircleAvatar(
          backgroundColor: p.superficieAlta,
          foregroundImage: foto == null ? null : NetworkImage(foto),
          child: Text(
            usuario.iniciales,
            style: const TextStyle(
              color: Colores.primario,
              fontSize: 30,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      ),
    );
  }
}

class _Pildora extends StatelessWidget {
  const new({required this.texto});

  final String texto;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    return Center(
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: Medidas.m,
          vertical: Medidas.s,
        ),
        decoration: BoxDecoration(
          color: p.superficieAlta,
          borderRadius: BorderRadius.circular(Medidas.radioPildora),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.check_circle, color: p.exito, size: 16),
            const SizedBox(width: Medidas.s),
            Flexible(
              child: Text(
                texto,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
