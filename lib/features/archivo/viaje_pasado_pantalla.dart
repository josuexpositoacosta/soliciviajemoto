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
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/core/ui/viaje.dart';
import 'package:soliciviajemoto/features/archivo/apuntar_cobrado.dart';
import 'package:soliciviajemoto/features/archivo/archivo_repositorio.dart';
import 'package:soliciviajemoto/features/archivo/archivo_viajes.dart';
import 'package:soliciviajemoto/features/archivo/lista_viajes.dart';
import 'package:soliciviajemoto/features/conductores/contactar.dart';
import 'package:soliciviajemoto/features/conductores/guardar_conductor.dart';
import 'package:soliciviajemoto/features/lugares/mis_lugares.dart';
import 'package:soliciviajemoto/features/lugares/pedir_a.dart';
import 'package:soliciviajemoto/features/pedidos/domicilio.dart';
import 'package:soliciviajemoto/features/pedidos/entregas.dart';
import 'package:soliciviajemoto/features/pedidos/formato.dart';
import 'package:soliciviajemoto/features/pedidos/pedido.dart';
import 'package:soliciviajemoto/features/pedidos/pedidos_repositorio.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_domicilio.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_viaje.dart' show Chapa;

/// El detalle de un viaje del archivo.
class ViajePasadoPantalla extends ConsumerWidget {
  const new({required this.viaje, super.key});

