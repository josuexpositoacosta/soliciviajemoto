import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/core/mapa/trazo.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/features/pedidos/formato.dart' show unosMin;
import 'package:soliciviajemoto/features/perfil/transporte.dart';
import 'package:soliciviajemoto/features/rutas/ruta.dart';
import 'package:soliciviajemoto/features/rutas/rutas.dart';
import 'package:soliciviajemoto/features/rutas/seguidor.dart';
import 'package:soliciviajemoto/features/rutas/velocidades.dart';
import 'package:soliciviajemoto/features/ubicacion/ubicacion.dart'
    show gpsFlojo;

/// De dónde salen los metros y los minutos.
enum BaseCamino {
  /// Aún se está buscando el camino: de momento, la línea recta.
  buscando,

  /// Por las calles del teléfono.
  calles,

  /// No hay camino en el mapa, o el GPS falla demasiado para saber en qué calle está.
  recta,
}

/// Lo que se enseña de un camino. Ya redondeado: si no cambia lo que se lee, es igual al anterior y nada se repinta.
@immutable
class ResumenCamino {
  new({
    required double metros,
    required this.minutos,
    required this.base,
    this.gpsMalo = false,
    this.llegado = false,
  }) : metros = metros < 995
           ? (metros / 10).round() * 10
           : (metros / 100).round() * 100;

  final int metros;

  /// Siempre «unos». En línea recta, una estimación.
  final int minutos;
  final BaseCamino base;
  final bool gpsMalo;
  final bool llegado;

  /// Solo por las calles se puede decir a qué hora llega.
  bool get porCalles => base == BaseCamino.calles;

  @override
  bool operator ==(Object other) =>
      other is ResumenCamino &&
      other.metros == metros &&
      other.minutos == minutos &&
      other.base == base &&
      other.gpsMalo == gpsMalo &&
      other.llegado == llegado;

  @override
  int get hashCode => Object.hash(metros, minutos, base, gpsMalo, llegado);
}

/// «80 m», «1,2 km».
String metrosTexto(int metros) => metros < 1000
    ? '$metros m'
    : '${(metros / 1000).toStringAsFixed(1).replaceAll('.', ',')} km';

/// «Unos 3,2 km · unos 9 min»; sin camino, «3,2 km en línea recta».
String caminoTexto(ResumenCamino r) => r.porCalles
    ? 'Unos ${metrosTexto(r.metros)} · ${unosMin(r.minutos)}'
    : '${metrosTexto(r.metros)} en línea recta';

/// El camino de alguien que se mueve: lo calcula, avanza por él y lo rehace si se sale. Todo en el teléfono, sin internet.
///
/// [trazo] va a `MapaCuba.trazo` y [resumen], a `FilaCamino`: al avanzar cambian solo ellos. Se le dice dónde está con
/// [ir], tantas veces como se quiera; al acabar, [cerrar].
class Camino {
  new(this._rutas, {this._reloj = DateTime.now});

  final Rutas _rutas;
  final DateTime Function() _reloj;

  /// Entre dos cálculos del mismo camino, como mínimo. `Seguidor` ya espera a varias posiciones fuera, pero cada camino
  /// nuevo empieza su cuenta.
  static const entreCalculos = Duration(seconds: 15);

  /// Lo que puede moverse el sitio al que viene alguien sin rehacer el camino.
  static const margenHasta = 60.0;

  /// Al final del camino, pero más lejos que esto del sitio, no ha llegado: la calle acaba antes.
  static const _aqui = 100.0;
  static const _distancia = Distance(
    roundResult: false,
    calculator: Haversine(),
  );

  final _trazo = ValueNotifier<TrazoMapa?>(null);
  final _resumen = ValueNotifier<ResumenCamino?>(null);

  ValueListenable<TrazoMapa?> get trazo => _trazo;
  ValueListenable<ResumenCamino?> get resumen => _resumen;

