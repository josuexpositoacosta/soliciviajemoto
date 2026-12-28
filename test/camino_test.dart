import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/features/pedidos/formato.dart';
import 'package:soliciviajemoto/features/perfil/transporte.dart';
import 'package:soliciviajemoto/features/rutas/camino.dart';
import 'package:soliciviajemoto/features/rutas/ruta.dart';
import 'package:soliciviajemoto/features/rutas/rutas.dart';

import 'falsos.dart';

const _desde = LatLng(22.4067, -79.9647);
const _hasta = LatLng(22.4329, -79.9072);
const _metro = Distance(roundResult: false, calculator: Haversine());

/// R3 · El camino que se pinta y avanza.
void main() {
  late DateTime ahora;
  late RutasFalsas rutas;
  late Camino camino;

  setUp(() {
    ahora = DateTime(2026, 12, 23, 10);
    rutas = RutasFalsas();
    camino = Camino(rutas, reloj: () => ahora);
    addTearDown(camino.cerrar);
  });

  Future<void> ir(
    LatLng? desde, {
    LatLng? hasta = _hasta,
    double precision = 10,
    Object? quien,
    Duration tras = const Duration(seconds: 5),
  }) async {
    ahora = ahora.add(tras);
    camino.ir(
      desde: desde,
      hasta: hasta,
      tipo: TipoTransporte.moto,
      precision: precision,
      quien: quien,
    );
    await pumpEventQueue();
  }

  test('mientras lo busca, los metros en recta y sin pintar nada', () async {
    final freno = rutas.freno = Completer<void>();
    await ir(_desde);
    expect(camino.resumen.value!.base, BaseCamino.buscando);
    expect(camino.trazo.value, isNull);
    // Moverse mientras tanto no pide otro.
    await ir(const LatLng(22.4070, -79.9647));
    expect(rutas.pedidas, hasLength(1));
    freno.complete();
    await pumpEventQueue();
    expect(camino.resumen.value!.porCalles, isTrue);
    // Desde donde está ahora, no desde donde lo pidió.
    expect(camino.trazo.value!.falta.first.latitude, closeTo(22.4070, 1e-6));
  });

  test('avanza sin recalcular y solo avisa si cambia lo que se lee', () async {
    await ir(_desde);
    final todo = camino.trazo.value!.todo;
    var avisos = 0;
    camino.resumen.addListener(() => avisos++);
    await ir(const LatLng(22.40671, -79.9647)); // Un metro.
    expect(avisos, 0);
    await ir(const LatLng(22.4100, -79.9647));
    expect(avisos, 1);
    expect(camino.trazo.value!.todo, same(todo));
    expect(rutas.pedidas, hasLength(1));
  });

  test('con el GPS malo no busca camino: la recta, y lo dice', () async {
    await ir(_desde, precision: 80);
    expect(rutas.pedidas, isEmpty);
    expect(camino.resumen.value!.gpsMalo, isTrue);
    expect(camino.resumen.value!.porCalles, isFalse);
    expect(camino.trazo.value!.recta, isTrue);
    await ir(_desde);
    expect(camino.resumen.value!.porCalles, isTrue);
  });

  test('cambiar de destino descarta lo que se estaba calculando', () async {
    final freno = rutas.freno = Completer<void>();
    await ir(_desde);
    const otro = LatLng(22.4100, -79.9600);
    await ir(_desde, hasta: otro);
    // De uno en uno: el nuevo espera a que acabe el que ya no vale.
    expect(rutas.pedidas, hasLength(1));
    freno.complete();
    await pumpEventQueue();
    expect(rutas.pedidas, hasLength(2));
    expect(camino.trazo.value!.todo.last, otro);
  });

  test('elegir varios seguidos solo calcula el primero y el último', () async {
    final freno = rutas.freno = Completer<void>();
    for (var i = 0; i < 6; i++) {
      await ir(_desde, hasta: LatLng(22.4100 + i / 1000, -79.9600));
    }
    expect(rutas.pedidas, hasLength(1));
    freno.complete();
    await pumpEventQueue();
    expect(rutas.pedidas, hasLength(2));
    expect(camino.trazo.value!.todo.last, const LatLng(22.4150, -79.9600));
  });

  test('quitarlo a medias no pinta ni pide nada más', () async {
    final freno = rutas.freno = Completer<void>();
    await ir(_desde);
    await ir(null, hasta: null);
    freno.complete();
    await pumpEventQueue();
    expect(rutas.pedidas, hasLength(1));
    expect(camino.trazo.value, isNull);
    expect(camino.resumen.value, isNull);
  });

  test('quien viene: moverse uno poco no lo rehace; alejarse, sí', () async {
    Future<void> yoEn(double metros) => ir(
      _desde,
      hasta: LatLng(_hasta.latitude + metros / 111195, _hasta.longitude),
      precision: 50,
      quien: 'yunior',
      tras: const Duration(seconds: 20),
    );
    await yoEn(0);
    for (var i = 1; i <= 5; i++) {
      await yoEn(10.0 * i);
    }
    expect(rutas.pedidas, hasLength(1));
    final antes = camino.trazo.value;
    final freno = rutas.freno = Completer<void>();
    await yoEn(80);
    expect(rutas.pedidas, hasLength(2));
    // El de antes no parpadea mientras llega el nuevo.
    expect(camino.trazo.value!.todo, same(antes!.todo));
    freno.complete();
    await pumpEventQueue();
    expect(camino.resumen.value!.porCalles, isTrue);
    expect(camino.trazo.value!.todo, isNot(same(antes.todo)));
    // Otro conductor es otro camino, aunque uno siga en el mismo sitio.
    await ir(const LatLng(22.4200, -79.9500), precision: 50, quien: 'dayana');
    expect(rutas.pedidas, hasLength(3));
  });

  test('quien viene por otra calle: con una posición basta', () async {
    await ir(_desde, precision: 50, quien: 'yunior');
    await ir(
      const LatLng(22.4100, -79.9800),
      precision: 50,
      quien: 'yunior',
      tras: const Duration(seconds: 60),
    );
    expect(rutas.pedidas, hasLength(2));
  });

  test('sin posición o sin destino no enseña nada', () async {
    await ir(_desde);
    await ir(null);
    expect(camino.trazo.value, isNull);
    expect(camino.resumen.value, isNull);
    await ir(_desde, hasta: null);
    expect(camino.resumen.value, isNull);
  });

  test(
    'un salto suelto del GPS no recalcula; irse de verdad, una vez',
    () async {
      await ir(_desde);
      const fuera = LatLng(22.4100, -79.9800);
      await ir(fuera);
      await ir(const LatLng(22.4105, -79.9647));
      expect(camino.calculos, 1);
      for (var i = 0; i < 4; i++) {
        await ir(LatLng(22.4110 + i / 5000, -79.9800));
      }
      expect(camino.calculos, 2);
    },
  );

  test('llega al sitio aunque quede lejos de la última calle', () async {
    await ir(_desde);
    await ir(_hasta);
    expect(camino.resumen.value!.llegado, isTrue);
  });

  test('lo redondeado y sus textos', () {
    ResumenCamino r(double m, BaseCamino base) =>
        ResumenCamino(metros: m, minutos: 4, base: base);
    expect(r(904, BaseCamino.calles).metros, 900);
    expect(r(997, BaseCamino.calles).metros, 1000);
    expect(r(904, BaseCamino.calles), r(896, BaseCamino.calles));
    expect(caminoTexto(r(3214, BaseCamino.calles)), 'Unos 3,2 km · unos 4 min');
    // Con un minuto, en singular.
    expect(unosMin(1), 'cerca de 1 min');
    expect(unosMinutos(1), 'Alrededor de 1 minuto');
    expect(unosMinutos(2), 'Unos 2 minutos');
    expect(caminoTexto(r(3214, BaseCamino.recta)), '3,2 km en línea recta');
  });

  // Con el motor y las calles de verdad: a 30 km/h, una posición cada 5 s con ruido. En la tercera parte se sale hacia el
  // norte y vuelve. Mientras se aleja, cada camino nuevo le manda dar la vuelta y no hace caso: es el peor caso.
  for (final (que, rodeo, maximo) in [
    ('sin desvío no recalcula', null, 1),
    ('por otra calle, unas pocas veces', 0.002, 5),
    ('con un rodeo de más de 2 km, como mucho cada 15 s', 0.010, 16),
  ]) {
    test('un viaje $que', () async {
      final motor = _Medido();
      addTearDown(motor.cerrar);
      final viaje = Camino(motor, reloj: () => ahora);
      addTearDown(viaje.cerrar);
      final plan = await motor.calcular(_desde, _hasta, TipoTransporte.moto);
      final tramos = <(Ruta, double)>[];
      if (rodeo == null) {
        tramos.add((plan, plan.metros));
      } else {
        final a = _alCabo(plan.linea, plan.metros / 3);
        final b = LatLng(a.latitude + rodeo, a.longitude);
        final ida = await motor.calcular(a, b, TipoTransporte.moto);
        final vuelta = await motor.calcular(b, _hasta, TipoTransporte.moto);
        tramos
          ..add((plan, plan.metros / 3))
          ..add((ida, ida.metros))
          ..add((vuelta, vuelta.metros));
      }
      motor.tiempos.clear();

      final azar = math.Random(7);
      final pasos = [
        for (final (ruta, hasta) in tramos)
          for (var m = 0.0; m < hasta; m += 42) _alCabo(ruta.linea, m),
        _hasta,
      ];
      final reloj = Stopwatch();
      var avanzar = 0;
      DateTime? ultimo;
      for (final p in pasos) {
        ahora = ahora.add(const Duration(seconds: 5));
        final antes = viaje.calculos;
        // La primera, exacta: con ruido el camino puede salir por otra calle que la del viaje, y ya sería un desvío.
        final ruido = ultimo == null ? 0.0 : 0.0002;
        final desde = LatLng(
          p.latitude + (azar.nextDouble() - 0.5) * ruido,
          p.longitude + (azar.nextDouble() - 0.5) * ruido,
        );
        reloj.start();
        viaje.ir(
          desde: desde,
          hasta: _hasta,
          tipo: TipoTransporte.moto,
          precision: 12,
        );
        reloj.stop();
        if (viaje.calculos > antes) {
          if (ultimo != null) {
            expect(
              ahora.difference(ultimo),
              greaterThanOrEqualTo(Camino.entreCalculos),
            );
          }
          ultimo = ahora;
        }
        avanzar = reloj.elapsedMicroseconds;
        await motor.quieto();
      }
      debugPrint(
        'Viaje: $que: ${pasos.length} posiciones, ${viaje.calculos} cálculos de '
        '${[for (final t in motor.tiempos) (t / 1000).toStringAsFixed(1)]} ms; '
        'avanzar, ${avanzar ~/ pasos.length} µs de media',
      );
      expect(viaje.calculos, inInclusiveRange(rodeo == null ? 1 : 2, maximo));
      expect(viaje.resumen.value!.llegado, isTrue);
    });
  }
}

