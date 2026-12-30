import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/core/mapa/mapa_cuba.dart';
import 'package:soliciviajemoto/features/lugares/lugar.dart';
import 'package:soliciviajemoto/features/lugares/tipo_lugar.dart';
import 'package:soliciviajemoto/features/ubicacion/ubicacion.dart';

import 'falsos.dart';
import 'inicio_test.dart' as inicio;

const _parque = LatLng(22.4063, -79.9649);
const _santaClara = LatLng(22.40, -79.95);

const _apagada = GpsNoDisponible(
  'La ubicación del teléfono está apagada.',
  ajustes: AjustesGps.ubicacion,
);
const _sinLectura = GpsNoDisponible(
  'El GPS no encuentra tu posición.',
  ajustes: AjustesGps.ninguno,
);

/// Sabe dónde está Santa Clara, como el índice del teléfono.
class LugaresSantaClara extends LugaresFalsos {
  @override
  Future<List<LugarMapa>> buscar(
    String texto, {
    LatLng? cerca,
    int max = 8,
  }) async => [
    if (texto.toLowerCase().startsWith('parque'))
      const LugarMapa(
        nombre: 'Parque Vidal',
        punto: _parque,
        tipo: TipoLugar.parque,
        zona: 'Santa Clara',
      ),
    if (texto == 'Santa Clara')
      const LugarMapa(
        nombre: 'Santa Clara',
        punto: _santaClara,
        tipo: TipoLugar.localidad,
      ),
  ];
}

String _punto(String usuario, {String ciudad = 'Santa Clara'}) =>
    '{"usuario":"$usuario","datos":{"punto":[${_parque.latitude},${_parque.longitude}],"en":${ahoraPrueba.millisecondsSinceEpoch},"nombre":"Parque Vidal","ciudad":"$ciudad"}}';

final _conPunto = {'copia.punto': _punto('u1')};
final _pildora = find.byKey(const Key('pildora-problema'));
final _marcador = find.byKey(const Key('marcador-punto'));

AuthFalso _sesion() => AuthFalso(conSesion: AuthFalso.yunior);

