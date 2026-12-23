import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/features/pedidos/borrador.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';
import 'package:soliciviajemoto/features/ubicacion/ubicacion.dart';

import 'falsos.dart';
import 'inicio_test.dart' as inicio;
import 'mapa_inicio_test.dart' show tocarMapa;
import 'pedidos_falso.dart';

const _santiago = LecturaGps(LatLng(20.0217, -75.8294), 15);
const _parque = LatLng(22.4063, -79.9649);
const _apagada = GpsNoDisponible(
  'La ubicación del teléfono está apagada.',
  ajustes: AjustesGps.ubicacion,
);

/// El punto que confirmó en Santa Clara, hace [hace].
Map<String, Object> _conPunto({Duration hace = Duration.zero}) => {
  'copia.punto':
      '{"usuario":"u1","datos":{"punto":[${_parque.latitude},${_parque.longitude}],'
      '"en":${ahoraPrueba.subtract(hace).millisecondsSinceEpoch},'
      '"nombre":"Parque Vidal","ciudad":"Santa Clara"}}',
};

/// Dice la ciudad de verdad de cada punto.
class _Geo extends GeoFalso {
  static String _ciudad(LatLng p) =>
      p.latitude < 21 ? 'Santiago de Cuba' : 'Santa Clara';

  @override
  Future<Lugar?> inverso(LatLng punto) async {
    lugar = Lugar(ciudad: _ciudad(punto), direccion: 'Calle Enramadas');
    return super.inverso(punto);
  }

  @override
  Future<String?> ciudadSinRed(LatLng punto) async => _ciudad(punto);
}

GpsFalso _frio() => GpsFalso(fallo: sinPosicion);

Finder _k(String clave) => find.byKey(Key(clave));
final _boton = _k('centrar-mapa');
final _anillo = _k('anillo-buscando');

Future<void> _tocar(WidgetTester tester, String clave) async {
  await tester.ensureVisible(_k(clave));
  await tester.pumpAndSettle();
  await tester.tap(_k(clave));
  await tester.pumpAndSettle();
}

double _latitud(WidgetTester tester) => tester
    .widget<FlutterMap>(find.byType(FlutterMap))
    .mapController!
    .camera
    .center
    .latitude;

