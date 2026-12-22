import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/cabecera.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/features/auth/auth_repositorio.dart';
import 'package:soliciviajemoto/features/licencia/licencia.dart';

/// P12 · La licencia no deja usar la app en este teléfono: por qué y qué hacer.
/// (El plan, el precio y el pago por transferencia llegan con la fase 5.)
class LicenciaPantalla extends ConsumerWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = Paleta.de(context);
    final licencia = ref.watch(licenciaProvider);
    final l = licencia.value;
    final (titulo, texto) = textos(l);
    return PantallaConPie(
      cuerpo: [
        Align(
          alignment: Alignment.centerLeft,
          child: Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(
              gradient: Colores.degradado,
              borderRadius: BorderRadius.circular(Medidas.radioTarjeta),
            ),
            child: const Icon(
              Icons.workspace_premium,
              color: Colores.sobrePrimario,
              size: 32,
            ),
          ),
        ),
        const SizedBox(height: Medidas.l),
        Semantics(
          header: true,
          child: Text(
            titulo,
            key: const Key('titulo-licencia'),
            style: Theme.of(context).textTheme.headlineSmall,
          ),
        ),
        const SizedBox(height: Medidas.s),
        Text(
          texto,
          style: TextStyle(fontSize: Letra.cuerpo, color: p.tenue),
        ),
        const SizedBox(height: Medidas.l),
        Tarjeta(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const IconoCirculo(icono: Icons.check, tono: Tono.exito),
                  const SizedBox(width: Medidas.sm),
                  Expanded(
                    child: Text(
                      'Tus datos y tus motoristas guardados siguen ahí.',
                      style: const TextStyle(
                        fontSize: Letra.cuerpo,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: Medidas.sm),
              Row(
                children: [
                  const IconoCirculo(
                    icono: Icons.schedule,
                    tono: Tono.primario,
                  ),
                  const SizedBox(width: Medidas.sm),
                  Expanded(
                    child: Text(
                      'Muy pronto podrás activar tu plan desde aquí, pagando por transferencia.',
                      style: TextStyle(fontSize: Letra.cuerpo, color: p.tenue),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
      pie: [
        Boton(
          key: const Key('boton-comprobar-licencia'),
          texto: 'Volver a comprobar',
          icono: Icons.refresh,
          cargando: licencia.isLoading,
          alPulsar: () => ref.invalidate(licenciaProvider),
        ),
        const SizedBox(height: Medidas.s),
        Boton(
          texto: 'Salir',
          tipo: TipoBoton.tonal,
          alPulsar: () => ref.read(authRepositorioProvider).salir(),
        ),
      ],
    );
  }

  /// Título y explicación según por qué no vale la licencia.
  static (String, String) textos(Licencia? l) {
    if (l == null) {
      return ('Comprobando tu licencia…', '');
    }
    if (!l.esteTelefono && l.estado == EstadoLicencia.activa) {
      return (
        'Tu licencia está en otro teléfono',
        'Cada licencia vale para un solo teléfono. Pide al administrador que la pase a este.',
      );
    }
    return switch (l.estado) {
      EstadoLicencia.caducada when l.tipo == TipoLicencia.prueba => (
        'Tus 30 días de prueba terminaron',
        'Gracias por probar SoliciViajeMoto. Activa tu plan para seguir viajando.',
      ),
      EstadoLicencia.caducada => (
        'Tu plan terminó',
        'Renueva tu plan para seguir viajando.',
      ),
      _ => (
        'Tu licencia está desactivada',
        l.motivo == null || l.motivo!.isEmpty
            ? 'Habla con el administrador para volver a activarla.'
            : '${l.motivo}. Habla con el administrador para volver a activarla.',
      ),
    };
  }
}

/// Aviso en el inicio cuando a la licencia le quedan 7 días o menos.
class AvisoLicencia extends ConsumerWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = ref.watch(licenciaProvider).value;
    if (l == null || !l.porAcabar) return const SizedBox.shrink();
    final que = l.tipo == TipoLicencia.prueba ? 'de prueba' : 'de tu plan';
    return Align(
      alignment: Alignment.centerLeft,
      child: Etiqueta(
        key: const Key('aviso-licencia'),
        texto: l.dias == 0
            ? 'Hoy es tu último día $que'
            : l.dias == 1
            ? 'Te queda 1 día $que'
            : 'Te quedan ${l.dias} días $que',
        icono: Icons.schedule,
        tono: Tono.primario,
      ),
    );
  }
}
