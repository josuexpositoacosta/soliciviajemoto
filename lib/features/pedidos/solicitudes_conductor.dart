import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/core/router/rutas.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/iconos.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/core/ui/viaje.dart';
import 'package:soliciviajemoto/features/lugares/lugar.dart';
import 'package:soliciviajemoto/features/pedidos/conductor_control.dart';
import 'package:soliciviajemoto/features/pedidos/domicilio.dart';
import 'package:soliciviajemoto/features/pedidos/domicilio_conductor.dart';
import 'package:soliciviajemoto/features/pedidos/en_primer_plano.dart';
import 'package:soliciviajemoto/features/pedidos/entregas.dart';
import 'package:soliciviajemoto/features/pedidos/formato.dart';
import 'package:soliciviajemoto/features/pedidos/pedido.dart';
import 'package:soliciviajemoto/features/pedidos/pedidos_repositorio.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';
import 'package:soliciviajemoto/features/rutas/camino.dart';

/// «Ahora», «Hoy · 15:30», «Viernes 25 · 8:00».
String cuandoTexto(BuildContext context, DateTime? hora, DateTime ahora) =>
    hora == null
    ? 'Ahora'
    : '${diaTexto(hora, ahora)} · '
          '${horaTexto(hora, de24: MediaQuery.alwaysUse24HourFormatOf(context))}';

/// Enciende y apaga las consultas del conductor según lo que se ve, y avisa de que un cliente le eligió. Uno por pantalla,
/// alrededor de todo: así no depende de qué parte se esté enseñando.
///
/// Con [soloAcabar], en la pantalla de licencia, no se consultan solicitudes, que necesitan licencia.
class ConsultasConductor extends ConsumerStatefulWidget {
  const new({
    required this.alElegido,
    required this.child,
    super.key,
    this.soloAcabar = false,
  });

  /// Le eligieron para este viaje. Se dice una vez y con la pantalla a la vista.
  final ValueChanged<String> alElegido;
  final bool soloAcabar;
  final Widget child;

  @override
  ConsumerState<ConsultasConductor> createState() => _ConsultasState();
}

class _ConsultasState extends ConsumerState<ConsultasConductor>
    with EnPrimerPlano {
  bool _aLaVista = true;

  ConductorControl get _control => ref.read(conductorProvider.notifier);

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
      _siElegido();
    });
  }

  void _actualizarLista() {
    final disponible = ref.read(perfilProvider).value?.disponible ?? false;
    _control.lista(
      activa: _aLaVista && disponible && !widget.soloAcabar,
      disponible: disponible,
    );
  }

  void _siElegido() {
    if (!_aLaVista) return;
    final id = _control.tomarElegido();
    if (id != null) widget.alElegido(id);
  }

  @override
  Widget build(BuildContext context) {
    ref
      ..listen(
        perfilProvider.select((p) => p.value?.disponible),
        (_, _) => _actualizarLista(),
      )
      ..listen(conductorProvider.select((e) => e.viajes), (_, _) {
        _siElegido();
      });
    return widget.child;
  }
}

/// En la pantalla de licencia: los viajes en marcha, para poder acabarlos.
class ViajesConductor extends ConsumerWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final estado = ref.watch(conductorProvider);
    final ahora = ref.read(relojProvider)();
    return ConsultasConductor(
      soloAcabar: true,
      alElegido: (id) => context.push(Rutas.viajeConductor(id)).ignore(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (estado.noticia case final noticia?)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: Medidas.s),
              child: NoticiaConductor(noticia),
            ),
          for (final v in estado.viajes ?? const <Viaje>[])
            if (!v.olvidado(ahora))
              Padding(
                padding: const EdgeInsets.symmetric(vertical: Medidas.s),
                child: FilaViaje(viaje: v),
              ),
          for (final e in ref.watch(entregasProvider).values)
            if (e.porHacer)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: Medidas.s),
                child: FilaEntrega(e),
              ),
          if (estado.falloViajes && estado.viajes == null)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: Medidas.s),
              child: SinSaberViajes(),
            ),
        ],
      ),
    );
  }
}

/// Algo que pasó sin tocar nada, hasta que se quita con la X.
class NoticiaConductor extends ConsumerWidget {
  const new(this.texto, {super.key});

