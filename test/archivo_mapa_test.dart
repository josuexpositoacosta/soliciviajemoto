import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soliciviajemoto/core/mapa/archivo_mapa.dart';

void main() {
  late Directory carpeta;
  final mapa = Uint8List.fromList([
    for (var i = 0; i < 3 * 1024 * 1024 + 7; i++) (i * 31) & 255,
  ]);
  const antes = 1000;

  setUp(() => carpeta = Directory.systemTemp.createTempSync('mapa'));
  tearDown(() => carpeta.deleteSync(recursive: true));

  /// Un «APK» con el mapa en medio.
  SitioMapa conMapa({int libre = 1 << 40, String? suma, int? largo}) {
    final apk = File('${carpeta.path}/base.apk')
      ..writeAsBytesSync([...Uint8List(antes), ...mapa, 1, 2, 3]);
    return SitioMapa(
      carpeta: carpeta.path,
      libre: libre,
      enApk: MapaEnApk(
        apk: apk.path,
        inicio: antes,
        largo: largo ?? mapa.length,
        suma: suma ?? '${sha256.convert(mapa)}',
      ),
    );
  }

  SitioMapa sinMapa() => SitioMapa(carpeta: carpeta.path, libre: 1 << 40);
  ArchivoMapa archivo(SitioMapa? s) => ArchivoMapa(sitio: () async => s);
  List<String> guardados() => [
    for (final f in carpeta.listSync())
      if (f.path.contains('cuba-')) f.uri.pathSegments.last,
  ];

  test('con mapa en el APK se lee de ahí, sin esperar a la copia', () async {
    expect(await archivo(conMapa()).buscar(), 'asset://mapa/cuba.pmtiles');
    expect(guardados(), isEmpty);
  });

  test('la copia es igual y sirve al actualizar a un APK sin mapa', () async {
    expect(await archivo(conMapa()).guardar(), ResultadoCopia.copiado);
    expect(await archivo(conMapa()).guardar(), ResultadoCopia.yaEstaba);
    final url = await archivo(sinMapa()).buscar();
    expect(url, startsWith('file://'));
    expect(File.fromUri(Uri.parse(url!)).readAsBytesSync(), mapa);
    expect(await archivo(sinMapa()).guardar(), ResultadoCopia.sinMapa);
    expect(await archivo(sinMapa()).buscar(), url);
  });

  test('sin mapa ni copia, o fuera de Android, no hay dirección', () async {
    expect(await archivo(sinMapa()).buscar(), isNull);
    expect(await archivo(null).buscar(), isNull);
    expect(await archivo(null).guardar(), ResultadoCopia.sinMapa);
  });

  test(
    'sin espacio no copia ni deja restos, y el mapa se sigue viendo',
    () async {
      final a = archivo(conMapa(libre: ArchivoMapa.margen));
      expect(await a.guardar(), ResultadoCopia.sinEspacio);
      expect(guardados(), isEmpty);
      expect(await a.buscar(), 'asset://mapa/cuba.pmtiles');
    },
  );

  test(
    'una copia cortada a medias no se usa y la siguiente la rehace',
    () async {
      final s = conMapa();
      final nombre = 'cuba-${s.enApk!.suma}.pmtiles';
      File('${carpeta.path}/$nombre.parcial').writeAsBytesSync([1, 2, 3]);
      expect(await archivo(sinMapa()).buscar(), isNull);
      expect(await archivo(s).guardar(), ResultadoCopia.copiado);
      expect(guardados(), [nombre]);
    },
  );

  test(
    'si la suma no coincide o el APK se acaba antes, no queda copia',
    () async {
      for (final s in [
        conMapa(suma: 'ab' * 32),
        conMapa(largo: mapa.length + 100),
      ]) {
        expect(await archivo(s).guardar(), ResultadoCopia.fallida);
        expect(guardados(), isEmpty);
      }
    },
  );

  test('un mapa nuevo quita el anterior solo cuando está entero', () async {
    final vieja = File('${carpeta.path}/cuba-00ff.pmtiles')
      ..writeAsBytesSync([9]);
    await archivo(conMapa(suma: 'ab' * 32)).guardar();
    expect(vieja.existsSync(), isTrue);
    await archivo(conMapa()).guardar();
    expect(vieja.existsSync(), isFalse);
    expect(guardados(), hasLength(1));
  });

  test('dos avisos a la vez hacen una sola copia', () async {
    final a = archivo(conMapa());
    final r = await Future.wait([a.guardar(), a.guardar()]);
    expect(r, everyElement(ResultadoCopia.copiado));
  });
}
