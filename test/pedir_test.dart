import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/features/lugares/buscar_lugar_pantalla.dart';
import 'package:soliciviajemoto/features/lugares/lugar.dart';
import 'package:soliciviajemoto/features/lugares/mis_lugares.dart';
import 'package:soliciviajemoto/features/pedidos/pedido.dart';
import 'package:soliciviajemoto/features/pedidos/pedidos_repositorio.dart';
import 'package:soliciviajemoto/features/perfil/transporte.dart';
import 'package:soliciviajemoto/features/ubicacion/ubicacion.dart';

import 'falsos.dart';
import 'pedidos_falso.dart';

Future<void> abrirPedir(
  WidgetTester tester, {
  PedidosFalso? pedidos,
  GpsFalso? gps,
  GeoFalso? geo,
  ArchivoMapaFalso? mapa,
  double escala = 1,
}) async {
  await arrancar(
    tester,
    AuthFalso(conSesion: AuthFalso.yunior),
    pedidos: pedidos,
    gps: gps,
    geo: geo,
    mapa: mapa,
    escalaTexto: escala,
  );
  await irAPedir(tester);
}

Future<void> tocar(WidgetTester tester, String clave) async {
  final f = find.byKey(Key(clave));
  await traer(tester, clave);
  await tester.tap(f);
  await tester.pumpAndSettle();
}

Future<void> escribir(WidgetTester tester, String clave, String texto) async {
  final f = find.byKey(Key(clave));
  await traer(tester, clave);
  await tester.enterText(f, texto);
  await tester.pumpAndSettle();
}

/// El destino, escrito a mano en el buscador de «Tu pedido» y señalado en el mapa.
Future<void> escribirDestino(
  WidgetTester tester,
  String texto, {
  bool senalar = true,
}) async {
  await tocar(tester, 'buscar-destino');
  await escribir(tester, 'campo-buscar-lugar', texto);
  await tester.pump(const Duration(milliseconds: 200));
  await tester.pumpAndSettle();
  await tocar(tester, 'boton-usar-escrito');
  // Escrito no tiene punto: se señala en el mapa, que se abre solo.
  if (senalar) await senalarEnMapa(tester);
}

/// Mueve el mapa, que se abre en la recogida, y usa ese punto.
Future<void> senalarEnMapa(WidgetTester tester) async {
  await moverMapa(tester);
  await tocar(tester, 'boton-usar-punto');
}

Future<void> moverMapa(WidgetTester tester) async {
  await tester.drag(find.byType(FlutterMap), const Offset(80, 60));
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pumpAndSettle();
}

/// Abre una opción de «Tu pedido», toca [clave] y cierra con el botón de la hoja.
Future<void> opcion(WidgetTester tester, String cual, String clave) async {
  await tocar(tester, 'opcion-$cual');
  await tocar(tester, clave);
  await tocar(tester, 'listo');
}

Future<void> escribirReferencia(WidgetTester tester, String texto) async {
  await tocar(tester, 'opcion-referencia');
  await escribir(tester, 'campo-referencia', texto);
  await tocar(tester, 'listo');
}

Future<void> escribirNota(WidgetTester tester, String texto) async {
  await tocar(tester, 'opcion-nota');
  await escribir(tester, 'campo-nota', texto);
  await tocar(tester, 'listo');
}