  final String texto;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = Paleta.de(context);
    return Tarjeta(
      borde: p.peligro,
      relleno: const EdgeInsets.fromLTRB(
        Medidas.m,
        Medidas.s,
        Medidas.s,
        Medidas.s,
      ),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              liveRegion: true,
              child: Nota(
                key: const Key('noticia-conductor'),
                texto: texto,
                icono: Icons.cancel,
              ),
            ),
          ),
          const SizedBox(width: Medidas.s),
          BotonRedondo(
            key: const Key('quitar-noticia'),
            icono: Icons.close,
            descripcion: 'Quitar el aviso',
            alPulsar: ref.read(conductorProvider.notifier).olvidarNoticia,
          ),
        ],
      ),
    );
  }
}

class SinSaberViajes extends StatelessWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context) => const Nota(
    texto: 'No pudimos mirar si tienes viajes pendientes.',
    icono: Icons.cloud_off,
    error: true,
  );
}

/// Un viaje conseguido, en una fila que lo abre.
class FilaViaje extends ConsumerWidget {
  const new({required this.viaje, super.key});

  final Viaje viaje;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final v = viaje;
    final ahora = ref.read(relojProvider)();
    return FilaAbrir(
      key: Key('viaje-${v.id}'),
      icono: Icons.handshake,
      titulo:
          '${v.domicilio == null ? 'Viaje con' : 'Domicilio de'} ${primerNombre(v.nombre)}',
      detalle: [
        if (v.recogidaEn.isAfter(ahora))
          cuandoTexto(context, v.recogidaEn, ahora),
        v.referencia ?? v.destino ?? 'Ver los datos',
      ].join(' · '),
      alPulsar: () => context.push(Rutas.viajeConductor(v.id)).ignore(),
    );
  }
}

/// Fila de 56 dp que lleva a otro sitio: icono, título, detalle y flecha.
class FilaAbrir extends StatelessWidget {
  const new({
    required this.icono,
    required this.titulo,
    required this.detalle,
    required this.alPulsar,
    super.key,
    this.tono = Tono.primario,
  });

  final IconData icono;
  final String titulo;
  final String detalle;
  final VoidCallback alPulsar;
  final Tono tono;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    return Semantics(
      button: true,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(Medidas.radioControl),
          onTap: alPulsar,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: Medidas.altoControl),
            child: Row(
              children: [
                IconoCirculo(icono: icono, tono: tono),
                const SizedBox(width: Medidas.sm),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        titulo,
                        style: const TextStyle(
                          fontSize: Letra.cuerpo,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: Medidas.xxs),
                      Text(
                        detalle,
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
    );
  }
}

/// La última consulta falló: lo que se ve puede haber cambiado.
class FalloSolicitudes extends StatelessWidget {
  const new(this.fallo, {super.key});

  final PedidoFallido fallo;

  @override
  Widget build(BuildContext context) => Nota(
    key: const Key('fallo-solicitudes'),
    texto: fallo.motivo == MotivoFallo.sinRed
        ? 'Sin conexión: puede haber cambiado. Se vuelve a intentar cada minuto.'
        : fallo.mensaje,
    icono: fallo.motivo == MotivoFallo.sinRed ? Icons.cloud_off : Icons.error,
    error: true,
  );
}

/// Una pantalla sin nada que enseñar, o el final de algo: icono, qué pasa y qué hacer.
class Vacio extends StatelessWidget {
  const new({
    required this.icono,
    required this.titulo,
    required this.texto,
    super.key,
    this.tono = Tono.neutro,
  });

  final IconData icono;
  final String titulo;
  final String texto;
  final Tono tono;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      IconoCirculo(icono: icono, tono: tono, grande: true),
      const SizedBox(height: Medidas.sm),
      Text(
        titulo,
        textAlign: TextAlign.center,
        style: Theme.of(context).textTheme.titleLarge,
      ),
      const SizedBox(height: Medidas.xs),
      Text(
        texto,
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: Letra.cuerpo,
          color: Paleta.de(context).tenue,
        ),
      ),
    ],
  );
}

