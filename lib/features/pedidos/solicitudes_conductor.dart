import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/core/router/rutas.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/core/ui/viaje.dart';
import 'package:soliciviajemoto/features/pedidos/conductor_control.dart';
import 'package:soliciviajemoto/features/pedidos/en_primer_plano.dart';
import 'package:soliciviajemoto/features/pedidos/formato.dart';
import 'package:soliciviajemoto/features/pedidos/pedido.dart';
import 'package:soliciviajemoto/features/pedidos/pedidos_repositorio.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';

/// «Ahora», «Hoy · 15:30», «Viernes 25 · 8:00».
String cuandoTexto(BuildContext context, DateTime? hora, DateTime ahora) =>
    hora == null
    ? 'Ahora'
    : '${diaTexto(hora, ahora)} · '
          '${horaTexto(hora, de24: MediaQuery.alwaysUse24HourFormatOf(context))}';

/// Arriba en P10: los viajes conseguidos y lo que haya pasado con ellos. Es además quien enciende y apaga las consultas
/// del conductor, así que sigue vivo aunque la lista se desplace.
///
/// Con [soloAcabar], en la pantalla de licencia: los viajes en marcha, sin consultar solicitudes, que necesitan licencia.
class ViajesConductor extends ConsumerStatefulWidget {
  const new({super.key, this.soloAcabar = false});

  final bool soloAcabar;

  @override
  ConsumerState<ViajesConductor> createState() => _ViajesConductorState();
}