  /// Cuántas veces se ha calculado, para medir.
  int calculos = 0;

  Object? _quien;
  LatLng? _desde;
  LatLng? _hasta;
  TipoTransporte? _tipo;
  double _precision = 0;
  Seguidor? _seguidor;
  DateTime? _calculado;
  bool _calculando = false;
  bool _cerrado = false;
  int _vez = 0;

  /// Está en [desde] y va a [hasta]. Sin alguno de los dos no hay nada que enseñar. [precision]: la del GPS, en metros.
  ///
  /// [quien]: el que viene hacia uno, visto de lejos. [hasta] es entonces uno mismo, que se mueve un poco sin que el camino
  /// sea otro, y [desde] llega de tarde en tarde: si no encaja no es ruido del GPS, y se rehace ya.
  void ir({
    required LatLng? desde,
    required LatLng? hasta,
    required TipoTransporte tipo,
    double precision = 15,
    Object? quien,
  }) {
    if (_cerrado) return;
    final antes = _hasta;
    final elMismo =
        quien != null && quien == _quien && antes != null && hasta != null;
    var otroSitio = false;
    if (tipo != _tipo || quien != _quien || (hasta != antes && !elMismo)) {
      _olvidar();
      _hasta = hasta;
      _tipo = tipo;
      _quien = quien;
    } else {
      otroSitio = elMismo && _puede && _distancia(antes, hasta) > margenHasta;
      if (otroSitio) {
        _hasta = hasta;
      } else if (desde == _desde && precision == _precision) {
        return;
      }
    }
    if (desde == null || hasta == null) {
      _olvidar();
      _desde = null;
      return;
    }
    _desde = desde;
    _precision = precision;
    if (_seguidor != null) {
      // El de antes sigue a la vista hasta que esté el nuevo.
      if (otroSitio && !gpsFlojo(precision)) _calcular();
      return _avanzar();
    }
    final malo = gpsFlojo(precision);
    if (!malo) _calcular();
    _enRecta(malo ? BaseCamino.recta : BaseCamino.buscando);
  }

  void _olvidar() {
    _vez++;
    _seguidor = null;
    _calculado = null;
    _trazo.value = null;
    _resumen.value = null;
  }

  void _avanzar() {
    final seguidor = _seguidor!;
    final desde = _desde!;
    final a = seguidor.avance(
      desde.latitude,
      desde.longitude,
      precision: _precision,
      ahora: _reloj(),
    );
    final ruta = seguidor.ruta;
    if (ruta.hayCamino) {
      final lejos = _distancia(desde, _hasta!);
      _trazo.value = TrazoMapa(
        todo: ruta.linea,
        falta: [LatLng(a.lat, a.lon), ...ruta.linea.skip(a.indice)],
      );
      _resumen.value = ResumenCamino(
        metros: a.metros + ruta.metrosAlAcabar,
        minutos: Ruta.aMinutos(
          a.segundos + segundosEnRecta(ruta.metrosAlAcabar, _tipo!.marcha),
        ),
        base: BaseCamino.calles,
        // El sitio puede estar metido adentro, lejos de la última calle: estar en él también es llegar.
        llegado: lejos <= _aqui / 2 || (a.llegado && lejos <= _aqui),
      );
    } else {
      _enRecta(BaseCamino.recta);
    }
    if (a.recalcular || (a.fuera && _quien != null)) _calcular();
  }

  void _enRecta(BaseCamino base) {
    final (desde, hasta) = (_desde!, _hasta!);
    final metros = _distancia(desde, hasta);
    _trazo.value = base == BaseCamino.buscando
        ? null
        : TrazoMapa(todo: const [], falta: [desde, hasta], recta: true);
    _resumen.value = ResumenCamino(
      metros: metros,
      minutos: _tipo!.minutosEnRecta(metros),
      base: base,
      gpsMalo: gpsFlojo(_precision),
      llegado: !gpsFlojo(_precision) && metros <= _aqui / 2,
    );
  }