  final ViajePasado viaje;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = Paleta.de(context);
    // Lo apuntado cambia la fila de la lista: se enseña la de ahora.
    final v =
        ref.watch(
          archivoProvider.select(
            (e) => e.lista?.where((x) => x.id == viaje.id).firstOrNull,
          ),
        ) ??
        viaje;
    final ahora = ref.read(relojProvider)();
    final (estado, icono, tono) = estadoViaje(v);
    final precio = precioViaje(v);
    final nombre = v.nombre;
    final destino = v.destino;
    final d = v.domicilio;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: Medidas.anchoMaximo),
            child: Column(
              children: [
                Cabecera(
                  titulo: d == null ? 'Tu viaje' : 'Tu domicilio',
                  accion: const BotonAyuda(
                    guia: guiaViajePasado,
                    vidrio: false,
                  ),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.all(Medidas.m),
                    children: [
                      Text(
                        cuandoViaje(context, v, ahora),
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      const SizedBox(height: Medidas.s),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Etiqueta(
                          texto: estado,
                          icono: icono,
                          tono: tono,
                        ),
                      ),
                      const SizedBox(height: Medidas.m),
                      Tarjeta(
                        key: const Key('viaje-pasado-trayecto'),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Ruta(
                              recogida: v.desde ?? 'Sin referencia',
                              destino: destino,
                            ),
                            if (precio != null) ...[
                              const SizedBox(height: Medidas.sm),
                              MergeSemantics(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      v.aAcordar
                                          ? v.precio == null
                                                ? 'Precio'
                                                : 'Lo que cobraste'
                                          : d != null
                                          ? 'Precio del envío'
                                          : v.soyConductor
                                          ? 'Precio acordado'
                                          : v.estado ==
                                                EstadoSolicitud.completada
                                          ? 'Acordaste pagar'
                                          : 'Precio que acordaste',
                                      style: TextStyle(
                                        fontSize: Letra.pequeno,
                                        color: p.tenue,
                                      ),
                                    ),
                                    Text(
                                      precio,
                                      style: Letra.titular(
                                        Letra.titulo,
                                        color: p.primarioTexto,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      if (d != null) ...[
                        const SizedBox(height: Medidas.sm),
                        _Domicilio(viaje: v, domicilio: d, ahora: ahora),
                      ],
                      if (v.sePuedeApuntar(ahora)) ...[
                        const SizedBox(height: Medidas.sm),
                        ApuntarCobrado(solicitudId: v.id),
                      ],
                      const SizedBox(height: Medidas.m),
                      EtiquetaGrupo(
                        !v.soyConductor
                            ? 'Conductor'
                            : d == null
                            ? 'Cliente'
                            : 'Quien lo mandó',
                      ),
                      const SizedBox(height: Medidas.s),
                      Row(
                        children: [
                          if (nombre != null) ...[
                            Avatar(iniciales: inicialesDe(nombre)),
                            const SizedBox(width: Medidas.sm),
                          ],
                          Expanded(
                            child: Text(
                              nombre ?? 'Borró su cuenta',
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: Medidas.sm),
                      if (nombre != null &&
                          v.estado != EstadoSolicitud.cancelada)
                        _Contacto(viaje: v),
                      if (v.estado == EstadoSolicitud.cancelada)
                        Nota(
                          texto:
                              'De un ${d == null ? 'viaje' : 'domicilio'} cancelado no se guarda el contacto.',
                          icono: Icons.info,
                        ),
                      // «Otra vez» pide un viaje.
                      if (!v.soyConductor && destino != null && d == null) ...[
                        const SizedBox(height: Medidas.m),
                        Boton(
                          key: const Key('viaje-pedir-otra-vez'),
                          texto: 'Pedir otra vez',
                          icono: Icons.replay,
                          alPulsar: () => pedirA(
                            context,
                            ref,
                            DestinoViaje(
                              texto: destino,
                              punto: v.destinoPunto,
                              tipo: v.tipo,
                            ),
                            otraVez: true,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Qué se llevó, cómo se entregó y las cuentas.
class _Domicilio extends ConsumerWidget {
  const new({
    required this.viaje,
    required this.domicilio,
    required this.ahora,
  });

  final ViajePasado viaje;
  final Domicilio domicilio;
  final DateTime ahora;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final d = domicilio;
    final cobro = d.cobro;
    // Lo de estos días sigue entero en el teléfono: ahí se apunta o se deshace lo del dinero.
    final reciente = viaje.soyConductor
        ? ref.watch(entregasProvider.select((e) => e[viaje.id]))
        : null;
    final dado = reciente?.domicilio.devueltoEn ?? d.devueltoEn;
    return Column(
      key: const Key('viaje-pasado-domicilio'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TablaCuentas([
          Cuenta('Qué se llevó', d.resumen),
          if (cobro != null)
            Cuenta(
              viaje.soyConductor ? 'Para quien lo mandó' : 'Te traía',
              importeTexto(cobro.toDouble(), 'CUP'),
            ),
          Cuenta(
            'El envío lo pagaba',
            d.paga == PagaEnvio.recibe
                ? 'quien recibe'
                : viaje.soyConductor
                ? 'quien lo mandó'
                : 'tú',
          ),
          if (d.entregadoEn case final hora?)
            Cuenta('Se entregó', horaDelDia(context, hora, ahora)),
          if (dado != null && viaje.soyConductor)
            Cuenta('Le diste el dinero', horaDelDia(context, dado, ahora)),
        ]),
        if (d.porQue case final porQue?) ...[
          const SizedBox(height: Medidas.sm),
          Nota(
            key: const Key('viaje-pasado-motivo'),
            texto: '$porQue.',
            icono: Icons.info,
            tono: TonoNota.aviso,
          ),
        ],
        if (reciente?.entregada ?? false) ...[
          const SizedBox(height: Medidas.sm),
          Boton(
            key: const Key('ver-cuentas'),
            texto: 'Ver las cuentas',
            icono: Icons.payments,
            tipo: TipoBoton.tonal,
            alPulsar: () =>
                context.push(Rutas.viajeConductor(viaje.id)).ignore(),
          ),
        ],
      ],
    );
  }
}

/// Se pide al abrir el viaje: lo que el conductor oculte hoy no sale.
class _Contacto extends ConsumerWidget {
  const new({required this.viaje});

  final ViajePasado viaje;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = Paleta.de(context);
    final leido = ref.watch(contactoViajeProvider(viaje.id));
    if (leido.isLoading) {
      return const Padding(
        padding: EdgeInsets.all(Medidas.m),
        child: Center(
          child: CircularProgressIndicator(
            semanticsLabel: 'Mirando cómo contactar',
          ),
        ),
      );
    }
    if (leido.error case final error?) {
      final sinRed =
          error is PedidoFallido && error.motivo == MotivoFallo.sinRed;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Nota(
            key: const Key('fallo-contacto'),
            texto: sinRed
                ? 'Sin conexión: su teléfono solo se puede mirar con internet.'
                      '${viaje.soyConductor ? '' : ' Si lo guardaste, está en Conductores.'}'
                : '$error',
            icono: sinRed ? Icons.cloud_off : Icons.error,
            tono: TonoNota.aviso,
          ),
          const SizedBox(height: Medidas.s),
          Align(
            alignment: Alignment.centerLeft,
            child: ChipOpcion(
              key: const Key('reintentar-contacto'),
              texto: 'Reintentar',
              icono: Icons.refresh,
              seleccionado: false,
              alPulsar: () => ref.invalidate(contactoViajeProvider(viaje.id)),
            ),
          ),
        ],
      );
    }
    final c = leido.value;
    if (c == null) return const SizedBox.shrink();
    final nombre = primerNombre(viaje.nombre!);
    final transporte = [?c.tipo?.nombre, ?c.marca, ?c.color?.toLowerCase()];
    final telefono = c.telefono;
    // Solo cuenta lo del cliente a su conductor.
    final origen = viaje.soyConductor ? null : Origen.viaje(viaje.id);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (transporte.isNotEmpty) ...[
          Text(
            transporte.join(' · '),
            style: TextStyle(fontSize: Letra.cuerpo, color: p.tenue),
          ),
          const SizedBox(height: Medidas.s),
        ],
        if (c.chapa case final chapa?) ...[
          Align(
            alignment: Alignment.centerLeft,
            child: Chapa(chapa, pequena: true),
          ),
          const SizedBox(height: Medidas.sm),
        ],
        if (telefono != null) ...[
          Boton(
            key: const Key('boton-llamar'),
            texto: 'Llamar a $nombre',
            icono: Icons.call,
            tipo: TipoBoton.tonal,
            alPulsar: () => contactar(
              context,
              ref,
              Medio.llamada,
              telefono,
              origen: origen,
            ),
          ),
          const SizedBox(height: Medidas.s),
          Boton(
            key: const Key('boton-sms'),
            texto: 'Enviar SMS',
            icono: Icons.sms,
            tipo: TipoBoton.tonal,
            alPulsar: () => contactar(
              context,
              ref,
              Medio.sms,
              telefono,
              origen: origen,
              asunto: asuntoViajePasado,
            ),
          ),
        ] else
          Nota(
            key: const Key('sin-telefono'),
            texto: viaje.soyConductor
                ? viaje.domicilio == null
                      ? 'El teléfono del cliente solo se ve mientras dura el viaje.'
                      : 'El teléfono de quien lo mandó solo se ve mientras lo llevas.'
                : 'El teléfono de $nombre ahora no está disponible.',
            icono: Icons.phone_disabled,
          ),
        if (c.guardado) ...[
          const SizedBox(height: Medidas.sm),
          const Align(
            alignment: Alignment.centerLeft,
            child: Etiqueta(
              key: Key('ya-guardado'),
              texto: 'Guardado en Conductores',
              icono: Icons.bookmark_added,
            ),
          ),
        ] else if (c.guardable) ...[
          const SizedBox(height: Medidas.sm),
          GuardarConductor(solicitud: viaje.id, viaje: null, soloBoton: true),
        ],
      ],
    );
  }
}
