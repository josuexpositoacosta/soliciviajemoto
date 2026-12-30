import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/core/mapa/encuadre.dart';
import 'package:soliciviajemoto/core/mapa/mapa_cuba.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/iconos.dart';
import 'package:soliciviajemoto/core/ui/viaje.dart';
import 'package:soliciviajemoto/features/actividades/actividad.dart';
import 'package:soliciviajemoto/features/actividades/actividad_pantalla.dart';
import 'package:soliciviajemoto/features/actividades/actividades.dart';
import 'package:soliciviajemoto/features/actividades/actividades_pantalla.dart'
    show FilaActividad;
import 'package:soliciviajemoto/features/inicio/compartir_posicion.dart';
import 'package:soliciviajemoto/features/pedidos/formato.dart';
import 'package:soliciviajemoto/features/pedidos/mirada.dart';
import 'package:soliciviajemoto/features/pedidos/pedido.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_viaje.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';
import 'package:soliciviajemoto/features/ubicacion/boton_ubicarse.dart';
import 'package:soliciviajemoto/features/ubicacion/busqueda_gps.dart';
import 'package:soliciviajemoto/features/ubicacion/ciudad_gps.dart';
import 'package:soliciviajemoto/features/ubicacion/sitio_sabido.dart';
import 'package:soliciviajemoto/features/ubicacion/ubicacion.dart';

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
    this.antes = const [],
    this.recogidos,
    this.minimo,
    this.viaje,
    this.alActualizar,
    this.alPasar,
    this.gente,
    this.auxilio,
    this.servicios,
  });

  final Widget fijo;

  /// Lo que haya que decir sobre el mapa, bajo [fijo] y tan a la vista como él.
  final Widget? aviso;

  /// Va delante de [contenido] en la hoja. Si así no quedara mapa, detrás.
  final List<Widget> antes;
  final List<Widget> contenido;

  /// Cuántos de [contenido] se ven con la hoja recogida; null = todos.
  final int? recogidos;

  /// Con poco sitio, cuántos de [contenido] se ven como poco con la hoja recogida: los demás, al subirla, para que los puntos
  /// del mapa queden a la vista. null = la hoja no cede.
  final int? minimo;
  final List<Widget> pie;

  /// El viaje en marcha: el mapa es suyo y no salen las solicitudes.
  final Viaje? viaje;

  /// null = sin botón sobre el mapa.
  final VoidCallback? alActualizar;

  /// Al deslizar [contenido] de lado: 1, la siguiente; -1, la anterior.
  final ValueChanged<int>? alPasar;

  /// Dónde hay gente hoy, mientras espera: sale en el mapa aunque no tenga encendido «Ver en el mapa».
  final Actividad? gente;

  /// «Necesito ayuda», encima de la atribución.
  final Widget? auxilio;

  /// «Servicios», encima de ella.
  final Widget? servicios;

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
  double _abajo = Medidas.altoToque;

  /// Lo que mide cada trozo de la hoja, por su sitio.
  final _trozos = <Key, double>{};

  /// El mapa libre que hace falta para que quepan los marcadores sin pisarse.
  static const _mapaMinimo = 112.0;

  /// De la hoja, lo que no es contenido: el asa (28 arriba y 20 que sobresalen) y el margen de abajo.
  static const _marcoHoja = 48.0 + Medidas.sm;
  static const double _separacion = Medidas.s;

  /// Más despacio que esto no es un gesto.
  static const _velocidad = 100.0;

  Widget _deLado(Widget hijo) {
    final pasar = widget.alPasar;
    if (pasar == null) return hijo;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      // El lector tiene el botón y la lista.
      excludeFromSemantics: true,
      onHorizontalDragEnd: (d) {
        final v = d.primaryVelocity ?? 0;
        if (v.abs() > _velocidad) pasar(v < 0 ? 1 : -1);
      },
      child: hijo,
    );
  }

  List<Widget> _medidos(String de, List<Widget> hijos) => [
    for (final (i, hijo) in hijos.indexed)
      _Alto(
        key: ValueKey('$de$i'),
        alMedir: (alto) {
          if (mounted) setState(() => _trozos[ValueKey('$de$i')] = alto);
        },
        child: hijo,
      ),
  ];

  /// Los trozos de la hoja, en orden, y cuántos se ven recogida para que quepan en [sitio]. Lo demás, al subirla.
  (List<Widget>, int) _repartir(double sitio) {
    final antes = _medidos('antes', widget.antes);
    final contenido = _medidos('contenido', [
      for (final hijo in widget.contenido) _deLado(hijo),
    ]);
    final cuantos = widget.recogidos ?? contenido.length;
    final minimo = widget.minimo;
    double alto(Iterable<Widget> hijos) =>
        hijos.fold(0, (a, w) => a + (_trozos[w.key] ?? 0) + _separacion);
    final caben =
        alto(antes) + alto(contenido.take(cuantos)) - _separacion <= sitio;
    if (minimo == null || caben) {
      return ([...antes, ...contenido], antes.length + cuantos);
    }
    var n = cuantos;
    while (n > minimo && alto(contenido.take(n)) - _separacion > sitio) {
      n--;
    }
    return (
      [...contenido.take(cuantos), ...antes, ...contenido.skip(cuantos)],
      n,
    );
  }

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
    Widget mapa({
      required bool holgado,
      required double arriba,
      required List<Widget> trozos,
      required int recogidos,
    }) => MapaConHoja(
      control: _hoja,
      // Sin solicitud no hay puntos que guardar: que quepa lo que toca.
      topeRecogida: widget.minimo == null ? 0.62 : 0.5,
      mapa: _Mapa(
        key: _mapa,
        control: _control,
        hoja: _hoja,
        viaje: widget.viaje,
        gente: widget.gente,
        // Tumbado, el aviso va dentro y no se mide aquí.
        tapado: alLado ? (widget.aviso == null ? 0 : 1) : arriba.round(),
      ),
      arriba: alLado
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [if (!dentro) fijo, aviso],
            )
          // En vertical van fuera, encima de todo: aquí solo cuenta lo que ocupan.
          : SizedBox(height: holgado ? _altoAviso : 0),
      abajo: _Alto(
        alMedir: (alto) {
          if (mounted) setState(() => _abajo = alto);
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: Medidas.m),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (widget.servicios case final servicios?) ...[
                      servicios,
                      const SizedBox(height: Medidas.s),
                    ],
                    if (widget.auxilio case final auxilio?) ...[
                      auxilio,
                      const SizedBox(height: Medidas.s),
                    ],
                    const AtribucionOsm(),
                  ],
                ),
              ),
              const SizedBox(width: Medidas.s),
              Flex(
                // Con las dos píldoras al lado ya hay alto, y falta ancho para sus palabras.
                direction: widget.servicios != null && widget.auxilio != null
                    ? Axis.vertical
                    : Axis.horizontal,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (widget.alActualizar case final actualizar?) ...[
                    BotonRedondo(
                      key: const Key('boton-actualizar-solicitudes'),
                      icono: Icons.refresh,
                      descripcion: 'Actualizar las solicitudes',
                      tono: TonoRedondo.vidrio,
                      alPulsar: actualizar,
                    ),
                    const SizedBox(width: Medidas.sm, height: Medidas.s),
                  ],
                  _Ubicarse(
                    alPulsar: () => unawaited(_mapa.currentState?.ubicarse()),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
      hoja: Hoja(
        recogidos: recogidos,
        separacion: _separacion,
        children: [
          if (dentro) widget.fijo,
          ...trozos.take(recogidos),
          if (alLado) ...widget.pie,
          ...trozos.skip(recogidos),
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
              final (trozos, recogidos) = _repartir(
                alLado
                    ? double.infinity
                    : caja.maxHeight -
                          _marcoHoja -
                          _abajo -
                          arriba -
                          _mapaMinimo -
                          (holgado ? _altoAviso : 0),
              );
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
                      child: mapa(
                        holgado: holgado,
                        arriba: arriba,
                        trozos: trozos,
                        recogidos: recogidos,
                      ),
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

/// Aparte: cambia con cada lectura del GPS, y la hoja no.
class _Ubicarse extends ConsumerWidget {
  const new({required this.alPulsar});

  final VoidCallback alPulsar;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final disponible = ref.watch(
      perfilProvider.select((p) => p.value?.disponible ?? false),
    );
    final (ubicado, falla) = ref.watch(
      compartirPosicionProvider.select(
        (e) => (e.lectura != null, e.sinGps != null),
      ),
    );
    final busca = ref.watch(busquedaGpsProvider.select((b) => b.ocupada));
    return BotonUbicarse(
      key: const Key('boton-centrar'),
      ubicado: ubicado,
      // Disponible, el GPS lo lleva el turno.
      buscando: busca || disponible && !ubicado && !falla,
      sinGps: falla,
      descripcion: 'Centrar el mapa',
      alPulsar: alPulsar,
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
    required this.gente,
    required this.tapado,
    super.key,
  });

  final ControlMapa control;
  final ControlHoja hoja;
  final Viaje? viaje;
  final Actividad? gente;

  /// Lo que quitan de mapa la tarjeta y el aviso. Al cambiar se vuelve a encuadrar, si él no ha movido el mapa.
  final int tapado;

  @override
  ConsumerState<_Mapa> createState() => _MapaState();
}

class _MapaState extends ConsumerState<_Mapa> {
  List<LatLng> _puntos = const [];

  /// El que lleva el pin, que ocupa por encima de su punto y no alrededor.
  LatLng? _pin;

  /// Dónde se dejó el mapa la última vez.
  ({LatLng centro, double zoom})? _puesto;
  Object? _encuadre;
  int? _tapado;

  /// Los marcadores de la última vez, por todo lo que se ve de ellos: Flutter no reconstruye un widget que es el mismo.
  Map<Object, MarcadorMapa> _hechos = const {};

  /// Dónde está, si lo preguntó sin estar disponible: el turno, que es quien lee el GPS, está parado.
  LatLng? _suya;
  bool _esperaSuya = false;

  /// El botón de ubicarse. Sin estar disponible lee el GPS esta vez.
  Future<void> ubicarse() async {
    final perfil = ref.read(perfilProvider).value;
    final turno = ref.read(compartirPosicionProvider);
    final busqueda = ref.read(busquedaGpsProvider);
    if ((perfil?.disponible ?? false) || widget.viaje != null) {
      if (turno.lectura == null && turno.sinGps == null) {
        explicarBusqueda(context, busqueda);
      }
      return await centrar();
    }
    _esperaSuya = true;
    if (busqueda.ocupada) return explicarBusqueda(context, busqueda);
    try {
      final l = await ref.read(busquedaGpsProvider.notifier).leer(pedir: true);
      if (mounted) _ponerSuya(l);
    } on GpsNoDisponible catch (e) {
      if (!mounted) return;
      final ahora = ref.read(busquedaGpsProvider);
      if (e.sinLectura && !ahora.apagada) {
        return explicarBusqueda(context, ahora);
      }
      final arreglar = e.sinLectura ? gpsApagado : e;
      avisarSinGps(context, ref, arreglar);
    }
  }

  void _ponerSuya(LecturaGps l) {
    _esperaSuya = false;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    setState(() => _suya = l.punto);
    widget.control.mover(l.punto, zoom: MapaCuba.zoomInicial);
    unawaited(ref.read(ciudadGpsProvider.notifier).mirar(l));
  }

  /// Que se vea lo que importa en el hueco que deja la hoja.
  Future<void> centrar() async {
    // Dos veces: primero se miden los trozos de la hoja y luego la hoja que queda con ellos.
    await widget.hoja.hueco();
    if (!mounted) return;
    final hueco = await widget.hoja.hueco();
    if (!mounted || _puntos.isEmpty) return;
    final v = _puesto = _encajar(hueco ?? _aOjo());
    widget.control.mover(v.centro, zoom: v.zoom);
  }

  bool get _loMovio {
    final (puesto, centro, zoom) = (
      _puesto,
      widget.control.centro,
      widget.control.zoom,
    );
    if (puesto == null || centro == null || zoom == null) return false;
    return (zoom - puesto.zoom).abs() > 0.02 ||
        enPantalla(puesto.centro, centro, zoom).distance > 3;
  }

  /// Todos los marcadores enteros en [hueco]: los redondos ocupan alrededor de su punto y el pin, por encima.
  ({LatLng centro, double zoom}) _encajar(Size hueco) {
    const redondo = 28.0;
    const alto = 40.0;
    if (_puntos.isEmpty) return encuadrar(_puntos, hueco);
    final norte = _puntos.map((p) => p.latitude).reduce(math.max);
    final sur = _puntos.map((p) => p.latitude).reduce(math.min);
    final arriba = _pin?.latitude == norte ? alto : redondo;
    // Si hay otro igual de abajo, manda el que más ocupa.
    final abajo =
        _puntos.where((p) => p.latitude == sur).every((p) => p == _pin)
        ? 4.0
        : redondo;
    final v = encuadrar(
      _puntos,
      Size(
        math.max(48, hueco.width - 96),
        math.max(16, hueco.height - arriba - abajo),
      ),
    );
    // El centro sube la mitad de lo que falta arriba.
    final metros = (arriba - abajo) / 2 / pixeles(1, v.centro, v.zoom);
    return (
      centro: LatLng(v.centro.latitude + metros / 111320, v.centro.longitude),
      zoom: v.zoom,
    );
  }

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
    ref.listen(busquedaGpsProvider, (_, b) {
      if (b.encontrada case final l? when _esperaSuya) _ponerSuya(l);
    });
    final mirada = ref.watch(miradaProvider);
    final viaje = widget.viaje;
    // Sin estar disponible no se usa el GPS: la última lectura puede ser vieja.
    final yo = disponible || viaje != null ? posicion : _suya;
    final actual = viaje == null ? mirada.actual : null;
    final gente = viaje == null && actual == null ? widget.gente : null;
    final puntos = [
      ?yo,
      ?viaje?.recogida,
      ?viaje?.destinoPunto,
      ?actual?.recogida,
      ?actual?.destinoPunto,
      ?gente?.punto,
    ];
    // Un refresco o una solicitud nueva no mueven el mapa; pasar a otra, sí.
    final encuadre = (viaje?.id ?? actual?.id, yo == null, gente == null);
    final otro = encuadre != _encuadre;
    if (otro || (_tapado != widget.tapado && !_loMovio)) {
      _encuadre = encuadre;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(centrar());
      });
    }
    _tapado = widget.tapado;
    _pin = viaje?.destinoPunto ?? actual?.destinoPunto;
    _puntos = puntos;
    if (tapado) return ColoredBox(color: Paleta.de(context).manzana);
    // Lo guardado, si encendió «Ver en el mapa»: no pide nada ni mueve el mapa. Con un viaje, el mapa es suyo.
    final actividades = viaje != null
        ? const <Actividad>[]
        : ref.watch(actividadesProvider.select((a) => a.paraMapa));
    if (puntos.isEmpty && _puesto == null) {
      // Aún no hay nada que enseñar: donde se sabe que anda, en vez de toda Cuba. Está en el teléfono: ni GPS ni datos.
      final sabido = ref.watch(sitioSabidoProvider);
      if (sabido.isLoading && !sabido.hasValue) {
        return ColoredBox(color: Paleta.de(context).manzana);
      }
      final sitio = sabido.value ?? SitioSabido.cuba;
      _puesto = (centro: sitio.centro, zoom: sitio.zoom);
    }
    final inicio = puntos.isEmpty ? _puesto! : _encajar(_aOjo());
    return MapaCuba(
      centro: inicio.centro,
      zoom: inicio.zoom,
      control: widget.control,
      marcadores: _marcadores(yo, viaje, actual, mirada, [
        if (gente != null && !actividades.contains(gente)) gente,
        ...actividades,
      ]),
      marcadoresTocables: true,
      atribucion: false,
    );
  }

  /// En el mapa, como mucho: más no se distinguen y lo frenan.
  static const _maxActividades = 30;

  Future<void> _verActividad(Actividad a) async {
    final ver = await abrirHoja<bool>(
      context,
      titulo: 'Actividad',
      cuerpo: (context, _) => Material(
        type: MaterialType.transparency,
        child: FilaActividad(
          a,
          desde: ref.read(aquiProvider),
          alPulsar: () => Navigator.of(context).pop(true),
        ),
      ),
      pie: (context) => [
        Boton(
          key: const Key('ver-actividad'),
          texto: 'Ver la actividad',
          icono: Icons.event,
          alPulsar: () => Navigator.of(context).pop(true),
        ),
      ],
    );
    if ((ver ?? false) && mounted) ActividadPantalla.abrir(context, a);
  }

  List<MarcadorMapa> _marcadores(
    LatLng? yo,
    Viaje? viaje,
    SolicitudCercana? actual,
    Mirada mirada,
    List<Actividad> actividades,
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
          '${s.domicilio == null ? '' : 'Domicilio. '}'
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
            paquete: s.domicilio != null,
            descripcion: descripcion,
            alPulsar: () => ref.read(miradaProvider.notifier).ver(toca),
          ),
        ),
      );
    }

    final destino = viaje?.destinoPunto ?? actual?.destinoPunto;
    final hora = ref.read(relojProvider)();
    final lista = [
      // Las primeras: quedan debajo de todo lo demás. Solo las de hoy que no han acabado.
      for (final a
          in actividades
              .where((a) => a.esDeHoy(hora) && !a.pasada(hora))
              .take(_maxActividades))
        uno(a, () => marcadorActividad(a, alPulsar: () => _verActividad(a))),
      if (yo != null) uno(('yo', yo), () => marcadorTu(yo)),
      if (destino != null)
        uno(('destino', destino), () => marcadorDestino(destino)),
      if (viaje != null)
        uno(
          ('viaje', viaje.recogida),
          () => marcadorRecogida(
            viaje.recogida,
            paquete: viaje.domicilio != null,
          ),
        ),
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
    required this.paquete,
    required this.descripcion,
    required this.alPulsar,
    super.key,
  });

  final int cuantas;
  final bool elegida;
  final bool nueva;

  /// Es un domicilio.
  final bool paquete;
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
                : paquete
                ? DibujoPropio(
                    IconoPropio.recoger,
                    lado: elegida ? 28 : 22,
                    color: frente,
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
  const new({required this.alMedir, required super.child, super.key});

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
