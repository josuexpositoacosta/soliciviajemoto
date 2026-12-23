import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:soliciviajemoto/core/mapa/archivo_mapa.dart';
import 'package:soliciviajemoto/features/actualizar/actualizar_control.dart';
import 'package:soliciviajemoto/features/actualizar/armar.dart';
import 'package:soliciviajemoto/features/actualizar/descarga.dart';
import 'package:soliciviajemoto/features/actualizar/indice.dart';
import 'package:soliciviajemoto/features/actualizar/parche.dart';
import 'package:soliciviajemoto/features/actualizar/telefono_actualizar.dart';
import 'package:soliciviajemoto/features/actualizar/version_app.dart';

import '../tool/publicar/crear_parche.dart';
import 'parche_test.dart' show alAzar, apk;

class _Telefono implements TelefonoActualizar {
  new(this.carpeta, this.apk);

  final String carpeta;
  final File apk;
  int libre = 1 << 40;
  bool propia = true;
  bool permiso = true;

  /// Lo que dice Android de la APK armada; null = no es la nuestra.
  String? version = '0.4.0';
  int resumenes = 0;
  int instaladas = 0;

  File get nueva => File('$carpeta/${TelefonoActualizar.apkNueva}');

  @override
  Future<DatosInstalada?> datos() async => DatosInstalada(
    apk: apk.path,
    tamano: apk.lengthSync(),
    carpeta: carpeta,
    libre: libre,
    propia: propia,
    entera: true,
  );

  @override
  Future<String> resumen() async {
    resumenes++;
    return resumirArchivo(apk.path);
  }

  @override
  Future<String?> comprobar() async => nueva.existsSync() ? version : null;

  @override
  Future<Instalacion> instalar() async {
    if (!permiso) return Instalacion.permiso;
    if (version == null) return Instalacion.rechazada;
    instaladas++;
    return Instalacion.abierto;
  }

  @override
  Future<bool> tienePermiso() async => permiso;

  @override
  Future<bool> abrirPermiso() async => true;

  @override
  Future<bool> pasar(ApkParaPasar cual) async => true;
}

/// «Baja» de una carpeta, sin red.
class _Descargas extends Descargador {
  new(this.publicado) : super(http.Client());

  final Map<String, List<int>> publicado;
  late Indice elIndice;
  final bajados = <String>[];
  FalloDescarga? fallo;

  /// Si no es null, la descarga se queda a medias hasta que la paren.
  bool colgada = false;

  @override
  Future<Indice> indice(
    Iterable<Uri> enlaces,
    bool Function(Indice) vale,
  ) async {
    if (fallo case final f?) throw DescargaFallida(f);
    if (!vale(elIndice)) throw const DescargaFallida(FalloDescarga.enlaces);
    return elIndice;
  }

  @override
  Future<void> archivo({
    required Iterable<Uri> indices,
    required Bajable que,
    required File destino,
    void Function(int bajado)? avance,
    Future<void>? parar,
  }) async {
    final datos = publicado[que.nombre]!;
    destino.parent.createSync(recursive: true);
    if (colgada) {
      File('${destino.path}.bajando').writeAsBytesSync(datos.sublist(0, 100));
      avance?.call(100);
      await parar;
      throw const DescargaFallida(FalloDescarga.parada);
    }
    bajados.add(que.nombre);
    destino.writeAsBytesSync(datos);
    avance?.call(datos.length);
  }
}

class _Mapa extends ArchivoMapa {
  ResultadoCopia resultado = ResultadoCopia.yaEstaba;
  int guardados = 0;

  @override
  Future<String?> buscar() async => 'asset://mapa/cuba.pmtiles';

  @override
  Future<ResultadoCopia> guardar() async {
    guardados++;
    return resultado;
  }
}

class _Aviso extends AvisoVersionControl {
  @override
  Future<AvisoVersion?> build() async => AvisoVersion(
    ultima: '0.4.0',
    enlaces: [Uri.parse('https://uno.test/indice.json')],
  );
}

class _Viaje extends Notifier<bool> {
  @override
  bool build() => false;
  void poner({required bool hay}) => state = hay;
}

final _viaje = NotifierProvider<_Viaje, bool>(_Viaje.new);

