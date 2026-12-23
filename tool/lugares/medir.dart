// Prueba y mide el buscador de lugares sin Flutter ni teléfono:
//   fvm dart tool/lugares/medir.dart                      las búsquedas de test/referencia_lugares.dart
//   fvm dart tool/lugares/medir.dart LAT LON TEXTO…       otras
// Compilado (`fvm dart compile exe`) se parece más a la app publicada.
// ignore_for_file: avoid_print
import 'dart:io';
import 'dart:typed_data';

import 'package:soliciviajemoto/features/lugares/indice_lugares.dart';
import 'package:soliciviajemoto/features/lugares/municipios.dart';

import '../../test/referencia_lugares.dart';

void main(List<String> args) {
  final antes = ProcessInfo.currentRss;
  final reloj = Stopwatch()..start();
  Uint8List abre(String archivo) {
    final entero = gzip.decode(File(archivo).readAsBytesSync());
    return entero is Uint8List ? entero : Uint8List.fromList(entero);
  }

  final datos = abre('assets/mapa/lugares.bin');
  final limites = abre('assets/mapa/municipios.bin');
  final leer = reloj.elapsedMilliseconds;
  final indice = IndiceLugares(datos, municipios: Municipios(limites));
  print(
    '${indice.total} lugares del ${indice.fecha}: descomprimir $leer ms, montar ${reloj.elapsedMilliseconds - leer} ms, '
    'memoria del proceso de ${antes >> 20} a ${ProcessInfo.currentRss >> 20} MB',
  );

  final tiempos = <double>[];
  List<Hallazgo> busca(String texto, double lat, double lon) {
    reloj.reset();
    final r = indice.buscar(texto, lat: lat, lon: lon);
    tiempos.add(reloj.elapsedMicroseconds / 1000);
    return r;
  }

  if (args.length > 2) {
    for (final q in args.sublist(2)) {
      print('\n«$q»');
      for (final l in busca(q, double.parse(args[0]), double.parse(args[1]))) {
        print(
          '   ${l.grupo?.name ?? l.ambito?.name ?? '—'} | ${l.nombre} [${l.tipo.name}] ${l.zona ?? '—'}, ${l.ciudad}, '
          '${l.municipio ?? '—'}, ${l.provincia ?? '—'} · ${l.calle ?? '—'} · ${((l.metros ?? 0) / 1000).toStringAsFixed(1)} km',
        );
      }
    }
  } else {
    var fallos = 0;
    for (final (desde, lista) in [
      (santiago, desdeSantiago),
      (laHabana, desdeLaHabana),
    ]) {
      for (final q in lista) {
        final r = busca(q.busca, desde.lat, desde.lon);
        final puesto = r.indexWhere((l) => l.nombre == q.da) + 1;
        final bien = puesto > 0 && puesto <= q.puesto;
        if (!bien) fallos++;
        print(
          '${bien ? 'bien ' : 'FALLA'} «${q.busca}» → ${bien ? '$puesto.º ${q.da}' : '${q.da} ($puesto) en ${r.map((l) => '${l.nombre} [${l.tipo.name}]').join(' | ')}'}',
        );
      }
    }
    print('$fallos fallos');
  }
  tiempos.sort();
  print(
    'Por búsqueda: ${tiempos[tiempos.length ~/ 2].toStringAsFixed(1)} ms la mitad, ${tiempos.last.toStringAsFixed(1)} ms la peor',
  );
  reloj.reset();
  for (var i = 0; i < 50; i++) {
    indice.masCercano(santiago.lat, santiago.lon);
  }
  print(
    'Calle más próxima: ${(reloj.elapsedMicroseconds / 50000).toStringAsFixed(1)} ms',
  );
}
