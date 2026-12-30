import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:soliciviajemoto/core/hora_cuba.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/core/router/rutas.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/fila.dart';
import 'package:soliciviajemoto/core/ui/lista_por_partes.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/features/archivo/archivo_repositorio.dart';
import 'package:soliciviajemoto/features/archivo/archivo_viajes.dart';
import 'package:soliciviajemoto/features/pedidos/domicilio.dart';
import 'package:soliciviajemoto/features/pedidos/formato.dart';
import 'package:soliciviajemoto/features/pedidos/pedido.dart';
import 'package:soliciviajemoto/features/pedidos/pedidos_repositorio.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart';

/// Cómo acabó [v], para la etiqueta.
(String, IconData, Tono) estadoViaje(ViajePasado v) => switch (v.estado) {
  EstadoSolicitud.completada when v.domicilio?.entrega == Entrega.porAclarar =>
    ('Por aclarar', Icons.help, Tono.acento),
  EstadoSolicitud.completada when v.domicilio != null => (
    'Entregado',
    Icons.check_circle,
    Tono.exito,
  ),
  EstadoSolicitud.completada => ('Terminado', Icons.check_circle, Tono.exito),
  EstadoSolicitud.cancelada => (
    switch (v.canceladaPor) {
      null => 'Cancelado',
      final p when (p == ParteViaje.conductor) == v.soyConductor =>
        'Lo cancelaste',
      ParteViaje.conductor => 'Lo canceló el conductor',
      ParteViaje.cliente when v.domicilio != null =>
        'Lo canceló quien lo mandaba',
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

/// Los viajes pasados. Es un sliver: va en un [CustomScrollView]. Solo los pide mientras está a la vista, y los más viejos
/// al acercarse al final.
class ListaViajes extends ConsumerStatefulWidget {
  const new({super.key, this.soloConductor = false});

  /// En «Mi día»: solo lo que hizo como conductor, y delante lo que aún espera lo cobrado. Lo que pidió como cliente
  /// sigue en su historial.
  final bool soloConductor;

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
    final solo = widget.soloConductor;
    // Lo siguiente se pide tras el más viejo, aunque otro quede al final por el orden.
    var filas = lista != null && solo
        ? [
            ...lista.where((v) => v.sePuedeApuntar(ahora)),
            ...lista.where((v) => !v.sePuedeApuntar(ahora)),
          ]
        : lista;
    final primero = filas?.where((v) => !solo || v.soyConductor).firstOrNull;
    // Sin nada suyo y sin más que pedir, está vacía.
    if (solo && primero == null && !estado.mas && filas != null) filas = [];
    return SliverMainAxisGroup(
      key: const Key('lista-viajes'),
      slivers: [
        if (fallo != null)
          SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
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
            ),
          ),
        ListaPorPartes<ViajePasado>(
          filas: filas,
          clave: (v) => v.id,
          // Lo que pidió como cliente no ocupa sitio, pero cuenta para seguir pidiendo. El hueco va en cada fila.
          fila: (context, v, i) => solo && !v.soyConductor
              ? const SizedBox.shrink()
              : Padding(
                  padding: EdgeInsets.only(
                    top: v.id == primero?.id ? 0 : Medidas.sm,
                  ),
                  child: _Fila(
                    key: Key('viaje-pasado-${v.id}'),
                    viaje: v,
                    ahora: ahora,
                    primero: v.id == primero?.id,
                  ),
                ),
          hayMas: estado.mas,
          pedirMas: (_) => unawaited(control.verMas()),
          pidiendoMas: estado.cargandoMas,
          refrescando: estado.cargando,
          fallo: estado.falloMas?.mensaje,
          mientras: estado.cargando
              ? const Padding(
                  padding: EdgeInsets.all(Medidas.l),
                  child: Center(
                    child: CircularProgressIndicator(
                      semanticsLabel: 'Mirando tus viajes',
                    ),
                  ),
                )
              : null,
          vacio: const MensajeCentrado(
            icono: Icons.history,
            titulo: 'Aún no hay viajes',
            detalle: 'Aquí quedan los que hagas.',
          ),
          fin: Padding(
            padding: const EdgeInsets.only(top: Medidas.sm),
            child: Text(
              'No hay más. Los más antiguos se borran solos.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: Letra.pequeno,
                color: Paleta.de(context).tenue,
              ),
            ),
          ),
        ),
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
                  _FechaPrecio(
                    fecha: cuandoViaje(context, viaje, ahora),
                    precio: precio,
                  ),
                  const SizedBox(height: Medidas.xs),
                  Text(
                    viaje.domicilio != null
                        ? 'Domicilio · ${viaje.domicilio!.tipo}'
                        : viaje.destino == null
                        ? 'Desde ${viaje.desde ?? 'la recogida'}'
                        : 'A ${viaje.destino}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: Letra.cuerpo,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (viaje.desde != null &&
                      (viaje.destino != null || viaje.domicilio != null))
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
                    // Se toca la tarjeta entera, que abre donde se apunta.
                    const Align(
                      alignment: Alignment.centerLeft,
                      child: Etiqueta(
                        texto: 'Apuntar precio',
                        icono: Icons.edit,
                        tono: Tono.solido,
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

/// La fecha y el precio, puestos igual en todas las tarjetas: al lado si caben la fecha más larga y un precio grande, y
/// si no, el precio debajo. Depende del ancho y de la letra, nunca de lo que diga esta tarjeta.
class _FechaPrecio extends StatelessWidget {
  const new({required this.fecha, required this.precio});

  final String fecha;
  final String? precio;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    final estiloFecha = TextStyle(fontSize: Letra.pequeno, color: p.tenue);
    final estiloPrecio = Letra.titular(
      Letra.grande,
      color: p.primarioTexto,
      espaciado: 0,
    );
    final textoFecha = Text(fecha, style: estiloFecha);
    final precio = this.precio;
    if (precio == null) return textoFecha;
    final textoPrecio = Text(precio, style: estiloPrecio);
    final de24 = MediaQuery.alwaysUse24HourFormatOf(context);
    // La fecha con año más ancha que puede salir.
    final muestra = momentoEnCuba(2028, 5, 28, 12, 48);
    final fechaLarga =
        '${fechaPasadaTexto(muestra, momentoEnCuba(2030, 1, 1))}, '
        '${horaTexto(muestra, de24: de24)}';
    return LayoutBuilder(
      builder: (context, medidas) {
        final alLado =
            _ancho(context, fechaLarga, estiloFecha) +
                Medidas.sm +
                _ancho(
                  context,
                  '${precioTexto(99999)}\u00A0CUP',
                  estiloPrecio,
                ) <=
            medidas.maxWidth;
        return alLado
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Expanded(child: textoFecha),
                  const SizedBox(width: Medidas.sm),
                  textoPrecio,
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [textoFecha, textoPrecio],
              );
      },
    );
  }

  /// Lo que ocupa [texto] en una línea, con la letra del teléfono.
  static double _ancho(BuildContext context, String texto, TextStyle estilo) {
    var completo = DefaultTextStyle.of(context).style.merge(estilo);
    if (MediaQuery.boldTextOf(context)) {
      completo = completo.copyWith(fontWeight: FontWeight.bold);
    }
    final pintor = TextPainter(
      text: TextSpan(text: texto, style: completo),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final ancho = pintor.width;
    pintor.dispose();
    return ancho;
  }
}
