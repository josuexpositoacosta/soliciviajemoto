import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/features/ubicacion/ubicacion.dart';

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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const canal = MethodChannel('soliciviajemoto/gps');
  const lecturas = EventChannel('soliciviajemoto/gps/lecturas');
  const gps = GeolocatorGps();
  final mensajero =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late GeolocatorPlatform original;
  late _Geolocator geolocator;
  late bool conGoogle;
  late Map<String, double>? lectura;
  late List<String> llamadas;

  setUp(() {
    original = GeolocatorPlatform.instance;
    GeolocatorPlatform.instance = geolocator = _Geolocator();
    conGoogle = true;
    lectura = {'lat': 22.4, 'lon': -79.96, 'precision': 8};
    llamadas = [];
    mensajero.setMockMethodCallHandler(canal, (llamada) async {
      llamadas.add(llamada.method);
      return llamada.method == 'conGoogle' ? conGoogle : lectura;
    });
  });

  tearDown(() {
    GeolocatorPlatform.instance = original;
    mensajero
      ..setMockMethodCallHandler(canal, null)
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
    geolocator.ahora = _posicion(22.3);
    expect((await gps.leer()).punto.latitude, 22.3);
    const cada = Duration(minutes: 1);
    expect((await gps.seguir(cada: cada).first).punto.latitude, 22.3);
    expect(geolocator.pedidos, hasLength(2));
    for (final p in geolocator.pedidos) {
      expect((p! as AndroidSettings).forceLocationManager, isTrue);
    }
    expect(
      (geolocator.pedidos.last! as AndroidSettings).intervalDuration,
      cada,
    );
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