class _ViajesConductorState extends ConsumerState<ViajesConductor>
    with AutomaticKeepAliveClientMixin, EnPrimerPlano {
  bool _aLaVista = true;

  ConductorControl get _control => ref.read(conductorProvider.notifier);

  @override
  bool get wantKeepAlive => true;

  @override
  void alCambiarPlano({required bool visible}) {
    _actualizarLista();
    _control.app(delante: visible);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Tapado por otra pestaña o por otra pantalla encima.
    _aLaVista = Visibility.of(context) && TickerMode.valuesOf(context).enabled;
    scheduleMicrotask(() {
      if (!mounted) return;
      _actualizarLista();
      _abrirElegido();
    });
  }

  void _actualizarLista() {
    final disponible = ref.read(perfilProvider).value?.disponible ?? false;
    _control.lista(
      activa: _aLaVista && disponible && !widget.soloAcabar,
      disponible: disponible,
    );
  }

  void _abrirElegido() {
    if (!_aLaVista) return;
    final id = _control.tomarElegido();
    if (id != null) context.push(Rutas.viajeConductor(id)).ignore();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    ref
      ..listen(
        perfilProvider.select((p) => p.value?.disponible),
        (_, _) => _actualizarLista(),
      )
      ..listen(conductorProvider.select((e) => e.viajes), (_, _) {
        _abrirElegido();
      });
    final estado = ref.watch(conductorProvider);
    final ahora = ref.read(relojProvider)();
    final p = Paleta.de(context);
    final radio = BorderRadius.circular(Medidas.radioTarjeta);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (estado.noticia case final noticia?)
          Padding(
            padding: const EdgeInsets.only(top: Medidas.s, bottom: Medidas.s),
            child: Tarjeta(
              color: p.peligroSuave,
              child: Row(
                children: [
                  Expanded(
                    child: Nota(
                      key: const Key('noticia-conductor'),
                      texto: noticia,
                      icono: Icons.info,
                      error: true,
                    ),
                  ),
                  BotonRedondo(
                    icono: Icons.close,
                    descripcion: 'Quitar el aviso',
                    alPulsar: _control.olvidarNoticia,
                  ),
                ],
              ),
            ),
          ),
        for (final v in estado.viajes ?? const <Viaje>[])
          if (!widget.soloAcabar || !v.olvidado(ahora))
            Padding(
              padding: const EdgeInsets.only(top: Medidas.s, bottom: Medidas.s),
              child: Semantics(
                button: true,
                child: Material(
                  color: p.primarioSuave,
                  borderRadius: radio,
                  child: InkWell(
                    key: Key('viaje-${v.id}'),
                    borderRadius: radio,
                    onTap: () =>
                        context.push(Rutas.viajeConductor(v.id)).ignore(),
                    child: Padding(
                      padding: const EdgeInsets.all(Medidas.m),
                      child: Row(
                        children: [
                          const IconoCirculo(icono: Icons.handshake),
                          const SizedBox(width: Medidas.sm),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Viaje con ${primerNombre(v.nombre)}',
                                  style: const TextStyle(
                                    fontSize: Letra.cuerpo,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: Medidas.xxs),
                                Text(
                                  [
                                    if (v.recogidaEn.isAfter(ahora))
                                      cuandoTexto(context, v.recogidaEn, ahora),
                                    v.referencia ??
                                        v.destino ??
                                        'Ver los datos',
                                  ].join(' · '),
                                  style: TextStyle(
                                    fontSize: Letra.pequeno,
                                    color: p.tenue,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Icon(Icons.chevron_right, color: p.tenue),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
        if (estado.falloViajes && estado.viajes == null)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: Medidas.s),
            child: Nota(
              texto: 'No pudimos mirar si tienes viajes pendientes.',
              icono: Icons.cloud_off,
              error: true,
            ),
          ),
      ],
    );
  }
}

/// Abajo en P10: las solicitudes cerca, con «Actualizar» y la oferta que ya se haya hecho.
class SolicitudesConductor extends ConsumerWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = Paleta.de(context);
    final disponible = ref.watch(
      perfilProvider.select((x) => x.value?.disponible ?? false),
    );
    final estado = ref.watch(conductorProvider);
    final lista = estado.solicitudes ?? const <SolicitudCercana>[];
    final sinOferta = lista.where((s) => s.oferta == null).length;
    final primera = lista.where((s) => s.oferta == null).firstOrNull;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: Medidas.s,
          runSpacing: Medidas.xs,
          children: [
            Semantics(
              header: true,
              child: Text(
                'Solicitudes cerca',
                style: Letra.titular(
                  Letra.grande,
                  color: p.texto,
                  espaciado: 0,
                ),
              ),
            ),
            if (sinOferta > 0)
              Etiqueta(
                texto: sinOferta == 1 ? '1 nueva' : '$sinOferta nuevas',
                tono: Tono.primario,
              ),
          ],
        ),
        const SizedBox(height: Medidas.sm),
        if (!disponible)
          const _Vacio(
            icono: Icons.notifications_off,
            texto: 'Activa «Disponible» para ver las solicitudes de clientes cerca.',
          )
        else ...[
          if (estado.fallo case final fallo?) ...[
            Nota(
              key: const Key('fallo-solicitudes'),
              texto: fallo.motivo == MotivoFallo.sinRed
                  ? 'Sin conexión. Se vuelve a intentar cada minuto.'
                  : fallo.mensaje,
              icono: fallo.motivo == MotivoFallo.sinRed
                  ? Icons.cloud_off
                  : Icons.error,
              error: true,
            ),
            const SizedBox(height: Medidas.sm),
          ],
          if (lista.isEmpty && estado.fallo == null)
            _Vacio(
              icono: Icons.notifications_none,
              texto: estado.sinPosicion
                  ? 'Buscando tu ubicación para ver las solicitudes de cerca…'
                  : estado.solicitudes == null
                  ? 'Buscando solicitudes…'
                  : 'Aún no hay solicitudes cerca. Se mira cada minuto mientras tengas esto abierto.',
            ),
          if (lista.any((s) => s.recogida != null)) ...[
            Boton(
              key: const Key('ver-solicitudes-en-mapa'),
              texto: 'Ver en el mapa',
              tipo: TipoBoton.tonal,
              icono: Icons.map,
              alto: Medidas.altoToque,
              alPulsar: () => context.push(Rutas.solicitudesMapa).ignore(),
            ),
            const SizedBox(height: Medidas.sm),
          ],
          for (final s in lista) ...[
            TarjetaSolicitud(
              key: Key('solicitud-${s.id}'),
              solicitud: s,
              principal: identical(s, primera),
              alOfrecer: () => context.push(Rutas.ofertar(s.id)).ignore(),
            ),
            const SizedBox(height: Medidas.sm),
          ],
          const SizedBox(height: Medidas.s),
          Boton(
            key: const Key('boton-actualizar-solicitudes'),
            texto: 'Actualizar',
            tipo: TipoBoton.tonal,
            icono: Icons.refresh,
            alto: Medidas.altoToque,
            cargando: estado.consultando,
            alPulsar: () =>
                unawaited(ref.read(conductorProvider.notifier).actualizar()),
          ),
        ],
      ],
    );
  }
}

class _Vacio extends StatelessWidget {
  const new({required this.icono, required this.texto});

  final IconData icono;
  final String texto;

  @override
  Widget build(BuildContext context) => Tarjeta(
    child: Row(
      children: [
        IconoCirculo(icono: icono, tono: Tono.neutro),
        const SizedBox(width: Medidas.sm),
        Expanded(
          child: Text(
            texto,
            style: TextStyle(
              fontSize: Letra.cuerpo,
              color: Paleta.de(context).tenue,
            ),
          ),
        ),
      ],
    ),
  );
}

/// «Tarjeta de solicitud» del diseño, con la nota del cliente y la oferta propia.
class TarjetaSolicitud extends ConsumerWidget {
  const new({
    required this.solicitud,
    required this.principal,
    required this.alOfrecer,
    super.key,
  });

  final SolicitudCercana solicitud;

