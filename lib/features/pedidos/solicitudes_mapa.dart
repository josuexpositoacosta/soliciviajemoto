import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/core/mapa/encuadre.dart';
import 'package:soliciviajemoto/core/mapa/mapa_cuba.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/viaje.dart';
import 'package:soliciviajemoto/features/inicio/compartir_posicion.dart';
import 'package:soliciviajemoto/features/pedidos/formato.dart';
import 'package:soliciviajemoto/features/pedidos/mirada.dart';
import 'package:soliciviajemoto/features/pedidos/pedido.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_viaje.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';

/// El mapa del conductor, debajo de lo que toque: la solicitud que mira, su viaje o por qué no hay nada.
///
/// [fijo] («Disponible») no se quita nunca de arriba, aunque la hoja suba del todo. [pie], con el botón principal, va fuera de
/// lo que se desplaza: se ve siempre, por pequeño que sea el teléfono o grande la letra. En horizontal los dos van con lo
/// demás.
class SolicitudesMapa extends StatefulWidget {
  const new({
    required this.fijo,
    required this.contenido,
    required this.pie,
    super.key,
    this.aviso,
    this.recogidos,
    this.viaje,
    this.alActualizar,
  });

  final Widget fijo;

  /// Lo que haya que decir sobre el mapa, bajo [fijo] y tan a la vista como él.
  final Widget? aviso;
  final List<Widget> contenido;

  /// Cuántos de [contenido] se ven con la hoja recogida; null = todos.
  final int? recogidos;
  final List<Widget> pie;

  /// El viaje en marcha: el mapa es suyo y no salen las solicitudes.
  final Viaje? viaje;

  /// null = sin botón sobre el mapa.
  final VoidCallback? alActualizar;

  @override
  State<SolicitudesMapa> createState() => _SolicitudesMapaState();
}

class _SolicitudesMapaState extends State<SolicitudesMapa> {
  final _control = ControlMapa();
  final _hoja = ControlHoja();
  final _mapa = GlobalKey<_MapaState>();

  /// El sitio que se guarda para el aviso: cuando llega, el mapa no se mueve ni queda debajo lo que se mira.
  /// Con dos renglones de letra normal.
  static const _altoAviso = Medidas.s + 64;

  /// Con menos alto que esto no hay mapa que guardar: la hoja y los botones se apartan solo si hay aviso.
  static const _sobraAlto = 560.0;

  /// Lo que miden [SolicitudesMapa.fijo] y el aviso. Hasta dibujarlos, más o menos.
  double _fijo = 96;
  double _aviso = 0;

  @override
  void dispose() {
    _control.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    // Lo mismo que mira MapaConHoja para poner la hoja al lado.
    final ventana = View.of(context).physicalSize;
    final alLado = ventana.width > ventana.height;
    final medios = MediaQuery.of(context);
    // En horizontal con la letra muy grande no cabe sobre el mapa: va con lo demás.
    final dentro =
        alLado && medios.textScaler.scale(Letra.cuerpo) > Letra.cuerpo * 1.5;
    final fijo = Padding(
      padding: const EdgeInsets.fromLTRB(Medidas.m, Medidas.m, Medidas.m, 0),
      child: widget.fijo,
    );
    final aviso = widget.aviso == null
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.fromLTRB(
              Medidas.m,
              Medidas.s,
              Medidas.m,
              0,
            ),
            child: widget.aviso,
          );
    final recogidos = widget.recogidos ?? widget.contenido.length;
    Widget mapa({required bool holgado}) => MapaConHoja(
      control: _hoja,
      mapa: _Mapa(
        key: _mapa,
        control: _control,
        hoja: _hoja,
        viaje: widget.viaje,
      ),
      arriba: alLado
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [if (!dentro) fijo, aviso],
            )
          // En vertical van fuera, encima de todo: aquí solo cuenta lo que ocupan.
          : SizedBox(height: holgado ? _altoAviso : 0),
      abajo: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Medidas.m),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            const Expanded(
              child: Align(
                alignment: Alignment.bottomLeft,
                child: AtribucionOsm(),
              ),
            ),
            if (widget.alActualizar case final actualizar?) ...[
              const SizedBox(width: Medidas.s),
              BotonRedondo(
                key: const Key('boton-actualizar-solicitudes'),
                icono: Icons.refresh,
                descripcion: 'Actualizar las solicitudes',
                tono: TonoRedondo.vidrio,
                alPulsar: actualizar,
              ),
            ],
            const SizedBox(width: Medidas.sm),
            BotonRedondo(
              key: const Key('boton-centrar'),
              icono: Icons.my_location,
              descripcion: 'Centrar el mapa',
              tono: TonoRedondo.vidrio,
              alPulsar: () => _mapa.currentState?.centrar(),
            ),
          ],
        ),
      ),
      hoja: Hoja(
        recogidos: recogidos,
        separacion: Medidas.sm,
        children: [
          if (dentro) widget.fijo,
          ...widget.contenido.take(recogidos),
          if (alLado) ...widget.pie,
          ...widget.contenido.skip(recogidos),
        ],
      ),
    );
    return Column(
      children: [
        Expanded(
          child: LayoutBuilder(
            builder: (context, caja) {
              final holgado = caja.maxHeight >= _sobraAlto;
              final arriba =
                  _fijo + math.max(0, _aviso - (holgado ? _altoAviso : 0));
              return Stack(
                children: [
                  Positioned.fill(
                    // Para la hoja, la zona segura empieza debajo de lo fijo.
                    child: MediaQuery(
                      data: alLado
                          ? medios
                          : medios.copyWith(
                              padding: medios.padding.copyWith(top: arriba),
                            ),
                      child: mapa(holgado: holgado),
                    ),
                  ),
                  if (!alLado)
                    Positioned(
                      top: 0,
                      left: 0,
                      right: 0,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _Alto(
                            alMedir: (alto) {
                              if (mounted) setState(() => _fijo = alto);
                            },
                            child: SafeArea(bottom: false, child: fijo),
                          ),
                          _Alto(
                            alMedir: (alto) {
                              if (mounted) setState(() => _aviso = alto);
                            },
                            child: aviso,
                          ),
                        ],
                      ),
                    ),
                ],
              );
            },
          ),
        ),
        if (!alLado && widget.pie.isNotEmpty)
          ColoredBox(
            color: p.superficie,
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  Medidas.m,
                  Medidas.xs,
                  Medidas.m,
                  Medidas.m,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final (i, w) in widget.pie.indexed) ...[
                      if (i > 0) const SizedBox(height: Medidas.sm),
                      w,
                    ],
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// El mapa y sus marcadores. Aparte de la hoja: al pasar de solicitud solo cambian los dos marcadores que tocan y se mueve la
/// cámara; el mapa no se vuelve a crear.
class _Mapa extends ConsumerStatefulWidget {
  const new({
    required this.control,
    required this.hoja,
    required this.viaje,
    super.key,
  });

