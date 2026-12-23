import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:soliciviajemoto/features/actualizar/descarga.dart';
import 'package:soliciviajemoto/features/actualizar/indice.dart';
import 'package:soliciviajemoto/features/actualizar/parche.dart';

/// Manda las peticiones https a un servidor de prueba de este ordenador. El nombre de la máquina va en la ruta.
class _AlDeCasa extends http.BaseClient {
  new(this.puerto);

  final int puerto;
  final _red = IOClient(HttpClient());

  @override
  Future<http.StreamedResponse> send(http.BaseRequest p) {
    expect(p.url.scheme, 'https');
    final q = http.AbortableRequest(
      p.method,
      Uri.parse('http://127.0.0.1:$puerto/${p.url.host}${p.url.path}'),
      abortTrigger: (p as http.AbortableRequest).abortTrigger,
    );
    q
      ..followRedirects = p.followRedirects
      ..headers.addAll(p.headers);
    return _red.send(q);
  }
}

void main() {
  late Directory carpeta;
  late HttpServer servidor;
  late Descargador descargador;
  late File destino;

  /// Qué contesta cada ruta («casa/archivo»).
  final rutas = <String, Future<void> Function(HttpRequest)>{};
  final pedidas = <(String, String?)>[];

  final datos = [for (var i = 0; i < 300000; i++) (i * 7 + i ~/ 251) & 255];
  final que = Bajable(
    'svm.svmp',
    Huella(datos.length, '${sha256.convert(datos)}'),
  );
  final uno = Uri.parse('https://uno.test/v/indice.json');
  final dos = Uri.parse('https://dos.test/w/indice.json');

  setUp(() async {
    rutas.clear();
    pedidas.clear();
    carpeta = Directory.systemTemp.createTempSync('descarga');
    destino = File('${carpeta.path}/p.svmp');
    servidor = await HttpServer.bind('127.0.0.1', 0);
    servidor.listen((p) async {
      final ruta = p.uri.path.substring(1);
      pedidas.add((ruta, p.headers.value('range')));
      final hacer = rutas[ruta];
      if (hacer == null) {
        p.response.statusCode = 404;
        await p.response.close();
      } else {
        await hacer(p);
      }
    });
    descargador = Descargador(
      _AlDeCasa(servidor.port),
      quieta: const Duration(seconds: 2),
    );
  });
  tearDown(() async {
    await servidor.close(force: true);
    carpeta.deleteSync(recursive: true);
  });

  File parcial() => File('${destino.path}.bajando');

  /// Sirve [que] entendiendo «seguir desde», como GitHub.
  Future<void> Function(HttpRequest) sirve(List<int> que) => (p) async {
    final desde = int.parse(
      RegExp('[0-9]+').firstMatch(p.headers.value('range') ?? '0')![0]!,
    );
    if (desde > 0) {
      p.response
        ..statusCode = 206
        ..headers.set(
          'content-range',
          'bytes $desde-${que.length - 1}/${que.length}',
        );
    }
    p.response
      ..contentLength = que.length - desde
      ..add(que.sublist(desde));
    await p.response.close();
  };

  /// Anuncia todo, manda [cuantos] y cuelga.
  Future<void> Function(HttpRequest) corta(int cuantos) => (p) async {
    final s = await p.response.detachSocket(writeHeaders: false);
    s
      ..write('HTTP/1.1 200 OK\r\ncontent-length: ${datos.length}\r\n\r\n')
      ..add(datos.sublist(0, cuantos));
    await s.flush();
    s.destroy();
  };

  Future<void> bajar({
    Iterable<Uri>? de,
    void Function(int)? avance,
    Future<void>? parar,
    bool deCero = false,
  }) => descargador.archivo(
    indices: de ?? [uno, dos],
    que: que,
    destino: destino,
    avance: avance,
    parar: parar,
    deCero: deCero,
  );
  Matcher falla(FalloDescarga f) =>
      throwsA(isA<DescargaFallida>().having((e) => e.fallo, 'fallo', f));

  test('se corta y sigue donde iba, sin repetir lo bajado', () async {
    rutas['uno.test/v/svm.svmp'] = corta(100000);
    await expectLater(bajar(de: [uno]), falla(FalloDescarga.red));
    final hay = parcial().lengthSync();
    expect(hay, inInclusiveRange(1, 100000));
    expect(destino.existsSync(), isFalse);

    rutas['uno.test/v/svm.svmp'] = sirve(datos);
    final avances = <int>[];
    await bajar(de: [uno], avance: avances.add);
    expect(pedidas.last.$2, 'bytes=$hay-');
    expect(avances.first, hay);
    expect(avances.last, datos.length);
    expect(destino.readAsBytesSync(), datos);
    expect(parcial().existsSync(), isFalse);

    // Ya está y es buena: no se pide otra vez.
    final antes = pedidas.length;
    await bajar();
    expect(pedidas.length, antes);
  });

  test('lo que empezó un enlace lo termina el siguiente', () async {
    rutas['uno.test/v/svm.svmp'] = corta(100000);
    rutas['dos.test/w/svm.svmp'] = sirve(datos);
    await bajar();
    expect(pedidas.last.$1, 'dos.test/w/svm.svmp');
    expect(pedidas.last.$2, isNotNull);
    expect(destino.readAsBytesSync(), datos);
  });

  /// No entiende «seguir desde»: manda siempre todo.
  Future<void> todo(HttpRequest p) async {
    p.response
      ..contentLength = datos.length
      ..add(datos);
    try {
      await p.response.close();
    } on Exception {
      // Se le cortó, que es lo que tiene que pasar.
    }
  }

  test('con algo a medias, el que manda todo no vale: sigue otro', () async {
    parcial().writeAsBytesSync(datos.sublist(0, 5000));
    rutas['uno.test/v/svm.svmp'] = todo;
    rutas['dos.test/w/svm.svmp'] = sirve(datos);
    final avances = <int>[];
    await bajar(avance: avances.add);
    expect(avances.first, 5000);
    expect(pedidas.last, ('dos.test/w/svm.svmp', 'bytes=5000-'));
    expect(destino.readAsBytesSync(), datos);
  });

  test('si ninguno sabe seguir, para y lo guarda; de cero, solo si se le '
      'pide', () async {
    Future<void> sinRango(HttpRequest p) async {
      p.response.statusCode = 416;
      await p.response.close();
    }

    parcial().writeAsBytesSync(datos.sublist(0, 5000));
    rutas['uno.test/v/svm.svmp'] = todo;
    rutas['dos.test/w/svm.svmp'] = sinRango;
    final avances = <int>[];
    await expectLater(bajar(avance: avances.add), falla(FalloDescarga.noSigue));
    expect(avances, isEmpty);
    expect(parcial().readAsBytesSync(), datos.sublist(0, 5000));

    await bajar(deCero: true);
    expect(pedidas.last, ('uno.test/v/svm.svmp', null));
    expect(destino.readAsBytesSync(), datos);
  });

  test('lo bajado estaba mal: se tira y no se baja otra vez solo', () async {
    parcial().writeAsBytesSync(List.filled(5000, 9));
    rutas['uno.test/v/svm.svmp'] = sirve(datos);
    rutas['dos.test/w/svm.svmp'] = sirve(datos);
    await expectLater(bajar(), falla(FalloDescarga.danada));
    expect(pedidas, [('uno.test/v/svm.svmp', 'bytes=5000-')]);
    expect(parcial().existsSync(), isFalse);

    // Al volver a tocarlo empieza por el otro enlace.
    await bajar();
    expect(pedidas.last, ('dos.test/w/svm.svmp', null));
    expect(destino.readAsBytesSync(), datos);
  });

  test('uno completo pero dañado tampoco se repite solo', () async {
    destino.writeAsBytesSync([...datos]..[7] ^= 1);
    rutas['uno.test/v/svm.svmp'] = sirve(datos);
    await expectLater(bajar(), falla(FalloDescarga.danada));
    expect(pedidas, isEmpty);
    expect(destino.existsSync(), isFalse);
  });

  test('ni más bytes, ni otros, ni un rango que no es', () async {
    rutas['uno.test/v/svm.svmp'] = sirve([...datos, 1]);
    rutas['dos.test/w/svm.svmp'] = sirve([...datos]..[7] ^= 1);
    await expectLater(bajar(), falla(FalloDescarga.danada));
    expect(destino.existsSync(), isFalse);
    expect(parcial().existsSync(), isFalse);

    parcial().writeAsBytesSync(datos.sublist(0, 5000));
    rutas['uno.test/v/svm.svmp'] = (p) async {
      p.response
        ..statusCode = 206
        ..headers.set('content-range', 'bytes 0-${datos.length - 1}/*')
        ..add(datos);
      await p.response.close();
    };
    await expectLater(bajar(de: [uno]), falla(FalloDescarga.noSigue));
    expect(destino.existsSync(), isFalse);
  });

  test('sigue las redirecciones, pero nunca a http', () async {
    Future<void> Function(HttpRequest) manda(String a) => (p) async {
      p.response
        ..statusCode = 302
        ..headers.set('location', a);
      await p.response.close();
    };
    rutas['uno.test/v/svm.svmp'] = manda('http://dos.test/w/svm.svmp');
    rutas['dos.test/w/svm.svmp'] = sirve(datos);
    await expectLater(bajar(de: [uno]), falla(FalloDescarga.enlaces));
    expect(pedidas, hasLength(1));

    rutas['uno.test/v/svm.svmp'] = manda('https://dos.test/w/svm.svmp');
    await bajar(de: [uno]);
    expect(destino.readAsBytesSync(), datos);

    destino.deleteSync();
    rutas['uno.test/v/svm.svmp'] = manda('/v/svm.svmp');
    await expectLater(bajar(de: [uno]), falla(FalloDescarga.enlaces));
  });

  test('parar corta al momento y guarda lo bajado', () async {
    rutas['uno.test/v/svm.svmp'] = (p) async {
      p.response
        ..contentLength = datos.length
        ..add(datos.sublist(0, 50000));
      await p.response.flush();
      // Y se queda callado.
    };
    final parar = Completer<void>();
    final reloj = Stopwatch()..start();
    await expectLater(
      bajar(
        avance: (n) {
          if (n >= 50000 && !parar.isCompleted) parar.complete();
        },
        parar: parar.future,
      ),
      falla(FalloDescarga.parada),
    );
    expect(reloj.elapsed, lessThan(const Duration(seconds: 2)));
    expect(parcial().lengthSync(), 50000);
  });

  test('sin espacio', () async {
    Link(parcial().path).createSync('/dev/full');
    rutas['uno.test/v/svm.svmp'] = sirve(datos);
    await expectLater(bajar(de: [uno]), falla(FalloDescarga.sinEspacio));
  }, skip: !File('/dev/full').existsSync());

  group('el índice', () {
    Map<String, Object?> ficha([String? archivo]) => {
      'archivo': ?archivo,
      'tamano': 10,
      'sha256': 'a' * 64,
    };
    Map<String, Object?> bueno({String version = '0.4.0'}) => {
      'formato': 1,
      'version': version,
      'min_sdk': 24,
      'apk': ficha(),
      'completa': ficha('e.svmp'),
      'parches': [
        {'desde': '0.3.0', 'base': ficha(), ...ficha('p.svmp')},
      ],
      'con_mapa': ficha('m.svmp'),
    };
    Future<Indice> leer({bool Function(Indice)? vale}) =>
        descargador.indice([uno, dos], vale ?? (_) => true);
    void da(String ruta, Object? json) =>
        rutas[ruta] = sirve(utf8.encode(jsonEncode(json)));

    test('del primer enlace que lo tenga bien', () async {
      da('uno.test/v/indice.json', bueno(version: '0.3.0'));
      da('dos.test/w/indice.json', bueno());
      final i = await leer(vale: (i) => i.version == '0.4.0');
      expect(i.parches.single.archivo.nombre, 'p.svmp');
      expect(i.conMapa!.nombre, 'm.svmp');
      expect(i.minSdk, 24);
    });

    test('nada que se salga de lo previsto', () async {
      for (final malo in <Object?>[
        null,
        [1],
        {...bueno(), 'formato': 2},
        {...bueno(), 'version': '../../x'},
        {...bueno()}..remove('min_sdk'),
        {...bueno(), 'min_sdk': '24'},
        {...bueno(), 'completa': ficha('../../shared_prefs/x')},
        {...bueno(), 'completa': ficha('https://otro.test/x')},
        {...bueno(), 'completa': ficha('.oculto')},
        {
          ...bueno(),
          'apk': {'tamano': Indice.maximoApk + 1, 'sha256': 'a' * 64},
        },
        {
          ...bueno(),
          'apk': {'tamano': -1, 'sha256': 'a' * 64},
        },
        {
          ...bueno(),
          'apk': {'tamano': 5, 'sha256': 'corto'},
        },
        {...bueno(), 'relleno': 'x' * Indice.maximoBytes},
      ]) {
        da('uno.test/v/indice.json', malo);
        await expectLater(
          leer(),
          falla(FalloDescarga.enlaces),
          reason: '$malo'.length > 200 ? 'enorme' : '$malo',
        );
      }
    });

    test('sin servidor es la conexión, no el enlace', () async {
      await servidor.close(force: true);
      await expectLater(leer(), falla(FalloDescarga.red));
    });
  });
}