/// El barrio de [punto] o, si no tiene, la calle o el sitio conocido más próximo, según el mapa del teléfono. null si no se
/// sabe. Es todo lo que ve de un viaje quien aún no fue elegido.
final zonaProvider = FutureProvider.autoDispose.family<String?, LatLng>((
  ref,
  punto,
) async {
  final buscador = ref.watch(buscadorLugaresProvider);
  try {
    final donde = await buscador.donde(punto);
    if (donde?.barrio case final barrio?) return barrio;
    final cerca = await buscador.masCercano(punto, metros: 400);
    return cerca == null ? donde?.ciudad : 'Cerca de ${cerca.nombre}';
  } on Exception catch (e) {
    debugPrint('Sin zona: $e');
    return null;
  }
});

/// De dónde sale, sin lo que escribió el cliente: eso solo lo ve a quien elija.
String zonaRecogida(WidgetRef ref, SolicitudCercana s) =>
    switch (s.recogida) {
      final punto? => ref.watch(zonaProvider(punto)).value,
      null => null,
    } ??
    'Míralo en el mapa';

/// A dónde va, igual; null si no lo dijo.
String? zonaDestino(WidgetRef ref, SolicitudCercana s) =>
    switch (s.destinoPunto) {
      final punto? when s.domicilio == null =>
        ref.watch(zonaProvider(punto)).value ?? 'Míralo en el mapa',
      _ => s.aDonde,
    };

/// Una solicitud en la lista: a cuánto está, de dónde a dónde y lo que hay que saber para elegirla. Al tocarla se sirve
/// entera.
class FilaSolicitud extends ConsumerWidget {
  const new({
    required this.solicitud,
    required this.alPulsar,
    super.key,
    this.primera = false,
  });

  final SolicitudCercana solicitud;