  /// Uno a la vez, y no seguidos.
  bool get _puede {
    final ultimo = _calculado;
    return !_calculando &&
        (ultimo == null || _reloj().difference(ultimo).abs() >= entreCalculos);
  }

  void _calcular() {
    if (!_puede) return;
    _calculando = true;
    _calculado = _reloj();
    calculos++;
    unawaited(_pedir(++_vez, _desde!, _hasta!, _tipo!));
  }

  Future<void> _pedir(
    int vez,
    LatLng desde,
    LatLng hasta,
    TipoTransporte tipo,
  ) async {
    final ruta = await _rutas.calcular(desde, hasta, tipo);
    _calculando = false;
    if (_cerrado) return;
    // Mientras tanto pudo cambiar a dónde va, incluso varias veces: solo cuenta lo último.
    if (vez != _vez) {
      if (_desde != null && _hasta != null && !gpsFlojo(_precision)) {
        _calcular();
      }
      return;
    }
    _seguidor = Seguidor(ruta);
    _avanzar();
  }

  void cerrar() {
    _cerrado = true;
    _trazo.dispose();
    _resumen.dispose();
  }
}

/// Un [Camino] para una pantalla que ya se reconstruye cuando cambia dónde está alguien: el inicio con un lugar o un
/// conductor tocado, o el cliente que ve venir al suyo. Con [desde] o [hasta] en null no hay camino.
class ConCamino extends ConsumerStatefulWidget {
  const new({
    required this.desde,
    required this.hasta,
    required this.tipo,
    required this.builder,
    super.key,
    this.precision = 15,
  });

  final LatLng? desde;
  final LatLng? hasta;
  final TipoTransporte tipo;
  final double precision;
  final Widget Function(BuildContext context, Camino camino) builder;

  @override
  ConsumerState<ConCamino> createState() => _ConCaminoState();
}

class _ConCaminoState extends ConsumerState<ConCamino> {
  late final _camino = Camino(
    ref.read(rutasProvider),
    reloj: ref.read(relojProvider),
  );

  @override
  void initState() {
    super.initState();
    _ir();
  }

  @override
  void didUpdateWidget(ConCamino anterior) {
    super.didUpdateWidget(anterior);
    _ir();
  }

  /// Después: avisa a otros widgets, y no se puede mientras se construyen.
  void _ir() => scheduleMicrotask(() {
    if (!mounted) return;
    _camino.ir(
      desde: widget.desde,
      hasta: widget.hasta,
      tipo: widget.tipo,
      precision: widget.precision,
    );
  });

  @override
  void dispose() {
    _camino.cerrar();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _camino);
}

/// Un trayecto que no se mueve: de dónde a dónde y en qué.
typedef Trayecto = ({LatLng desde, LatLng hasta, TipoTransporte tipo});

/// Lo que mide y tarda un [Trayecto] por las calles, para «Tu pedido» y las solicitudes; se escribe con [caminoTexto]. Se
/// calcula en el teléfono, sin internet, y no falla: sin camino da la línea recta y lo dice.
final largoPorCallesProvider = FutureProvider.autoDispose
    .family<ResumenCamino, Trayecto>((ref, t) async {
      // Al pasar deprisa de uno a otro solo se calcula en el que se queda.
      final espera = Completer<void>();
      final reloj = Timer(const Duration(milliseconds: 250), espera.complete);
      ref.onDispose(reloj.cancel);
      final rutas = ref.watch(rutasProvider);
      await espera.future;
      final ruta = await rutas.calcular(t.desde, t.hasta, t.tipo);
      return ResumenCamino(
        metros: ruta.metros + ruta.metrosAlAcabar,
        minutos: Ruta.aMinutos(
          ruta.segundos + segundosEnRecta(ruta.metrosAlAcabar, t.tipo.marcha),
        ),
        base: ruta.hayCamino ? BaseCamino.calles : BaseCamino.recta,
      );
    });
