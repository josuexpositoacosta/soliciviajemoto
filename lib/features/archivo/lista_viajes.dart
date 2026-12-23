import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/core/router/rutas.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/fila.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/features/archivo/archivo_repositorio.dart';
import 'package:soliciviajemoto/features/archivo/archivo_viajes.dart';
import 'package:soliciviajemoto/features/pedidos/formato.dart';
import 'package:soliciviajemoto/features/pedidos/pedido.dart';
import 'package:soliciviajemoto/features/pedidos/pedidos_repositorio.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart';

/// Cómo acabó [v], para la etiqueta.
(String, IconData, Tono) estadoViaje(ViajePasado v) => switch (v.estado) {
  EstadoSolicitud.completada => ('Terminado', Icons.check_circle, Tono.exito),
  EstadoSolicitud.cancelada => (
    switch (v.canceladaPor) {
      null => 'Cancelado',
      final p when (p == ParteViaje.conductor) == v.soyConductor =>
        'Lo cancelaste',
      ParteViaje.conductor => 'Lo canceló el conductor',
      ParteViaje.cliente => 'Lo canceló el cliente',
    },
    Icons.cancel,
    Tono.neutro,
  ),
  _ => ('Sin cerrar', Icons.help, Tono.acento),
};

String? precioViaje(ViajePasado v) => v.precio != null
    ? '${precioTexto(v.precio!)}\u00A0${v.moneda}'
    : v.aAcordar
    ? 'A acordar'
    : null;

String cuandoViaje(BuildContext context, ViajePasado v, DateTime ahora) =>
    '${fechaPasadaTexto(v.fecha, ahora)}, '
    '${horaTexto(v.fecha, de24: MediaQuery.alwaysUse24HourFormatOf(context))}';

/// Los viajes pasados, para meter en una lista que se desplaza. Solo los pide mientras está a la vista.
class ListaViajes extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<ListaViajes> createState() => _ListaViajesState();
}

class _ListaViajesState extends ConsumerState<ListaViajes> {
  late final AppLifecycleListener _ciclo;
  bool _visible = false;

  void _abrir() {
    // Fuera de la construcción: cambia el estado.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(ref.read(archivoProvider.notifier).abrir());
    });
  }

  @override
  void initState() {
    super.initState();
    _ciclo = AppLifecycleListener(
      onShow: () {
        if (_visible) _abrir();
      },
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final antes = _visible;
    // Tapada por otra pestaña (IndexedStack) o por otra pantalla encima.
    _visible = Visibility.of(context) && TickerMode.valuesOf(context).enabled;
    if (_visible && !antes) _abrir();
  }

  @override
  void dispose() {
    _ciclo.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final estado = ref.watch(archivoProvider);
    final control = ref.read(archivoProvider.notifier);
    final ahora = ref.read(relojProvider)();
    final lista = estado.lista;
    final fallo = estado.fallo;
    final hora = estado.hora;
    final sinRed = fallo?.motivo == MotivoFallo.sinRed;
    return Column(
      key: const Key('lista-viajes'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (fallo != null) ...[
          Nota(
            key: const Key('fallo-viajes'),
            texto: lista == null || hora == null
                ? fallo.mensaje
                : '${sinRed ? 'Sin conexión' : 'No se pudo consultar'}: esto es lo guardado en tu teléfono, de '
                      '${pasadoTexto(hora, ahora).toLowerCase()} '
                      '${aLasTexto(hora, de24: MediaQuery.alwaysUse24HourFormatOf(context))}.',
            icono: sinRed ? Icons.cloud_off : Icons.error,
            tono: TonoNota.aviso,
          ),
          const SizedBox(height: Medidas.s),
          Align(
            alignment: Alignment.centerLeft,
            child: ChipOpcion(
              key: const Key('reintentar-viajes'),
              texto: 'Reintentar',
              icono: Icons.refresh,
              seleccionado: false,
              alPulsar: control.actualizar,
            ),
          ),
          const SizedBox(height: Medidas.sm),
        ],
        if (lista == null) ...[
          if (estado.cargando)
            const Padding(
              padding: EdgeInsets.all(Medidas.l),
              child: Center(
                child: CircularProgressIndicator(
                  semanticsLabel: 'Mirando tus viajes',
                ),
              ),
            ),
        ] else if (lista.isEmpty)
          const MensajeCentrado(
            icono: Icons.history,
            titulo: 'Aún no hay viajes',
            detalle: 'Aquí quedan los de los últimos 12 meses.',
          )
        else ...[
          for (final (i, v) in lista.indexed) ...[
            _Fila(
              key: Key('viaje-pasado-${v.id}'),
              viaje: v,
              ahora: ahora,
              primero: i == 0,
            ),
            const SizedBox(height: Medidas.sm),
          ],
          if (estado.falloMas case final f?) ...[
            Nota(
              key: const Key('fallo-mas-viajes'),
              texto: f.mensaje,
              icono: Icons.error,
              tono: TonoNota.aviso,
            ),
            const SizedBox(height: Medidas.sm),
          ],
          if (estado.mas)
            Boton(
              key: const Key('ver-mas-viajes'),
              texto: estado.cargandoMas ? 'Buscando…' : 'Ver más viajes',
              icono: Icons.expand_more,
              tipo: TipoBoton.tonal,
              cargando: estado.cargandoMas,
              alPulsar: control.verMas,
            )
          else
            Text(
              'Son los viajes de los últimos 12 meses.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: Letra.pequeno,
                color: Paleta.de(context).tenue,
              ),
            ),
        ],
      ],
    );
  }
}