Future<void> _tocar(WidgetTester tester, String clave) async {
  final f = find.byKey(Key(clave));
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

Future<void> _irYVolver(WidgetTester tester) async {
  for (final e in [
    AppLifecycleState.inactive,
    AppLifecycleState.hidden,
    AppLifecycleState.paused,
    AppLifecycleState.hidden,
    AppLifecycleState.inactive,
    AppLifecycleState.resumed,
  ]) {
    tester.binding.handleAppLifecycleStateChanged(e);
  }
  await tester.pumpAndSettle();
}

(LatLng, double) _camara(WidgetTester tester) {
  final c = tester
      .widget<FlutterMap>(find.byType(FlutterMap))
      .mapController!
      .camera;
  return (c.center, c.zoom);
}

void main() {
  testWidgets('se apaga con «Tú» en el mapa: el título no dice que no sabemos '
      'dónde está', (tester) async {
    movil(tester);
    final gps = GpsFalso();
    await arrancar(tester, _sesion(), gps: gps, escalaTexto: 1.4);
    expect(find.text('Tú'), findsOneWidget);
    gps.fallo = _apagada;
    await cambiarInicio(tester, 'Lista');
    await _tocar(tester, 'boton-actualizar');
    await cambiarInicio(tester, 'Mapa');
    expect(find.text('Tú'), findsOneWidget);
    expect(find.text('No sabemos si sigues ahí'), findsOneWidget);
    expect(find.text('No sabemos dónde estás'), findsNothing);
    expect(_pildora, findsOneWidget);
  });

  testWidgets('se apaga con el inicio abierto: se dice sin tocar nada, sin '
      'leer el GPS ni consultar', (tester) async {
    movil(tester);
    final gps = GpsFalso();
    final cercania = CercaniaFalsa();
    await arrancar(
      tester,
      _sesion(),
      gps: gps,
      cercania: cercania,
      escalaTexto: 1.4,
    );
    final (lecturas, consultas) = (gps.lecturas, cercania.consultas);
    gps.apagados.add(null);
    await tester.pumpAndSettle();
    expect(_pildora, findsOneWidget);
    expect(find.text('La ubicación está apagada'), findsOneWidget);
    expect(find.text('No sabemos si sigues ahí'), findsOneWidget);
    expect(find.text('Tú'), findsOneWidget);
    expect((gps.lecturas, cercania.consultas), (lecturas, consultas));
    // Y al encenderla se quita.
    gps.encendidos.add(null);
    await tester.pumpAndSettle();
    expect(_pildora, findsNothing);
    expect(find.text('No sabemos si sigues ahí'), findsNothing);
  });

  testWidgets('del registro con la calle escrita al inicio, sin GPS', (
    tester,
  ) async {
    movil(tester);
    final gps = GpsFalso(fallo: _apagada)..permiso = false;
    final cercania = CercaniaFalsa();
    final perfil = PerfilFalso()..ciudad = null;
    await arrancar(
      tester,
      _sesion(),
      perfil: perfil,
      gps: gps,
      cercania: cercania,
      lugares: LugaresSantaClara(),
    );
    await _tocar(tester, 'boton-escribir-calle');
    await tester.enterText(find.byKey(const Key('campo-calle')), 'parque');
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Parque Vidal'));
    await tester.pumpAndSettle();
    await _tocar(tester, 'boton-confirmar-ubicacion');
    expect(perfil.punto, _parque);

    expect(gps.peticiones, 0);
    expect(cercania.consultas, 1);
    expect(cercania.ultimoPunto, _parque);
    // Lo que falta, arriba; su punto no parece el GPS.
    expect(find.text('La ubicación está apagada'), findsOneWidget);
    expect(find.text('Tu punto'), findsOneWidget);
    expect(find.text('Tú'), findsNothing);
    expect(_camara(tester).$1.latitude, closeTo(_parque.latitude, 0.001));
    expect(perfil.posiciones, isEmpty);
    expect(await guardado(), contains('copia.punto'));
  });

  for (final (como, fallo, permiso) in [
    ('apagado', _apagada, true),
    ('con permiso y sin lectura', _sinLectura, true),
    ('sin permiso', null, false),
  ]) {
    testWidgets('al reabrir, GPS $como: su punto y sus conductores', (
      tester,
    ) async {
      movil(tester);
      final gps = GpsFalso(fallo: fallo)..permiso = permiso;
      final cercania = CercaniaFalsa();
      await arrancar(
        tester,
        _sesion(),
        gps: gps,
        cercania: cercania,
        memoria: _conPunto,
      );
      expect(_pildora, findsOneWidget);
      expect(cercania.consultas, 1);
      expect(cercania.ultimoPunto, _parque);
      expect(gps.peticiones, 0);
      // El foco va y viene: ni una consulta de más.
      for (var i = 0; i < 3; i++) {
        await _irYVolver(tester);
      }
      expect(cercania.consultas, 1);
      await irAPedir(tester);
      expect(find.text('Te recogen en tu punto'), findsOneWidget);
      expect(find.text('Parque Vidal'), findsOneWidget);
      expect(gps.peticiones, 0);
    });
  }

  testWidgets('«Encender la ubicación» sigue a mano; al volver, manda el GPS', (
    tester,
  ) async {
    movil(tester);
    final gps = GpsFalso(fallo: _apagada)
      ..lectura = const LecturaGps(LatLng(22.43, -79.93), 12);
    final cercania = CercaniaFalsa();
    await arrancar(
      tester,
      _sesion(),
      gps: gps,
      cercania: cercania,
      memoria: _conPunto,
    );
    expect(find.text('Encender la ubicación'), findsOneWidget);
    await _tocar(tester, 'activar-gps');
    expect(gps.ajustesAbiertos, [AjustesGps.ubicacion]);
    gps.fallo = null;
    await _irYVolver(tester);
    expect(_pildora, findsNothing);
    expect(find.text('Tú'), findsOneWidget);
    expect(cercania.ultimoPunto, gps.lectura.punto);
  });

  for (final escala in [1.0, 1.4, 2.0]) {
    testWidgets('S-F5 · «apagada» se dice una vez, con su salida, letra '
        '${(escala * 100).round()} %', (tester) async {
      movil(tester);
      final dicho = find.textContaining(
        RegExp('ubicación( del teléfono)? está apagada'),
        // Con la letra grande, en la lista queda por debajo de lo que se ve.
        skipOffstage: false,
      );
      for (final (memoria, enMapa) in [
        (const <String, Object>{}, true),
        (const <String, Object>{}, false),
        (_conPunto, true),
        (_conPunto, false),
      ]) {
        final gps = GpsFalso(fallo: _apagada);
        await arrancar(
          tester,
          _sesion(),
          gps: gps,
          lugares: LugaresSantaClara(),
          memoria: memoria,
          mapaInicio: enMapa,
          escalaTexto: escala,
        );
        final caso = 'con punto: ${memoria.isNotEmpty}, mapa: $enMapa';
        expect(dicho, findsOneWidget, reason: caso);
        await traer(tester, 'activar-gps');
        await _tocar(tester, 'activar-gps');
        expect(gps.ajustesAbiertos, [AjustesGps.ubicacion], reason: caso);
        // Al tocar el botón de ubicarse tampoco se repite.
        if (enMapa) {
          await _tocar(tester, 'centrar-mapa');
          expect(find.byType(SnackBar), findsOneWidget, reason: caso);
          expect(dicho, findsOneWidget, reason: caso);
        }
        expect(tester.takeException(), isNull, reason: caso);
        await tester.pumpWidget(const SizedBox());
      }
    });
  }

  group('S-F7 · el mapa del conductor, antes de ponerse disponible', () {
    String ultima(LatLng p, Duration hace) =>
        '{"usuario":"u1","datos":{"punto":[${p.latitude},${p.longitude}],'
        '"en":${ahoraPrueba.subtract(hace).millisecondsSinceEpoch}}}';
    const trabajando = LatLng(22.43, -79.93);
    const dia = Duration(days: 1);
    for (final (como, memoria, centro) in [
      ('en su ciudad', const <String, Object>{}, _santaClara),
      ('en el punto del registro', _conPunto, _parque),
      (
        'donde estuvo la última vez',
        {'copia.ultimaLectura': ultima(trabajando, dia)},
        trabajando,
      ),
      (
        'en el punto, si es de después',
        {..._conPunto, 'copia.ultimaLectura': ultima(trabajando, dia)},
        _parque,
      ),
      (
        'donde estuvo, si es de después del punto',
        {..._conPunto, 'copia.ultimaLectura': ultima(trabajando, -dia)},
        trabajando,
      ),
    ]) {
      testWidgets(como, (tester) async {
        movil(tester);
        final gps = GpsFalso();
        final geo = GeoFalso();
        await arrancar(
          tester,
          _sesion(),
          perfil: inicio.conductor(),
          gps: gps,
          geo: geo,
          lugares: LugaresSantaClara(),
          memoria: memoria,
        );
        final (c, zoom) = _camara(tester);
        expect(c.latitude, closeTo(centro.latitude, 0.001));
        expect(c.longitude, closeTo(centro.longitude, 0.001));
        expect(zoom, greaterThanOrEqualTo(14));
        expect(gps.lecturas, 0);
        expect(gps.aperturas, 0);
        expect(geo.consultas, 0);
      });
    }

    testWidgets('al dejar de estar disponible se queda donde estaba', (
      tester,
    ) async {
      movil(tester);
      final gps = GpsFalso()..lectura = const LecturaGps(trabajando, 12);
      await arrancar(
        tester,
        _sesion(),
        perfil: inicio.conductor()..disponible = true,
        gps: gps,
        lugares: LugaresSantaClara(),
      );
      expect(_camara(tester).$1.latitude, closeTo(trabajando.latitude, 0.01));
      expect(await guardado(), contains('copia.ultimaLectura'));
      await _tocar(tester, 'interruptor-disponible');
      expect(_camara(tester).$1.latitude, closeTo(trabajando.latitude, 0.01));
    });
  });

  group('S-F13 · encenderla sin salir de la app', () {
    testWidgets('el inicio se entera solo, y deja de escuchar', (tester) async {
      movil(tester);
      final gps = GpsFalso(fallo: _apagada)
        ..lectura = const LecturaGps(LatLng(22.43, -79.93), 12);
      final cercania = CercaniaFalsa();
      await arrancar(
        tester,
        _sesion(),
        gps: gps,
        cercania: cercania,
        memoria: _conPunto,
      );
      final lecturas = gps.lecturas;
      expect(gps.encendidos.hasListener, isTrue);
      // Mientras sigue apagada no se pregunta nada.
      await tester.pump(const Duration(minutes: 3));
      expect(gps.lecturas, lecturas);
      gps
        ..fallo = null
        ..encendidos.add(null);
      await tester.pumpAndSettle();
      expect(gps.lecturas, lecturas + 1);
      expect(gps.peticiones, 0);
      expect(_pildora, findsNothing);
      expect(find.text('Tú'), findsOneWidget);
      expect(cercania.ultimoPunto, gps.lectura.punto);
      expect(gps.encendidos.hasListener, isFalse);
    });

    testWidgets('con «Tu pedido» delante, los dos', (tester) async {
      movil(tester);
      final gps = GpsFalso(fallo: _apagada);
      await arrancar(
        tester,
        _sesion(),
        gps: gps,
        lugares: LugaresSantaClara(),
      );
      await irAPedir(tester);
      expect(find.text('Sin ubicación'), findsOneWidget);
      gps
        ..fallo = null
        ..encendidos.add(null);
      await tester.pumpAndSettle();
      expect(find.text('Sin ubicación'), findsNothing);
      await _tocar(tester, 'boton-volver');
      expect(_pildora, findsNothing);
      expect(gps.encendidos.hasListener, isFalse);
    });
  });

  testWidgets('la píldora lleva a cambiar el punto', (tester) async {
    movil(tester);
    await arrancar(
      tester,
      _sesion(),
      gps: GpsFalso(fallo: _apagada),
      memoria: _conPunto,
    );
    await _tocar(tester, 'cambiar-punto');
    expect(find.text('Escribir mi calle'), findsOneWidget);
    expect(find.text('Elegir en el mapa'), findsOneWidget);
    await _tocar(tester, 'boton-reintentar-gps');
    expect(find.text('Encender la ubicación'), findsOneWidget);
    // El título ya lo dice.
    expect(find.text('La ubicación está apagada'), findsOneWidget);
    expect(find.text(_apagada.mensaje), findsNothing);
  });

  testWidgets('sin red también se ve', (tester) async {
    movil(tester);
    await arrancar(
      tester,
      _sesion(),
      gps: GpsFalso(fallo: _apagada),
      cercania: CercaniaFalsa()..sinRed = true,
      memoria: _conPunto,
    );
    expect(find.byKey(const Key('marcador-punto')), findsOneWidget);
    expect(_pildora, findsOneWidget);
  });

  testWidgets('el de otra cuenta o el de otra ciudad no valen', (tester) async {
    movil(tester);
    for (final memoria in [
      {'copia.punto': _punto('otro')},
      {'copia.punto': _punto('u1', ciudad: 'Bayamo')},
    ]) {
      final cercania = CercaniaFalsa();
      await arrancar(
        tester,
        _sesion(),
        gps: GpsFalso(fallo: _apagada),
        cercania: cercania,
        lugares: LugaresSantaClara(),
        memoria: memoria,
      );
      expect(_marcador, findsNothing);
      expect(cercania.consultas, 0);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('al salir de la cuenta se borra', (tester) async {
    movil(tester);
    final auth = _sesion();
    await arrancar(
      tester,
      auth,
      memoria: {
        ..._conPunto,
        'ubicacion_corregida':
            '{"usuario":"u1","punto":[22.4,-79.9],"gps":[22.4,-79.9]}',
      },
    );
    await auth.salir();
    await tester.pumpAndSettle();
    final queda = await guardado();
    expect(queda, isNot(contains('copia.punto')));
    expect(queda, isNot(contains('ubicacion_corregida')));
  });

  testWidgets('sin punto: su ciudad con calles; sin saber cuál es, Cuba', (
    tester,
  ) async {
    movil(tester);
    for (final (lugares, centro) in [
      (LugaresSantaClara(), _santaClara),
      (LugaresFalsos(), MapaCuba.cuba),
    ]) {
      final cercania = CercaniaFalsa();
      await arrancar(
        tester,
        _sesion(),
        gps: GpsFalso(fallo: _apagada),
        cercania: cercania,
        lugares: lugares,
      );
      final (c, zoom) = _camara(tester);
      expect(c.latitude, closeTo(centro.latitude, 0.001));
      expect(zoom, centro == MapaCuba.cuba ? lessThan(7) : greaterThan(13));
      expect(find.text('La ubicación está apagada'), findsWidgets);
      expect(cercania.consultas, 0);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('si el GPS tarda, el mapa ya está donde se sabe', (tester) async {
    movil(tester);
    final gps = GpsFalso()..espera = Completer<void>();
    final cercania = CercaniaFalsa();
    await arrancar(
      tester,
      _sesion(),
      gps: gps,
      cercania: cercania,
      lugares: LugaresSantaClara(),
    );
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(_camara(tester).$1.latitude, closeTo(_santaClara.latitude, 0.001));
    expect(cercania.consultas, 0);
    gps.espera!.complete();
    await tester.pumpAndSettle();
    final (c, zoom) = _camara(tester);
    expect(c.latitude, closeTo(gps.lectura.punto.latitude, 0.001));
    expect(zoom, greaterThan(13.5));
  });

  for (final (alto, escala) in [(640.0, 1.4), (640.0, 2.0), (780.0, 1.0)]) {
    testWidgets('cabe a 360 × ${alto.round()}, letra ${escala * 100} %', (
      tester,
    ) async {
      movil(tester, alto: alto);
      for (final gps in [
        GpsFalso(fallo: _apagada),
        GpsFalso()..permiso = false,
      ]) {
        await arrancar(
          tester,
          _sesion(),
          gps: gps,
          memoria: _conPunto,
          escalaTexto: escala,
        );
        expect(tester.takeException(), isNull);
        expect(_pildora.hitTestable(), findsOneWidget);
        expect(
          find.byKey(const Key('boton-pedir')).hitTestable(),
          findsOneWidget,
        );
        await irAPedir(tester);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      }
    });
  }

  group('la recogida', () {
    testWidgets('mientras busca se puede elegir a mano, y el GPS no lo pisa', (
      tester,
    ) async {
      movil(tester);
      final gps = GpsFalso()..espera = Completer<void>();
      await arrancar(
        tester,
        _sesion(),
        gps: gps,
        lugares: LugaresSantaClara(),
        memoria: _conPunto,
      );
      await irAPedir(tester);
      // Empieza en su punto, sin esperar al GPS.
      expect(find.text('Te recogen en tu punto'), findsOneWidget);
      expect(find.text('Buscando tu posición…'), findsNothing);
      await _tocar(tester, 'corregir-recogida');
      // Abre en su punto, no en toda Cuba.
      expect(find.text('Mueve el mapa'), findsOneWidget);
      expect(_camara(tester).$1.latitude, closeTo(_parque.latitude, 0.001));
      await _tocar(tester, 'boton-usar-punto');
      expect(find.text('Calle Independencia 52'), findsOneWidget);
      expect(find.text('Recogerme donde estoy'), findsOneWidget);
      gps.espera!.complete();
      await tester.pumpAndSettle();
      expect(find.text('Recogerme donde estoy'), findsOneWidget);
    });

    testWidgets('sin punto, el mapa abre en su ciudad', (tester) async {
      movil(tester);
      await arrancar(
        tester,
        _sesion(),
        gps: GpsFalso(fallo: _apagada),
        lugares: LugaresSantaClara(),
      );
      await irAPedir(tester);
      await _tocar(tester, 'corregir-recogida');
      expect(find.text('Mueve el mapa'), findsOneWidget);
      expect(_camara(tester).$1.latitude, closeTo(_santaClara.latitude, 0.001));
    });

    testWidgets('«Recogerme donde estoy» sí pide el permiso', (tester) async {
      movil(tester);
      final gps = GpsFalso()..permiso = false;
      await arrancar(tester, _sesion(), gps: gps, memoria: _conPunto);
      await irAPedir(tester);
      expect(gps.peticiones, 0);
      await _tocar(tester, 'recogida-gps');
      expect(gps.peticiones, 1);
      expect(find.text('Te recogen en tu punto'), findsNothing);
    });
  });
}
