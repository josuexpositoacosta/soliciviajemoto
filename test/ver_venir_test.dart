import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/core/mapa/deslizar.dart';
import 'package:soliciviajemoto/core/mapa/mapa_cuba.dart';
import 'package:soliciviajemoto/core/mapa/trazo.dart';
import 'package:soliciviajemoto/features/pedidos/formato.dart';
import 'package:soliciviajemoto/features/pedidos/pedido.dart';
import 'package:soliciviajemoto/features/pedidos/pedidos_repositorio.dart';
import 'package:soliciviajemoto/features/pedidos/pedidos_supabase.dart';

import 'falsos.dart';
import 'ofertas_test.dart' show oferta;
import 'pedido_sin_red_test.dart' show clave;
import 'pedidos_falso.dart';
import 'pedir_test.dart' show tocar;
import 'viaje_test.dart' show enViaje;

const recogida = LatLng(22.4067, -79.9647);

/// A 1,1 km de la recogida.
const lejos = LatLng(22.4167, -79.9647);
const cerca = LatLng(22.4100, -79.9647);

final marcador = find.byKey(const Key('conductor-viene'));

/// Cuándo se le vio.
String? detalle(WidgetTester tester) => texto(tester, 'estado-detalle');

String? texto(WidgetTester tester, String clave) =>
    tester.widget<Text>(find.byKey(Key(clave))).data;

TrazoMapa? trazo(WidgetTester tester) =>
    tester.widget<MapaCuba>(find.byType(MapaCuba)).trazo?.value;

MapCamera camara(WidgetTester tester) =>
    tester.widget<FlutterMap>(find.byType(FlutterMap)).mapController!.camera;

/// Con el viaje abierto y el conductor visto hace 90 s en [lejos].
Future<(PedidosFalso, AvisosFalsos)> viniendo(
  WidgetTester tester, {
  double escala = 1,
  RutasFalsas? rutas,
}) async {
  final avisos = AvisosFalsos();
  final pedidos = await enViaje(
    tester,
    avisos: avisos,
    escala: escala,
    rutas: rutas,
  );
  pedidos.posiciones['s1'] = const PosicionLeida(lejos, Duration(seconds: 90));
  avisos.emitir(const Aviso(TipoAviso.conectado));
  await tester.pumpAndSettle();
  return (pedidos, avisos);
}