LatLng _alCabo(List<LatLng> linea, double metros) {
  var quedan = metros;
  for (var i = 1; i < linea.length; i++) {
    final paso = _metro(linea[i - 1], linea[i]);
    if (paso >= quedan && paso > 0) {
      final k = quedan / paso;
      return LatLng(
        linea[i - 1].latitude + k * (linea[i].latitude - linea[i - 1].latitude),
        linea[i - 1].longitude +
            k * (linea[i].longitude - linea[i - 1].longitude),
      );
    }
    quedan -= paso;
  }
  return linea.last;
}

/// El motor de verdad, apuntando lo que tarda.
class _Medido extends Rutas {
  new()
    : super(
        leer: () async =>
            ByteData.sublistView(File(Rutas.archivo).readAsBytesSync()),
      );

  final tiempos = <int>[];
  Future<void> _ultimo = Future.value();

  @override
  Future<Ruta> calcular(LatLng desde, LatLng hasta, TipoTransporte t) {
    final reloj = Stopwatch()..start();
    final ruta = super.calcular(desde, hasta, t);
    _ultimo = ruta.then((_) => tiempos.add(reloj.elapsedMicroseconds));
    return ruta;
  }

  Future<void> quieto() async {
    await _ultimo;
    await pumpEventQueue();
  }
}
