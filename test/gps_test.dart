import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/features/ubicacion/ubicacion.dart';

import 'falsos.dart';

Position _posicion(double lat, {Duration hace = Duration.zero}) => Position(
  latitude: lat,
  longitude: -79.96,
  timestamp: DateTime.now().subtract(hace),
  accuracy: 30,
  altitude: 0,
  altitudeAccuracy: 0,
  heading: 0,
  headingAccuracy: 0,
  speed: 0,
  speedAccuracy: 0,
);

/// geolocator falso: apunta con qué ajustes se le pide leer.
class _Geolocator extends GeolocatorPlatform {
  bool encendida = true;
  LocationPermission permiso = LocationPermission.whileInUse;
  int permisosPedidos = 0;
  Position? deGoogle;
  Position? deAndroid;
  Position? ahora;
  final pedidos = <LocationSettings?>[];

  @override
  Future<bool> isLocationServiceEnabled() async => encendida;

  @override
  Future<LocationPermission> checkPermission() async => permiso;

  @override
  Future<LocationPermission> requestPermission() async {
    permisosPedidos++;
    await espera;
    return contesta ?? permiso;
  }

  /// Lo que contesta Android al pedirlo: como en el de verdad, «para siempre» solo se sabe así.
  LocationPermission? contesta;
  Future<void>? espera;
  int ajustes = 0;

  @override
  Future<bool> openAppSettings() async {
    ajustes++;
    return true;
  }

  final estados = StreamController<ServiceStatus>.broadcast();

  @override
  Stream<ServiceStatus> getServiceStatusStream() => estados.stream;

  @override
  Future<Position?> getLastKnownPosition({
    bool forceLocationManager = false,
  }) async => forceLocationManager ? deAndroid : deGoogle;

  @override
  Future<Position> getCurrentPosition({
    LocationSettings? locationSettings,
  }) async {
    pedidos.add(locationSettings);
    return ahora ?? (throw TimeoutException('sin lectura'));
  }

  @override
  Stream<Position> getPositionStream({LocationSettings? locationSettings}) {
    pedidos.add(locationSettings);
    return Stream.value(ahora!);
  }
}

/// Para la app entera: lee y avisa como el de verdad; lo demás, falso.
class _GpsDeVerdad extends GpsFalso {
  static const _gps = GeolocatorGps(plazo: Duration(milliseconds: 100));

  @override
  Future<bool> conPermiso() => _gps.conPermiso();

  @override
  Future<LecturaGps> leer({bool pedir = false}) => _gps.leer(pedir: pedir);

  @override
  Stream<void> encendida() => _gps.encendida();

  @override
  Stream<void> apagada() => _gps.apagada();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const canal = MethodChannel('soliciviajemoto/gps');
  const lecturas = EventChannel('soliciviajemoto/gps/lecturas');
  const satelites = EventChannel('soliciviajemoto/gps/satelites');
  const busca = EventChannel('soliciviajemoto/gps/busca');
  const ajuste = EventChannel('soliciviajemoto/gps/encendida');
  const gps = GeolocatorGps(plazo: Duration(milliseconds: 100));
  final mensajero =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late GeolocatorPlatform original;
  late _Geolocator geolocator;
  late bool conGoogle;
  late Map<String, double>? lectura;
  late List<String> llamadas;

  /// Lo que dice Android de si está encendida; null, lo mismo que geolocator.
  late bool? android;

  /// Google ni contesta ni falla.
  late bool googleMudo;
  late Map<EventChannel, MockStreamHandlerEventSink> encendidos;
  late Map<EventChannel, int> veces;

  setUp(() {
    original = GeolocatorPlatform.instance;
    GeolocatorPlatform.instance = geolocator = _Geolocator();
    conGoogle = true;
    lectura = {'lat': 22.4, 'lon': -79.96, 'precision': 8};
    llamadas = [];
    googleMudo = false;
    android = null;
    encendidos = {};
    veces = {};
    for (final c in [satelites, busca, ajuste]) {
      mensajero.setMockStreamHandler(
        c,
        MockStreamHandler.inline(
          onListen: (_, sucesos) {
            encendidos[c] = sucesos;
            veces[c] = (veces[c] ?? 0) + 1;
          },
          // Con llaves: lo que devuelva iría como respuesta del canal.
          onCancel: (_) {
            encendidos.remove(c);
          },
        ),
      );
    }
    mensajero.setMockMethodCallHandler(canal, (llamada) async {
      if (llamada.method == 'encendida') return android ?? geolocator.encendida;
      llamadas.add(llamada.method);
      if (googleMudo && llamada.method != 'dejarDeLeer') {
        return await Completer<Object>().future;
      }
      return llamada.method == 'conGoogle' ? conGoogle : lectura;
    });
  });