class _Fila extends StatelessWidget {
  const new({
    required this.viaje,
    required this.ahora,
    required this.primero,
    super.key,
  });

  /// El que señala la ayuda.
  final bool primero;

  final ViajePasado viaje;
  final DateTime ahora;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    final (estado, icono, tono) = estadoViaje(viaje);
    final precio = precioViaje(viaje);
    final radio = BorderRadius.circular(Medidas.radioTarjeta);
    final tenue = TextStyle(fontSize: Letra.pequeno, color: p.tenue);
    return MergeSemantics(
      child: Semantics(
        button: true,
        child: Material(
          key: primero ? const Key('primer-viaje') : null,
          color: p.superficie,
          borderRadius: radio,
          child: InkWell(
            borderRadius: radio,
            onTap: () => context
                .push(Rutas.viajePasado(viaje.id), extra: viaje)
                .ignore(),
            child: Padding(
              padding: const EdgeInsets.all(Medidas.m),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    spacing: Medidas.sm,
                    children: [
                      Text(cuandoViaje(context, viaje, ahora), style: tenue),
                      if (precio != null)
                        Text(
                          precio,
                          style: Letra.titular(
                            Letra.grande,
                            color: p.primarioTexto,
                            espaciado: 0,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: Medidas.xs),
                  Text(
                    viaje.destino == null
                        ? 'Desde ${viaje.desde ?? 'la recogida'}'
                        : 'A ${viaje.destino}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: Letra.cuerpo,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (viaje.destino != null && viaje.desde != null)
                    Text(
                      'Desde ${viaje.desde}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: tenue,
                    ),
                  const SizedBox(height: Medidas.xs),
                  Text(
                    'Con ${viaje.nombre ?? 'una cuenta borrada'}',
                    style: const TextStyle(fontSize: Letra.cuerpo),
                  ),
                  const SizedBox(height: Medidas.s),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Etiqueta(texto: estado, icono: icono, tono: tono),
                  ),
                  if (viaje.sePuedeApuntar(ahora)) ...[
                    const SizedBox(height: Medidas.s),
                    Text(
                      'Toca para apuntar lo que cobraste',
                      style: TextStyle(
                        fontSize: Letra.pequeno,
                        fontWeight: FontWeight.w700,
                        color: p.primarioTexto,
                      ),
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
