import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/core/router/rutas.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/cabecera.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/features/pedidos/en_primer_plano.dart';
import 'package:soliciviajemoto/features/pedidos/formato.dart';
import 'package:soliciviajemoto/features/pedidos/ofertas_control.dart';
import 'package:soliciviajemoto/features/pedidos/pedido.dart';
import 'package:soliciviajemoto/features/pedidos/pedido_cerrado.dart';
import 'package:soliciviajemoto/features/pedidos/pedido_en_curso.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart';
import 'package:soliciviajemoto/features/perfil/transporte.dart';

/// P07 · Las ofertas del pedido abierto.
class OfertasPantalla extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<OfertasPantalla> createState() => _OfertasPantallaState();
}

class _OfertasPantallaState extends ConsumerState<OfertasPantalla>
    with EnPrimerPlano {
  OfertasControl get _control => ref.read(ofertasProvider.notifier);

  @override
  void alCambiarPlano({required bool visible}) {
    if (visible && _salir(ref.read(pedidoEnCursoProvider).value)) return;
    _control.delante(visible: visible);
  }

  /// Sin pedido, al inicio; con conductor, a sus datos. true si se va.
  bool _salir(EnCurso? enCurso) {
    if (enCurso != null && !enCurso.asignada) return false;
    // Si hay una pregunta abierta encima («¿Cancelar?»), se cierra con la pantalla.
    Navigator.of(context).popUntil((r) => r is! PopupRoute);
    if (enCurso == null) {
      context.go(Rutas.inicio);
    } else {
      context.pushReplacement(Rutas.viaje);
    }
    return true;
  }

  Set<String> _ids() => {
    for (final o in ref.read(ofertasProvider).ofertas ?? const <Oferta>[]) o.id,
  };

  Future<void> _rechazar() async {
    var vistas = _ids();
    var nuevas = const <Oferta>[];
    while (true) {
      final si = await confirmar(
        context,
        titulo: nuevas.isEmpty
            ? '¿Rechazar todas las ofertas?'
            : nuevas.length == 1
            ? 'Acaba de llegar otra oferta'
            : 'Acaban de llegar ${nuevas.length} ofertas',
        detalle: nuevas.isEmpty
            ? 'Tu pedido sigue abierto y pueden llegarte otras.'
            : '${nuevas.map((o) => '${primerNombre(o.nombre)}: ${precioTexto(o.precio)} ${o.moneda}').join('\n')}\n'
                  'No se ha rechazado ninguna. ¿Rechazar también lo nuevo?',
        si: 'Rechazar todas',
        no: 'Seguir mirando',
      );
      if (!si || !mounted) return;
      // Lo que llegó con la pregunta abierta quedó tapado: no se rechaza sin enseñarlo.
      final llegaron = !vistas.containsAll(_ids());
      if (!llegaron && await _control.rechazarTodas(vistas)) return;
      if (!mounted) return;
      final ahora = ref.read(ofertasProvider).ofertas ?? const [];
      nuevas = [
        for (final o in ahora)
          if (!vistas.contains(o.id)) o,
      ];
      if (nuevas.isEmpty) return;
      vistas = _ids();
    }
  }

  Future<void> _cancelar() async {
    final si = await confirmar(
      context,
      titulo: '¿Cancelar el pedido?',
      detalle: 'Se pierden las ofertas que tengas y dejan de llegarte nuevas.',
      si: 'Sí, cancelar',
      no: 'Seguir esperando',
    );
    if (si && mounted) await _control.cancelar();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(pedidoEnCursoProvider, (antes, ahora) {
      final estado = ref.read(ofertasProvider);
      final cerrado =
          (estado.caducada && estado.accion == null) ||
          !(antes?.value?.abierta ?? true);
      // En la pantalla de «cerrado», a dónde ir lo deciden sus botones.
      if (ahora.value == null && cerrado) return;
      _salir(ahora.value);
    });
    final enCurso = ref.watch(pedidoEnCursoProvider).value;
    final estado = ref.watch(ofertasProvider);
    if (enCurso == null || enCurso.asignada) {
      // Un instante, mientras se cambia de pantalla.
      return const Scaffold(body: SizedBox.expand());
    }
    final s = enCurso.solicitud;
    if (!enCurso.abierta) return PedidoCerrado(solicitud: s);
    if (estado.caducada && estado.accion == null) {
      return PedidoCerrado(solicitud: s.conEstado(EstadoSolicitud.caducada));
    }
    final p = Paleta.de(context);
    final ofertas = estado.ofertas ?? const <Oferta>[];
    final ruta = [?s.referencia, ?s.destino].join(' → ');
    final ocupado = estado.accion != null;
    final mejor = ofertas.firstOrNull;
    final comparable =
        ofertas.where((o) => o.moneda == mejor?.moneda).length > 1;
    final cabeza = Padding(
      padding: const EdgeInsets.fromLTRB(
        Medidas.m,
        Medidas.l,
        Medidas.m,
        Medidas.sm,
      ),
      child: Column(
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
                liveRegion: true,
                child: Text(
                  switch (ofertas.length) {
                    0 => 'Buscando ofertas',
                    1 => '1 oferta',
                    final n => '$n ofertas',
                  },
                  key: const Key('titulo-ofertas'),
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
              ),
              _conexion(estado),
            ],
          ),
          const SizedBox(height: Medidas.s),
          CuentaAtras(caduca: enCurso.caduca),
          if (enCurso.preferente case final preferente?) ...[
            const SizedBox(height: Medidas.s),
            AvisoPreferente(
              // Otro pedido, otra cuenta.
              key: ValueKey(s.id),
              preferente: preferente,
              alAcabar: () => setState(() {}),
            ),
          ],
        ],
      ),
    );
    final lista = Padding(
      padding: const EdgeInsets.fromLTRB(
        Medidas.m,
        Medidas.xs,
        Medidas.m,
        Medidas.m,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (ruta.isNotEmpty) ...[
            Text(
              ruta,
              style: TextStyle(
                fontSize: Letra.pequeno,
                fontWeight: FontWeight.w500,
                color: p.tenue,
              ),
            ),
            const SizedBox(height: Medidas.sm),
          ],
          if (ofertas.isEmpty)
            _vacio(estado, enCurso)
          else ...[
            for (final o in ofertas) ...[
              TarjetaOferta(
                key: Key('oferta-${o.id}'),
                oferta: o,
                mejor: identical(o, mejor),
                conEtiqueta: comparable,
                cargando: estado.ofertaElegida == o.id,
                alElegir: ocupado ? null : () => unawaited(_control.aceptar(o)),
              ),
              const SizedBox(height: Medidas.sm),
            ],
            Boton(
              key: const Key('boton-rechazar'),
              texto: 'Rechazar todas',
              tipo: TipoBoton.tonal,
              alto: Medidas.altoToque,
              cargando: estado.accion == Accion.rechazar,
              alPulsar: ocupado ? null : _rechazar,
            ),
          ],
        ],
      ),
    );
    final pie = Padding(
      padding: const EdgeInsets.fromLTRB(
        Medidas.m,
        Medidas.sm,
        Medidas.m,
        Medidas.m,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (estado.aviso case final aviso?) ...[
            // Con la letra muy grande se desplaza en vez de comerse la lista.
            ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height / 5,
              ),
              child: SingleChildScrollView(
                child: Nota(
                  key: const Key('aviso-ofertas'),
                  texto: aviso,
                  icono: Icons.error,
                  error: true,
                ),
              ),
            ),
            const SizedBox(height: Medidas.sm),
          ],
          Boton(
            key: const Key('boton-cancelar-pedido'),
            texto: 'Cancelar pedido',
            tipo: TipoBoton.peligro,
            alto: Medidas.altoToque,
            cargando: estado.accion == Accion.cancelar,
            alPulsar: ocupado ? null : _cancelar,
          ),
        ],
      ),
    );
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: Medidas.anchoMaximo),
            // En horizontal no queda alto para fijar cabeza y pie.
            child: PantallaConPie.esBaja(context)
                ? SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [cabeza, lista, pie],
                    ),
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      cabeza,
                      Expanded(child: SingleChildScrollView(child: lista)),
                      pie,
                    ],
                  ),
          ),
        ),
      ),
    );
  }

  Widget _conexion(OfertasEstado e) => e.sinRed
      ? const Etiqueta(
          texto: 'Sin conexión',
          icono: Icons.cloud_off,
          tono: Tono.peligro,
        )
      : e.enVivo
      ? const Etiqueta(texto: 'En vivo', icono: Icons.wifi_tethering)
      : e.ofertas == null
      ? const Etiqueta(
          texto: 'Conectando…',
          icono: Icons.sync,
          tono: Tono.neutro,
        )
      : Etiqueta(
          texto: 'Se actualiza cada ${e.cada.inSeconds} s',
          icono: Icons.sync,
          tono: Tono.neutro,
        );

  Widget _vacio(OfertasEstado e, EnCurso enCurso) {
    final p = Paleta.de(context);
    final cerca = enCurso.conductoresCerca;
    final preferente = enCurso.preferente;
    final soloEl =
        preferente != null &&
        preferente.falta(ref.read(relojProvider)()) > Duration.zero;
    final (titulo, detalle) = e.sinRed
        ? (
            'No podemos ver tus ofertas',
            'Tu pedido sigue abierto. Se vuelve a intentar cada 20 s; no hace falta que hagas nada.',
          )
        : soloEl
        ? (
            'Esperando a ${primerNombre(preferente.nombre)}',
            'Nadie más lo ve todavía. En un momento lo verán también los demás conductores cercanos.',
          )
        : cerca == 0
        ? (
            'Ahora no hay conductores cerca',
            'Tu pedido sigue abierto: si alguno se pone disponible, lo verá.',
          )
        : (
            'Aún no hay ofertas',
            switch (cerca) {
              null => 'Los conductores cercanos ya pueden ver tu pedido.',
              1 => 'Hay 1 conductor cerca que puede ver tu pedido.',
              final n => 'Hay $n conductores cerca que pueden ver tu pedido.',
            },
          );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: Medidas.l),
      child: Column(
        children: [
          IconoCirculo(
            icono: e.sinRed ? Icons.cloud_off : Icons.wifi_tethering,
            tono: e.sinRed ? Tono.peligro : Tono.primario,
            grande: true,
          ),
          const SizedBox(height: Medidas.m),
          Text(
            titulo,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: Medidas.s),
          Text(
            detalle,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: Letra.cuerpo, color: p.tenue),
          ),
        ],
      ),
    );
  }
}

