import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/fila.dart';
import 'package:soliciviajemoto/features/actualizar/actualizar_control.dart';
import 'package:soliciviajemoto/features/actualizar/actualizar_pantalla.dart';
import 'package:soliciviajemoto/features/actualizar/textos.dart';
import 'package:soliciviajemoto/features/actualizar/version_app.dart';

/// Tira encima de la barra inferior: una línea y se toca entera. Sin nada que decir, o con un viaje acordado, no ocupa.
///
/// «Ahora no» la quita hasta la próxima vez que se abra la app, salvo si ya es obligatoria. En el perfil sigue.
class AvisoVersionTira extends ConsumerWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(limpiarActualizarProvider);
    final nivel = ref.watch(nivelVersionProvider);
    final aviso = ref.watch(avisoVersionProvider).value;
    if (nivel == null || aviso == null) return const SizedBox.shrink();
    if (nivel != NivelVersion.obligatoria && ref.watch(avisoCalladoProvider) ||
        (ref.watch(enViajeProvider) ?? false)) {
      return const SizedBox.shrink();
    }
    final p = Paleta.de(context);
    return Semantics(
      container: true,
      button: true,
      child: Material(
        color: nivel == NivelVersion.nueva ? p.superficieAlta : p.primarioSuave,
        child: InkWell(
          key: const Key('aviso-version'),
          onTap: () => ActualizarPantalla.abrir(context),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: Medidas.altoToque),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: Medidas.m,
                vertical: Medidas.s,
              ),
              child: Row(
                children: [
                  Icon(Icons.system_update, size: 20, color: p.primarioTexto),
                  const SizedBox(width: Medidas.s),
                  Expanded(
                    child: Text(
                      textosAviso(nivel, aviso).$1,
                      style: const TextStyle(
                        fontSize: Letra.cuerpo,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Icon(Icons.chevron_right, color: p.tenue),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// La misma puerta, en el perfil: sigue ahí tras «Ahora no».
class FilaActualizar extends StatelessWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context) => FilaAccion(
    key: const Key('boton-actualizar'),
    icono: Icons.system_update,
    titulo: 'Hay una versión nueva',
    detalle: 'Se baja solo lo que cambió',
    alPulsar: () => ActualizarPantalla.abrir(context),
  );
}

/// En la pantalla de pausa: solo si lo que falta es actualizar.
class BotonActualizar extends ConsumerWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      ref.watch(nivelVersionProvider) != NivelVersion.obligatoria
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.only(bottom: Medidas.sm),
          child: Boton(
            key: const Key('boton-actualizar'),
            texto: 'Actualizar',
            icono: Icons.system_update,
            alPulsar: () => ActualizarPantalla.abrir(context),
          ),
        );
}
