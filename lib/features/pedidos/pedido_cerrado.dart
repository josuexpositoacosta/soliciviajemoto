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
import 'package:soliciviajemoto/features/pedidos/pedido.dart';
import 'package:soliciviajemoto/features/pedidos/pedido_en_curso.dart';

/// El pedido se acabó sin viaje (o ya terminó): qué pasó y volver a pedir lo mismo.
class PedidoCerrado extends ConsumerWidget {
  const new({required this.solicitud, super.key});

  final Solicitud solicitud;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (icono, titulo, detalle) = switch (solicitud.estado) {
      EstadoSolicitud.cancelada
          when solicitud.canceladaPor == ParteViaje.conductor =>
        (
          Icons.person_off,
          'El conductor canceló el viaje',
          'Vuelve a pedir y te llegarán ofertas de otros conductores.',
        ),
      EstadoSolicitud.cancelada => (
        Icons.cancel,
        'Este pedido está cancelado',
        'Puedes volver a pedirlo con lo mismo que escribiste.',
      ),
      EstadoSolicitud.completada => (
        Icons.check_circle,
        'Este viaje ya terminó',
        'Puedes pedir otro igual cuando quieras.',
      ),
      _ => (
        Icons.timer_off,
        'Tu pedido caducó',
        'Pasaron 30 minutos sin elegir una oferta. Lo que escribiste sigue guardado.',
      ),
    };
    final p = Paleta.de(context);
    final viaje = ref.watch(pedidoEnCursoProvider).value?.viaje;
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
        if (solicitud.estado == EstadoSolicitud.completada) ...[
          const SizedBox(height: Medidas.l),
          GuardarConductor(
            solicitud: solicitud.id,
            viaje: viaje?.id == solicitud.id ? viaje : null,
          ),
        ],
      ],
      pie: [
        if (ref.watch(licenciaProvider).vale) ...[
          Boton(
            key: const Key('boton-volver-a-pedir'),
            texto: 'Volver a pedir',
            icono: Icons.refresh,
            alPulsar: () {
              ref.read(borradorProvider).volverAPedir(solicitud);
              context.pushReplacement(Rutas.pedir);
              ref.read(pedidoEnCursoProvider.notifier).poner(null);
            },
          ),
          const SizedBox(height: Medidas.s),
        ],
        Boton(
          key: const Key('boton-al-inicio'),
          texto: 'Ir al inicio',
          icono: Icons.home,
          tipo: TipoBoton.tonal,
          alPulsar: () {
            context.go(Rutas.inicio);
            ref.read(pedidoEnCursoProvider.notifier).poner(null);
          },
        ),
      ],
    );
  }
}