void main() {
  testWidgets('se ve dónde está, a cuánto y desde cuándo; el tiempo corre', (
    tester,
  ) async {
    movil(tester);
    final (pedidos, _) = await viniendo(tester);
    expect(marcador, findsOneWidget);
    expect(find.text('hace 1 min'), findsOneWidget);
    expect(detalle(tester), 'Visto hace 1 min');
    // Por las calles: minutos, metros y a qué hora.
    expect(texto(tester, 'estado-titulo'), 'Llega en 4 min');
    expect(texto(tester, 'camino-detalle'), startsWith('a 1,1 km · a la'));
    expect(trazo(tester)!.recta, isFalse);
    expect(
      find.bySemanticsLabel(RegExp('Yunior.*a 1,1 km de la recogida')),
      findsOneWidget,
    );
    final antes = pedidos.llamadas.length;
    await tester.pump(const Duration(minutes: 2));
    await tester.pump();
    expect(find.text('hace 3 min'), findsOneWidget);
    expect(pedidos.llamadas.length, antes);
  });

  testWidgets('un aviso lo mueve deslizándose y sin consultar', (tester) async {
    movil(tester);
    final (pedidos, avisos) = await viniendo(tester);
    final antes = pedidos.llamadas.length;
    avisos.emitir(const Aviso(TipoAviso.posicion, 's1', cerca));
    await tester.pump();
    await tester.pump();
    final desliza = find.descendant(
      of: find.byType(Deslizar),
      matching: find.byType(Transform),
    );
    double falta() =>
        tester.widget<Transform>(desliza.first).transform.getTranslation().y;
    // Va hacia el sur: empieza más arriba que su punto.
    final alPrincipio = falta();
    expect(alPrincipio, lessThan(-1));
    await tester.pump(Deslizar.duracion ~/ 2);
    expect(falta(), greaterThan(alPrincipio));
    await tester.pumpAndSettle();
    expect(falta(), 0);
    expect(find.text('ahora mismo'), findsOneWidget);
    expect(pedidos.llamadas.length, antes);
  });

  testWidgets('si puso su punto a mano se dice, hasta que llegue uno del GPS', (
    tester,
  ) async {
    movil(tester);
    final (pedidos, avisos) = await viniendo(tester);
    expect(find.text(textoAMano), findsNothing);
    // Por la consulta.
    pedidos.posiciones['s1'] = const PosicionLeida(
      lejos,
      Duration(seconds: 90),
      aMano: true,
    );
    avisos.emitir(const Aviso(TipoAviso.conectado));
    await tester.pumpAndSettle();
    expect(find.text(textoAMano), findsOneWidget);
    expect(detalle(tester), 'Visto hace 1 min');
    expect(tester.takeException(), isNull);
    // En vivo, lo dice cada aviso.
    Future<void> avisa(Map<String, dynamic> datos) async {
      avisos.emitir(
        avisoDe(TipoAviso.posicion, {
          'payload': {
            'solicitud': 's1',
            'lat': 22.41,
            'lon': -79.9647,
            ...datos,
          },
        }),
      );
      await tester.pumpAndSettle();
    }

    await avisa({});
    expect(find.text(textoAMano), findsNothing);
    await avisa({'mano': true});
    expect(find.text(textoAMano), findsOneWidget);
    await avisa({});
    expect(find.text(textoAMano), findsNothing);
  });

  testWidgets('el aviso de otro viaje no lo mueve', (tester) async {
    movil(tester);
    final (_, avisos) = await viniendo(tester);
    avisos.emitir(const Aviso(TipoAviso.posicion, 'otro', cerca));
    await tester.pumpAndSettle();
    expect(detalle(tester), 'Visto hace 1 min');
    expect(texto(tester, 'estado-titulo'), 'Llega en 4 min');
  });

  testWidgets('se encuadran él y la recogida; si mueves el mapa, mandas tú', (
    tester,
  ) async {
    movil(tester);
    final (_, avisos) = await viniendo(tester);
    void seVen(LatLng p) =>
        expect(camara(tester).visibleBounds.contains(p), isTrue);
    seVen(lejos);
    seVen(recogida);
    // Se aleja: se sigue viendo.
    const masLejos = LatLng(22.4467, -79.9647);
    avisos.emitir(const Aviso(TipoAviso.posicion, 's1', masLejos));
    await tester.pumpAndSettle();
    seVen(masLejos);
    seVen(recogida);

    await tester.dragFrom(const Offset(180, 250), const Offset(0, 60));
    await tester.pumpAndSettle();
    final centro = camara(tester).center;
    avisos.emitir(const Aviso(TipoAviso.posicion, 's1', cerca));
    await tester.pumpAndSettle();
    expect(camara(tester).center, centro);
    await tocar(tester, 'boton-centrar');
    expect(camara(tester).center, isNot(centro));
    seVen(cerca);
    seVen(recogida);
  });

  testWidgets('sin avisos en vivo, una consulta por minuto lo trae', (
    tester,
  ) async {
    movil(tester);
    final avisos = AvisosFalsos()..conecta = false;
    final pedidos = await enViaje(tester, avisos: avisos);
    expect(marcador, findsNothing);
    pedidos.posiciones['s1'] = const PosicionLeida(lejos, Duration.zero);
    final antes = pedidos.veces('solicitud');
    await tester.pump(const Duration(seconds: 61));
    await tester.pumpAndSettle();
    expect(pedidos.veces('solicitud'), antes + 1);
    expect(marcador, findsOneWidget);
  });

  testWidgets('al llegar deja de verse, y no vuelve con un aviso tardío', (
    tester,
  ) async {
    movil(tester);
    final (pedidos, avisos) = await viniendo(tester);
    pedidos.llegar('s1', tester.binding.clock.now());
    avisos.emitir(const Aviso(TipoAviso.viaje, 's1'));
    await tester.pumpAndSettle();
    expect(find.text('Yunior ya llegó'), findsOneWidget);
    expect(marcador, findsNothing);
    avisos.emitir(const Aviso(TipoAviso.posicion, 's1', cerca));
    await tester.pumpAndSettle();
    expect(marcador, findsNothing);
    expect((await guardado())[clave].toString(), isNot(contains('"hora":')));
  });

  testWidgets('sin red, al reabrir, lo último visto con su hora', (
    tester,
  ) async {
    movil(tester);
    await viniendo(tester);
    final memoria = await guardado();
    await tester.pumpWidget(const SizedBox());
    await arrancar(
      tester,
      AuthFalso(conSesion: AuthFalso.yunior),
      pedidos: PedidosFalso()..fallos['enCurso'] = [sinRed, sinRed, sinRed],
      avisos: AvisosFalsos()..conecta = false,
      memoria: memoria,
    );
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpAndSettle();
    await tocar(tester, 'pedido-en-curso');
    expect(marcador, findsOneWidget);
    expect(detalle(tester), startsWith('Visto a la'));
    // De entonces: ni camino, ni minutos, ni hora de llegada.
    expect(trazo(tester), isNull);
    expect(texto(tester, 'estado-titulo'), 'Yunior va por ti');
    expect(texto(tester, 'camino-detalle'), 'Estaba a 1,1 km de la recogida');
  });

  testWidgets('de hace más de 2 h ya no se enseña', (tester) async {
    movil(tester);
    await viniendo(tester);
    await tester.pump(const Duration(hours: 2, minutes: 1));
    await tester.pump();
    expect(marcador, findsNothing);
    expect(find.byKey(const Key('camino-detalle')), findsNothing);
    expect(trazo(tester), isNull);
  });

  testWidgets('avanza por el camino sin recalcular ni repintar el mapa', (
    tester,
  ) async {
    movil(tester);
    final (pedidos, avisos) = await viniendo(tester);
    final todo = trazo(tester)!.todo;
    final antes = pedidos.llamadas.length;
    avisos.emitir(const Aviso(TipoAviso.posicion, 's1', cerca));
    await tester.pumpAndSettle();
    expect(texto(tester, 'camino-detalle'), startsWith('a 370 m · a la'));
    expect(trazo(tester)!.todo, same(todo));
    expect(trazo(tester)!.falta.first, cerca);
    expect(pedidos.llamadas.length, antes);
  });

  testWidgets('sin camino en el mapa dice «en línea recta» y no la hora', (
    tester,
  ) async {
    movil(tester);
    await viniendo(tester, rutas: RutasFalsas()..sinCamino = true);
    expect(texto(tester, 'estado-titulo'), 'Yunior va por ti');
    expect(texto(tester, 'camino-detalle'), 'a 1,1 km en línea recta');
    expect(trazo(tester)!.recta, isTrue);
  });

  testWidgets('visto hace más de 12 min: sin camino ni hora', (tester) async {
    movil(tester);
    await viniendo(tester);
    await tester.pump(const Duration(minutes: 13));
    await tester.pumpAndSettle();
    expect(marcador, findsOneWidget);
    expect(trazo(tester), isNull);
    expect(texto(tester, 'camino-detalle'), startsWith('Estaba a 1,1 km'));
  });

  testWidgets('programado para mañana: dice desde cuándo lo verá', (
    tester,
  ) async {
    movil(tester);
    final hora = tester.binding.clock.now().add(const Duration(days: 1));
    final pedidos = PedidosFalso();
    final s = Solicitud(
      id: 's1',
      estado: EstadoSolicitud.asignada,
      caducaEn: hora,
      hora: hora,
    );
    pedidos.solicitudes['s1'] = s;
    pedidos.viajes['s1'] = pedidos.viajeCon(oferta('o1', 150), s);
    await arrancar(
      tester,
      AuthFalso(conSesion: AuthFalso.yunior),
      pedidos: pedidos,
    );
    await tocar(tester, 'pedido-en-curso');
    expect(marcador, findsNothing);
    expect(
      find.byKey(const Key('lo-veras-venir'), skipOffstage: false),
      findsOneWidget,
    );
  });

  test('el aviso trae el punto; los demás avisos, no', () {
    expect(
      puntoDe({
        'event': 'posicion',
        'payload': {'solicitud': 's1', 'lat': 22, 'lon': -79.95},
      }),
      const LatLng(22, -79.95),
    );
    expect(
      puntoDe({
        'payload': {'solicitud': 's1'},
      }),
      isNull,
    );
  });

  test('la posición leída y la guardada aguantan la ida y la vuelta', () {
    final s = Solicitud.desde({
      'id': 's1',
      'estado': 'asignada',
      'caduca_en': '2026-12-22T15:00:00Z',
      'conductor_en': {'lat': 22.4, 'lon': -79.95, 'hace_s': 90},
    });
    expect(s.conductor!.punto, const LatLng(22.4, -79.95));
    expect(s.conductor!.hace, const Duration(seconds: 90));
    // La solicitud no lo guarda: caduca por su cuenta.
    expect(s.aMapa().keys, isNot(contains('conductor_en')));

    final visto = ConductorVisto(cerca, DateTime.utc(2026, 12, 22, 15));
    expect(ConductorVisto.desde(visto.aMapa()).aMapa(), visto.aMapa());
    // Un servidor o una copia de antes no dicen si lo puso a mano.
    expect((s.conductor!.aMano, visto.aMano), (false, false));
    final puesto = ConductorVisto(cerca, visto.hora, aMano: true);
    expect(ConductorVisto.desde(puesto.aMapa()).aMano, isTrue);
    // Con el reloj atrasado después, no sale «hace -5 min».
    expect(visto.edad(DateTime.utc(2026, 12, 22, 14, 55)), Duration.zero);
  });

  test('«a la 1:05» y «a las 15:04»', () {
    expect(aLasTexto(DateTime(2026, 12, 22, 15, 4), de24: true), 'a las 15:04');
    expect(
      aLasTexto(DateTime(2026, 12, 22, 13, 5), de24: false),
      startsWith('a la 1:05'),
    );
  });

  for (final tema in Brightness.values) {
    for (final (escala, ancho, alto) in [
      (1.0, 360.0, 640.0),
      (1.4, 360.0, 640.0),
      (2.0, 360.0, 780.0),
      (1.4, 780.0, 360.0),
      (2.0, 780.0, 360.0),
    ]) {
      testWidgets(
        'viniendo cabe: letra ${(escala * 100).round()} %, ${ancho.round()} × ${alto.round()}, ${tema.name}',
        (tester) async {
          movil(tester, alto: alto, ancho: ancho);
          tester.platformDispatcher.platformBrightnessTestValue = tema;
          addTearDown(
            tester.platformDispatcher.clearPlatformBrightnessTestValue,
          );
          await viniendo(tester, escala: escala);
          expect(tester.takeException(), isNull);
          expect(marcador, findsOneWidget);
          // Cuándo llega, siempre a la vista.
          expect(
            find.byKey(const Key('estado-viaje')).hitTestable(),
            findsOneWidget,
          );
          expect(detalle(tester), 'Visto hace 1 min');
          expect(
            find.byKey(const Key('boton-centrar')).hitTestable(),
            findsOneWidget,
          );
        },
      );
    }
  }
}
