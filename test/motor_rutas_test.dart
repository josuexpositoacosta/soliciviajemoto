import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:soliciviajemoto/features/rutas/calles.dart';
import 'package:soliciviajemoto/features/rutas/motor_rutas.dart';
import 'package:soliciviajemoto/features/rutas/ruta.dart';
import 'package:soliciviajemoto/features/rutas/seguidor.dart';
import 'package:soliciviajemoto/features/rutas/velocidades.dart';

typedef _P = (double lat, double lon);

const _parqueVidal = (22.4067, -79.9647);
const _universidadCentral = (22.4329, -79.9072);
const _capitolio = (23.1353, -82.3597);
const _plazaRevolucion = (23.1229, -82.3865);
const _parqueCespedes = (20.0215, -75.8295);
const _aeropuertoSantiago = (19.9706, -75.8353);
const _nuevaGerona = (21.885, -82.80);

double _metros(_P a, _P b) {
  int u(double g) => (g / Calles.unidad).round();
  return Calles.metros(u(a.$1), u(a.$2), u(b.$1), u(b.$2));
}

/// R1 y R2 · Las calles de verdad, las que van en la app.
void main() {
  late final Uint8List bytes;
  late final MotorRutas motor;

  setUpAll(() {
    bytes = File('assets/mapa/calles.bin').readAsBytesSync();
    motor = MotorRutas(Calles(bytes));
  });

  Ruta va(_P a, _P b, [Marcha marcha = Marcha.moto]) =>
      motor.calcular(a.$1, a.$2, b.$1, b.$2, marcha);

  group('Archivo', () {
    test('pesa menos de 5 MB y trae Cuba entera', () {
      expect(bytes.length, lessThan(5000 * 1000));
      expect(motor.calles.totalCruces, greaterThan(350000));
      expect(motor.calles.totalTramos, greaterThan(450000));
      expect(motor.calles.fecha, greaterThan(20260000));
    });

    test('estropeado o cortado, lo dice', () {
      expect(() => Calles(Uint8List(10)), throwsFormatException);
      expect(() => Calles(Uint8List(100)), throwsFormatException);
      for (final largo in [1000, 1000000]) {
        expect(
          () => Calles(Uint8List.sublistView(bytes, 0, largo)),
          throwsFormatException,
        );
      }
    });
  });

  group('Camino', () {
    for (final (nombre, a, b, desde, hasta) in [
      ('Santa Clara', _parqueVidal, _universidadCentral, 6500, 9000),
      ('La Habana', _capitolio, _plazaRevolucion, 3300, 4800),
      ('Santiago', _parqueCespedes, _aeropuertoSantiago, 6000, 8500),
    ]) {
      test('$nombre: largo, minutos y línea de una ruta conocida', () {
        final r = va(a, b);
        expect(r.hayCamino, isTrue);
        expect(r.metros, inInclusiveRange(desde, hasta));
        expect(r.metros / r.segundos * 3.6, inInclusiveRange(15, 45));
        // Empieza y acaba donde se dijo, salvo lo que hay hasta la calle.
        final n = r.puntos.length;
        expect(
          _metros((r.puntos[0], r.puntos[1]), a),
          closeTo(r.metrosAlEmpezar, 3),
        );
        expect(
          _metros((r.puntos[n - 2], r.puntos[n - 1]), b),
          closeTo(r.metrosAlAcabar, 3),
        );
        // Sin saltos: cada trozo mide lo que dice, y nada va hacia atrás.
        for (var i = 1; i < r.largo; i++) {
          final paso = r.metrosHasta[i] - r.metrosHasta[i - 1];
          final (p, q) = (
            (r.puntos[2 * i - 2], r.puntos[2 * i - 1]),
            (r.puntos[2 * i], r.puntos[2 * i + 1]),
          );
          expect(_metros(p, q), closeTo(paso, 3 + paso * 0.01));
          expect(r.segundosHasta[i], greaterThan(r.segundosHasta[i - 1]));
        }
      });
    }

    test('una calle de un solo sentido, al revés obliga a dar la vuelta', () {
      for (final (a, b) in [
        ((20.01947, -75.83165), (20.01938, -75.83108)),
        ((22.40304, -79.96673), (22.40248, -79.96644)),
        ((23.13579, -82.36508), (23.13625, -82.36503)),
      ]) {
        expect(va(a, b).metros, lessThan(80));
        expect(va(b, a).metros, greaterThan(200));
      }
    });

    test('la rotonda se rodea por la derecha', () {
      // La del aeropuerto de Santiago: cuatro puntos, en el sentido en que se gira.
      const y = 19.98293;
      const x = -75.84335;
      const d = 60 / 111195;
      const e = d / 0.94;
      const p = [(y, x + e), (y + d, x), (y, x - e), (y - d, x)];
      for (var i = 0; i < 4; i++) {
        final (a, b) = (p[i], p[(i + 1) % 4]);
        expect(va(a, b).metros, lessThan(130));
        expect(va(b, a).metros, greaterThan(230));
      }
    });

    test('sin camino: la recta, y lo dice', () {
      // De la Isla de la Juventud no se sale por carretera.
      final r = va(_nuevaGerona, _capitolio);
      expect(r.hayCamino, isFalse);
      expect(r.largo, 2);
      expect(r.metros, closeTo(_metros(_nuevaGerona, _capitolio), 1));
      expect(r.minutos, greaterThan(60));
      // Pero dentro de ella sí hay calles.
      expect(va(_nuevaGerona, (21.88, -82.81)).hayCamino, isTrue);
    });

    test('lejos de toda calle, tampoco hay camino', () {
      expect(va((23.4, -82.36), _capitolio).hayCamino, isFalse);
      expect(va(_capitolio, (23.4, -82.36)).hayCamino, isFalse);
      expect(va(_capitolio, (0, 0)).hayCamino, isFalse);
      expect(motor.enganchar(23.4, -82.36), isEmpty);
    });

    test('origen y destino en el mismo sitio', () {
      final r = va(_parqueVidal, _parqueVidal);
      expect(r.hayCamino, isTrue);
      expect(r.metros, 0);
      expect(r.minutos, 1);
      expect(r.largo, 2);
    });

    test('engancha a mitad de la calle, y no a su cruce', () {
      // A mitad de cuadra, a 0–5 m de la calle.
      final e = motor.enganchar(20.01943, -75.83136).first;
      expect(e.distancia, lessThan(5));
      final c = motor.calles.celda(e.celda);
      expect(e.metros, inInclusiveRange(20, c.metros[e.tramo] - 20));
    });

    test('cada transporte, a su paso', () {
      final minutos = {
        for (final m in Marcha.values)
          m: va(_parqueVidal, _universidadCentral, m).minutos,
      };
      expect(minutos[Marcha.bicitaxi], greaterThan(2 * minutos[Marcha.moto]!));
      expect(minutos[Marcha.triciclo], greaterThan(minutos[Marcha.moto]!));
    });

    test('el bicitaxi no coge la autopista si hay otra', () {
      // La Habana – Santa Clara: el carro va por la autopista, y es más largo ir por la carretera.
      const salida = (23.05, -82.33);
      final carro = va(salida, _parqueVidal, Marcha.carro);
      final bici = va(salida, _parqueVidal, Marcha.bicitaxi);
      expect(bici.metros, greaterThan(carro.metros + 5000));
    });

    test('de punta a punta de la isla, y suelta la memoria', () {
      final r = va(_capitolio, _parqueCespedes);
      expect(r.hayCamino, isTrue);
      expect(r.metros, inInclusiveRange(820000, 920000));
      expect(motor.calles.crucesMontados, 0);
    });
  });

  test(
    'sin ruta, los minutos salen de la recta con lo que rodean las calles',
    () {
      // 1000 m en línea recta, a 21 km/h por 1300 m de calle: 3,7 minutos.
      expect(Ruta.aMinutos(segundosEnRecta(1000, Marcha.moto)), 4);
      expect(Ruta.aMinutos(0), 1);
    },
  );

  group('Avance', () {
    late final Ruta ruta;
    final inicio = DateTime(2026, 12, 22, 9);

    setUpAll(() => ruta = va(_parqueVidal, _universidadCentral));

    /// El sitio de la ruta a esos metros.
    _P en(double metros) {
      var i = 1;
      while (i < ruta.largo - 1 && ruta.metrosHasta[i] < metros) {
        i++;
      }
      final de = ruta.metrosHasta[i - 1];
      final k = ((metros - de) / (ruta.metrosHasta[i] - de)).clamp(0.0, 1.0);
      final p = ruta.puntos;
      return (
        p[2 * i - 2] + k * (p[2 * i] - p[2 * i - 2]),
        p[2 * i - 1] + k * (p[2 * i + 1] - p[2 * i - 1]),
      );
    }

    _P movido(_P p, double norte, double este) =>
        (p.$1 + norte / 111195, p.$2 + este / 111195 / 0.924);

    test('baja lo que falta hasta llegar', () {
      final s = Seguidor(ruta);
      var antes = double.infinity;
      for (var m = 0.0; m < ruta.metros; m += 50) {
        final (lat, lon) = en(m);
        final a = s.avance(
          lat,
          lon,
          ahora: inicio.add(Duration(seconds: m ~/ 8)),
        );
        expect(a.metros, closeTo(ruta.metros - m, 12), reason: 'a $m m');
        expect(a.metros, lessThan(antes));
        expect(a.fuera || a.recalcular, isFalse);
        antes = a.metros;
      }
      final (lat, lon) = en(ruta.metros);
      final a = s.avance(lat, lon, ahora: inicio.add(const Duration(hours: 1)));
      expect(a.llegado, isTrue);
      expect(a.minutos, 1);
      expect(a.metros, closeTo(0, 1));
    });

    test('el ruido del GPS no hace recalcular', () {
      for (var semilla = 0; semilla < 20; semilla++) {
        final azar = math.Random(semilla);
        final s = Seguidor(ruta);
        for (var i = 0; i * 25 < ruta.metros; i++) {
          // Hasta 50 m en cualquier dirección.
          final (radio, rumbo) = (
            azar.nextDouble() * 50,
            azar.nextDouble() * 2 * math.pi,
          );
          final (lat, lon) = movido(
            en(i * 25),
            radio * math.sin(rumbo),
            radio * math.cos(rumbo),
          );
          final a = s.avance(
            lat,
            lon,
            precision: 10 + radio * 0.6,
            ahora: inicio.add(Duration(seconds: 3 * i)),
          );
          expect(a.recalcular, isFalse, reason: 'semilla $semilla, paso $i');
        }
      }
    });

    test('un salto suelto se olvida; una posición mala no cuenta', () {
      final s = Seguidor(ruta);
      for (var i = 0; i < 40; i++) {
        final salto = i % 5 == 4 ? 300.0 : 0.0;
        final (lat, lon) = movido(en(500 + i * 25), salto, 0);
        final a = s.avance(
          lat,
          lon,
          ahora: inicio.add(Duration(seconds: 3 * i)),
        );
        expect(a.recalcular, isFalse);
      }
      final (lat, lon) = movido(en(1500), 3000, 0);
      for (var i = 0; i < 10; i++) {
        final a = s.avance(
          lat,
          lon,
          precision: 800,
          ahora: inicio.add(Duration(minutes: 5, seconds: 3 * i)),
        );
        expect(a.recalcular, isFalse);
      }
    });

    test('al desviarse, avisa pronto y no lo repite enseguida', () {
      final s = Seguidor(ruta);
      final avisos = <int>[];
      final (lat0, lon0) = en(1000);
      s.avance(lat0, lon0, ahora: inicio);
      for (var i = 1; i <= 10; i++) {
        // Se aleja 30 m cada 3 s.
        final (lat, lon) = movido(en(1000), i * 30, 0);
        final a = s.avance(
          lat,
          lon,
          ahora: inicio.add(Duration(seconds: 3 * i)),
        );
        if (a.recalcular) avisos.add(3 * i);
        // Mientras está fuera, lo que falta no salta.
        expect(a.metros, closeTo(ruta.metros - 1000, 80));
      }
      expect(avisos, isNotEmpty);
      expect(avisos.first, inInclusiveRange(6, 18));
      for (var i = 1; i < avisos.length; i++) {
        expect(avisos[i] - avisos[i - 1], greaterThanOrEqualTo(10));
      }
    });

    test('dar la vuelta también es salirse', () {
      final s = Seguidor(ruta);
      var aviso = false;
      for (var i = 0; i < 40; i++) {
        // Va hasta los 2000 m y vuelve por donde vino.
        final m = i < 20 ? 1500.0 + i * 25 : 2000.0 - (i - 20) * 25;
        final (lat, lon) = en(m);
        final a = s.avance(
          lat,
          lon,
          ahora: inicio.add(Duration(seconds: 3 * i)),
        );
        if (i < 22) expect(a.recalcular, isFalse);
        aviso |= a.recalcular;
      }
      expect(aviso, isTrue);
    });

    test(
      'sin camino: lo que falta en recta, y se prueba otra vez al moverse',
      () {
        final recta = va((23.4, -82.36), _capitolio);
        final s = Seguidor(recta);
        final a = s.avance(23.4, -82.36, ahora: inicio);
        expect(a.recalcular, isFalse);
        expect(a.metros, closeTo(recta.metros, 5));
        final b = s.avance(
          23.39,
          -82.36,
          ahora: inicio.add(const Duration(minutes: 5)),
        );
        expect(b.recalcular, isTrue);
        expect(b.metros, lessThan(a.metros));
        expect(b.segundos, lessThan(a.segundos));
      },
    );
  });
}