/// «Yunior lo ve primero · 45 s» y, al acabar, que ya lo ven todos.
class AvisoPreferente extends ConsumerStatefulWidget {
  const new({required this.preferente, required this.alAcabar, super.key});

  final Preferente preferente;

  /// Se acabó su minuto con la pantalla delante.
  final VoidCallback alAcabar;

  @override
  ConsumerState<AvisoPreferente> createState() => _AvisoPreferenteState();
}

class _AvisoPreferenteState extends ConsumerState<AvisoPreferente> {
  Timer? _reloj;

  Duration get _falta => widget.preferente.falta(ref.read(relojProvider)());

  @override
  void initState() {
    super.initState();
    if (_falta == Duration.zero) return;
    _reloj = Timer.periodic(const Duration(seconds: 1), (reloj) {
      setState(() {});
      if (_falta > Duration.zero) return;
      reloj.cancel();
      widget.alAcabar();
    });
  }

  @override
  void dispose() {
    _reloj?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    final nombre = primerNombre(widget.preferente.nombre);
    final falta = _falta;
    final segundos = (falta.inMilliseconds / 1000).ceil();
    final corre = falta > Duration.zero;
    final (texto, icono) = widget.preferente.hasta == null
        ? (
            '$nombre no podía recibirlo ahora: tu pedido salió para todos los conductores cercanos.',
            Icons.campaign,
          )
        : corre
        ? ('$nombre lo ve primero', Icons.timer)
        : (
            '$nombre lo vio primero. Ya lo ven todos los conductores cercanos.',
            Icons.campaign,
          );
    return Semantics(
      key: const Key('aviso-preferente'),
      // Se dice al cambiar de fase, no a cada segundo.
      liveRegion: true,
      label: corre ? '$texto, durante un minuto' : texto,
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: Medidas.sm,
          vertical: Medidas.s,
        ),
        decoration: BoxDecoration(
          color: corre ? p.primarioSuave : p.superficieAlta,
          borderRadius: BorderRadius.circular(Medidas.radioControl),
        ),
        child: Row(
          children: [
            Icon(icono, size: 20, color: corre ? p.primarioTexto : p.tenue),
            const SizedBox(width: Medidas.s),
            Expanded(
              child: Text(
                texto,
                style: TextStyle(
                  fontSize: Letra.pequeno,
                  fontWeight: FontWeight.w600,
                  color: p.texto,
                ),
              ),
            ),
            if (corre) ...[
              const SizedBox(width: Medidas.s),
              Text(
                '$segundos s',
                key: const Key('cuenta-preferente'),
                style: Letra.titular(Letra.grande, color: p.primarioTexto),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Barra de tiempo y «28 min». Solo se repinta cuando cambia lo que se lee; que caduque lo decide [OfertasControl].
class CuentaAtras extends ConsumerStatefulWidget {
  const new({required this.caduca, super.key});

  final DateTime caduca;

  @override
  ConsumerState<CuentaAtras> createState() => _CuentaAtrasState();
}

class _CuentaAtrasState extends ConsumerState<CuentaAtras> {
  late final Timer _reloj;
  String _visto = '';

  Duration get _falta {
    final falta = widget.caduca.difference(ref.read(relojProvider)());
    // Con la hora del teléfono mal puesta saldrían cifras absurdas.
    return falta < Duration.zero
        ? Duration.zero
        : falta > duracionPedido
        ? duracionPedido
        : falta;
  }

  @override
  void initState() {
    super.initState();
    _reloj = Timer.periodic(const Duration(seconds: 1), (_) {
      if (restanteTexto(_falta) != _visto) setState(() {});
    });
  }

  @override
  void dispose() {
    _reloj.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    final falta = _falta;
    _visto = restanteTexto(falta);
    return Semantics(
      label: 'El pedido caduca en $_visto',
      excludeSemantics: true,
      child: Row(
        children: [
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(2),
              child: LinearProgressIndicator(
                value: falta.inSeconds / duracionPedido.inSeconds,
                minHeight: 4,
                color: Colores.primario,
                backgroundColor: p.superficieAlta,
              ),
            ),
          ),
          const SizedBox(width: Medidas.s),
          Text(
            _visto,
            key: const Key('cuenta-atras'),
            style: TextStyle(
              fontSize: Letra.mini,
              fontWeight: FontWeight.w700,
              color: p.tenue,
            ),
          ),
        ],
      ),
    );
  }
}

/// «Tarjeta de oferta» del diseño: precio y minutos en grande; la mejor, con borde y botón amarillos.
class TarjetaOferta extends StatelessWidget {
  const new({
    required this.oferta,
    required this.mejor,
    required this.conEtiqueta,
    required this.alElegir,
    super.key,
    this.cargando = false,
  });

  final Oferta oferta;
  final bool mejor;

  /// «Mejor precio» solo tiene sentido si hay con qué comparar.
  final bool conEtiqueta;
  final bool cargando;
  final VoidCallback? alElegir;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    final o = oferta;
    final tipo = o.tipo;
    final transporte = [
      if (tipo != null && tipo != TipoTransporte.otro) tipo.nombre,
      ?o.marca,
      ?o.color?.toLowerCase(),
    ].join(' · ');
    final min = o.llegaMin;
    final tenue = TextStyle(
      fontSize: Letra.pequeno,
      fontWeight: FontWeight.w500,
      color: p.tenue,
    );
    return Container(
      padding: const EdgeInsets.all(Medidas.m),
      decoration: BoxDecoration(
        color: p.superficie,
        borderRadius: BorderRadius.circular(Medidas.radioTarjeta),
        border: Border.all(
          color: mejor ? Colores.primario : p.borde,
          width: mejor ? 2 : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (mejor && conEtiqueta) ...[
            const Align(
              alignment: Alignment.centerLeft,
              child: Etiqueta(
                texto: 'Mejor precio',
                icono: Icons.sell,
                tono: Tono.solido,
              ),
            ),
            const SizedBox(height: Medidas.sm),
          ],
          Row(
            children: [
              Avatar(iniciales: inicialesDe(o.nombre)),
              const SizedBox(width: Medidas.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      o.nombre,
                      style: const TextStyle(
                        fontSize: Letra.grande,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (transporte.isNotEmpty) ...[
                      const SizedBox(height: Medidas.xxs),
                      Row(
                        children: [
                          Icon(
                            tipo?.icono ?? Icons.commute,
                            size: 16,
                            color: p.primarioTexto,
                          ),
                          const SizedBox(width: Medidas.xs),
                          Expanded(child: Text(transporte, style: tenue)),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: Medidas.sm),
          // Con la letra grande, los minutos bajan a otra línea en vez de cortarse.
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.end,
            spacing: Medidas.sm,
            runSpacing: Medidas.xs,
            children: [
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text.rich(
                  TextSpan(
                    text: precioTexto(o.precio),
                    style: Letra.titular(Letra.display, color: p.primarioTexto),
                    children: [
                      TextSpan(
                        text: ' ${o.moneda}',
                        style: TextStyle(
                          fontFamily: Letra.texto,
                          fontSize: Letra.pequeno,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0,
                          color: p.tenue,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  if (min != null)
                    Text(
                      '$min min',
                      semanticsLabel: 'Llega en $min minutos',
                      style: Letra.titular(Letra.subtitulo, color: p.texto),
                    ),
                  Text(distanciaTexto(o.distancia), style: tenue),
                ],
              ),
            ],
          ),
          const SizedBox(height: Medidas.sm),
          Boton(
            key: Key('elegir-${o.id}'),
            texto: 'Elegir a ${primerNombre(o.nombre)}',
            tipo: mejor ? TipoBoton.primario : TipoBoton.tonal,
            alto: Medidas.altoToque,
            cargando: cargando,
            alPulsar: alElegir,
          ),
        ],
      ),
    );
  }
}
