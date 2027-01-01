import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soliciviajemoto/features/pedidos/ofertar_pantalla.dart';
import 'package:soliciviajemoto/features/pedidos/pedido.dart';
import 'package:soliciviajemoto/features/pedidos/pedidos_repositorio.dart';

import 'archivo_falso.dart';
import 'falsos.dart';
import 'inicio_test.dart' as inicio;
import 'ofertas_test.dart' show plano;
import 'pedidos_falso.dart';
import 'pedir_test.dart' show tocar;

SolicitudCercana cercana(
  String id, {
  MiOferta? oferta,
  DateTime? hora,
  String? nota,
}) => SolicitudCercana(
  id: id,
  distancia: 400,
  caducaEn: DateTime(2100),
  referencia: 'Frente a la farmacia',
  destino: 'Hospital Arnaldo Milián',
  nota: nota,
  hora: hora,
  oferta: oferta,
);

MiOferta mia({EstadoOferta estado = EstadoOferta.enviada}) =>
    MiOferta(id: 'o0', estado: estado, precio: 150, moneda: 'CUP', llegaMin: 5);

Future<PerfilFalso> conductor(
  WidgetTester tester,
  PedidosFalso pedidos, {
  AvisosFalsos? avisos,
  TelefonoFalso? telefono,
  GpsFalso? gps,
  RutasFalsas? rutas,
  ArchivoFalso? archivo,
  bool disponible = true,

  /// Abre la lista, si hay solicitudes; si no, se queda en la que se sirve.
  bool lista = false,
  Map<String, Object> memoria = const {},
  double escala = 1,
  AvisoRedFalso? red,
}) async {
  final perfil = inicio.conductor()..disponible = disponible;
  await arrancar(
    tester,
    AuthFalso(conSesion: AuthFalso.yunior),
    perfil: perfil,
    pedidos: pedidos,
    avisos: avisos,
    telefono: telefono,
    gps: gps,
    rutas: rutas,
    archivo: archivo,
    red: red,
    memoria: memoria,
    escalaTexto: escala,
  );
  if (lista) await tocar(tester, 'ver-lista');
  return perfil;
}

/// Desde la lista o desde la que se sirve, hasta la pantalla del precio.
Future<void> darPrecio(WidgetTester tester, String id) async {
  if (find.byKey(const Key('lista-solicitudes')).evaluate().isNotEmpty) {
    await tocar(tester, 'solicitud-$id');
  }
  expect(find.byKey(Key('ficha-$id')), findsOneWidget);
  await tocar(tester, 'ofrecer-en-mapa');
}

/// Desliza la que mira: hacia la izquierda, la siguiente; hacia la derecha, la de antes.
Future<void> deslizar(WidgetTester tester, double cuanto) async {
  await tester.fling(
    find.byWidgetPredicate(
      (w) => switch (w.key) {
        ValueKey<String>(:final value) => value.startsWith('ficha-'),
        _ => false,
      },
    ),
    Offset(cuanto, 0),
    900,
  );
  await tester.pumpAndSettle();
}

