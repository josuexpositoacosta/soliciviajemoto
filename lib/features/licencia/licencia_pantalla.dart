import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/cabecera.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/core/ui/viaje.dart';
import 'package:soliciviajemoto/features/auth/auth_repositorio.dart';
import 'package:soliciviajemoto/features/auth/confirmar_salir.dart';
import 'package:soliciviajemoto/features/conductores/mis_conductores.dart';
import 'package:soliciviajemoto/features/conductores/mis_conductores_vista.dart';
import 'package:soliciviajemoto/features/licencia/licencia.dart';
import 'package:soliciviajemoto/features/pedidos/pedido_en_curso.dart';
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
  bool _comprobando = false;
  Comprobacion? _resultado;

  Future<void> _comprobar() async {
    setState(() {
      _comprobando = true;
      _resultado = null;
    });
    final r = await ref.read(licenciaProvider.notifier).volverAComprobar();
    // Si ya vale, el router abre el inicio y esta pantalla desaparece.
    if (!mounted) return;
    setState(() {
      _comprobando = false;
      _resultado = r;
    });
  }

  void _verConductores() => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (context) => const SingleChildScrollView(
      child: Hoja(children: [ConductoresSoloVer()]),
    ),
  ).ignore();

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    final l = ref.watch(licenciaProvider).value;
    final rol = ref.watch(perfilProvider.select((v) => v.value?.rol));
    // Lo guardado en el teléfono: aquí no se consulta.
    final conConductores =
        rol == Rol.cliente &&
        ref.watch(
          misConductoresProvider.select((e) => e.lista?.isNotEmpty ?? false),
        );
    final (titulo, texto) = LicenciaPantalla.textos(l);
    final resultado = _resultado;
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
        if (rol == Rol.conductor)
          const ViajesConductor(soloAcabar: true)
        else if (rol == Rol.cliente)
          const AvisoPedidoEnCurso(soloViaje: true),
        const SizedBox(height: Medidas.l),
        Tarjeta(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(
                children: [
                  IconoCirculo(icono: Icons.check, tono: Tono.exito),
                  SizedBox(width: Medidas.sm),
                  Expanded(
                    child: Text(
                      'Tus datos y tus conductores guardados siguen ahí.',
                      style: TextStyle(
                        fontSize: Letra.cuerpo,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
              if (conConductores) ...[
                const SizedBox(height: Medidas.sm),
                Boton(
                  key: const Key('ver-mis-conductores'),
                  texto: 'Ver mis conductores',
                  tipo: TipoBoton.tonal,
                  alto: Medidas.altoToque,
                  alPulsar: _verConductores,
                ),
              ],
              const SizedBox(height: Medidas.sm),
              Row(
                children: [
                  const IconoCirculo(icono: Icons.schedule),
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
        if (resultado != null) ...[
          Semantics(
            liveRegion: true,
            child: Row(
              children: [
                Icon(
                  resultado == Comprobacion.bien
                      ? Icons.info_outline
                      : Icons.cloud_off,
                  size: 20,
                  color: resultado == Comprobacion.bien ? p.tenue : p.peligro,
                ),
                const SizedBox(width: Medidas.s),
                Expanded(
                  child: Text(
                    switch (resultado) {
                      Comprobacion.sinRed => 'Sin conexión: no se pudo comprobar. Activa los datos o el Wi-Fi e inténtalo de nuevo.',
                      Comprobacion.servidor => 'El servidor no pudo responder. Inténtalo de nuevo en un momento.',
                      Comprobacion.bien =>
                        'Comprobado ahora mismo: todo sigue igual.',
                    },
                    key: const Key('resultado-comprobar'),
                    style: const TextStyle(fontSize: Letra.pequeno),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: Medidas.sm),
        ],
        Boton(
          key: const Key('boton-comprobar-licencia'),
          texto: 'Volver a comprobar',
          icono: Icons.refresh,
          cargando: _comprobando,
          alPulsar: _comprobar,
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