  /// Solo una lleva el botón amarillo.
  final bool principal;
  final VoidCallback alOfrecer;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = Paleta.de(context);
    final s = solicitud;
    final distancia = distanciaTexto(s.distancia);
    return Tarjeta(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (s.paraTi) ...[
            TeEligio(solicitud: s),
            const SizedBox(height: Medidas.sm),
          ],
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: Medidas.s,
            runSpacing: Medidas.xs,
            children: [
              Text(
                distancia,
                style: Letra.titular(Letra.subtitulo, color: p.primarioTexto),
              ),
              Etiqueta(
                texto: cuandoTexto(context, s.hora, ref.read(relojProvider)()),
                icono: s.hora == null ? Icons.bolt : Icons.schedule,
                tono: Tono.acento,
              ),
            ],
          ),
          const SizedBox(height: Medidas.m),
          Ruta(
            recogida: s.referencia ?? 'El cliente no dio referencia',
            destino: s.destino,
          ),
          if (s.recogida != null) ...[
            const SizedBox(height: Medidas.sm),
            LargoViaje(solicitud: s),
          ],
          if (s.nota case final nota?) ...[
            const SizedBox(height: Medidas.sm),
            Nota(texto: nota, icono: Icons.sticky_note_2),
          ],
          if (s.oferta case final o?) ...[
            const SizedBox(height: Medidas.sm),
            Align(
              alignment: Alignment.centerLeft,
              child: EtiquetaOferta(key: Key('mi-oferta-${s.id}'), oferta: o),
            ),
          ],
          const SizedBox(height: Medidas.m),
          Boton(
            key: Key('ofrecer-${s.id}'),
            texto: textoOfrecer(s),
            tipo: principal ? TipoBoton.primario : TipoBoton.tonal,
            alto: Medidas.altoToque,
            alPulsar: alOfrecer,
          ),
        ],
      ),
    );
  }
}

/// «Te eligió a ti» y, mientras no haya ofrecido, cuánto le queda para verla él solo.
class TeEligio extends ConsumerStatefulWidget {
  const new({required this.solicitud, super.key});

  final SolicitudCercana solicitud;

  @override
  ConsumerState<TeEligio> createState() => _TeEligioState();
}

class _TeEligioState extends ConsumerState<TeEligio> {
  Timer? _reloj;

  /// null = el servidor no lo dijo: no se inventa.
  Duration? get _queda =>
      widget.solicitud.soloTuyaHasta?.difference(ref.read(relojProvider)());

  @override
  void initState() {
    super.initState();
    _contar();
  }

  @override
  void didUpdateWidget(TeEligio antes) {
    super.didUpdateWidget(antes);
    _contar();
  }

  void _contar() {
    _reloj?.cancel();
    if ((_queda ?? Duration.zero) <= Duration.zero) return;
    _reloj = Timer.periodic(const Duration(seconds: 1), (reloj) {
      if ((_queda ?? Duration.zero) <= Duration.zero) reloj.cancel();
      setState(() {});
    });
  }

  @override
  void dispose() {
    _reloj?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final queda = _queda;
    final segundos = queda == null
        ? null
        : (queda.inMilliseconds / 1000).ceil();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          liveRegion: true,
          child: const Etiqueta(
            key: Key('te-eligio'),
            texto: 'Te eligió a ti',
            icono: Icons.star,
            tono: Tono.primario,
          ),
        ),
        if (segundos != null && widget.solicitud.oferta == null) ...[
          const SizedBox(height: Medidas.xs),
          Nota(
            key: const Key('ventaja'),
            texto: segundos > 0
                ? 'Solo tú la ves durante $segundos s más.'
                : 'Los demás conductores ya pueden verla.',
            icono: segundos > 0 ? Icons.timer : Icons.group,
          ),
        ],
      ],
    );
  }
}

/// Lo que se puede hacer con una solicitud, según su oferta.
String textoOfrecer(SolicitudCercana s) => switch (s.oferta?.estado) {
  null || EstadoOferta.retirada => 'Ofrecer precio',
  EstadoOferta.rechazada => 'Ofrecer otro precio',
  _ => 'Cambiar o retirar',
};

/// Cuánto hay de la recogida al destino, dicho en línea recta: la app no sabe la ruta por las calles.
class LargoViaje extends StatelessWidget {
  const new({required this.solicitud, super.key});

  final SolicitudCercana solicitud;

  @override
  Widget build(BuildContext context) {
    final largo = solicitud.largo;
    return Nota(
      texto: largo == null
          ? 'El cliente no marcó el destino en el mapa'
          : largoTexto(largo),
      icono: Icons.straighten,
    );
  }
}

/// «150 CUP · esperando respuesta».
class EtiquetaOferta extends StatelessWidget {
  const new({required this.oferta, super.key});

  final MiOferta oferta;

  @override
  Widget build(BuildContext context) {
    final (texto, icono, tono) = switch (oferta.estado) {
      EstadoOferta.enviada => (
        'esperando respuesta',
        Icons.hourglass_top,
        Tono.primario,
      ),
      EstadoOferta.aceptada => ('aceptada', Icons.check_circle, Tono.exito),
      EstadoOferta.rechazada => ('rechazada', Icons.block, Tono.peligro),
      EstadoOferta.retirada => ('retirada', Icons.block, Tono.peligro),
    };
    return Etiqueta(
      texto: '${precioTexto(oferta.precio)} ${oferta.moneda} · $texto',
      icono: icono,
      tono: tono,
    );
  }
}