void main() {
  late Directory raiz;
  late _Telefono telefono;
  late _Descargas descargas;
  late _Mapa mapa;
  late ProviderContainer caja;

  final codigo = alAzar(1, 80000);
  final vieja = apk({'lib/a.so': codigo});
  final nueva = apk({
    'lib/a.so': [...codigo]..[9000] ^= 1,
    'classes.dex': alAzar(2, 500),
  });

  setUp(() async {
    raiz = Directory.systemTemp.createTempSync('actualizar');
    File poner(String n, List<int> d) =>
        File('${raiz.path}/$n')..writeAsBytesSync(d);
    final base = poner('base.apk', vieja);
    final n = poner('n.apk', nueva).path;
    telefono = _Telefono('${raiz.path}/actualizar', base);
    mapa = _Mapa();
    final parche = crearParche(
      nuevo: n,
      salida: '${raiz.path}/p',
      bases: [base.path],
    );
    final entera = crearParche(nuevo: n, salida: '${raiz.path}/e');
    final extra = [1, 2, 3];
    descargas =
        _Descargas({
            'p.svmp': File('${raiz.path}/p').readAsBytesSync(),
            'e.svmp': File('${raiz.path}/e').readAsBytesSync(),
            'm.svmp': extra,
          })
          ..elIndice = Indice(
            version: '0.4.0',
            apk: Huella(nueva.length, '${sha256.convert(nueva)}'),
            completa: Bajable('e.svmp', entera),
            parches: [
              // Mide igual que la instalada, pero no es ella.
              ParcheDesde(
                Huella(vieja.length, 'f' * 64),
                Bajable('otro.svmp', parche),
              ),
              ParcheDesde(
                Huella(vieja.length, '${sha256.convert(vieja)}'),
                Bajable('p.svmp', parche),
              ),
            ],
            conMapa: Bajable('m.svmp', Huella(3, '${sha256.convert(extra)}')),
          );
    caja = ProviderContainer(
      overrides: [
        telefonoActualizarProvider.overrideWithValue(telefono),
        descargadorProvider.overrideWithValue(descargas),
        archivoMapaProvider.overrideWithValue(mapa),
        avisoVersionProvider.overrideWith(_Aviso.new),
        versionInstaladaProvider.overrideWith((ref) => '0.3.0'),
        enViajeProvider.overrideWith((ref) => ref.watch(_viaje)),
      ],
    );
    await caja.read(avisoVersionProvider.future);
  });
  tearDown(() {
    caja.dispose();
    raiz.deleteSync(recursive: true);
  });

  ActualizarControl control() => caja.read(actualizarProvider.notifier);
  EstadoActualizar estado() => caja.read(actualizarProvider);
  List<String> quedan() {
    final d = Directory(telefono.carpeta);
    return d.existsSync()
        ? ([for (final f in d.listSync()) f.uri.pathSegments.last]..sort())
        : [];
  }

  test('dice cuánto pesa sin bajar nada; al tocar, baja y arma', () async {
    await control().mirar();
    expect(estado().paso, PasoActualizar.elegir);
    expect(estado().plan!.esParche, isTrue);
    expect(estado().plan!.total, descargas.publicado['p.svmp']!.length + 3);
    expect(descargas.bajados, isEmpty);

    await control().bajar();
    expect(estado().paso, PasoActualizar.lista);
    expect(mapa.guardados, 1);
    expect(telefono.nueva.readAsBytesSync(), nueva);
    // El parche ya no hace falta; lo del mapa se guarda para pasar la app.
    expect(quedan(), ['con-mapa-0.4.0.svmp', 'nueva.apk']);

    await control().instalar();
    expect(telefono.instaladas, 1);

    // Si no llegó a instalarla, al volver sigue ahí sin gastar más datos.
    final bajados = descargas.bajados.length;
    descargas.fallo = FalloDescarga.red;
    await control().mirar();
    expect(estado().paso, PasoActualizar.lista);
    expect(descargas.bajados, hasLength(bajados));
  });

  test('sin parche para la suya: la entera, diciendo lo que pesa', () async {
    telefono.apk.writeAsBytesSync([...vieja, 0]);
    await control().mirar();
    expect(estado().plan!.esParche, isFalse);
    expect(estado().plan!.principal.nombre, 'e.svmp');
    // Ninguno mide como la suya: no hace falta resumirla.
    expect(telefono.resumenes, 0);
    await control().bajar();
    expect(telefono.nueva.readAsBytesSync(), nueva);
  });

  test(
    'el parche no sirve: ofrece la entera y espera a que la toque',
    () async {
      descargas.publicado['p.svmp'] = [...descargas.publicado['p.svmp']!]
        ..[200] ^= 9;
      await control().mirar();
      await control().bajar();
      expect(estado().paso, PasoActualizar.elegir);
      expect(estado().fallo, FalloActualizar.parche);
      expect(estado().plan!.esParche, isFalse);
      expect(descargas.bajados, isNot(contains('e.svmp')));
      expect(telefono.nueva.existsSync(), isFalse);

      await control().bajar();
      expect(estado().paso, PasoActualizar.lista);
      expect(telefono.nueva.readAsBytesSync(), nueva);
    },
  );

  test('si el mapa no queda a salvo, no baja nada', () async {
    await control().mirar();
    mapa.resultado = ResultadoCopia.sinEspacio;
    await control().bajar();
    expect(estado().fallo, FalloActualizar.mapaSinEspacio);
    mapa.resultado = ResultadoCopia.fallida;
    await control().bajar();
    expect(estado().fallo, FalloActualizar.mapa);
    expect(descargas.bajados, isEmpty);
  });

  test('sin espacio dice cuánto falta antes de gastar datos', () async {
    await control().mirar();
    telefono.libre = ActualizarControl.margen;
    await control().bajar();
    expect(estado().fallo, FalloActualizar.sinEspacio);
    expect(estado().falta, estado().plan!.total + nueva.length * 2);
    expect(descargas.bajados, isEmpty);
  });

  test('otra firma: se borra y no se ofrece instalar', () async {
    await control().mirar();
    telefono.version = null;
    await control().bajar();
    expect(estado().paso, PasoActualizar.sinSaber);
    expect(estado().fallo, FalloActualizar.firma);
    expect(quedan(), isEmpty);
  });

  test('con un viaje acordado ni mira, ni baja, ni instala', () async {
    caja.read(_viaje.notifier).poner(hay: true);
    await control().mirar();
    expect(estado().fallo, FalloActualizar.viaje);

    caja.read(_viaje.notifier).poner(hay: false);
    await control().mirar();
    caja.read(_viaje.notifier).poner(hay: true);
    await control().bajar();
    expect(estado().fallo, FalloActualizar.viaje);
    expect(descargas.bajados, isEmpty);

    caja.read(_viaje.notifier).poner(hay: false);
    await control().bajar();
    caja.read(_viaje.notifier).poner(hay: true);
    await control().instalar();
    expect(telefono.instaladas, 0);
    expect(estado().paso, PasoActualizar.lista);
    expect(estado().fallo, FalloActualizar.viaje);
  });

  test('si sale un viaje mientras baja, se para sola y se guarda', () async {
    await control().mirar();
    descargas.colgada = true;
    final bajando = control().bajar();
    await pumpEventQueue();
    expect(estado().paso, PasoActualizar.bajando);
    caja.read(_viaje.notifier).poner(hay: true);
    await bajando;
    expect(estado().paso, PasoActualizar.elegir);
    expect(estado().fallo, FalloActualizar.viaje);
    expect(estado().hecho, 100);
  });

  test('parar', () async {
    await control().mirar();
    descargas.colgada = true;
    final bajando = control().bajar();
    await pumpEventQueue();
    control().parar();
    await bajando;
    expect(estado().fallo, FalloActualizar.parada);
    expect(estado().hecho, 100);
  });

  test('sin el permiso lo explica y, al darlo, sigue solo', () async {
    await control().mirar();
    await control().bajar();
    telefono.permiso = false;
    await control().instalar();
    expect(estado().fallo, FalloActualizar.permiso);
    await control().alVolver();
    expect(telefono.instaladas, 0);
    telefono.permiso = true;
    await control().alVolver();
    expect(telefono.instaladas, 1);
  });

  test('sin red, o si no se actualiza ella misma, lo dice', () async {
    descargas.fallo = FalloDescarga.red;
    await control().mirar();
    expect(estado().fallo, FalloActualizar.red);
    telefono.propia = false;
    await control().mirar();
    expect(estado().paso, PasoActualizar.tienda);
  });

  test('al abrir limpia los restos y guarda lo que aún sirve', () async {
    final c = CarpetaActualizar(telefono.carpeta);
    Directory(c.ruta).createSync();
    for (final n in [
      'parche-0.4.0.svmp.bajando',
      'parche-0.2.0.svmp',
      'con-mapa-0.2.0.svmp',
      'con-mapa-0.3.0.svmp',
      'nueva.apk.parcial',
    ]) {
      c.archivo(n).writeAsBytesSync([1]);
    }
    c.archivo('con-mapa.apk')
      ..writeAsBytesSync([1])
      ..setLastModifiedSync(DateTime.now().subtract(const Duration(hours: 2)));
    await caja.read(limpiarActualizarProvider.future);
    expect(quedan(), ['con-mapa-0.3.0.svmp', 'parche-0.4.0.svmp.bajando']);
  });

  test('armar en otro hilo da lo mismo y avisa del avance', () async {
    final sale = '${raiz.path}/sale';
    await armarAparte(
      parche: '${raiz.path}/p',
      bases: [telefono.apk.path],
      destino: sale,
    );
    expect(File(sale).readAsBytesSync(), nueva);
    await expectLater(
      armarAparte(parche: '${raiz.path}/p', bases: const [], destino: sale),
      throwsA(isA<ParcheFallido>()),
    );
  });
}
