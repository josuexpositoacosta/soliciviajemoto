// Prueba y mide el cálculo de rutas sin Flutter ni teléfono:
//   fvm dart compile exe tool/rutas/medir.dart -o /tmp/medir && /tmp/medir
//   /tmp/medir LAT LON LAT LON [moto|triciclo|carro|bicitaxi]     una ruta suelta, con sus puntos
// Compilado se parece más a la app publicada.
// ignore_for_file: avoid_print
import 'dart:io';
import 'dart:math' as math;

import 'package:soliciviajemoto/features/rutas/calles.dart';
import 'package:soliciviajemoto/features/rutas/motor_rutas.dart';
import 'package:soliciviajemoto/features/rutas/ruta.dart';
import 'package:soliciviajemoto/features/rutas/velocidades.dart';

const ciudades = {
  'La Habana': (23.12, -82.38),
  'Santa Clara': (22.406, -79.965),
  'Santiago': (20.02, -75.82),
  'Camagüey': (21.38, -77.917),
};

int get memoria => ProcessInfo.currentRss >> 20;

double recta(double a, double b, double c, double d) => Calles.metros(
  (a / Calles.unidad).round(),
  (b / Calles.unidad).round(),
  (c / Calles.unidad).round(),
  (d / Calles.unidad).round(),
);

void cuenta(String que, Ruta r, double linea, int mirados, double ms) => print(
  '$que: ${r.hayCamino ? '' : 'SIN CAMINO, '}${(r.metros / 1000).toStringAsFixed(1)} km '
  '(recta ${(linea / 1000).toStringAsFixed(1)}), ${r.minutos} min, ${r.largo} puntos, $mirados cruces, ${ms.toStringAsFixed(1)} ms',
);

void main(List<String> args) {
  final antes = memoria;
  final reloj = Stopwatch()..start();
  final calles = Calles(File('assets/mapa/calles.bin').readAsBytesSync());
  print(
    '${calles.totalCruces} cruces y ${calles.totalTramos} tramos del ${calles.fecha}: abrir ${reloj.elapsedMilliseconds} ms, '
    'memoria del proceso de $antes a $memoria MB',
  );
  final motor = MotorRutas(calles);

  (Ruta, double) mide(double a, double b, double c, double d, Marcha m) {
    reloj.reset();
    final r = motor.calcular(a, b, c, d, m);
    return (r, reloj.elapsedMicroseconds / 1000);
  }

  if (args.length >= 4) {
    final [a, b, c, d] = [for (final v in args.take(4)) double.parse(v)];
    final marcha = args.length > 4
        ? Marcha.values.byName(args[4])
        : Marcha.moto;
    final (r, ms) = mide(a, b, c, d, marcha);
    cuenta(marcha.name, r, recta(a, b, c, d), motor.mirados, ms);
    print('Memoria del proceso: $memoria MB');
    print([for (final p in r.linea) '${p.latitude},${p.longitude}'].join(' '));
    return;
  }

  for (final MapEntry(key: ciudad, value: (lat, lon)) in ciudades.entries) {
    final azar = math.Random(1);
    double cerca() => (azar.nextDouble() * 2 - 1) * 0.05;
    final (tiempos, veces, kmh, mirados) = (
      <double>[],
      <double>[],
      <double>[],
      <int>[],
    );
    var (sin, primera) = (0, 0.0);
    while (tiempos.length < 300) {
      final (a, b) = (lat + cerca(), lon + cerca());
      final (c, d) = (lat + cerca(), lon + cerca());
      final linea = recta(a, b, c, d);
      if (linea < 700) continue;
      // En el mar o en el monte no se pide un viaje.
      if ([
        motor.enganchar(a, b),
        motor.enganchar(c, d),
      ].any((e) => e.isEmpty || e.first.distancia > 100)) {
        continue;
      }
      if (tiempos.isEmpty) calles.soltar();
      final (r, ms) = mide(a, b, c, d, Marcha.moto);
      if (tiempos.isEmpty) primera = ms;
      tiempos.add(ms);
      if (!r.hayCamino) {
        sin++;
        print('  sin camino: $a $b $c $d');
        continue;
      }
      veces.add(r.metros / linea);
      kmh.add(r.metros / r.segundos * 3.6);
      mirados.add(motor.mirados);
    }
    for (final l in [tiempos, veces, kmh]) {
      l.sort();
    }
    mirados.sort();
    String p(List<num> l, double k, [int cifras = 1]) =>
        l[((l.length - 1) * k).round()].toStringAsFixed(cifras);
    print(
      '$ciudad (300 rutas): ${p(tiempos, 0.5)} ms la mitad, ${p(tiempos, 0.95)} el 95 %, ${p(tiempos, 1)} la peor, '
      '${primera.toStringAsFixed(1)} la primera; '
      'cruces ${p(mirados, 0.5, 0)} y ${p(mirados, 1, 0)}; calles/recta ${p(veces, 0.5, 2)}, ${p(veces, 0.9, 2)}, ${p(veces, 1, 2)}; '
      '${p(kmh, 0.5)} km/h; sin camino $sin; montados ${calles.crucesMontados}; $memoria MB',
    );
  }
  // Con esto se eligen las velocidades «en ciudad» de velocidades.dart, para cuando solo se sabe la línea recta.
  for (final m in Marcha.values) {
    final azar = math.Random(2);
    final enCiudad = <double>[];
    while (enCiudad.length < 400) {
      final (lat, lon) = ciudades.values.elementAt(enCiudad.length % 4);
      double cerca() => (azar.nextDouble() * 2 - 1) * 0.03;
      final (a, b, c, d) = (
        lat + cerca(),
        lon + cerca(),
        lat + cerca(),
        lon + cerca(),
      );
      final linea = recta(a, b, c, d);
      if (linea < 700) continue;
      final r = motor.calcular(a, b, c, d, m);
      if (!r.hayCamino || r.metrosAlEmpezar + r.metrosAlAcabar > 100) continue;
      enCiudad.add(linea * callesPorRecta / r.segundos * 3.6);
    }
    enCiudad.sort();
    print('${m.name}: ${enCiudad[200].toStringAsFixed(1)} km/h en ciudad');
  }
  for (final (que, a, b, c, d) in [
    ('Santa Clara – Cienfuegos', 22.406, -79.965, 22.146, -80.436),
    ('La Habana – Santa Clara', 23.13, -82.36, 22.406, -79.965),
    ('La Habana – Santiago', 23.13, -82.36, 20.02, -75.83),
    ('Santiago – La Habana', 20.02, -75.83, 23.13, -82.36),
  ]) {
    for (final m in [Marcha.moto, Marcha.bicitaxi]) {
      final (r, ms) = mide(a, b, c, d, m);
      cuenta('$que (${m.name})', r, recta(a, b, c, d), motor.mirados, ms);
    }
  }
  print(
    'Memoria al acabar: $memoria MB; la mayor, ${ProcessInfo.maxRss >> 20} MB',
  );
}
