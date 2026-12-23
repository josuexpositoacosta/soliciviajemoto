import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/cabecera.dart';
import 'package:soliciviajemoto/core/ui/fila.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/features/actualizar/aviso_version.dart';
import 'package:soliciviajemoto/features/actualizar/version_app.dart';
import 'package:soliciviajemoto/features/auth/auth_repositorio.dart';
import 'package:soliciviajemoto/features/auth/confirmar_salir.dart';
import 'package:soliciviajemoto/features/conductores/conductores_repositorio.dart';
import 'package:soliciviajemoto/features/conductores/mis_conductores.dart';
import 'package:soliciviajemoto/features/conductores/mis_conductores_vista.dart';
import 'package:soliciviajemoto/features/licencia/licencia.dart';
import 'package:soliciviajemoto/features/licencia/volver_a_comprobar.dart';
import 'package:soliciviajemoto/features/pedidos/pedido_en_curso.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart';
import 'package:soliciviajemoto/features/pedidos/solicitudes_conductor.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';

/// P12 · La licencia no deja usar la app en este teléfono: por qué y qué hacer.
/// (El plan, el precio y el pago por transferencia llegan con la fase 5.)
///
/// Un viaje acordado antes se puede acabar: su tarjeta sale aquí. Lo nuevo no, y el servidor también lo impide.
class LicenciaPantalla extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<LicenciaPantalla> createState() => _LicenciaPantallaState();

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
      EstadoLicencia.sinComprobar => (
        'Conéctate para seguir',
        'Llevamos demasiado tiempo sin poder comprobar tu licencia. Activa los datos o el Wi-Fi un momento y toca «Volver a comprobar».',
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

class _LicenciaPantallaState extends ConsumerState<LicenciaPantalla> {
  Future<void> _salir() async {
    final auth = ref.read(authRepositorioProvider);
    if (await confirmarSalir(context, ref)) await auth.salir();
  }

  @override
  Widget build(BuildContext context) {
    final l = ref.watch(licenciaProvider).value;
    final rol = ref.watch(perfilProvider.select((v) => v.value?.rol));
    // Lo guardado en el teléfono: aquí no se consulta.
    final guardados = rol == Rol.cliente
        ? ref.watch(misConductoresProvider.select((e) => e.visibles)) ??
              const []
        : const <ConductorGuardado>[];
    final (titulo, texto) = LicenciaPantalla.textos(l);
    return PantallaConPie(
      cuerpo: [
        MensajeCentrado(
          icono: l?.estado == EstadoLicencia.sinComprobar
              ? Icons.cloud_off
              : Icons.lock,
          tono: Tono.primario,
          titulo: titulo,
          claveTitulo: const Key('titulo-licencia'),
          detalle: texto,
        ),
        // Un viaje acordado antes se puede acabar.
        if (rol == Rol.conductor)
          const ViajesConductor()
        else if (rol == Rol.cliente)
          const AvisoPedidoEnCurso(soloViaje: true),
        const SizedBox(height: Medidas.m),
        Nota(
          texto: rol == Rol.conductor
              ? 'Tus datos y tu transporte siguen ahí.'
              : 'Tus datos y tus conductores guardados siguen ahí.',
          icono: Icons.check_circle,
        ),
        const SizedBox(height: Medidas.sm),
        const Nota(
          texto: 'Muy pronto podrás activar tu plan desde aquí, pagando por transferencia.',
          icono: Icons.schedule,
        ),
      ],
      pie: [
        const BotonActualizar(),
        VolverAComprobar(
          // Si hay que actualizar, eso es lo primero.
          tipo: ref.watch(nivelVersionProvider) == NivelVersion.obligatoria
              ? TipoBoton.tonal
              : TipoBoton.primario,
        ),
        if (guardados.isNotEmpty) ...[
          const SizedBox(height: Medidas.sm),
          Boton(
            key: const Key('ver-mis-conductores'),
            texto: 'Llamar a un guardado',
            tipo: TipoBoton.tonal,
            icono: Icons.call,
            alPulsar: () => ConductoresSoloVer.abrir(context, guardados),
          ),
        ],
        const SizedBox(height: Medidas.sm),
        Boton(texto: 'Salir', tipo: TipoBoton.tonal, alPulsar: _salir),
      ],
    );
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
