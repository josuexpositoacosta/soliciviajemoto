import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:soliciviajemoto/core/ayuda/boton_ayuda.dart';
import 'package:soliciviajemoto/core/ayuda/pasos.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/core/router/rutas.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/cabecera.dart';
import 'package:soliciviajemoto/core/ui/estado_viaje.dart' show horaEntera;
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/features/conductores/contactar.dart';
import 'package:soliciviajemoto/features/conductores/guardar_conductor.dart';
import 'package:soliciviajemoto/features/pedidos/domicilio.dart';
import 'package:soliciviajemoto/features/pedidos/formato.dart';
import 'package:soliciviajemoto/features/pedidos/pedido.dart';
import 'package:soliciviajemoto/features/pedidos/pedido_en_curso.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_domicilio.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart';

/// Quien lo mandó, cuando ya se entregó: a quién, qué dinero le traen y qué paga. Lo que el conductor apunta de ese dinero no
/// sale aquí.
class DomicilioRecibido extends ConsumerWidget {
  const new({required this.solicitud, required this.viaje, super.key});

  final Solicitud solicitud;
  final Viaje? viaje;

  void _llamar(
    BuildContext context,
    WidgetRef ref,
    Medio medio,
    String telefono,
  ) => contactar(
    context,
    ref,
    medio,
    telefono,
    origen: Origen.viaje(solicitud.id),
    asunto: 'te escribo por mi domicilio en SoliciViajeMoto.',
  );

  /// La app no media en el dinero: solo ayuda a hablarlo.
  Future<void> _problema(
    BuildContext context,
    WidgetRef ref,
    String nombre,
    String telefono,
  ) async {
    final medio = await abrirHoja<Medio>(
      context,
      titulo: 'Háblalo con $nombre',
      cuerpo: (_, _) => const Nota(
        texto:
            'El dinero es entre ustedes dos: la app no cobra, no lo guarda y no puede reclamarlo. Llámalo o escríbele y '
            'aclárenlo.',
        icono: Icons.info,
      ),
      pie: (context) => [
        Boton(
          key: const Key('problema-llamar'),
          texto: 'Llamar a $nombre',
          icono: Icons.call,
          alPulsar: () => Navigator.of(context).pop(Medio.llamada),
        ),
        Boton(
          key: const Key('problema-sms'),
          texto: 'Escribirle un SMS',
          icono: Icons.sms,
          tipo: TipoBoton.tonal,
          alPulsar: () => Navigator.of(context).pop(Medio.sms),
        ),
      ],
    );
    if (medio == null || !context.mounted) return;
    _llamar(context, ref, medio, telefono);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final v = viaje;
    final d = solicitud.domicilio!;
    final conductor = v == null ? 'el conductor' : primerNombre(v.nombre);
    final quien = [
      d.recibe,
      v?.domicilio?.recibe,
    ].nonNulls.map(primerNombre).firstOrNull;
    final telefono = v?.telefono;
    final entregado = d.entregadoEn;
    final hora = entregado == null
        ? null
        : horaDelDia(context, entregado, ref.read(relojProvider)());
    final aclarar = d.entrega == Entrega.porAclarar;
    final envio = importeTexto(v?.precio, v?.moneda);
    void alInicio() {
      context.go(Rutas.inicio);
      ref.read(pedidoEnCursoProvider.notifier).quitar(solicitud.id);
    }

    return PantallaConPie(
      cabecera: Cabecera(
        titulo: 'Tu domicilio',
        alVolver: alInicio,
        accion: const BotonAyuda(guia: guiaDomicilioRecibido, vidrio: false),
      ),
      cuerpo: [
        Center(
          child: IconoCirculo(
            icono: aclarar ? Icons.help : Icons.check_circle,
            tono: aclarar ? Tono.acento : Tono.exito,
            grande: true,
          ),
        ),
        const SizedBox(height: Medidas.sm),
        Semantics(
          header: true,
          liveRegion: true,
          child: Text(
            aclarar
                ? '${capital(conductor)} dice que lo entregó'
                : quien == null
                ? 'Tu paquete ya se entregó'
                : '$quien ya lo recibió',
            key: const Key('domicilio-recibido'),
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleLarge,
          ),
        ),
        if (hora != null) ...[
          const SizedBox(height: Medidas.xs),
          Text(
            horaEntera(aclarar ? hora : '$hora, con el código.'),
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: Letra.cuerpo,
              color: Paleta.de(context).tenue,
            ),
          ),
        ],
        const SizedBox(height: Medidas.m),
        if (aclarar) ...[
          Nota(
            key: const Key('por-aclarar'),
            texto:
                'Por aclarar: ${enMedio(d.porQue ?? 'Se entregó sin comprobar el código')}. Pregunta a '
                '${quien ?? 'quien recibe'} si lo tiene.',
            icono: Icons.info,
            tono: TonoNota.aviso,
          ),
          const SizedBox(height: Medidas.sm),
        ],
        KeyedSubtree(
          key: const Key('cuentas-recibido'),
          child: TablaCuentas([
            if (d.cobro case final cobro?)
              Cuenta(
                '${capital(conductor)} te trae',
                importeTexto(cobro.toDouble(), 'CUP'),
                grande: true,
              ),
            if (d.paga == PagaEnvio.manda)
              Cuenta('Tú le pagas el envío', envio)
            else
              Cuenta('El envío lo paga ${quien ?? 'quien recibe'}', envio),
          ]),
        ),
        const SizedBox(height: Medidas.sm),
        const Nota(
          texto: 'El dinero se lo dan en la mano. La app no cobra nada.',
          icono: Icons.payments,
        ),
        if (telefono != null)
          EnlaceAccion(
            key: const Key('problema-dinero'),
            texto: 'Hay un problema con el dinero',
            icono: Icons.report_problem,
            alPulsar: () => _problema(context, ref, conductor, telefono),
          ),
        const SizedBox(height: Medidas.sm),
        GuardarConductor(solicitud: solicitud.id, viaje: v),
      ],
      pie: [
        Boton(
          key: const Key('boton-al-inicio'),
          texto: 'Volver al inicio',
          icono: Icons.home,
          alPulsar: alInicio,
        ),
        if (telefono != null) ...[
          const SizedBox(height: Medidas.s),
          Boton(
            key: const Key('boton-llamar'),
            texto: 'Llamar a $conductor',
            icono: Icons.call,
            tipo: TipoBoton.tonal,
            alPulsar: () => _llamar(context, ref, Medio.llamada, telefono),
          ),
        ],
      ],
    );
  }
}
