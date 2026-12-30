import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/core/mapa/encuadre.dart';
import 'package:soliciviajemoto/core/mapa/mapa_cuba.dart';
import 'package:soliciviajemoto/core/mapa/motor_mapa.dart';
import 'package:soliciviajemoto/core/mapa/trazo.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/viaje.dart';
import 'package:soliciviajemoto/features/cerca/cerca.dart';
import 'package:soliciviajemoto/features/inicio/resumen_cerca.dart';
import 'package:soliciviajemoto/features/ubicacion/boton_ubicarse.dart';
import 'package:soliciviajemoto/features/ubicacion/correccion.dart';
import 'package:soliciviajemoto/features/ubicacion/sitio_sabido.dart';
import 'package:soliciviajemoto/features/ubicacion/ubicacion.dart';

/// Mapa del inicio del cliente: él, los transportes libres y el punto que toque. Solo se construye si se ve.
class MapaCerca extends StatefulWidget {
  const new({
    required this.yo,
    required this.conductores,
    required this.control,
    required this.alTocar,
    required this.alElegir,
    super.key,
    this.precision,
    this.punto,
    this.elegido,
    this.confirmado,
    this.corregido = false,
    this.sabido,
    this.alMover,
    this.trazo,
    this.otros = const [],
  });

  /// Otros marcadores que se tocan: los negocios.
  final List<MarcadorMapa> otros;

  /// null mientras no hay GPS ni un punto confirmado: no se enseña un sitio que no es el suyo.
  final LatLng? yo;

  /// Lo que puede fallar el GPS, en metros; null si el punto lo puso él a mano.
  final double? precision;
  final List<ConductorCerca> conductores;
  final ControlMapa control;

  /// Tocó el mapa fuera de los marcadores.
  final AlTocarMapa alTocar;
  final ValueChanged<ConductorCerca> alElegir;

  /// Mientras se mueve el mapa; con el dedo o porque lo movió la app.
  final void Function(LatLng centro, {required bool conGesto})? alMover;

  /// El punto que tocó, con su pin.
  final LatLng? punto;
  final ConductorCerca? elegido;

  /// El camino al punto, o el del conductor elegido. Al cambiar solo se repinta él.
  final ValueListenable<TrazoMapa?>? trazo;

  /// [yo] no es del GPS: es el punto que confirmó.
  final PuntoConfirmado? confirmado;

  /// [yo] lo puso él a mano, con el GPS encendido.
  final bool corregido;

  /// Dónde ponerse si no hay [yo]; null si aún se está buscando.
  final SitioSabido? sabido;

  @override
  State<MapaCerca> createState() => _MapaCercaState();
}

