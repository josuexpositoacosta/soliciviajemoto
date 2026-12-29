import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:soliciviajemoto/core/router/rutas.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/cabecera.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/features/conductores/guardar_conductor.dart';
import 'package:soliciviajemoto/features/licencia/licencia.dart';
import 'package:soliciviajemoto/features/pedidos/borrador.dart';
import 'package:soliciviajemoto/features/pedidos/domicilio_recibido.dart';
import 'package:soliciviajemoto/features/pedidos/formato.dart';
import 'package:soliciviajemoto/features/pedidos/pedido.dart';
import 'package:soliciviajemoto/features/pedidos/pedido_en_curso.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_viaje.dart'
    show ViajeTerminado;

/// El pedido se acabó sin viaje (o ya terminó): qué pasó y volver a pedir lo mismo.
class PedidoCerrado extends ConsumerWidget {
  const new({required this.solicitud, super.key});

  final Solicitud solicitud;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final enCurso = ref.watch(pedidoEnCursoProvider).value?.viaje;
    final viaje = enCurso?.id == solicitud.id ? enCurso : null;
    final terminado = solicitud.estado == EstadoSolicitud.completada;
    final domicilio = solicitud.domicilio;
    if (terminado && domicilio != null) {
      return DomicilioRecibido(solicitud: solicitud, viaje: viaje);
    }
    final conductor = viaje == null
        ? 'El conductor'
        : primerNombre(viaje.nombre);
    final (icono, titulo, detalle) = switch (solicitud.estado) {
      EstadoSolicitud.cancelada
          when solicitud.canceladaPor == ParteViaje.conductor =>
        (
          Icons.cancel,
          domicilio == null
              ? '$conductor canceló el viaje'
              : '$conductor no puede llevarlo',
          domicilio == null
              ? 'Tu destino y tu nota siguen guardados.'
              : '${domicilio.porQue == null ? '' : '${domicilio.porQue}. '}Lo que escribiste sigue guardado: pídelo otra '
                    'vez y elige a otro.',
        ),
      EstadoSolicitud.cancelada => (
        Icons.cancel,
        'Este pedido está cancelado',
        'Puedes volver a pedirlo con lo mismo que escribiste.',
      ),
      _ => (
        Icons.timer_off,
        'Tu pedido caducó',
        'Pasaron 30 minutos sin elegir una oferta. Lo que escribiste sigue guardado.',
      ),
    };
    final p = Paleta.de(context);
    final conLicencia = ref.watch(licenciaProvider).vale;
    void alInicio() {
      context.go(Rutas.inicio);
      ref.read(pedidoEnCursoProvider.notifier).poner(null);
    }

    final volverAPedir = Boton(
      key: const Key('boton-volver-a-pedir'),
      texto: 'Volver a pedir',
      icono: terminado ? Icons.replay : Icons.refresh,
      tipo: terminado ? TipoBoton.tonal : TipoBoton.primario,
      alPulsar: () {
        final cerrado = ref.read(pedidoEnCursoProvider).value;
        ref
            .read(borradorProvider)
            .volverAPedir(
              solicitud,
              puntos: cerrado?.solicitud.id == solicitud.id
                  ? cerrado?.puntos
                  : null,
            );
        context.pushReplacement(Rutas.pedir);
        ref.read(pedidoEnCursoProvider.notifier).poner(null);
      },
    );
    if (terminado) {
      return PantallaConPie(
        cuerpo: [
          ViajeTerminado(
            viaje: viaje,
            detalle: viaje?.destino ?? solicitud.destino,
            etiquetaPrecio: 'Acordaste pagar',
          ),
          const SizedBox(height: Medidas.sm),
          GuardarConductor(solicitud: solicitud.id, viaje: viaje),
        ],
        pie: [
          Boton(
            key: const Key('boton-al-inicio'),
            texto: 'Listo',
            icono: Icons.check,
            alPulsar: alInicio,
          ),
          if (conLicencia) ...[const SizedBox(height: Medidas.s), volverAPedir],
        ],
      );
    }
    return PantallaConPie(
      enBarra: true,
      cuerpo: [
        const SizedBox(height: Medidas.xxl),
        Center(
          child: IconoCirculo(icono: icono, tono: Tono.neutro, grande: true),
        ),
        const SizedBox(height: Medidas.m),
        Semantics(
          header: true,
          liveRegion: true,
          child: Text(
            titulo,
            key: const Key('pedido-cerrado'),
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.headlineSmall,
          ),
        ),
        const SizedBox(height: Medidas.s),
        Text(
          detalle,
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: Letra.cuerpo, color: p.tenue),
        ),
      ],
      pie: [
        if (conLicencia) ...[volverAPedir, const SizedBox(height: Medidas.s)],
        Boton(
          key: const Key('boton-al-inicio'),
          texto: 'Ir al inicio',
          icono: Icons.home,
          tipo: TipoBoton.tonal,
          alPulsar: alInicio,
        ),
      ],
    );
  }
}