void main() {
  group('P10 · solicitudes', () {
    testWidgets(
      'enseña distancia, hora y su oferta, y nada de lo que escribió el cliente',
      (tester) async {
        movil(tester, alto: 1600);
        final pedidos = PedidosFalso()
          ..cercanas = [
            cercana('s1', nota: 'Llevo una maleta'),
            cercana('s2', oferta: mia()),
            cercana('s3', oferta: mia(estado: EstadoOferta.rechazada)),
          ];
        await conductor(tester, pedidos, lista: true);
        expect(find.text('a 400 m'), findsNWidgets(3));
        expect(find.text('Frente a la farmacia'), findsNothing);
        expect(find.text('Llevar a: Lo sabrás si te elige'), findsNWidgets(3));
        expect(find.text('3 cerca'), findsOneWidget);
        expect(find.text('150 CUP · esperando respuesta'), findsOneWidget);
        expect(find.text('150 CUP · rechazado'), findsOneWidget);
        await tocar(tester, 'solicitud-s3');
        expect(find.text('Dar otro precio'), findsOneWidget);
        expect(find.text('3 de 3'), findsOneWidget);
        await tocar(tester, 'solicitud-siguiente');
        expect(find.text('Dar precio'), findsOneWidget);
        expect(find.textContaining('· ahora'), findsOneWidget);
        expect(
          find.text('Llevo una maleta', skipOffstage: false),
          findsNothing,
        );
      },
    );

    testWidgets('sin disponible no consulta; al activarlo, sí', (tester) async {
      movil(tester);
      final pedidos = PedidosFalso()..cercanas = [cercana('s1')];
      await conductor(tester, pedidos, disponible: false);
      await tester.pump(const Duration(minutes: 5));
      expect(pedidos.veces('cercanas'), 0);
      expect(find.text('Ahora no te ven'), findsOneWidget);

      await tocar(tester, 'interruptor-disponible');
      expect(pedidos.veces('cercanas'), 1);
      expect(find.byKey(const Key('ficha-s1')), findsOneWidget);

      await tocar(tester, 'interruptor-disponible');
      expect(find.byKey(const Key('ficha-s1')), findsNothing);
      await tester.pump(const Duration(minutes: 5));
      expect(pedidos.veces('cercanas'), 1);
    });

    testWidgets('cada 60 s, y solo con la lista delante', (tester) async {
      movil(tester);
      final avisos = AvisosFalsos();
      final pedidos = PedidosFalso()..cercanas = [cercana('s1')];
      await conductor(tester, pedidos, lista: true, avisos: avisos);
      expect(pedidos.veces('cercanas'), 1);
      expect(pedidos.veces('viajes'), 1);
      await tester.pump(const Duration(seconds: 61));
      await tester.pumpAndSettle();
      expect(pedidos.veces('cercanas'), 2);
      // En vivo, los viajes no se preguntan.
      expect(pedidos.veces('viajes'), 1);

      // En otra pestaña, nada.
      await tocar(tester, 'destino-2');
      await tester.pump(const Duration(minutes: 5));
      expect(pedidos.veces('cercanas'), 2);
      await tocar(tester, 'destino-0');
      expect(pedidos.veces('cercanas'), 3);

      // Con otra pantalla encima, tampoco.
      await darPrecio(tester, 's1');
      await tester.pump(const Duration(minutes: 5));
      expect(pedidos.veces('cercanas'), 3);
      await tocar(tester, 'boton-volver');
      expect(pedidos.veces('cercanas'), 4);

      // En segundo plano, ni consultas ni canal.
      await plano(tester, delante: false);
      expect(avisos.abiertos, 0);
      await tester.pump(const Duration(minutes: 5));
      expect(pedidos.veces('cercanas'), 4);
      await plano(tester, delante: true);
      expect(avisos.abiertos, 1);
      expect(pedidos.veces('cercanas'), 5);
    });

    testWidgets('«Actualizar» consulta; sin red lo dice y guarda la lista', (
      tester,
    ) async {
      movil(tester);
      final pedidos = PedidosFalso()..cercanas = [cercana('s1')];
      await conductor(tester, pedidos, lista: true);
      pedidos.fallos['cercanas'] = [sinRed];
      await tocar(tester, 'boton-actualizar-solicitudes');
      expect(find.byKey(const Key('fallo-solicitudes')), findsOneWidget);
      expect(find.byKey(const Key('solicitud-s1')), findsOneWidget);
      await tocar(tester, 'boton-actualizar-solicitudes');
      expect(find.byKey(const Key('fallo-solicitudes')), findsNothing);
      expect(pedidos.veces('cercanas'), 3);
    });
  });

  group('P11 · ofrecer', () {
    testWidgets('sube de 10 en 10, envía y se ve en la lista', (tester) async {
      movil(tester);
      final pedidos = PedidosFalso()..cercanas = [cercana('s1')];
      await conductor(
        tester,
        pedidos,
        lista: true,
        memoria: {'oferta_moneda': 'USD', 'oferta_precio': 20.0},
      );
      await darPrecio(tester, 's1');
      // Recuerda la moneda y el último precio; 400 m son unos 3 min.
      expect(find.text('Enviar 20 USD'), findsOneWidget);
      await tocar(tester, 'precio-mas');
      await tocar(tester, 'precio-mas');
      await tocar(tester, 'precio-menos');
      await tocar(tester, 'llego-10');
      await tocar(tester, 'boton-enviar-oferta');
      final o = pedidos.ofertasEnviadas.values.single;
      expect((o.precio, o.moneda, o.llegaMin), (30, 'USD', 10));
      // Se queda diciendo que salió; de ahí, a las demás.
      expect(find.text('Precio enviado'), findsOneWidget);
      expect(find.text('30 USD'), findsOneWidget);
      expect(find.text('Llegas en 10 min'), findsOneWidget);
      await tocar(tester, 'ver-otras-solicitudes');
      expect(find.text('30 USD · esperando respuesta'), findsOneWidget);
    });

    testWidgets('el precio se escribe a mano y sin precio no se envía', (
      tester,
    ) async {
      movil(tester);
      final pedidos = PedidosFalso()..cercanas = [cercana('s1')];
      await conductor(tester, pedidos, lista: true);
      await darPrecio(tester, 's1');
      expect(find.text('Escribe tu precio'), findsOneWidget);
      await tocar(tester, 'boton-enviar-oferta');
      expect(pedidos.veces('enviarOferta'), 0);
      await tester.enterText(find.byKey(const Key('campo-precio')), '175,5');
      await tester.pumpAndSettle();
      await tocar(tester, 'boton-enviar-oferta');
      expect(pedidos.ofertasEnviadas.values.single.precio, 175.5);
    });

    testWidgets('tras un corte, reintentar usa el mismo id', (tester) async {
      movil(tester);
      final pedidos = PedidosFalso()
        ..cercanas = [cercana('s1')]
        ..fallos['enviarOferta'] = [sinRed, sinRed]
        ..guardarAntesDeFallar = true;
      await conductor(
        tester,
        pedidos,
        lista: true,
        memoria: {'oferta_precio': 100.0},
      );
      await darPrecio(tester, 's1');
      await tocar(tester, 'boton-enviar-oferta');
      expect(find.byKey(const Key('error-ofertar')), findsOneWidget);
      expect(find.textContaining('no manda dos precios'), findsOneWidget);
      expect(find.text('Reintentar · 100 CUP'), findsOneWidget);
      // Salir y volver conserva la oferta pendiente.
      await tocar(tester, 'boton-volver');
      await darPrecio(tester, 's1');
      await tocar(tester, 'boton-enviar-oferta');
      await tocar(tester, 'boton-enviar-oferta');
      expect(pedidos.llamadas.where((l) => l.startsWith('enviarOferta')), [
        'enviarOferta p1',
        'enviarOferta p1',
        'enviarOferta p1',
      ]);
      expect(pedidos.ofertasEnviadas, hasLength(1));
      expect(find.text('Precio enviado'), findsOneWidget);
      expect(find.text('100 CUP'), findsOneWidget);
    });

    testWidgets('cambiar el precio, también tras un corte, usa otro id', (
      tester,
    ) async {
      movil(tester);
      final pedidos = PedidosFalso()
        ..cercanas = [cercana('s1', oferta: mia())]
        ..fallos['enviarOferta'] = [sinRed];
      await conductor(tester, pedidos, lista: true);
      await darPrecio(tester, 's1');
      expect(find.text('Precio enviado'), findsOneWidget);
      expect(find.byKey(const Key('campo-precio')), findsNothing);
      await tocar(tester, 'boton-cambiar-oferta');
      // Lo mismo que ya está enviado no se manda otra vez.
      expect(find.text('Precio enviado · 150 CUP'), findsOneWidget);
      await tocar(tester, 'boton-enviar-oferta');
      expect(pedidos.veces('enviarOferta'), 0);

      await tocar(tester, 'precio-mas');
      expect(find.text('Cambiar a 160 CUP'), findsOneWidget);
      await tocar(tester, 'boton-enviar-oferta');
      await tocar(tester, 'precio-mas');
      await tocar(tester, 'boton-enviar-oferta');
      expect(pedidos.llamadas.where((l) => l.startsWith('enviarOferta')), [
        'enviarOferta p1',
        'enviarOferta p2',
      ]);
      expect(find.text('Precio enviado'), findsOneWidget);
      expect(find.text('170 CUP'), findsOneWidget);
    });

    testWidgets('doble toque: una sola oferta', (tester) async {
      movil(tester);
      final pedidos = PedidosFalso()..cercanas = [cercana('s1')];
      await conductor(
        tester,
        pedidos,
        lista: true,
        memoria: {'oferta_precio': 100.0},
      );
      await darPrecio(tester, 's1');
      final freno = pedidos.freno = Completer<void>();
      final boton = find.byKey(const Key('boton-enviar-oferta'));
      await tester.tap(boton);
      await tester.tap(boton, warnIfMissed: false);
      await tester.pump();
      expect(find.text('Enviando 100 CUP…'), findsOneWidget);
      await tester.tap(boton, warnIfMissed: false);
      expect(pedidos.veces('enviarOferta'), 1);
      pedidos.freno = null;
      freno.complete();
      await tester.pumpAndSettle();
      expect(find.text('Precio enviado'), findsOneWidget);
      expect(pedidos.veces('enviarOferta'), 1);
    });

    testWidgets('retirar pregunta y la quita', (tester) async {
      movil(tester);
      final pedidos = PedidosFalso()..cercanas = [cercana('s1', oferta: mia())];
      await conductor(tester, pedidos, lista: true);
      await darPrecio(tester, 's1');
      await tocar(tester, 'boton-retirar');
      await tocar(tester, 'confirmar-si');
      expect(pedidos.ofertasRetiradas, ['o0']);
      expect(find.byKey(const Key('mi-oferta-s1')), findsNothing);
      expect(find.text('Dar precio'), findsOneWidget);
    });

    testWidgets('la solicitud ya no está (PT404): lo dice y refresca', (
      tester,
    ) async {
      movil(tester);
      final pedidos = PedidosFalso()
        ..cercanas = [cercana('s1')]
        ..fallos['enviarOferta'] = [
          const PedidoFallido(
            MotivoFallo.noExiste,
            'Esa solicitud ya no está disponible',
          ),
        ];
      await conductor(
        tester,
        pedidos,
        lista: true,
        memoria: {'oferta_precio': 100.0},
      );
      await darPrecio(tester, 's1');
      pedidos.cercanas = const [];
      await tocar(tester, 'boton-enviar-oferta');
      expect(find.text('Ya no está disponible'), findsOneWidget);
      expect(find.text('Esa solicitud ya no está disponible'), findsOneWidget);
      expect(find.byKey(const Key('boton-enviar-oferta')), findsNothing);
      await tocar(tester, 'boton-volver');
      expect(find.byKey(const Key('ficha-s1')), findsNothing);
      expect(find.byKey(const Key('sin-solicitudes')), findsOneWidget);
    });

    testWidgets('dejar de cambiarla vuelve a la enviada, como estaba', (
      tester,
    ) async {
      movil(tester);
      final pedidos = PedidosFalso()..cercanas = [cercana('s1', oferta: mia())];
      await conductor(tester, pedidos, lista: true);
      await darPrecio(tester, 's1');
      await tocar(tester, 'boton-cambiar-oferta');
      await tocar(tester, 'precio-mas');
      await tocar(tester, 'boton-volver');
      expect(find.text('Precio enviado'), findsOneWidget);
      expect(find.text('150 CUP'), findsOneWidget);
      await tocar(tester, 'boton-volver');
      expect(find.byKey(const Key('ficha-s1')), findsOneWidget);
      expect(pedidos.veces('enviarOferta'), 0);
    });

    testWidgets('precios a un toque y otra moneda; cerrar la hoja la deja', (
      tester,
    ) async {
      movil(tester);
      final pedidos = PedidosFalso()..cercanas = [cercana('s1')];
      await conductor(
        tester,
        pedidos,
        lista: true,
        memoria: {'oferta_precio': 250.0},
      );
      await darPrecio(tester, 's1');
      for (final t in ['200', '300']) {
        expect(find.text(t), findsOneWidget, reason: t);
      }
      await tocar(tester, 'precio-rapido-1');
      expect(find.text('Enviar 300 CUP'), findsOneWidget);

      await tocar(tester, 'moneda');
      await tocar(tester, 'moneda-otra');
      await tester.enterText(find.byKey(const Key('campo-moneda')), 'ca');
      await tester.pumpAndSettle();
      expect(find.text('Son tres letras, por ejemplo CAD.'), findsOneWidget);
      await tocar(tester, 'moneda-lista');
      expect(find.text('¿En qué moneda?'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('campo-moneda')), 'cad');
      await tester.pumpAndSettle();
      await tocar(tester, 'moneda-lista');
      expect(find.text('Enviar 300 CAD'), findsOneWidget);

      await tocar(tester, 'moneda');
      await tocar(tester, 'moneda-USD');
      await tester.tapAt(const Offset(180, 20));
      await tester.pumpAndSettle();
      expect(find.text('Enviar 300 CAD'), findsOneWidget);
    });

    test('los precios rápidos dan un salto redondo', () {
      expect(preciosRapidos(250), [200, 300]);
      expect(preciosRapidos(20), [15, 25]);
      expect(preciosRapidos(1500), [1300, 1700]);
      expect(preciosRapidos(2), isEmpty);
      // Por encima del máximo no se ofrece.
      expect(preciosRapidos(precioMaximo), hasLength(1));
      for (final p in [3.0, 7.5, 99.0, 12345.0]) {
        expect(preciosRapidos(p).first, greaterThan(0));
      }
    });

    test('lee el precio con coma o punto y rechaza lo que no vale', () {
      expect(leerPrecio('150'), 150);
      expect(leerPrecio('1500,50'), 1500.5);
      expect(leerPrecio('0'), isNull);
      expect(leerPrecio('0,001'), isNull);
      expect(leerPrecio('1.500,50'), isNull);
      expect(leerPrecio('10000001'), isNull);
      expect(leerPrecio(''), isNull);
    });
  });

  group('viaje conseguido', () {
    testWidgets('al ser elegido abre el viaje con Llamar y SMS', (
      tester,
    ) async {
      movil(tester);
      final avisos = AvisosFalsos();
      final telefono = TelefonoFalso();
      final pedidos = PedidosFalso()..cercanas = [cercana('s1', oferta: mia())];
      await conductor(tester, pedidos, avisos: avisos, telefono: telefono);
      pedidos.asignarme('s1', telefono: '+53 5 765 4321');
      avisos.emitir(const Aviso(TipoAviso.viaje, 's1'));
      await tester.pumpAndSettle();
      expect(find.text('Ana te eligió'), findsOneWidget);
      expect(find.text('150 CUP'), findsOneWidget);
      await tocar(tester, 'abrir-elegido');
      expect(find.text('Ana Torres'), findsOneWidget);
      expect(find.text('150 CUP'), findsOneWidget);
      await tocar(tester, 'boton-llamar');
      await tocar(tester, 'boton-sms');
      expect(telefono.llamadas, [
        'tel +53 5 765 4321',
        'sms +53 5 765 4321 Hola, soy Yunior, tu conductor de SoliciViajeMoto.',
      ]);
      expect(find.byType(FlutterMap), findsOneWidget);
      await tocar(tester, 'como-llegar');
      expect(telefono.llamadas.last, 'mapa 22.4067,-79.9647 Recogida');
    });

    testWidgets('elegido mientras cambia su oferta: se lo dice y va al viaje', (
      tester,
    ) async {
      movil(tester);
      final avisos = AvisosFalsos();
      final pedidos = PedidosFalso()..cercanas = [cercana('s1', oferta: mia())];
      await conductor(tester, pedidos, avisos: avisos);
      await tocar(tester, 'ofrecer-en-mapa');
      await tocar(tester, 'boton-cambiar-oferta');
      await tocar(tester, 'moneda');
      pedidos.asignarme('s1');
      avisos.emitir(const Aviso(TipoAviso.viaje, 's1'));
      await tester.pumpAndSettle();
      expect(find.text('Ana te eligió'), findsOneWidget);
      await tocar(tester, 'abrir-elegido');
      expect(find.text('Ana Torres'), findsOneWidget);
      // Sin teléfono no hay botones que no hagan nada.
      expect(find.byKey(const Key('sin-telefono')), findsOneWidget);
      expect(find.byKey(const Key('boton-llamar')), findsNothing);
      // Al volver no se abre otra vez.
      await tocar(tester, 'boton-volver');
      expect(find.text('Tu viaje con Ana'), findsOneWidget);
    });

    testWidgets(
      'al abrir la app con un viaje lo enseña, aunque no esté disponible',
      (tester) async {
        movil(tester);
        final pedidos = PedidosFalso()
          ..cercanas = [cercana('s1')]
          ..asignarme('s1');
        // Sin posición, el botón de centrar gira.
        sinAnimaciones(tester);
        await conductor(tester, pedidos, disponible: false);
        await tocar(tester, 'viaje-s1');
        expect(find.text('Ana Torres'), findsOneWidget);
      },
    );

    testWidgets('el cliente cancela: se avisa en la pantalla y en el inicio', (
      tester,
    ) async {
      movil(tester);
      final avisos = AvisosFalsos();
      final pedidos = PedidosFalso()
        ..cercanas = [cercana('s1')]
        ..asignarme('s1');
      await conductor(tester, pedidos, avisos: avisos);
      await tocar(tester, 'viaje-s1');
      pedidos.viajes.clear();
      avisos.emitir(const Aviso(TipoAviso.viaje, 's1'));
      await tester.pumpAndSettle();
      expect(find.textContaining('El viaje con Ana Torres'), findsOneWidget);
      await tocar(tester, 'boton-al-inicio');
      expect(find.byKey(const Key('viaje-s1')), findsNothing);
      expect(find.byKey(const Key('noticia-conductor')), findsNothing);
    });

    testWidgets('sin avisos en vivo, el viaje se descubre al minuto', (
      tester,
    ) async {
      movil(tester);
      final avisos = AvisosFalsos()..conecta = false;
      final pedidos = PedidosFalso()..cercanas = [cercana('s1', oferta: mia())];
      await conductor(tester, pedidos, avisos: avisos);
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(pedidos.veces('viajes'), 1);
      pedidos.asignarme('s1');
      await tester.pump(const Duration(seconds: 60));
      await tester.pumpAndSettle();
      expect(find.text('Ana te eligió'), findsOneWidget);
    });

    for (final (boton, terminado) in [
      ('boton-terminar', true),
      ('boton-cancelar-viaje', false),
    ]) {
      testWidgets('$boton: pregunta, aguanta un corte y vuelve al inicio', (
        tester,
      ) async {
        movil(tester);
        final pedidos = PedidosFalso()
          ..cercanas = [cercana('s1')]
          ..fallos['terminar'] = [sinRed]
          ..fallos['cancelarViaje'] = [sinRed]
          ..asignarme('s1');
        await conductor(tester, pedidos);
        await tocar(tester, 'viaje-s1');
        // «Terminar» está en «Más»; «Cancelar», a la vista.
        if (terminado) await tocar(tester, 'mas-opciones');
        await tocar(tester, boton);
        await tocar(tester, 'confirmar-no');
        expect(find.byKey(const Key('error-viaje')), findsNothing);
        if (terminado) await tocar(tester, 'mas-opciones');
        await tocar(tester, boton);
        await tocar(tester, 'confirmar-si');
        expect(find.byKey(const Key('error-viaje')), findsOneWidget);
        await tocar(tester, 'boton-reintentar');
        expect(pedidos.viajesTerminados, terminado ? ['s1'] : isEmpty);
        expect(pedidos.viajesCancelados, terminado ? isEmpty : ['s1']);
        if (terminado) {
          expect(find.byKey(const Key('viaje-terminado')), findsOneWidget);
          expect(find.text('150 CUP'), findsOneWidget);
          await tocar(tester, 'boton-al-inicio');
        }
        expect(find.byKey(const Key('sin-solicitudes')), findsOneWidget);
        expect(find.byKey(const Key('viaje-s1')), findsNothing);
        // Lo cerró él: no es noticia.
        expect(find.byKey(const Key('noticia-conductor')), findsNothing);
      });
    }
  });

  for (final tema in Brightness.values) {
    for (final (escala, ancho, alto) in [
      (1.0, 360.0, 640.0),
      (1.4, 360.0, 640.0),
      (2.0, 360.0, 780.0),
      (1.0, 780.0, 360.0),
      (2.0, 780.0, 360.0),
    ]) {
      testWidgets(
        'P10, P11 y viaje caben: letra ${(escala * 100).round()} %, ${ancho.round()} × ${alto.round()}, ${tema.name}',
        (tester) async {
          movil(tester, alto: alto, ancho: ancho);
          tester.platformDispatcher.platformBrightnessTestValue = tema;
          addTearDown(
            tester.platformDispatcher.clearPlatformBrightnessTestValue,
          );
          final avisos = AvisosFalsos();
          final pedidos = PedidosFalso()
            ..fallos['enviarOferta'] = [sinRed]
            ..cercanas = [
              cercana(
                's1',
                oferta: mia(),
                nota: 'Llevo una maleta grande y una caja',
              ),
              cercana('s2'),
            ];
          await conductor(
            tester,
            pedidos,
            avisos: avisos,
            escala: escala,
            lista: true,
          );
          expect(tester.takeException(), isNull);
          await darPrecio(tester, 's1');
          expect(find.text('Precio enviado'), findsOneWidget);
          for (final clave in ['boton-cambiar-oferta', 'boton-retirar']) {
            expect(
              tester.getSize(find.byKey(Key(clave))).height,
              greaterThanOrEqualTo(48),
              reason: clave,
            );
          }
          expect(tester.takeException(), isNull);
          await tocar(tester, 'boton-cambiar-oferta');
          expect(tester.takeException(), isNull);
          await tester.enterText(
            find.byKey(const Key('campo-precio')),
            '9999999,99',
          );
          tester.view.viewInsets = const FakeViewPadding(bottom: 200);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          tester.view.resetViewInsets();
          await tester.pumpAndSettle();
          await tocar(tester, 'moneda');
          await tocar(tester, 'moneda-otra');
          expect(tester.takeException(), isNull);
          await tocar(tester, 'moneda-CUP');
          await tocar(tester, 'moneda-lista');
          await tocar(tester, 'boton-enviar-oferta');
          expect(find.byKey(const Key('error-ofertar')), findsOneWidget);
          expect(tester.takeException(), isNull);
          for (final clave in [
            'precio-mas',
            'moneda',
            'llego-5',
            'boton-retirar',
            'boton-enviar-oferta',
          ]) {
            expect(
              tester.getSize(find.byKey(Key(clave))).height,
              greaterThanOrEqualTo(48),
              reason: clave,
            );
          }
          pedidos.asignarme('s1', telefono: '+53 5 765 4321');
          avisos.emitir(const Aviso(TipoAviso.viaje, 's1'));
          await tester.pumpAndSettle();
          expect(find.text('Ana te eligió'), findsOneWidget);
          expect(tester.takeException(), isNull);
          await tocar(tester, 'abrir-elegido');
          expect(find.text('Ana Torres'), findsOneWidget);
          expect(tester.takeException(), isNull);
          // La acción principal, siempre a la vista.
          if (alto > ancho) {
            expect(
              find.byKey(const Key('boton-ya-llegue')).hitTestable(),
              findsOneWidget,
            );
          }
          await tocar(tester, 'mas-opciones');
          expect(tester.takeException(), isNull);
          await tocar(tester, 'cerrar-mas');
          await tocar(tester, 'boton-cancelar-viaje');
          expect(tester.takeException(), isNull);
          await tocar(tester, 'confirmar-no');
          await tocar(tester, 'boton-ya-llegue');
          expect(tester.takeException(), isNull);
          await tocar(tester, 'boton-terminar');
          await tocar(tester, 'confirmar-si');
          expect(find.byKey(const Key('viaje-terminado')), findsOneWidget);
          expect(tester.takeException(), isNull);
        },
      );
    }
  }
}