  tearDown(() async {
    GeolocatorGps.olvidarFuentes();
    await pumpEventQueue();
    GeolocatorPlatform.instance = original;
    mensajero
      ..setMockMethodCallHandler(canal, null)
      ..setMockStreamHandler(satelites, null)
      ..setMockStreamHandler(busca, null)
      ..setMockStreamHandler(ajuste, null)
      ..setMockStreamHandler(lecturas, null);
  });

  test(
    'lee de Google sin pasar por geolocator, que enseña el cuadro',
    () async {
      final l = await gps.leer();
      expect(l.punto, const LatLng(22.4, -79.96));
      expect(l.precision, 8);
      expect(geolocator.pedidos, isEmpty);
    },
  );

  test('sin lectura: la más nueva de las que ya había', () async {
    lectura = null;
    geolocator
      ..deGoogle = _posicion(22.1, hace: const Duration(minutes: 20))
      ..deAndroid = _posicion(22.2, hace: const Duration(minutes: 5));
    expect((await gps.leer()).punto.latitude, 22.2);
    expect(geolocator.pedidos, isEmpty);
  });

  test('una posición de hace más de 30 min no vale', () async {
    lectura = null;
    geolocator.deGoogle = _posicion(22.1, hace: const Duration(minutes: 31));
    await expectLater(
      gps.leer(),
      throwsA(
        isA<GpsNoDisponible>().having(
          (e) => e.ajustes,
          'ajustes',
          AjustesGps.ninguno,
        ),
      ),
    );
  });

  test('avisa al encender la ubicación, sin leer nada', () async {
    var veces = 0;
    final oye = gps.encendida().listen((_) => veces++);
    // Otra pantalla debajo: se enteran las dos, y dejar una no calla a la otra.
    final debajo = gps.encendida().listen((_) => veces++);
    await pumpEventQueue();
    encendidos[ajuste]!.success(true);
    await pumpEventQueue();
    expect(veces, 2);
    await debajo.cancel();
    encendidos[ajuste]!.success(true);
    await pumpEventQueue();
    expect(veces, 3);
    expect(llamadas, isEmpty);
    expect(geolocator.pedidos, isEmpty);
    await oye.cancel();
    await pumpEventQueue();
    expect(encendidos, isEmpty);
  });

  test('avisa al apagarla, y cada aviso va a quien lo espera', () async {
    var encendidas = 0;
    var apagadas = 0;
    final oye = gps.encendida().listen((_) => encendidas++);
    final oyeApagar = gps.apagada().listen((_) => apagadas++);
    await pumpEventQueue();
    encendidos[ajuste]!.success(false);
    await pumpEventQueue();
    expect((encendidas, apagadas), (0, 1));
    encendidos[ajuste]!.success(true);
    await pumpEventQueue();
    expect((encendidas, apagadas), (1, 1));
    expect(llamadas, isEmpty);
    expect(geolocator.pedidos, isEmpty);
    await oye.cancel();
    await oyeApagar.cancel();
    await pumpEventQueue();
    expect(encendidos, isEmpty);
  });

