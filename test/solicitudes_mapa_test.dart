import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/features/pedidos/pedido.dart';
import 'package:soliciviajemoto/features/pedidos/pedidos_repositorio.dart';

import 'conductor_test.dart' show conductor, deslizar;
import 'falsos.dart';
import 'inicio_test.dart' as inicio;
import 'pedidos_falso.dart';
import 'pedir_test.dart' show tocar;

const cerca = LatLng(22.4100, -79.9605);
const lejos = LatLng(22.4400, -79.9900);

/// Siempre un objeto nuevo, como en cada refresco.
SolicitudCercana solicitud(String id, LatLng recogida, {DateTime? hora}) =>
    SolicitudCercana(
      id: id,
      distancia: 400,
      caducaEn: DateTime(2100),
      referencia: 'Portal de $id',
      destino: 'Destino de $id',
      nota: 'Llevo una maleta grande y una caja',
      hora: hora,
      recogida: recogida,
      destinoPunto: const LatLng(22.3700, -79.9605),
    );

Finder clave(String k) => find.byKey(Key(k));

/// Lo que pasa pocas veces también tiene que caber, con su botón a la vista.
void _pocasVeces(Brightness tema, double escala, double alto) {
  Future<void> abrir(
    WidgetTester tester, {
    ServicioTurnoFalso? servicio,
    Map<String, Object> memoria = const {},
    bool disponible = true,
    PedidosFalso? pedidos,
  }) {
    movil(tester, alto: alto);
    tester.platformDispatcher.platformBrightnessTestValue = tema;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    return arrancar(
      tester,
      AuthFalso(conSesion: AuthFalso.yunior),
      perfil: inicio.conductor()..disponible = disponible,
      pedidos: pedidos ?? PedidosFalso(),
      servicio: servicio,
      memoria: memoria,
      escalaTexto: escala,
    );
  }

  final como = 'letra ${(escala * 100).round()} %, ${tema.name}';

  testWidgets('la explicación del aviso cabe: $como', (tester) async {
    await abrir(
      tester,
      servicio: ServicioTurnoFalso()..conNotificaciones = false,
      disponible: false,
    );
    await tocar(tester, 'interruptor-disponible');
    expect(clave('confirmar-si').hitTestable(), findsOneWidget);
    expect(clave('confirmar-no').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('«¿Sigues trabajando?» cabe y al contestar vuelve la de antes: '
      '$como', (tester) async {
    await abrir(
      tester,
      pedidos: PedidosFalso()..cercanas = [solicitud('s1', cerca)],
    );
    await tester.pump(const Duration(hours: 12, minutes: 1));
    await tester.pumpAndSettle();
    expect(clave('aviso-sigues'), findsOneWidget);
    expect(find.text('Llevas 12 horas'), findsOneWidget);
    expect(find.text('Sigo trabajando').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Sigo trabajando'));
    await tester.pumpAndSettle();
    expect(clave('ficha-s1'), findsOneWidget);
  });

  testWidgets('la batería cabe y se puede dejar para luego: $como', (
    tester,
  ) async {
    await abrir(tester, memoria: {'marca.turnoAbierto': 'u1'});
    expect(clave('aviso-cortado'), findsOneWidget);
    expect(find.text('Abrir ajustes').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tocar(tester, 'corte-ahora-no');
    expect(clave('aviso-cortado'), findsNothing);
    expect(clave('sin-solicitudes'), findsOneWidget);
  });
}

void main() {
  for (final tema in Brightness.values) {
    _pocasVeces(tema, 1.4, 640);
    _pocasVeces(tema, 2, 780);
  }

  (LatLng, double) camara(WidgetTester tester) {
    final c = tester
        .widget<FlutterMap>(find.byType(FlutterMap))
        .mapController!
        .camera;
    return (c.center, c.zoom);
  }

  Offset sitio(WidgetTester tester, String id) =>
      tester.getCenter(clave('punto-$id'));

  Future<PedidosFalso> abrir(
    WidgetTester tester,
    List<SolicitudCercana> lista,
  ) async {
    movil(tester);
    final pedidos = PedidosFalso()..cercanas = lista;
    await conductor(tester, pedidos);
    return pedidos;
  }

  Future<void> refrescar(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 61));
    await tester.pumpAndSettle();
  }

  testWidgets('al abrir se ve la primera entera; al pasar, la otra', (
    tester,
  ) async {
    await abrir(tester, [solicitud('s1', cerca), solicitud('s2', lejos)]);
    expect(find.text('1 de 2').hitTestable(), findsOneWidget);
    expect(clave('ficha-s1'), findsOneWidget);
    // En la parte del mapa que no tapan ni «Disponible» ni la hoja.
    void aLaVista(String id) {
      final p = sitio(tester, id);
      final arriba = tester.getBottomLeft(clave('titulo-disponible')).dy;
      expect(p.dx, inInclusiveRange(0, 360), reason: id);
      expect(p.dy, inInclusiveRange(arriba, 420), reason: id);
    }

    aLaVista('s1');
    final primera = camara(tester);
    await tocar(tester, 'solicitud-siguiente');
    expect(clave('ficha-s2'), findsOneWidget);
    expect(camara(tester), isNot(primera));
    aLaVista('s2');
  });

  testWidgets('el refresco no mueve el mapa ni cambia de solicitud', (
    tester,
  ) async {
    final pedidos = await abrir(tester, [
      solicitud('s1', cerca),
      solicitud('s2', lejos),
    ]);
    final abierto = camara(tester);
    await tester.dragFrom(const Offset(180, 200), const Offset(60, 60));
    await tester.pumpAndSettle();
    final movido = camara(tester);
    expect(movido, isNot(abierto));
    // Las mismas en otro orden.
    pedidos.cercanas = [solicitud('s2', lejos), solicitud('s1', cerca)];
    await refrescar(tester);
    expect(pedidos.veces('cercanas'), 2);
    expect(camara(tester), movido);
    expect(clave('ficha-s1'), findsOneWidget);
    expect(find.text('1 de 2'), findsOneWidget);

    await tocar(tester, 'boton-centrar');
    expect(camara(tester), abierto);
  });

  testWidgets('la nueva avisa y espera: ni mapa, ni hoja, ni lista se mueven', (
    tester,
  ) async {
    final pedidos = await abrir(tester, [solicitud('s1', cerca)]);
    final antes = camara(tester);
    final boton = tester.getTopLeft(clave('ofrecer-en-mapa'));
    final punto = sitio(tester, 's1');
    pedidos.cercanas = [solicitud('s2', lejos), solicitud('s1', cerca)];
    await refrescar(tester);
    expect(find.text('Nueva a 400 m · ver'), findsOneWidget);
    expect(clave('ficha-s1'), findsOneWidget);
    expect(tester.getTopLeft(clave('ofrecer-en-mapa')), boton);
    expect(camara(tester), antes);
    expect(sitio(tester, 's1'), punto);
    // Su punto ya está en el mapa.
    expect(clave('punto-s2'), findsOneWidget);

    await tocar(tester, 'ver-nuevas');
    expect(clave('ver-nuevas'), findsNothing);
    expect(clave('ficha-s2'), findsOneWidget);
    expect(find.text('1 de 2'), findsOneWidget);
    expect(camara(tester), isNot(antes));
    expect(pedidos.veces('cercanas'), 2);
  });

  testWidgets('si él pide actualizar, las nuevas entran sin esperar', (
    tester,
  ) async {
    final pedidos = await abrir(tester, [solicitud('s1', cerca)]);
    pedidos.cercanas = [solicitud('s2', lejos), solicitud('s1', cerca)];
    await tocar(tester, 'boton-actualizar-solicitudes');
    expect(clave('ver-nuevas'), findsNothing);
    expect(clave('ficha-s1'), findsOneWidget);
    expect(find.text('2 de 2'), findsOneWidget);
  });

  testWidgets('la lista, a un toque: sin mapa y sin consultar; al abrir otra '
      'vez se sirve una', (tester) async {
    final pedidos = await abrir(tester, [
      for (var i = 0; i < 8; i++) solicitud('s$i', cerca),
    ]);
    await deslizar(tester, 200);
    expect(clave('ficha-s7'), findsOneWidget);
    await tocar(tester, 'ver-lista');
    expect(find.byType(FlutterMap), findsNothing);
    expect(find.text('8 cerca').hitTestable(), findsOneWidget);
    // Sigue la misma.
    expect(clave('solicitud-s7').hitTestable(), findsOneWidget);
    expect(pedidos.veces('cercanas'), 1);
    await tocar(tester, 'ver-mapa');
    expect(find.byType(FlutterMap), findsOneWidget);
    expect(clave('ficha-s7'), findsOneWidget);
    // «Atrás» del teléfono, también.
    await tocar(tester, 'ver-lista');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(clave('ficha-s7'), findsOneWidget);
    await tocar(tester, 'ver-lista');

    // Como si hubiera cerrado bien: sin la pregunta de por qué se cortó.
    final memoria = await guardado()
      ..remove('marca.turnoAbierto');
    await tester.pumpWidget(const SizedBox());
    await conductor(
      tester,
      PedidosFalso()..cercanas = [solicitud('s1', cerca)],
      memoria: memoria,
    );
    expect(clave('ficha-s1'), findsOneWidget);
  });

  testWidgets('con otra pantalla encima se suelta el mapa y vuelve donde '
      'estaba; en otra pestaña se queda', (tester) async {
    await abrir(tester, [solicitud('s1', cerca), solicitud('s2', lejos)]);
    await tocar(tester, 'solicitud-siguiente');
    final antes = camara(tester);
    final todos = find.byType(FlutterMap, skipOffstage: false);
    await tocar(tester, 'destino-2');
    expect(todos, findsOneWidget);
    await tocar(tester, 'destino-0');
    await tocar(tester, 'ofrecer-en-mapa');
    // Solo el pequeño de la oferta.
    expect(todos, findsOneWidget);
    await tocar(tester, 'boton-volver');
    expect(clave('ficha-s2'), findsOneWidget);
    expect(camara(tester), antes);
  });

  testWidgets('sin red: lo dice, conserva lo que había y deja reintentar', (
    tester,
  ) async {
    final pedidos = await abrir(tester, [solicitud('s1', cerca)]);
    pedidos.fallos['cercanas'] = [sinRed];
    await tocar(tester, 'boton-actualizar-solicitudes');
    expect(clave('sin-conexion').hitTestable(), findsOneWidget);
    expect(clave('ficha-s1'), findsOneWidget);
    expect(clave('fallo-solicitudes'), findsOneWidget);
    await tocar(tester, 'boton-actualizar-solicitudes');
    expect(clave('sin-conexion'), findsNothing);
  });

  testWidgets('sin red desde el principio: «Reintentar» las trae', (
    tester,
  ) async {
    movil(tester);
    final pedidos = PedidosFalso()
      ..cercanas = [solicitud('s1', cerca)]
      ..fallos['cercanas'] = [sinRed];
    await conductor(tester, pedidos);
    expect(find.text('No podemos traer solicitudes'), findsOneWidget);
    expect(find.text('Reintentar'), findsOneWidget);
    await tocar(tester, 'boton-actualizar-solicitudes');
    expect(clave('ficha-s1'), findsOneWidget);
  });

  testWidgets('no disponible: un solo control, y el mapa sin «Tú»', (
    tester,
  ) async {
    movil(tester);
    final pedidos = PedidosFalso()..cercanas = [solicitud('s1', cerca)];
    await conductor(tester, pedidos, disponible: false);
    expect(find.byType(Switch), findsNothing);
    expect(find.text('Ponerme disponible'), findsOneWidget);
    expect(find.byType(FlutterMap), findsOneWidget);
    expect(find.bySemanticsLabel('Tú'), findsNothing);
    await tocar(tester, 'interruptor-disponible');
    expect(find.byType(Switch), findsOneWidget);
    expect(find.text('Ponerme disponible'), findsNothing);
    expect(find.bySemanticsLabel('Tú'), findsOneWidget);
    expect(clave('ficha-s1'), findsOneWidget);
  });

  testWidgets('con un viaje en marcha manda él; las demás, en la lista', (
    tester,
  ) async {
    movil(tester);
    final pedidos = PedidosFalso(reloj: tester.binding.clock.now)
      ..cercanas = [solicitud('s1', cerca), solicitud('s2', lejos)]
      ..asignarme('s1');
    await conductor(tester, pedidos);
    expect(find.text('Tu viaje con Ana'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('Paso 1 de 3')), findsOneWidget);
    expect(clave('punto-s2'), findsNothing);
    expect(find.text('1 solicitud cerca'), findsOneWidget);
    await tocar(tester, 'ver-lista');
    expect(clave('solicitud-s2'), findsOneWidget);
    expect(clave('viaje-s1').hitTestable(), findsOneWidget);
  });

  testWidgets('mientras dice que le eligieron, su posición se sigue mandando', (
    tester,
  ) async {
    movil(tester);
    final avisos = AvisosFalsos();
    final servicio = ServicioTurnoFalso();
    final pedidos = PedidosFalso()..cercanas = [solicitud('s1', cerca)];
    await arrancar(
      tester,
      AuthFalso(conSesion: AuthFalso.yunior),
      perfil: inicio.conductor()..disponible = true,
      pedidos: pedidos,
      avisos: avisos,
      servicio: servicio,
    );
    pedidos.asignarme('s1');
    avisos.emitir(const Aviso(TipoAviso.viaje, 's1'));
    await tester.pumpAndSettle();
    expect(clave('te-eligieron'), findsOneWidget);
    expect(servicio.enMarcha, isTrue);
    expect(servicio.empezados, 1);
  });

  testWidgets('un viaje para luego no tapa las solicitudes', (tester) async {
    movil(tester);
    final hora = tester.binding.clock.now().add(const Duration(hours: 5));
    final pedidos = PedidosFalso()
      ..cercanas = [solicitud('s1', cerca, hora: hora), solicitud('s2', lejos)]
      ..asignarme('s1');
    await conductor(tester, pedidos);
    expect(find.text('Viaje con Ana'), findsOneWidget);
    expect(clave('ofrecer-en-mapa').hitTestable(), findsOneWidget);
  });

  testWidgets(
    'el cliente cancela: la noticia va sobre el mapa hasta quitarla',
    (tester) async {
      movil(tester);
      final avisos = AvisosFalsos();
      final pedidos = PedidosFalso()
        ..cercanas = [solicitud('s1', cerca), solicitud('s2', lejos)]
        ..asignarme('s1');
      await conductor(tester, pedidos, avisos: avisos);
      pedidos.viajes.clear();
      avisos.emitir(const Aviso(TipoAviso.viaje, 's1'));
      await tester.pumpAndSettle();
      expect(clave('noticia-conductor').hitTestable(), findsOneWidget);
      expect(clave('ficha-s2'), findsOneWidget);
      await tocar(tester, 'quitar-noticia');
      expect(clave('noticia-conductor'), findsNothing);
    },
  );

  for (final tema in Brightness.values) {
    for (final (escala, ancho, alto) in [
      (1.0, 360.0, 640.0),
      (1.4, 360.0, 640.0),
      (2.0, 360.0, 780.0),
      (1.0, 780.0, 360.0),
      (2.0, 780.0, 360.0),
    ]) {
      testWidgets(
        '«Disponible» y el botón principal, siempre a la vista: letra '
        '${(escala * 100).round()} %, ${ancho.round()} × ${alto.round()}, ${tema.name}',
        (tester) async {
          movil(tester, alto: alto, ancho: ancho);
          tester.platformDispatcher.platformBrightnessTestValue = tema;
          addTearDown(
            tester.platformDispatcher.clearPlatformBrightnessTestValue,
          );
          final vertical = alto > ancho;
          final pedidos = PedidosFalso();
          await conductor(tester, pedidos, escala: escala, disponible: false);
          expect(tester.takeException(), isNull);
          if (vertical) {
            expect(clave('interruptor-disponible').hitTestable(), findsOne);
          }
          await tocar(tester, 'interruptor-disponible');
          expect(clave('sin-solicitudes'), findsOneWidget);
          expect(tester.takeException(), isNull);

          pedidos.cercanas = [solicitud('s1', cerca)];
          await refrescar(tester);
          pedidos.cercanas = [
            solicitud('s1', cerca),
            solicitud('s2', lejos, hora: DateTime(2100, 1, 1, 15, 30)),
          ];
          await refrescar(tester);
          expect(tester.takeException(), isNull);
          if (vertical) {
            expect(clave('interruptor-disponible').hitTestable(), findsOne);
            expect(clave('ofrecer-en-mapa').hitTestable(), findsOneWidget);
            expect(clave('ver-nuevas').hitTestable(), findsOneWidget);
            // Con la hoja subida del todo, también.
            if (clave('asa-hoja').evaluate().isNotEmpty) {
              await tester.fling(clave('asa-hoja'), const Offset(0, -500), 900);
              await tester.pumpAndSettle();
              expect(clave('interruptor-disponible').hitTestable(), findsOne);
              expect(clave('ofrecer-en-mapa').hitTestable(), findsOneWidget);
              expect(tester.takeException(), isNull);
              await tester.fling(clave('asa-hoja'), const Offset(0, 500), 900);
              await tester.pumpAndSettle();
            }
          }
          await tocar(tester, 'ver-nuevas');
          for (final k in [
            'ofrecer-en-mapa',
            'ver-lista',
            'solicitud-siguiente',
            'punto-s2',
            'boton-centrar',
            'boton-actualizar-solicitudes',
          ]) {
            expect(
              tester.getSize(clave(k)).height,
              greaterThanOrEqualTo(48),
              reason: k,
            );
          }
          await tocar(tester, 'ver-lista');
          expect(tester.takeException(), isNull);
          expect(clave('solicitud-s2').hitTestable(), findsOneWidget);
          // Tumbado, la cabecera se desplaza con la lista.
          await tester.drag(clave('lista-solicitudes'), const Offset(0, 2000));
          await tester.pumpAndSettle();
          expect(tester.getSize(clave('ver-mapa')).height, 48);
          await tocar(tester, 'ver-mapa');
          await tocar(tester, 'interruptor-disponible');
          expect(find.text('Ahora no te ven'), findsOneWidget);
          expect(tester.takeException(), isNull);
        },
      );
    }
  }
}