  /// La que señala la ayuda.
  final bool primera;
  final VoidCallback alPulsar;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = Paleta.de(context);
    final s = solicitud;
    final d = s.domicilio;
    final tenue = TextStyle(fontSize: Letra.pequeno, color: p.tenue);
    return MergeSemantics(
      key: primera ? const Key('primera-solicitud') : null,
      child: Semantics(
        button: true,
        child: Tarjeta(
          relleno: EdgeInsets.zero,
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              borderRadius: BorderRadius.circular(Medidas.radioTarjeta),
              onTap: alPulsar,
              child: Padding(
                padding: const EdgeInsets.all(Medidas.sm),
                child: Row(
                  children: [
                    Icon(
                      d == null ? Icons.hail : iconoDeClave(d.icono),
                      size: 28,
                      color: p.primarioTexto,
                    ),
                    const SizedBox(width: Medidas.sm),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (s.paraTi) ...[
                            TeEligio(solicitud: s, corto: true),
                            const SizedBox(height: Medidas.xs),
                          ],
                          Text(
                            distanciaTexto(s.distancia),
                            style: Letra.titular(
                              Letra.subtitulo,
                              color: p.primarioTexto,
                            ),
                          ),
                          if (d != null)
                            Text('Domicilio · ${d.resumen}', style: tenue),
                          Text(
                            zonaRecogida(ref, s),
                            style: const TextStyle(
                              fontSize: Letra.cuerpo,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          if (zonaDestino(ref, s) case final destino?)
                            Text(
                              '${d == null ? 'Llevar a' : 'Entregar en'}: $destino',
                              style: tenue,
                            ),
                          if (d != null) Text(cobroTexto(d), style: tenue),
                          if (s.hora != null) ...[
                            const SizedBox(height: Medidas.xs),
                            Etiqueta(
                              texto: cuandoTexto(
                                context,
                                s.hora,
                                ref.read(relojProvider)(),
                              ),
                              icono: Icons.schedule,
                              tono: Tono.acento,
                            ),
                          ],
                          if (s.oferta case final o?) ...[
                            const SizedBox(height: Medidas.xs),
                            EtiquetaOferta(
                              key: Key('mi-oferta-${s.id}'),
                              oferta: o,
                            ),
                          ],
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
    );
  }
}

/// Cuánto cobra al entregar un domicilio, a quién se lo lleva y quién le paga a él.
String cobroTexto(Domicilio d) {
  final recibe = d.paga == PagaEnvio.recibe;
  return switch (d.cobro) {
    final cobro? =>
      'Cobras ${importeTexto(cobro.toDouble(), 'CUP')} y se los llevas a quien manda'
          '${recibe ? '. Tu envío lo paga quien recibe' : ''}',
    null when recibe => 'Solo cobras tu envío, a quien recibe',
    null => 'No cobras al entregar. Tu envío lo paga quien manda',
  };
}

/// De dónde a dónde.
class RutaSolicitud extends ConsumerWidget {
  const new(this.solicitud, {super.key});

  final SolicitudCercana solicitud;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = solicitud;
    return Ruta(
      recogidaEtiqueta: 'Recoger en',
      recogida: zonaRecogida(ref, s),
      destinoEtiqueta: s.domicilio == null ? 'Llevar a' : 'Entregar en',
      destino: zonaDestino(ref, s),
    );
  }
}

/// «Te eligió a ti» y, mientras no haya ofrecido, cuánto le queda para verla él solo.
class TeEligio extends ConsumerStatefulWidget {
  const new({required this.solicitud, super.key, this.corto = false});

  final SolicitudCercana solicitud;

  /// Todo en la etiqueta: «Te eligió a ti · 42 s».
  final bool corto;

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
    final cuenta =
        segundos != null && segundos > 0 && widget.solicitud.oferta == null;
    if (widget.corto) {
      return Semantics(
        // Sin la cuenta: el lector la repetiría cada segundo.
        liveRegion: true,
        label: cuenta
            ? 'Te eligió a ti. Por ahora solo tú la ves'
            : 'Te eligió a ti',
        excludeSemantics: true,
        child: Etiqueta(
          key: const Key('te-eligio'),
          texto: cuenta ? 'Te eligió a ti · $segundos s' : 'Te eligió a ti',
          icono: Icons.star,
          tono: Tono.primario,
        ),
      );
    }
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
  null || EstadoOferta.retirada => 'Dar precio',
  EstadoOferta.rechazada => 'Dar otro precio',
  _ => 'Cambiar o retirar',
};

/// Cuánto hay de la recogida al destino. Por las calles solo si [porCalles], para la única que se mira: en una lista serían
/// muchos cálculos seguidos, y se queda en línea recta.
class LargoViaje extends ConsumerWidget {
  const new({
    required this.solicitud,
    super.key,
    this.porCalles = false,
    this.como,
  });

  final SolicitudCercana solicitud;
  final bool porCalles;

  /// En una línea de texto con algo más, en vez de en una nota.
  final String Function(String largo)? como;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final largo = solicitud.largo;
    final r = switch ((solicitud.recogida, solicitud.destinoPunto)) {
      (final desde?, final hasta?) when porCalles =>
        ref
            .watch(
              largoPorCallesProvider((
                desde: desde,
                hasta: hasta,
                // El suyo, de lo guardado en el teléfono.
                tipo:
                    ref.watch(vehiculoGuardadoProvider).value?.tipo ??
                    TipoTransporte.moto,
              )),
            )
            .value,
      _ => null,
    };
    final texto = largo == null
        ? como == null
              ? 'El cliente no marcó el destino en el mapa'
              : 'Sin destino en el mapa'
        : r != null && r.porCalles
        ? 'Viaje de unos ${metrosTexto(r.metros)}'
        : largoTexto(largo);
    if (como case final como?) {
      return Text(
        como(texto),
        key: const Key('largo-viaje'),
        style: TextStyle(
          fontSize: Letra.pequeno,
          color: Paleta.de(context).tenue,
        ),
      );
    }
    return Nota(texto: texto, icono: Icons.straighten);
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
      EstadoOferta.aceptada => ('aceptado', Icons.check_circle, Tono.exito),
      EstadoOferta.rechazada => ('rechazado', Icons.block, Tono.peligro),
      EstadoOferta.retirada => ('retirado', Icons.block, Tono.peligro),
    };
    return Etiqueta(
      texto:
          '${oferta.precio == null ? 'A acordar' : importeTexto(oferta.precio, oferta.moneda)} · $texto',
      icono: icono,
      tono: tono,
    );
  }
}