void main() {
  testWidgets('pide con lo escrito y pasa a las ofertas', (tester) async {
    movil(tester);
    final pedidos = PedidosFalso();
    await abrirPedir(tester, pedidos: pedidos);
    expect(find.text('Calle Independencia 52'), findsOneWidget);

    await escribirDestino(tester, ' Hospital Arnaldo Milián ');
    await escribirReferencia(tester, 'Portal verde');
    await opcion(tester, 'tipo', 'tipo-bicitaxi');
    await escribirNota(tester, 'Llevo una maleta');
    // El valor de cada opción queda a la vista.
    expect(find.text('Bicitaxi'), findsOneWidget);
    expect(find.text('Llevo una maleta'), findsOneWidget);
    await tocar(tester, 'boton-pedir-ofertas');

    final p = pedidos.pedidos.values.single;
    expect(p.destino, 'Hospital Arnaldo Milián');
    expect(p.referencia, 'Portal verde');
    expect(p.nota, 'Llevo una maleta');
    expect(p.tipo, TipoTransporte.bicitaxi);
    expect(p.hora, isNull);
    expect(p.ciudad, 'Santa Clara');
    expect(p.recogida, GpsFalso().lectura.punto);
    expect(find.text('Esperando precios'), findsOneWidget);
    expect(find.text('4 conductores cerca al pedirlo'), findsOneWidget);
  });

  testWidgets('sin destino no hay cómo enviar: el botón lo pregunta', (
    tester,
  ) async {
    movil(tester);
    final pedidos = PedidosFalso();
    await abrirPedir(tester, pedidos: pedidos);
    expect(find.byKey(const Key('boton-pedir-ofertas')), findsNothing);
    expect(find.text('¿A dónde vas?'), findsOneWidget);
    expect(pedidos.veces('pedir'), 0);
  });

  testWidgets('sin red conserva lo escrito y reintenta con el mismo id', (
    tester,
  ) async {
    movil(tester);
    final pedidos = PedidosFalso()
      ..fallos['pedir'] = [sinRed, sinRed]
      ..guardarAntesDeFallar = true;
    await abrirPedir(tester, pedidos: pedidos);
    await escribirDestino(tester, 'Terminal');
    await tocar(tester, 'boton-pedir-ofertas');

    expect(find.byKey(const Key('error-pedir')), findsOneWidget);
    expect(find.text('Reintentar'), findsOneWidget);
    expect(find.text('Terminal'), findsOneWidget);

    // Salir y volver a entrar tampoco lo pierde.
    await tocar(tester, 'boton-volver');
    await irAPedir(tester);
    expect(find.text('Terminal'), findsOneWidget);
    await tocar(tester, 'boton-pedir-ofertas');
    await tocar(tester, 'boton-pedir-ofertas');

    expect(pedidos.llamadas.where((l) => l.startsWith('pedir')), [
      'pedir p1',
      'pedir p1',
      'pedir p1',
    ]);
    expect(pedidos.pedidos, hasLength(1));
    expect(find.text('Esperando precios'), findsOneWidget);
  });

  testWidgets(
    'si tras un envío sin respuesta cambia lo escrito, cancela el de antes y pide otro',
    (tester) async {
      movil(tester);
      final pedidos = PedidosFalso()
        ..fallos['pedir'] = [sinRed]
        ..guardarAntesDeFallar = true;
      await abrirPedir(tester, pedidos: pedidos);
      await escribirDestino(tester, 'Terminal');
      await tocar(tester, 'boton-pedir-ofertas');
      await escribirDestino(tester, 'Hospital');
      await tocar(tester, 'boton-pedir-ofertas');

      expect(pedidos.solicitudes['p1']!.estado, EstadoSolicitud.cancelada);
      expect(pedidos.solicitudes['p2']!.estado, EstadoSolicitud.abierta);
      expect(pedidos.solicitudes['p2']!.destino, 'Hospital');
    },
  );

  testWidgets('el doble toque en pedir manda un solo pedido', (tester) async {
    movil(tester);
    final pedidos = PedidosFalso();
    await abrirPedir(tester, pedidos: pedidos);
    await escribirDestino(tester, 'Terminal');
    final boton = find.byKey(const Key('boton-pedir-ofertas'));
    await tester.tap(boton);
    await tester.tap(boton, warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(pedidos.veces('pedir'), 1);
  });

  testWidgets(
    'la licencia caducada (23514) se dice con el texto del servidor',
    (tester) async {
      movil(tester);
      final pedidos = PedidosFalso()
        ..fallos['pedir'] = [
          const PedidoFallido(
            MotivoFallo.noValido,
            'Tu licencia no está activa: no puedes pedir viajes',
          ),
        ];
      await abrirPedir(tester, pedidos: pedidos);
      await escribirDestino(tester, 'Terminal');
      await tocar(tester, 'boton-pedir-ofertas');
      expect(
        find.text('Tu licencia no está activa: no puedes pedir viajes'),
        findsOneWidget,
      );
      expect(find.text('Pedir precios'), findsOneWidget);
    },
  );

  testWidgets('con otro pedido ya abierto (PT409) lleva a ese', (tester) async {
    movil(tester);
    final pedidos = PedidosFalso();
    await abrirPedir(tester, pedidos: pedidos);
    // Se abrió desde otro teléfono con la misma cuenta.
    pedidos.solicitudes['otro'] = Solicitud(
      id: 'otro',
      estado: EstadoSolicitud.abierta,
      caducaEn: tester.binding.clock.now().add(const Duration(minutes: 10)),
      destino: 'Parque Vidal',
    );
    await escribirDestino(tester, 'Terminal');
    await tocar(tester, 'boton-pedir-ofertas');
    expect(find.text('A Parque Vidal'), findsOneWidget);
    expect(find.textContaining('Ya tenías este pedido'), findsOneWidget);
  });

  testWidgets('más tarde: propone una hora futura y deja elegir el día', (
    tester,
  ) async {
    movil(tester);
    final pedidos = PedidosFalso();
    await abrirPedir(tester, pedidos: pedidos);
    await escribirDestino(tester, 'Terminal');
    await tocar(tester, 'opcion-cuando');
    await tester.tap(find.text('Más tarde'));
    await tester.pumpAndSettle();
    await tocar(tester, 'dia-2');
    await tocar(tester, 'listo');
    await tocar(tester, 'boton-pedir-ofertas');
    final hora = pedidos.pedidos.values.single.hora!;
    final falta = hora.difference(tester.binding.clock.now());
    expect(falta.inHours, inInclusiveRange(24, 72));
  });

  testWidgets('elegir en el mapa rellena el destino, y se ve el camino', (
    tester,
  ) async {
    movil(tester);
    final mapa = ArchivoMapaFalso();
    final geo = GeoFalso();
    final pedidos = PedidosFalso();
    await abrirPedir(tester, pedidos: pedidos, mapa: mapa, geo: geo);
    expect(find.byType(FlutterMap), findsOneWidget);

    geo.lugar = const Lugar(ciudad: 'Santa Clara', direccion: 'Calle Maceo 9');
    await tocar(tester, 'buscar-destino');
    await tocar(tester, 'boton-buscar-mapa');
    expect(find.byType(FlutterMap), findsOneWidget);
    await senalarEnMapa(tester);
    expect(find.text('Calle Maceo 9'), findsOneWidget);
    // Con los dos puntos se sabe cuánto hay.
    expect(find.byKey(const Key('largo-viaje')), findsOneWidget);
    // Por las calles, en cuanto se calcula.
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(find.textContaining('en línea recta'), findsNothing);
    expect(find.textContaining('de viaje en moto · '), findsOneWidget);

    await tocar(tester, 'boton-pedir-ofertas');
    expect(pedidos.pedidos.values.single.destinoPunto, isNotNull);
  });

  testWidgets('sin GPS lo dice y se puede elegir la recogida en el mapa', (
    tester,
  ) async {
    movil(tester);
    final gps = GpsFalso(
      fallo: const GpsNoDisponible(
        'La ubicación del teléfono está apagada.',
        ajustes: AjustesGps.ubicacion,
      ),
    );
    await abrirPedir(tester, gps: gps);
    expect(
      find.text('La ubicación del teléfono está apagada.'),
      findsOneWidget,
    );
    expect(find.byKey(const Key('corregir-recogida')), findsOneWidget);
    await tocar(tester, 'buscar-destino');
    Navigator.of(tester.element(find.byType(BuscarLugarPantalla))).pop(
      const LugarMapa(
        nombre: 'Terminal',
        punto: LatLng(22.4, -79.9),
        tipo: TipoLugar.calle,
      ),
    );
    await tester.pumpAndSettle();
    await tocar(tester, 'boton-pedir-ofertas');
    expect(find.text('Falta el punto de recogida.'), findsOneWidget);
  });

  testWidgets('sin dirección (geocodificador sin red) se pide igual', (
    tester,
  ) async {
    movil(tester);
    final pedidos = PedidosFalso();
    await abrirPedir(tester, pedidos: pedidos, geo: GeoFalso()..sinRed = true);
    expect(find.text('Tu ubicación actual'), findsOneWidget);
    await escribirDestino(tester, 'Terminal');
    await tocar(tester, 'boton-pedir-ofertas');
    expect(pedidos.pedidos.values.single.ciudad, 'Santa Clara');
  });

  testWidgets('enviando lo dice, no deja cambiar nada y sigue siendo uno', (
    tester,
  ) async {
    movil(tester);
    final pedidos = PedidosFalso();
    await abrirPedir(tester, pedidos: pedidos);
    await escribirDestino(tester, 'Terminal');
    final freno = pedidos.freno = Completer<void>();
    await tester.tap(find.byKey(const Key('boton-pedir-ofertas')));
    await tester.pump();
    expect(find.text('Enviando…'), findsOneWidget);
    expect(find.textContaining('No cierres la app'), findsOneWidget);
    await tester.tap(find.byKey(const Key('opcion-tipo')), warnIfMissed: false);
    await tester.pump();
    expect(find.byKey(const Key('tipo-moto')), findsNothing);
    pedidos.freno = null;
    freno.complete();
    await tester.pumpAndSettle();
    expect(pedidos.veces('pedir'), 1);
    expect(find.text('Esperando precios'), findsOneWidget);
  });

  testWidgets('sin internet, espera a que vuelva; se puede probar igualmente', (
    tester,
  ) async {
    movil(tester);
    final red = AvisoRedFalso();
    final pedidos = PedidosFalso();
    await arrancar(
      tester,
      AuthFalso(conSesion: AuthFalso.yunior),
      pedidos: pedidos,
      cercania: CercaniaFalsa()..sinRed = true,
      red: red,
    );
    await irAPedir(tester);
    await escribirDestino(tester, 'Terminal');
    expect(find.text('Esperando internet…'), findsOneWidget);
    await tocar(tester, 'boton-pedir-ofertas');
    expect(pedidos.veces('pedir'), 0);

    await tocar(tester, 'probar-igualmente');
    expect(find.text('Pedir precios'), findsOneWidget);
    await tocar(tester, 'boton-volver');
    await tocar(tester, 'boton-pedir');
    expect(find.text('Esperando internet…'), findsOneWidget);
    red.avisar();
    await tester.pumpAndSettle();
    expect(find.text('Esperando internet…'), findsNothing);
    // No lo manda solo: lo decide el cliente.
    expect(pedidos.veces('pedir'), 0);
    await tocar(tester, 'boton-pedir-ofertas');
    expect(pedidos.pedidos.values.single.destino, 'Terminal');
  });

  testWidgets('elegir punto: «Centrar» lleva el pin a donde estoy', (
    tester,
  ) async {
    movil(tester);
    final gps = GpsFalso();
    final pedidos = PedidosFalso();
    await abrirPedir(tester, pedidos: pedidos, gps: gps);
    await escribirDestino(tester, 'Terminal');
    await tocar(tester, 'corregir-recogida');
    expect(find.text('Mueve el mapa'), findsOneWidget);
    expect(find.textContaining('Cerca de Calle Maceo'), findsOneWidget);
    await tester.drag(find.byType(FlutterMap), const Offset(80, 60));
    await tester.pumpAndSettle();
    await tocar(tester, 'centrar-punto');
    await tocar(tester, 'boton-usar-punto');
    await tocar(tester, 'boton-pedir-ofertas');
    final p = pedidos.pedidos.values.single.recogida;
    expect(p.latitude, closeTo(gps.lectura.punto.latitude, 1e-9));
    expect(p.longitude, closeTo(gps.lectura.punto.longitude, 1e-9));
  });

  testWidgets('Casa, Trabajo y el último destino, a un toque', (tester) async {
    movil(tester);
    final pedidos = PedidosFalso();
    await arrancar(
      tester,
      AuthFalso(conSesion: AuthFalso.yunior),
      pedidos: pedidos,
    );
    final lugares = ProviderScope.containerOf(
      tester.element(find.byType(Navigator).first),
    ).read(misLugaresProvider.notifier);
    await lugares.guardar(
      const LugarGuardado(
        clase: ClaseLugar.casa,
        etiqueta: 'Casa',
        lugar: LugarMapa(
          nombre: 'Calle Colón 118',
          punto: LatLng(22.4, -79.96),
        ),
      ),
    );
    await lugares.usado(const DestinoViaje(texto: 'Terminal, Centro'));
    await irAPedir(tester);
    expect(find.text('Terminal'), findsOneWidget);
    await tocar(tester, 'ir-casa');
    expect(find.text('Calle Colón 118'), findsOneWidget);
    // Un toque pone el destino; pedir es otro.
    expect(pedidos.veces('pedir'), 0);
    await tocar(tester, 'boton-pedir-ofertas');
    expect(pedidos.pedidos.values.single.destino, 'Calle Colón 118');
  });

  for (final tema in Brightness.values) {
    for (final (escala, alto) in [
      (1.0, 640.0),
      (1.4, 640.0),
      (2.0, 780.0),
      (1.0, 360.0),
      (2.0, 360.0),
    ]) {
      testWidgets(
        'cabe con letra al ${(escala * 100).round()} % en ${alto < 480 ? 'horizontal' : '360 × ${alto.round()}'}, tema ${tema.name}',
        (tester) async {
          movil(tester, alto: alto, ancho: alto < 480 ? 780 : 360);
          tester.platformDispatcher.platformBrightnessTestValue = tema;
          addTearDown(
            tester.platformDispatcher.clearPlatformBrightnessTestValue,
          );
          final pedidos = PedidosFalso()..fallos['pedir'] = [sinRed];
          await abrirPedir(tester, pedidos: pedidos, escala: escala);
          expect(tester.takeException(), isNull);
          await escribirDestino(tester, 'Hospital Arnaldo Milián');
          void toca(List<String> claves) {
            expect(tester.takeException(), isNull);
            for (final clave in claves) {
              expect(
                tester.getSize(find.byKey(Key(clave))).height,
                greaterThanOrEqualTo(48),
                reason: clave,
              );
            }
          }

          /// Lo principal se ve sin desplazar, menos en horizontal, que va todo junto.
          void aLaVista(String clave) {
            if (alto < 480) return;
            expect(
              tester.getRect(find.byKey(Key(clave))).bottom,
              lessThanOrEqualTo(alto),
              reason: clave,
            );
          }

          await tocar(tester, 'opcion-cuando');
          await tester.ensureVisible(find.text('Más tarde'));
          await tester.tap(find.text('Más tarde'));
          await tester.pumpAndSettle();
          aLaVista('listo');
          toca(['boton-hora', 'dia-1', 'listo']);
          await tocar(tester, 'listo');
          await tocar(tester, 'opcion-tipo');
          aLaVista('listo');
          toca(['tipo-moto', 'listo']);
          await tocar(tester, 'listo');
          await escribirNota(tester, 'Llevo dos maletas grandes y una niña');
          aLaVista('boton-pedir-ofertas');
          await tocar(tester, 'boton-pedir-ofertas');
          expect(find.text('Reintentar'), findsOneWidget);
          aLaVista('boton-pedir-ofertas');
          toca([
            'boton-pedir-ofertas',
            'buscar-destino',
            'corregir-recogida',
            'opcion-cuando',
            'opcion-tipo',
            'opcion-referencia',
            'opcion-nota',
          ]);
          // Con el teclado abierto tampoco desborda.
          tester.view.viewInsets = const FakeViewPadding(bottom: 200);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          tester.view.resetViewInsets();
          await tester.pumpAndSettle();
          await tocar(tester, 'corregir-recogida');
          expect(tester.takeException(), isNull);
        },
      );
    }
  }
}