  testWidgets(
    'S-F13 · «Mi ubicación» se entera al encenderla, con el inicio debajo',
    (tester) async {
      movil(tester);
      sinAnimaciones(tester);
      Future<void> tocar(String clave) async {
        final f = find.byKey(Key(clave));
        await tester.ensureVisible(f);
        await tester.pumpAndSettle();
        await tester.tap(f);
        await tester.pumpAndSettle();
      }

      // Google, por quien pregunta geolocator, tarda en enterarse de que está encendida.
      geolocator.encendida = android = false;
      Future<void> encender() async {
        android = true;
        geolocator.estados.add(ServiceStatus.enabled);
        // Directo, sin [encendidos]: se creó en `setUp`, fuera del reloj de esta prueba, y no llegaría a tiempo.
        await mensajero.handlePlatformMessage(
          ajuste.name,
          ajuste.codec.encodeSuccessEnvelope(true),
          null,
        );
        await tester.pumpAndSettle();
        // Dejar de escuchar las fuentes del GPS acaba fuera del reloj de la prueba.
        for (var i = 0; i < 3; i++) {
          await tester.runAsync(pumpEventQueue);
          await tester.pumpAndSettle();
        }
      }

      await arrancar(
        tester,
        AuthFalso(conSesion: AuthFalso.yunior),
        gps: _GpsDeVerdad(),
        memoria: {
          'copia.punto':
              '{"usuario":"u1","datos":{"punto":[22.4063,-79.9649],"en":${ahoraPrueba.millisecondsSinceEpoch},"nombre":"Parque Vidal","ciudad":"Santa Clara"}}',
        },
      );
      await tocar('cambiar-punto');
      // Como en el teléfono: encenderla y apagarla antes de tocar nada. El inicio, tapado, lo oye y sigue a la escucha.
      await encender();
      android = false;
      await tocar('boton-reintentar-gps');
      expect(find.text('La ubicación está apagada'), findsOneWidget);
      await encender();
      expect(find.text('La ubicación está apagada'), findsNothing);
      expect(find.text('Estás en Santa Clara'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );

  test('ubicación apagada: el aviso de la app, sin intentar leer', () async {
    geolocator.encendida = false;
    final apagada = throwsA(
      isA<GpsNoDisponible>().having(
        (e) => e.ajustes,
        'ajustes',
        AjustesGps.ubicacion,
      ),
    );
    await expectLater(gps.leer(), apagada);
    await expectLater(
      gps.seguir(cada: const Duration(minutes: 1)).first,
      apagada,
    );
    expect(llamadas, isEmpty);
  });

  test('sin servicios de Google: el GPS de Android, nunca el otro', () async {
    conGoogle = false;
    final leida = gps.leer();
    await pumpEventQueue();
    encendidos[satelites]!.success({
      'lat': 22.3,
      'lon': -79.96,
      'precision': 9.0,
    });
    expect((await leida).punto.latitude, 22.3);
    expect(llamadas, isNot(contains('leer')));
    geolocator.ahora = _posicion(22.3);
    const cada = Duration(minutes: 1);
    expect((await gps.seguir(cada: cada).first).punto.latitude, 22.3);
    final pedido = geolocator.pedidos.single! as AndroidSettings;
    expect(pedido.forceLocationManager, isTrue);
    expect(pedido.intervalDuration, cada);
  });

  const posicion = {'lat': 22.6, 'lon': -79.96, 'precision': 9.0};

  test(
    'Google no contesta: vale la del GPS directo, y se apaga todo',
    () async {
      googleMudo = true;
      final leida = gps.leer();
      await pumpEventQueue();
      encendidos[satelites]!.success(posicion);
      expect((await leida).punto.latitude, 22.6);
      await pumpEventQueue();
      expect(encendidos, isEmpty);
      expect(llamadas.last, 'dejarDeLeer');
    },
  );

  test('las dos fuentes: una sola posición y todo apagado', () async {
    // Google contesta primero.
    expect((await gps.leer()).punto.latitude, 22.4);
    await pumpEventQueue();
    expect(encendidos, isEmpty);

    // Buscando, las dos a la vez.
    lectura = null;
    final dadas = <double>[];
    final oye = gps.buscar().listen((l) => dadas.add(l.punto.latitude));
    await pumpEventQueue();
    expect(encendidos.keys, unorderedEquals([satelites, busca]));
    encendidos[busca]!.success(posicion);
    await pumpEventQueue();
    await oye.cancel();
    await pumpEventQueue();
    expect(dadas, [22.6]);
    expect(encendidos, isEmpty);
  });

  test('sin lectura, seguir buscando no apaga los satélites', () async {
    lectura = null;
    await expectLater(
      gps.leer(),
      throwsA(
        isA<GpsNoDisponible>().having((e) => e.sinLectura, 'sinLectura', true),
      ),
    );
    final primera = gps.buscar().first;
    await pumpEventQueue();
    expect(veces[satelites], 1);
    encendidos[satelites]!.success(posicion);
    expect((await primera).punto.latitude, 22.6);
    await pumpEventQueue();
    expect(encendidos, isEmpty);
  });

  test('apagar la ubicación a mitad no acaba la búsqueda', () async {
    lectura = null;
    geolocator.encendida = false;
    final primera = gps.buscar().first;
    await pumpEventQueue();
    for (final c in [satelites, busca]) {
      encendidos[c]!.error(code: 'apagada');
    }
    await pumpEventQueue();
    expect(encendidos, hasLength(2));
    encendidos[satelites]!.success(posicion);
    expect((await primera).punto.latitude, 22.6);
  });

  test('la señal: todo lo que manda Android tiene su nombre', () async {
    const senal = EventChannel('soliciviajemoto/gps/senal');
    mensajero.setMockStreamHandler(
      senal,
      MockStreamHandler.inline(
        onListen: (_, sucesos) {
          for (final s in [
            'encendida',
            'sinSatelites',
            'conSatelites',
            'apagada',
          ]) {
            sucesos.success(s);
          }
          sucesos.endOfStream();
        },
      ),
    );
    addTearDown(() => mensajero.setMockStreamHandler(senal, null));
    expect(await gps.senal().toList(), [
      SenalGps.encendida,
      SenalGps.sinSatelites,
      SenalGps.conSatelites,
      SenalGps.apagada,
    ]);
  });

  test('seguir: pide el intervalo y da cada lectura', () async {
    Object? pedido;
    mensajero.setMockStreamHandler(
      lecturas,
      MockStreamHandler.inline(
        onListen: (argumentos, sucesos) {
          pedido = argumentos;
          sucesos
            ..success({'lat': 22.4, 'lon': -79.96, 'precision': 8.0})
            ..success({'lat': 22.5, 'lon': -79.96, 'precision': 9.0});
        },
      ),
    );
    final dos = await gps
        .seguir(cada: const Duration(seconds: 30))
        .take(2)
        .toList();
    expect(pedido, 30000);
    expect([for (final l in dos) l.punto.latitude], [22.4, 22.5]);
    expect(geolocator.pedidos, isEmpty);
  });

  test('moverse: su propio canal, con intervalo y metros', () async {
    Object? pedido;
    mensajero.setMockStreamHandler(
      const EventChannel('soliciviajemoto/gps/movimiento'),
      MockStreamHandler.inline(
        onListen: (argumentos, sucesos) {
          pedido = argumentos;
          sucesos.success({'lat': 22.4, 'lon': -79.96, 'precision': 8.0});
        },
      ),
    );
    final l = await gps
        .moverse(cada: const Duration(seconds: 10), metros: 15)
        .first;
    expect(pedido, [10000, 15]);
    expect(l.punto.latitude, 22.4);
    expect(geolocator.pedidos, isEmpty);
  });

  test('moverse: sin servicios de Google, el GPS de Android', () async {
    conGoogle = false;
    geolocator.ahora = _posicion(22.3);
    await gps.moverse(cada: const Duration(seconds: 10), metros: 15).first;
    final p = geolocator.pedidos.single! as AndroidSettings;
    expect(p.forceLocationManager, isTrue);
    expect(p.distanceFilter, 15);
  });

  test('moverse: sin permiso falla y no lo pide', () async {
    geolocator.permiso = LocationPermission.denied;
    await expectLater(
      gps.moverse(cada: const Duration(seconds: 10), metros: 15).first,
      throwsA(isA<GpsNoDisponible>()),
    );
    expect(geolocator.permisosPedidos, 0);
  });

  test('sin permiso, solo lo pide quien lo dice', () async {
    geolocator.permiso = LocationPermission.denied;
    final falta = throwsA(
      isA<GpsNoDisponible>().having((e) => e.sinPermiso, 'sinPermiso', isTrue),
    );
    await expectLater(gps.leer(), falta);
    await expectLater(
      gps.seguir(cada: const Duration(minutes: 1)).first,
      falta,
    );
    expect(geolocator.permisosPedidos, 0);
    await expectLater(gps.leer(pedir: true), falta);
    expect(geolocator.permisosPedidos, 1);
  });

  test('nunca hay dos peticiones a la vez', () async {
    final ventana = Completer<void>();
    geolocator
      ..permiso = LocationPermission.denied
      ..contesta = LocationPermission.whileInUse
      ..espera = ventana.future;
    final dos = [gps.leer(pedir: true), gps.leer(pedir: true)];
    await pumpEventQueue();
    ventana.complete();
    expect(await Future.wait(dos), hasLength(2));
    expect(geolocator.permisosPedidos, 1);
  });

  test('si Android ya no enseña la ventana, abre los ajustes', () async {
    geolocator
      ..permiso = LocationPermission.denied
      ..contesta = LocationPermission.deniedForever;
    final negado = throwsA(
      isA<GpsNoDisponible>().having(
        (e) => e.ajustes,
        'ajustes',
        AjustesGps.app,
      ),
    );
    await expectLater(gps.leer(pedir: true), negado);
    expect(geolocator.ajustes, 1);
    // La vio y dijo que no: no se le lleva a ningún sitio.
    geolocator.espera = Future.delayed(const Duration(milliseconds: 500));
    await expectLater(gps.leer(pedir: true), negado);
    expect(geolocator.ajustes, 1);
  });

  test('seguir: si apagan la ubicación, avisa del fallo', () async {
    mensajero.setMockStreamHandler(
      lecturas,
      MockStreamHandler.inline(
        onListen: (_, sucesos) => sucesos.error(code: 'apagada'),
      ),
    );
    await expectLater(
      gps.seguir(cada: const Duration(minutes: 1)).first,
      throwsA(isA<PlatformException>()),
    );
  });
}
