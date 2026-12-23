import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/features/actualizar/parche.dart';

typedef Armar = Future<void> Function({
  required String parche,
  required List<String> bases,
  required String destino,
  Huella? esperado,
  void Function(int hecho)? avance,
});

/// [aplicarParche] en otro hilo, que tarda unos segundos.
Future<void> armarAparte({
  required String parche,
  required List<String> bases,
  required String destino,
  Huella? esperado,
  void Function(int hecho)? avance,
}) async {
  final puerto = ReceivePort();
  final oye = puerto.listen((hecho) => avance?.call(hecho as int));
  try {
    await _lanzar(parche, bases, destino, esperado, puerto.sendPort);
  } finally {
    await oye.cancel();
    puerto.close();
  }
}

/// Suelta, para que no se lleve nada más al otro hilo.
Future<void> _lanzar(
  String parche,
  List<String> bases,
  String destino,
  Huella? esperado,
  SendPort salida,
) => Isolate.run(() {
  var dicho = 0;
  aplicarParche(
    parche: parche,
    bases: bases,
    destino: destino,
    esperado: esperado,
    avance: (hecho) {
      // De mega en mega basta para la barra.
      if (hecho - dicho < 1 << 20) return;
      dicho = hecho;
      salida.send(hecho);
    },
  );
}, debugName: 'armar la APK');

final armarProvider = Provider<Armar>((ref) => armarAparte);

/// Los archivos de la actualización. Todos con nombre fijo o comprobado, dentro de su carpeta.
class CarpetaActualizar {
  const new(this.ruta);

  final String ruta;

  File archivo(String nombre) => File('$ruta/$nombre');

  /// Lo que falta para armar la APK con mapa de esta versión; se guarda para pasarla después, ya sin internet.
  File conMapa(String version) => archivo('con-mapa-$version.svmp');

  File get _plan => archivo('plan');

  /// La versión que se empezó a bajar, para saber al limpiar qué archivos hacen falta; null si ninguna. Llevan la del
  /// índice, que puede ser más nueva que la del aviso.
  String? get plan {
    try {
      return _plan.existsSync() ? _plan.readAsStringSync() : null;
    } on FileSystemException {
      return null;
    }
  }

  void apuntarPlan(String version) {
    Directory(ruta).createSync(recursive: true);
    _plan.writeAsStringSync(version);
  }

  int get ocupa => _archivos.fold(0, (n, f) => n + f.lengthSync());

  /// Borra todo menos lo que se llame como en [salvo] (o eso mismo a medio bajar).
  void limpiar({Set<String> salvo = const {}}) {
    for (final f in _archivos) {
      final nombre = f.uri.pathSegments.last;
      if (salvo.contains(nombre) || salvo.any((s) => nombre == '$s.bajando')) {
        continue;
      }
      try {
        f.deleteSync();
      } on FileSystemException {
        // Se intenta la próxima vez.
      }
    }
  }

  Iterable<File> get _archivos {
    final d = Directory(ruta);
    return d.existsSync() ? d.listSync().whereType<File>() : const [];
  }
}