  final ControlMapa control;
  final ControlHoja hoja;
  final Viaje? viaje;

  @override
  ConsumerState<_Mapa> createState() => _MapaState();
}

class _MapaState extends ConsumerState<_Mapa> {
  List<LatLng> _puntos = const [];
  Object? _encuadre;

  /// Los marcadores de la última vez, por todo lo que se ve de ellos: Flutter no reconstruye un widget que es el mismo.
  Map<Object, MarcadorMapa> _hechos = const {};

  /// Que se vea lo que importa en el hueco que deja la hoja.
  Future<void> centrar() async {
    final hueco = await widget.hoja.hueco();
    if (!mounted || _puntos.isEmpty) return;
    final v = encuadrar(_puntos, _dentro(hueco ?? _aOjo()));
    widget.control.mover(v.centro, zoom: v.zoom);
  }

  /// El margen deja sitio a los marcadores: medio de alto por cada lado.
  Size _dentro(Size hueco) => Size(
    (hueco.width - 96).clamp(48, double.infinity),
    (hueco.height - 56).clamp(48, double.infinity),
  );

  /// Antes de que la hoja se mida.
  Size _aOjo() {
    final pantalla = MediaQuery.sizeOf(context);
    return Size(pantalla.width, pantalla.height * 0.35);
  }