void main() {
  // Con la letra de las pruebas, más ancha, no se sabe si cabe.
  setUpAll(letraReal);
  Future<void> cliente(
    WidgetTester tester,
    GpsFalso gps, {
    CercaniaFalsa? cercania,
    PerfilFalso? perfil,
    PedidosFalso? pedidos,
    GeoFalso? geo,
    Map<String, Object> memoria = const {},
    double escala = 1,
    bool quieto = true,
  }) async {
    movil(tester);
    if (quieto) sinAnimaciones(tester);
    await arrancar(
      tester,
      AuthFalso(conSesion: AuthFalso.yunior),
      gps: gps,
      cercania: cercania,
      perfil: perfil,
      pedidos: pedidos,
      geo: geo,
      memoria: memoria,
      escalaTexto: escala,
    );
  }

  group('el botón de ubicarse', () {
    testWidgets('gira desde el principio, también sin red, y se para', (
      tester,
    ) async {
      final gps = GpsFalso()..espera = Completer<void>();
      await cliente(tester, gps, cercania: CercaniaFalsa()..sinRed = true);
      expect(_anillo, findsOneWidget);
      expect(
        find.descendant(
          of: _boton,
          matching: find.byIcon(Icons.location_searching),
        ),
        findsOneWidget,
      );
      expect(find.text('Buscando tu ubicación…'), findsWidgets);
      gps.espera!.complete();
      await tester.pumpAndSettle();
      expect(_anillo, findsNothing);
      expect(
        find.descendant(of: _boton, matching: find.byIcon(Icons.my_location)),
        findsOneWidget,
      );
    });

    testWidgets('con una tarjeta abierta también, y se lee bien', (
      tester,
    ) async {
      final lector = tester.ensureSemantics();
      await cliente(tester, _frio(), memoria: _conPunto());
      await tocarMapa(tester);
      expect(_k('tarjeta-punto'), findsOneWidget);
      expect(_anillo, findsOneWidget);
      expect(_boton.hitTestable(), findsOneWidget);
      expect(find.bySemanticsLabel('Buscando tu ubicación'), findsOneWidget);
      lector.dispose();
    });

    testWidgets('girar no repinta el mapa', (tester) async {
      final gps = _frio();
      movil(tester);
      sinAnimaciones(tester);
      await cliente(tester, gps, memoria: _conPunto());
      // Con las animaciones puestas tiene que girar de verdad.
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures();
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(tester.hasRunningAnimations, isTrue);
      var delMapa = 0;
      var todos = 0;
      debugOnProfilePaint = (r) {
        final de = r.debugCreator;
        if (de is! DebugCreator) return;
        todos++;
        if (de.element.findAncestorWidgetOfExactType<FlutterMap>() != null) {
          delMapa++;
        }
      };
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      debugOnProfilePaint = null;
      expect(todos, greaterThan(0));
      expect(delMapa, 0);
      gps
        ..fallo = null
        ..satelites.add(gps.lectura);
      await tester.pumpAndSettle();
      expect(tester.hasRunningAnimations, isFalse);
    });

    testWidgets('tocarlo mientras busca lo explica y deja elegir', (
      tester,
    ) async {
      await cliente(tester, _frio(), memoria: _conPunto());
      final antes = _latitud(tester);
      await _tocar(tester, 'centrar-mapa');
      expect(find.byType(SnackBar), findsOneWidget);
      expect(_latitud(tester), antes);
      await tester.tap(find.text('Elegir en el mapa'));
      await tester.pumpAndSettle();
      expect(_k('boton-confirmar-ubicacion'), findsOneWidget);
    });

    testWidgets('sin buscar, lee otra vez y al llegar centra en «Tú»', (
      tester,
    ) async {
      final gps = GpsFalso(fallo: _apagada);
      await cliente(tester, gps, geo: _Geo(), memoria: _conPunto());
      // La tarjeta de un lugar no lo impide.
      await tocarMapa(tester);
      gps
        ..fallo = null
        ..lectura = const LecturaGps(LatLng(22.43, -79.93), 12);
      final lecturas = gps.lecturas;
      await _tocar(tester, 'centrar-mapa');
      expect(gps.lecturas, greaterThan(lecturas));
      expect(_latitud(tester), closeTo(22.43, 0.001));
      expect(find.text('Tú'), findsOneWidget);
    });

    testWidgets('con la ubicación apagada, lo dice y lleva a encenderla', (
      tester,
    ) async {
      final gps = GpsFalso(fallo: _apagada);
      await cliente(tester, gps, memoria: _conPunto());
      await _tocar(tester, 'centrar-mapa');
      await tester.tap(
        find.descendant(
          of: find.byType(SnackBar),
          matching: find.text('Encender la ubicación'),
        ),
      );
      await tester.pumpAndSettle();
      expect(gps.ajustesAbiertos, [AjustesGps.ubicacion]);
    });

    testWidgets('en el mapa del conductor', (tester) async {
      movil(tester);
      sinAnimaciones(tester);
      final gps = _frio();
      await arrancar(
        tester,
        AuthFalso(conSesion: AuthFalso.yunior),
        perfil: inicio.conductor(),
        gps: gps,
      );
      expect(_anillo, findsNothing);
      await _tocar(tester, 'boton-centrar');
      expect(_anillo, findsOneWidget);
      gps.satelites.add(_santiago);
      await tester.pumpAndSettle();
      expect(_anillo, findsNothing);
      expect(_latitud(tester), closeTo(_santiago.punto.latitude, 0.01));
    });

    testWidgets('al elegir un punto', (tester) async {
      final gps = _frio();
      await cliente(tester, gps, memoria: _conPunto());
      await irAPedir(tester);
      await _tocar(tester, 'corregir-recogida');
      expect(_anillo, findsOneWidget);
      await _tocar(tester, 'centrar-punto');
      gps.satelites.add(_santiago);
      await tester.pumpAndSettle();
      expect(_latitud(tester), closeTo(_santiago.punto.latitude, 0.001));
    });
  });

  group('buscando satélites', () {
    final titulo = find.text('Buscando tu ubicación…');

    testWidgets('si apagan la ubicación a mitad, sigue sola al encenderla', (
      tester,
    ) async {
      final gps = _frio();
      await cliente(tester, gps, memoria: _conPunto());
      gps.senales.add(SenalGps.apagada);
      await tester.pumpAndSettle();
      expect(_anillo, findsNothing);
      expect(find.text('La ubicación está apagada'), findsOneWidget);
      expect(gps.satelites.hasListener, isTrue);
      await _tocar(tester, 'centrar-mapa');
      expect(find.text('Encender la ubicación'), findsWidgets);
      gps.senales.add(SenalGps.encendida);
      await tester.pumpAndSettle();
      expect(_anillo, findsOneWidget);
      gps.satelites.add(gps.lectura);
      await tester.pumpAndSettle();
      expect(find.text('Tú'), findsOneWidget);
      expect(gps.senales.hasListener, isFalse);
    });

    testWidgets('dice si llega señal, y solo cuando es seguro', (tester) async {
      final gps = _frio();
      await cliente(tester, gps);
      final nada = find.textContaining('Aquí no llega señal de satélites');
      gps.senales.add(SenalGps.sinSatelites);
      await tester.pump(const Duration(seconds: 50));
      expect(nada, findsNothing);
      await tester.pump(const Duration(seconds: 11));
      expect(nada, findsWidgets);
      gps.senales.add(SenalGps.conSatelites);
      await tester.pumpAndSettle();
      expect(nada, findsNothing);
      expect(
        find.textContaining('Ya vemos satélites, falta poco.'),
        findsWidgets,
      );
    });

    testWidgets('«Tu pedido» parte al instante de la posición del inicio', (
      tester,
    ) async {
      final gps = GpsFalso();
      await cliente(tester, gps);
      final antes = gps.lecturas;
      gps.espera = Completer<void>();
      await irAPedir(tester);
      expect(find.text('Calle Independencia 52'), findsOneWidget);
      expect(find.text('Buscando tu posición…'), findsNothing);
      // Se afina por detrás, sin pisar lo que elija a mano.
      expect(gps.lecturas, antes + 1);
      await _tocar(tester, 'corregir-recogida');
      await _tocar(tester, 'boton-usar-punto');
      gps
        ..lectura = const LecturaGps(LatLng(22.43, -79.93), 5)
        ..espera!.complete();
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('recogida-gps')),
        findsOneWidget,
        reason: 'sigue la del mapa',
      );
      expect(titulo, findsNothing);
    });
  });

  group('«Tu punto» no parece el GPS', () {
    testWidgets('arriba manda la búsqueda, y el marcador va apagado', (
      tester,
    ) async {
      await cliente(
        tester,
        _frio(),
        // Sin red tampoco se calla.
        cercania: CercaniaFalsa()..sinRed = true,
        memoria: _conPunto(),
      );
      expect(
        find.descendant(
          of: _k('pildora-problema'),
          matching: find.text('Buscando tu ubicación…'),
        ),
        findsOneWidget,
      );
      expect(find.textContaining('Tu punto: Parque Vidal'), findsNothing);
      final icono = find.descendant(
        of: _k('marcador-punto'),
        matching: find.byIcon(Icons.push_pin),
      );
      expect(
        tester.widget<Icon>(icono).color,
        Paleta.de(tester.element(icono)).tenue,
      );
    });

    testWidgets('las distancias dicen desde dónde', (tester) async {
      await cliente(tester, _frio(), memoria: _conPunto());
      await _tocar(tester, 'cerrar-pista');
      expect(find.textContaining('cerca de tu punto ·'), findsOneWidget);
      await tocarMapa(tester);
      expect(find.textContaining('desde tu punto'), findsOneWidget);
      expect(find.textContaining('de ti'), findsNothing);
    });
  });

  group('un punto de otra sesión', () {
    final viejo = _conPunto(hace: const Duration(hours: 5));

    testWidgets('reciente no pregunta; viejo, una vez', (tester) async {
      await cliente(tester, _frio(), memoria: _conPunto());
      expect(_k('sigues-aqui'), findsNothing);
      await tester.pumpWidget(const SizedBox());

      await cliente(tester, _frio(), memoria: viejo);
      expect(find.text('¿Sigues en Santa Clara?'), findsOneWidget);
      expect(_boton.hitTestable(), findsOneWidget);
      await _tocar(tester, 'si-sigo');
      expect(_k('sigues-aqui'), findsNothing);
      final memoria = await guardado();
      await tester.pumpWidget(const SizedBox());
      await cliente(tester, _frio(), memoria: memoria);
      expect(_k('sigues-aqui'), findsNothing);
    });

    testWidgets('«No» deja decirlo sin internet', (tester) async {
      final perfil = PerfilFalso()
        ..falloGuardar = registroFallido(http.ClientException('sin red'));
      await cliente(
        tester,
        _frio(),
        perfil: perfil,
        cercania: CercaniaFalsa()..sinRed = true,
        geo: _Geo(),
        memoria: viejo,
      );
      await _tocar(tester, 'no-sigo');
      expect(find.text('¿Dónde estás?'), findsOneWidget);
      expect(_k('boton-escribir-calle'), findsOneWidget);
      await _tocar(tester, 'boton-elegir-mapa');
      await _tocar(tester, 'boton-confirmar-ubicacion');
      // Se guarda aquí, y el inicio ya cuenta desde ahí.
      expect(_k('sigues-aqui'), findsNothing);
      expect(_k('marcador-punto'), findsOneWidget);
    });

    testWidgets('no se pide el viaje sin confirmar la recogida', (
      tester,
    ) async {
      final pedidos = PedidosFalso();
      await cliente(tester, _frio(), pedidos: pedidos, memoria: viejo);
      await irAPedir(tester);
      await _tocar(tester, 'boton-pedir-ofertas');
      expect(find.text('Confirma dónde te recogen.'), findsOneWidget);
      expect(pedidos.veces('pedir'), 0);
      await _tocar(tester, 'confirmar-recogida');
      expect(_k('confirmar-recogida'), findsNothing);
      expect(find.text('Confirma dónde te recogen.'), findsNothing);
    });
  });

  test('un pedido a medias de hace horas tampoco sale sin confirmarla', () {
    var ahora = ahoraPrueba;
    Borrador nuevo() => Borrador(
      repositorio: PedidosFalso(),
      nuevoId: () => 'a1',
      ahora: () => ahora,
    );
    final antes = nuevo()
      ..recogerEn(_parque)
      ..irA('Terminal');
    expect(antes.falta, isNull);
    ahora = ahora.add(const Duration(hours: 4));
    // Escribir algo más no la hace nueva.
    final copia = (antes..referencia = 'Portal').aCopia();
    final despues = nuevo()..recuperar(copia);
    for (final b in [antes, despues]) {
      expect(b.falta, 'Confirma dónde te recogen.');
      b.confirmarRecogida();
      expect(b.falta, isNull);
    }
    antes.dispose();
    despues.dispose();
  });

  group('el GPS llega en otra ciudad', () {
    testWidgets('salta a «Tú», avisa y consulta en la nueva', (tester) async {
      final gps = _frio();
      final cercania = CercaniaFalsa();
      final perfil = PerfilFalso();
      await cliente(
        tester,
        gps,
        cercania: cercania,
        perfil: perfil,
        geo: _Geo(),
        memoria: _conPunto(),
      );
      expect(cercania.ultimaCiudad, 'Santa Clara');
      final antes = cercania.consultas;
      gps.satelites.add(_santiago);
      await tester.pumpAndSettle();
      expect(find.text('Estás en Santiago de Cuba.'), findsOneWidget);
      expect(find.text('Tú'), findsOneWidget);
      expect(_latitud(tester), closeTo(_santiago.punto.latitude, 0.001));
      expect(perfil.ciudad, 'Santiago de Cuba');
      expect(cercania.ultimaCiudad, 'Santiago de Cuba');
      expect(cercania.consultas, antes + 1);
      // El punto de Santa Clara ya no cuenta para nada.
      expect(await guardado(), isNot(contains('copia.punto')));
    });

    testWidgets('sin red: se guarda, y se sube al volver', (tester) async {
      final gps = _frio();
      final red = AvisoRedFalso();
      final perfil = PerfilFalso()
        ..falloGuardar = registroFallido(http.ClientException('sin red'));
      final cercania = CercaniaFalsa()..sinRed = true;
      movil(tester);
      sinAnimaciones(tester);
      await arrancar(
        tester,
        AuthFalso(conSesion: AuthFalso.yunior),
        gps: gps,
        cercania: cercania,
        perfil: perfil,
        geo: _Geo(),
        red: red,
        memoria: _conPunto(),
      );
      gps.satelites.add(_santiago);
      await tester.pumpAndSettle();
      expect(find.text('Estás en Santiago de Cuba.'), findsOneWidget);
      expect(find.text('Tú'), findsOneWidget);
      expect(cercania.ultimaCiudad, 'Santiago de Cuba');
      expect(perfil.ciudad, 'Santa Clara');

      perfil.falloGuardar = null;
      cercania.sinRed = false;
      red.avisar();
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(perfil.ciudad, 'Santiago de Cuba');
    });

    testWidgets('reabrir sin red no vuelve a la ciudad de antes', (
      tester,
    ) async {
      final perfil = PerfilFalso()
        ..falloGuardar = registroFallido(http.ClientException('sin red'));
      final cercania = CercaniaFalsa();
      await cliente(
        tester,
        GpsFalso()..lectura = _santiago,
        perfil: perfil,
        cercania: cercania,
        geo: _Geo(),
      );
      expect(cercania.ultimaCiudad, 'Santiago de Cuba');
      final memoria = await guardado();
      await tester.pumpWidget(const SizedBox());
      final otra = CercaniaFalsa();
      await cliente(
        tester,
        GpsFalso()..lectura = _santiago,
        perfil: perfil,
        cercania: otra,
        geo: _Geo(),
        memoria: memoria,
      );
      expect(otra.ultimaCiudad, 'Santiago de Cuba');
      perfil.falloGuardar = null;
      await tester.pump(const Duration(minutes: 3));
      await tester.pumpAndSettle();
      expect(perfil.ciudad, 'Santiago de Cuba');
    });

    testWidgets('en la misma ciudad no se pregunta a nadie', (tester) async {
      final geo = _Geo();
      await cliente(tester, GpsFalso(), geo: geo);
      expect(geo.consultas, 0);
      expect(find.textContaining('Estás en'), findsNothing);
    });

    testWidgets('el conductor, al ponerse disponible', (tester) async {
      movil(tester);
      final perfil = inicio.conductor();
      await arrancar(
        tester,
        AuthFalso(conSesion: AuthFalso.yunior),
        perfil: perfil,
        geo: _Geo(),
        gps: GpsFalso()..lectura = _santiago,
      );
      await _tocar(tester, 'interruptor-disponible');
      expect(perfil.disponible, isTrue);
      expect(perfil.ciudad, 'Santiago de Cuba');
      expect(find.text('Estás en Santiago de Cuba.'), findsOneWidget);
    });
  });

  for (final escala in [1.4, 2.0]) {
    testWidgets('cabe con la letra al ${escala * 100} %', (tester) async {
      await cliente(
        tester,
        _frio(),
        memoria: _conPunto(hace: const Duration(hours: 5)),
        escala: escala,
      );
      expect(tester.takeException(), isNull);
      expect(_k('boton-pedir').hitTestable(), findsOneWidget);
      expect(_boton.hitTestable(), findsOneWidget);
      await _tocar(tester, 'centrar-mapa');
      expect(tester.takeException(), isNull);
      await irAPedir(tester);
      expect(tester.takeException(), isNull);
      await _tocar(tester, 'confirmar-recogida');
      expect(tester.takeException(), isNull);
    });
  }
}