class _MapaCercaState extends State<MapaCerca>
    with SingleTickerProviderStateMixin {
  /// Más lejos que esto no se ha ido en un minuto: se perdió su pista un rato, y se le pone donde está sin más.
  static const _maxDesliza = 1500;

  late final _paso = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 800),
  );

  /// Dónde estaban antes los que se acaban de mover, por su ficha. Sin ella no se sabe si es el mismo: cambia sin animación.
  Map<String, LatLng> _desde = const {};

  @override
  void didUpdateWidget(MapaCerca anterior) {
    super.didUpdateWidget(anterior);
    final antes = {
      for (final c in anterior.conductores)
        ?c.transporte.ficha: c.transporte.punto,
    };
    final movidos = {
      for (final ConductorCerca(:transporte) in widget.conductores)
        if (antes[transporte.ficha] case final punto?
            when punto != transporte.punto &&
                const Distance()(punto, transporte.punto) <= _maxDesliza)
          transporte.ficha!: punto,
    };
    if (movidos.isEmpty) return;
    _desde = movidos;
    if (MediaQuery.disableAnimationsOf(context)) {
      _paso.value = 1;
    } else {
      unawaited(_paso.forward(from: 0));
    }
  }

  @override
  void dispose() {
    _paso.dispose();
    super.dispose();
  }

  /// El marcador ya está en su sitio nuevo; mientras dura, se dibuja corrido hacia el de antes. Así solo se repinta él.
  Widget _deslizar(ConductorCerca c, Widget hijo) {
    final desde = _desde[c.transporte.ficha];
    if (desde == null) return hijo;
    return AnimatedBuilder(
      animation: _paso,
      builder: (_, hijo) => Transform.translate(
        offset:
            enPantalla(
              c.transporte.punto,
              desde,
              widget.control.zoom ?? MapaCuba.zoomInicial,
            ) *
            (1 - Curves.easeInOut.transform(_paso.value)),
        child: hijo,
      ),
      child: hijo,
    );
  }

  /// En una zona con muchos, los letreros se taparían: solo los primeros, que son los más próximos, y el elegido.
  static const _conHora = 8;

  /// Los marcadores de la última vez, por todo lo que se ve de ellos. Flutter no reconstruye un widget que es el mismo:
  /// así, cuando cambia otra cosa de la pantalla, los demás conductores no se rehacen.
  Map<Object, MarcadorMapa> _hechos = const {};

  /// A menos metros que esto del elegido, los letreros se apartan. Fijo, y no según el zoom: así no saltan al alejar el mapa.
  static const _junto = 500;

  /// Los que llevan el letrero encima en vez de debajo: el elegido es grande y taparía el de quien tiene al norte, y el suyo
  /// taparía al que tiene al sur.
  Set<int> _conLetreroEncima() {
    final elegido = widget.elegido;
    if (elegido == null) return const {};
    final suyo = elegido.transporte.punto;
    final encima = <int>{};
    ConductorCerca? vecino;
    var menos = double.infinity;
    for (final c in widget.conductores) {
      final punto = c.transporte.punto;
      if (c.indice == elegido.indice) continue;
      final metros = const Distance()(suyo, punto);
      if (metros > _junto) continue;
      if (punto.latitude >= suyo.latitude) encima.add(c.indice);
      if (metros < menos) {
        menos = metros;
        vecino = c;
      }
    }
    if (vecino != null && !encima.contains(vecino.indice)) {
      encima.add(elegido.indice);
    }
    return encima;
  }

  /// Los de ahora: aprovecha los de [_hechos] y olvida los que ya no están.
  List<MarcadorMapa> _marcadores() {
    final antes = _hechos;
    final ahora = <Object, MarcadorMapa>{};
    final conEncima = _conLetreroEncima();
    MarcadorMapa uno(ConductorCerca c, {required bool conHora}) {
      final t = c.transporte;
      final encima = conEncima.contains(c.indice);
      final que = (
        c.indice,
        t.punto,
        t.tipo,
        t.distancia,
        t.ficha,
        c.ficha,
        haceVisto(c),
        c.indice == widget.elegido?.indice,
        conHora,
        encima,
        _desde[t.ficha],
      );
      return ahora[que] =
          antes[que] ?? _marcador(c, conHora: conHora, encima: encima);
    }

    final lista = [
      // Al revés: el más próximo queda encima.
      for (final (i, c) in widget.conductores.indexed.toList().reversed)
        if (c.indice != widget.elegido?.indice) uno(c, conHora: i < _conHora),
      // El elegido, por encima de los demás.
      if (widget.elegido case final c?) uno(c, conHora: true),
    ];
    _hechos = ahora;
    return lista;
  }

  /// Con cuándo se supo de él debajo. Los que no se ven hace rato van atenuados y con un reloj: puede que ya no estén ahí.
  MarcadorMapa _marcador(
    ConductorCerca c, {
    required bool conHora,
    required bool encima,
  }) {
    final t = c.transporte;
    final elegido = c.indice == widget.elegido?.indice;
    final haceRato = c.estado == EdadPosicion.haceRato;
    final marcador = MarcadorTransporte(icono: t.tipo.icono);
    return MarcadorMapa(
      punto: t.punto,
      // El icono queda en el centro, que es el punto; el letrero, debajo o encima, y hay sitio para los dos.
      tamano: conHora
          ? Size(96, (elegido ? 60 : Medidas.altoToque) + 2 * _Hace.alto)
          : Size.square(elegido ? 60 : Medidas.altoToque),
      // En su propia capa: al mover el mapa se recoloca lo ya dibujado, y al deslizarse uno no se repintan los demás.
      hijo: RepaintBoundary(
        child: _deslizar(
          c,
          Semantics(
            // Cada uno se lee por separado, no todos seguidos.
            container: true,
            button: true,
            selected: elegido,
            label: [
              ?c.ficha?.nombre,
              t.tipo.nombre,
              aUnos(t.distancia),
              haceVisto(c),
            ].join(', '),
            excludeSemantics: true,
            onTap: () => widget.alElegir(c),
            child: Stack(
              alignment: Alignment.center,
              children: [
                // Solo se toca el icono: lo de alrededor es mapa u otro conductor.
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => widget.alElegir(c),
                  child: SizedBox.square(
                    dimension: elegido ? 60 : Medidas.altoToque,
                    child: Center(
                      child: elegido
                          ? _Anillo(child: marcador)
                          : haceRato
                          ? Stack(
                              clipBehavior: Clip.none,
                              children: [
                                Opacity(opacity: 0.55, child: marcador),
                                const Positioned(
                                  right: -4,
                                  top: -4,
                                  child: _Reloj(),
                                ),
                              ],
                            )
                          : marcador,
                    ),
                  ),
                ),
                if (conHora)
                  Align(
                    alignment: encima
                        ? Alignment.topCenter
                        : Alignment.bottomCenter,
                    child: _Hace(haceTexto(c.edad), tenue: haceRato),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Con otra pantalla encima (el viaje, elegir un punto o mi ubicación, que llevan su mapa) este se suelta: nunca hay dos
    // en memoria. Al volver, [MapaCerca.control] sabe dónde estaba. En otra pestaña se queda, para volver al momento.
    if (Visibility.of(context) && !TickerMode.valuesOf(context).enabled) {
      return ColoredBox(color: Paleta.de(context).manzana);
    }
    final yo = widget.yo;
    // Sin GPS se puede ver a quien se eligió, pero no a uno mismo.
    final suyo = yo ?? widget.elegido?.transporte.punto;
    final centro = suyo ?? widget.sabido?.centro;
    if (centro == null) return const _Buscando();
    return MapaCuba(
      centro: centro,
      zoom: suyo == null ? widget.sabido!.zoom : MapaCuba.zoomInicial,
      control: widget.control,
      atribucion: false,
      marcadoresTocables: true,
      alTocar: widget.alTocar,
      alMover: widget.alMover,
      trazo: widget.trazo,
      marcadores: [
        // Debajo de todo.
        if (widget.precision case final precision? when yo != null)
          MarcadorMapa(
            punto: yo,
            tamano: const Size.square(64),
            hijo: IgnorePointer(
              child: _CirculoPrecision(
                yo: yo,
                metros: precision,
                control: widget.control,
              ),
            ),
          ),
        ..._marcadores(),
        ...widget.otros,
        // Tocar aquí es tocar lo que hay debajo.
        if (yo != null)
          MarcadorMapa(
            punto: yo,
            tamano: const Size(72, 112),
            hijo: IgnorePointer(
              child: _Tu(
                precision: widget.precision,
                confirmado: widget.confirmado,
                corregido: widget.corregido,
              ),
            ),
          ),
        if (widget.punto case final punto?)
          MarcadorMapa(
            punto: punto,
            tamano: const Size(40, 64),
            alineacion: Alignment.bottomCenter,
            hijo: IgnorePointer(
              child: Semantics(
                container: true,
                label: 'Punto elegido',
                child: const PinRecogida(key: Key('pin-punto')),
              ),
            ),
          ),
      ],
    );
  }
}

/// «hace 2 min» bajo un conductor: la última vez que se supo dónde estaba. Con «hace», que si no parece lo que tarda.
class _Hace extends StatelessWidget {
  const new(this.texto, {required this.tenue});

  static const alto = 24.0;

  final String texto;
  final bool tenue;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    return IgnorePointer(
      child: SizedBox(
        height: alto,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
            decoration: BoxDecoration(
              color: p.superficie,
              borderRadius: BorderRadius.circular(Medidas.radioPildora),
              border: Border.all(color: p.borde),
            ),
            child: Text(
              texto,
              maxLines: 1,
              style: TextStyle(
                fontSize: Letra.mini,
                fontWeight: FontWeight.w700,
                color: tenue ? p.tenue : p.texto,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// La marca de «hace rato» de un marcador.
class _Reloj extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    return Container(
      padding: const EdgeInsets.all(1),
      decoration: BoxDecoration(color: p.superficie, shape: BoxShape.circle),
      child: Icon(Icons.schedule, size: 16, color: p.texto),
    );
  }
}

/// Hasta dónde puede estar de verdad «Tú». Crece y mengua con el zoom; si no sale del halo de «Tú», no se dibuja.
class _CirculoPrecision extends StatelessWidget {
  const new({required this.yo, required this.metros, required this.control});

  final LatLng yo;
  final double metros;
  final ControlMapa control;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    return ListenableBuilder(
      listenable: control,
      builder: (_, circulo) {
        final diametro =
            2 * pixeles(metros, yo, control.zoom ?? MapaCuba.zoomInicial);
        if (diametro <= 64) return const SizedBox.shrink();
        // Sale de su sitio a propósito: el del marcador no cambia de tamaño.
        return OverflowBox(
          minWidth: 0,
          minHeight: 0,
          maxWidth: double.infinity,
          maxHeight: double.infinity,
          child: SizedBox.square(dimension: diametro, child: circulo),
        );
      },
      child: DecoratedBox(
        key: const Key('circulo-precision'),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: p.acento.withValues(alpha: 0.12),
          border: Border.all(color: p.acento.withValues(alpha: 0.6), width: 2),
        ),
      ),
    );
  }
}

/// «Tú» con su nombre: no se confunde con un conductor. El punto queda en el centro. Con [confirmado] no dice que esté ahí:
/// es «Tu punto», con su chincheta.
class _Tu extends StatelessWidget {
  const new({
    required this.precision,
    this.confirmado,
    this.corregido = false,
  });

  final double? precision;
  final PuntoConfirmado? confirmado;
  final bool corregido;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    return Semantics(
      container: true,
      label: switch (precision) {
        _ when confirmado != null =>
          '${confirmado!.corto}. Lo elegiste tú, no es el GPS',
        _ when corregido => 'Tú estás aquí. Lo pusiste tú, no es el GPS',
        final m? when gpsFlojo(m) => 'Tú estás aquí. ${textoGpsFlojo(m)}',
        _ => 'Tú estás aquí',
      },
      excludeSemantics: true,
      child: Stack(
        alignment: Alignment.center,
        children: [
          if (confirmado == null) const MarcadorYo() else const _Chincheta(),
          Align(
            alignment: Alignment.bottomCenter,
            child: SizedBox(
              height: 32,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.topCenter,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: Medidas.s,
                    vertical: Medidas.xxs,
                  ),
                  decoration: BoxDecoration(
                    color: p.superficie,
                    borderRadius: BorderRadius.circular(Medidas.radioPildora),
                    boxShadow: p.sombraElevada,
                  ),
                  child: Text(
                    confirmado == null ? 'Tú' : 'Tu punto',
                    style: TextStyle(
                      fontSize: Letra.pequeno,
                      fontWeight: FontWeight.w700,
                      color: confirmado == null ? p.acento : p.tenue,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// El punto que confirmó, apagado: no puede parecer que el GPS lo encontró.
class _Chincheta extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    return Container(
      key: const Key('marcador-punto'),
      width: 36,
      height: 36,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: p.superficie,
        border: Border.all(color: p.tenue, width: 2),
      ),
      child: Icon(Icons.push_pin, size: 20, color: p.tenue),
    );
  }
}

/// Alrededor del transporte elegido: se nota por el tamaño, no solo por el color.
class _Anillo extends StatelessWidget {
  const new({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    return Container(
      key: const Key('transporte-elegido'),
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: p.superficie,
        border: Border.all(color: p.acento, width: 4),
      ),
      child: child,
    );
  }
}

/// Junto al borde de la hoja: un aviso, la atribución y volver a «tú».
class PieMapa extends StatelessWidget {
  const new({
    required this.control,
    required this.yo,
    required this.ubicado,
    required this.alUbicarse,
    super.key,
    this.pildora,
    this.sinGps = false,
    this.buscando,
  });

  final ControlMapa control;
  final LatLng? yo;

  /// [yo] es del GPS, no el punto que confirmó.
  final bool ubicado;
  final bool sinGps;

  /// Como en [BotonUbicarse].
  final bool? buscando;
  final VoidCallback alUbicarse;

  /// Encima de la atribución. Con una tarjeta abierta no va: taparía el letrero de los de al lado.
  final Widget? pildora;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: Medidas.m),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ?pildora,
              CustomSingleChildLayout(
                delegate: _SinTaparTu(control, yo, BajoElCentro.de(context)),
                child: const AtribucionOsm(),
              ),
            ],
          ),
        ),
        const SizedBox(width: Medidas.s),
        BotonUbicarse(
          key: const Key('centrar-mapa'),
          ubicado: ubicado,
          sinGps: sinGps,
          buscando: buscando,
          alPulsar: alUbicarse,
        ),
      ],
    ),
  );
}

/// La atribución, abajo a la izquierda. Si ahí taparía a «Tú», se encoge hasta caber a su lado o se va al otro: tiene que
/// verse siempre, y «Tú» también.
class _SinTaparTu extends SingleChildLayoutDelegate {
  new(this.control, this.yo, this.bajo) : super(relayout: control);

  final ControlMapa control;
  final LatLng? yo;

  /// Como [BajoElCentro.dp]; sin él, «Tú» cuenta como a su altura desde el centro del mapa para abajo.
  final double? bajo;

  /// Lo que ocupa «Tú» a cada lado de su punto, por encima y, con el nombre, por debajo.
  static const _alLado = 36.0;
  static const _encima = 18.0;
  static const _debajo = 56.0;

  /// Lo más alta que es la atribución, y lo más estrecha que se deja.
  static const _altoAtribucion = 40.0;
  static const _anchoMinimo = 80.0;

  /// Lo que queda a cada lado de «Tú», si está a la altura de la atribución; si no, null.
  ({double izquierda, double derecha})? _lados(double ancho) {
    final (yo, centro, zoom) = (this.yo, control.centro, control.zoom);
    if (yo == null || centro == null || zoom == null) return null;
    final d = enPantalla(centro, yo, zoom);
    // El centro del mapa es el de toda la fila, con el botón de centrar.
    final x = (ancho + Medidas.s + Medidas.altoToque) / 2 + d.dx;
    final bajo = this.bajo;
    final aSuAltura = bajo == null
        ? d.dy + _debajo > 0
        : d.dy + _debajo > bajo - _altoAtribucion && d.dy - _encima < bajo;
    if (!aSuAltura || x + _alLado <= 0 || x - _alLado >= ancho) return null;
    return (izquierda: x - _alLado, derecha: ancho - x - _alLado);
  }

  @override
  Size getSize(BoxConstraints c) => Size(c.maxWidth, Medidas.altoToque);

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints c) {
    final caja = getSize(c);
    final lados = _lados(caja.width);
    if (lados == null) return BoxConstraints.loose(caja);
    final sitio = math.max(lados.izquierda, lados.derecha);
    return BoxConstraints.loose(
      Size(math.min(caja.width, math.max(_anchoMinimo, sitio)), caja.height),
    );
  }

  @override
  Offset getPositionForChild(Size size, Size hijo) {
    final lados = _lados(size.width);
    final izquierda = lados == null || hijo.width <= lados.izquierda;
    return Offset(
      izquierda ? 0 : size.width - hijo.width,
      size.height - hijo.height,
    );
  }

  @override
  bool shouldRelayout(_SinTaparTu antes) =>
      antes.control != control || antes.yo != yo || antes.bajo != bajo;
}

/// Una línea sobre el mapa que se toca: un aviso o la pista de la primera vez.
class PildoraMapa extends StatelessWidget {
  const new({
    required this.texto,
    required this.icono,
    required this.alPulsar,
    required this.ayuda,
    super.key,
    this.color,
    this.descripcion,
    this.cerrable = false,
  });

  final String texto;

  /// Para el lector de pantalla, si [texto] se queda corto.
  final String? descripcion;
  final IconData icono;

  /// El del icono; por defecto, el del texto tenue.
  final Color? color;
  final VoidCallback alPulsar;

  /// Qué pasa al tocarla, para el lector de pantalla.
  final String ayuda;

  /// Con una X: tocarla la quita.
  final bool cerrable;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    final radio = BorderRadius.circular(Medidas.radioPildora);
    return Semantics(
      button: true,
      hint: ayuda,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: radio,
          boxShadow: p.sombraElevada,
        ),
        child: Material(
          color: p.superficie,
          shape: RoundedRectangleBorder(
            borderRadius: radio,
            side: BorderSide(color: p.borde),
          ),
          child: InkWell(
            borderRadius: radio,
            onTap: alPulsar,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: Medidas.altoToque),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: Medidas.m),
                // Una sola línea: con letra muy grande se ajusta al ancho en vez de tapar el mapa.
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(icono, size: 20, color: color ?? p.tenue),
                      const SizedBox(width: Medidas.s),
                      Text(
                        texto,
                        semanticsLabel: descripcion,
                        maxLines: 1,
                        style: TextStyle(
                          fontSize: Letra.cuerpo,
                          fontWeight: FontWeight.w600,
                          color: p.texto,
                        ),
                      ),
                      if (cerrable) ...[
                        const SizedBox(width: Medidas.s),
                        Icon(Icons.close, size: 20, color: p.tenue),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// En lugar del mapa, lo que tarda el GPS en contestar.
class _Buscando extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    return ColoredBox(
      color: p.mapa,
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: Medidas.l),
          child: Column(
            children: [
              Icon(Icons.my_location, size: 40, color: p.tenue),
              const SizedBox(height: Medidas.s),
              const Text(
                'Buscando dónde estás…',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: Letra.cuerpo,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