  @override
  Widget build(BuildContext context) {
    // Con otra pantalla encima (la oferta o el viaje, que llevan su mapa) este se suelta: nunca hay dos completos en memoria.
    // En otra pestaña se queda, para volver al momento.
    final tapado =
        Visibility.of(context) && !TickerMode.valuesOf(context).enabled;
    final disponible = ref.watch(
      perfilProvider.select((p) => p.value?.disponible ?? false),
    );
    final posicion = ref.watch(
      compartirPosicionProvider.select((e) => e.lectura?.punto),
    );
    final mirada = ref.watch(miradaProvider);
    final viaje = widget.viaje;
    // Sin estar disponible no se usa el GPS: la última lectura puede ser vieja.
    final yo = disponible || viaje != null ? posicion : null;
    final actual = viaje == null ? mirada.actual : null;
    final puntos = [
      ?yo,
      ?viaje?.recogida,
      ?viaje?.destinoPunto,
      ?actual?.recogida,
      ?actual?.destinoPunto,
    ];
    // Un refresco o una solicitud nueva no mueven el mapa; pasar a otra, sí.
    final encuadre = (viaje?.id ?? actual?.id, yo == null);
    if (encuadre != _encuadre) {
      _encuadre = encuadre;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(centrar());
      });
    }
    _puntos = puntos;
    if (tapado) return ColoredBox(color: Paleta.de(context).manzana);
    final inicio = encuadrar(puntos, _dentro(_aOjo()));
    return MapaCuba(
      centro: inicio.centro,
      zoom: inicio.zoom,
      control: widget.control,
      marcadores: _marcadores(yo, viaje, actual, mirada),
      marcadoresTocables: true,
      atribucion: false,
    );
  }

  List<MarcadorMapa> _marcadores(
    LatLng? yo,
    Viaje? viaje,
    SolicitudCercana? actual,
    Mirada mirada,
  ) {
    final antes = _hechos;
    final ahora = <Object, MarcadorMapa>{};
    MarcadorMapa uno(Object que, MarcadorMapa Function() hacer) =>
        ahora[que] = antes[que] ?? hacer();

    final nuevas = {for (final s in mirada.nuevas) s.id};
    // Varias recogidas pueden caer en el mismo punto: van en un solo marcador, que las pasa una a una.
    final sitios = <LatLng, List<SolicitudCercana>>{};
    if (viaje == null) {
      for (final s in [...mirada.lista, ...mirada.nuevas]) {
        if (s.recogida case final r?) (sitios[r] ??= []).add(s);
      }
    }
    MarcadorMapa sitio(LatLng punto, List<SolicitudCercana> aqui) {
      final elegida = aqui.contains(actual);
      final s = elegida ? actual! : aqui.first;
      final toca = elegida
          ? aqui[(aqui.indexOf(s) + 1) % aqui.length].id
          : s.id;
      final nueva = aqui.any((x) => nuevas.contains(x.id));
      final descripcion =
          '${nueva ? 'Nueva. ' : ''}${s.paraTi ? 'Te eligió a ti. ' : ''}'
          'Recogida ${distanciaTexto(s.distancia)}'
          '${s.destino == null ? '' : ', a ${s.destino}'}'
          '${aqui.length > 1 ? '. Hay ${aqui.length} solicitudes aquí' : ''}';
      return uno(
        (punto, aqui.first.id, aqui.length, elegida, nueva, toca, descripcion),
        () => MarcadorMapa(
          punto: punto,
          tamano: const Size.square(56),
          hijo: _Marcador(
            key: Key('punto-${aqui.first.id}'),
            cuantas: aqui.length,
            elegida: elegida,
            nueva: nueva,
            descripcion: descripcion,
            alPulsar: () => ref.read(miradaProvider.notifier).ver(toca),
          ),
        ),
      );
    }

    final destino = viaje?.destinoPunto ?? actual?.destinoPunto;
    final lista = [
      if (yo != null) uno(('yo', yo), () => marcadorTu(yo)),
      if (destino != null)
        uno(('destino', destino), () => marcadorDestino(destino)),
      if (viaje != null)
        uno(('viaje', viaje.recogida), () => marcadorRecogida(viaje.recogida)),
      for (final MapEntry(key: punto, value: aqui) in sitios.entries)
        if (!aqui.contains(actual)) sitio(punto, aqui),
      // La elegida, la última: queda encima.
      if (sitios[actual?.recogida] case final aqui?)
        sitio(actual!.recogida!, aqui),
    ];
    _hechos = ahora;
    return lista;
  }
}

class _Marcador extends StatelessWidget {
  const new({
    required this.cuantas,
    required this.elegida,
    required this.nueva,
    required this.descripcion,
    required this.alPulsar,
    super.key,
  });

  final int cuantas;
  final bool elegida;
  final bool nueva;
  final String descripcion;
  final VoidCallback alPulsar;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    final frente = elegida
        ? p.acento
        : nueva
        ? p.primarioTexto
        : p.tenue;
    // La elegida también crece: no se distingue solo por el color.
    final lado = elegida ? 52.0 : 42.0;
    return Semantics(
      container: true,
      button: true,
      selected: elegida,
      label: descripcion,
      excludeSemantics: true,
      onTap: alPulsar,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: alPulsar,
        child: Center(
          child: Container(
            width: lado,
            height: lado,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: p.superficie,
              shape: BoxShape.circle,
              border: Border.all(
                color: nueva && !elegida ? p.primarioTexto : p.acento,
                width: elegida ? 4 : 2,
              ),
              boxShadow: p.sombraElevada,
            ),
            child: cuantas > 1
                ? Text(
                    '$cuantas',
                    textScaler: TextScaler.noScaling,
                    style: Letra.titular(
                      Letra.grande,
                      color: frente,
                      espaciado: 0,
                    ),
                  )
                : Icon(Icons.hail, size: elegida ? 28 : 22, color: frente),
          ),
        ),
      ),
    );
  }
}

/// Avisa, después de dibujar, cada vez que cambia el alto de [child].
class _Alto extends SingleChildRenderObjectWidget {
  const new({required this.alMedir, required super.child});

  final ValueChanged<double> alMedir;

  @override
  _RenderAlto createRenderObject(BuildContext context) => _RenderAlto(alMedir);

  @override
  void updateRenderObject(BuildContext context, _RenderAlto renderObject) =>
      renderObject.alMedir = alMedir;
}

class _RenderAlto extends RenderProxyBox {
  new(this.alMedir);

  ValueChanged<double> alMedir;
  double? _contado;

  @override
  void performLayout() {
    super.performLayout();
    if (size.height == _contado) return;
    final alto = _contado = size.height;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (attached) alMedir(alto);
    });
  }
}
