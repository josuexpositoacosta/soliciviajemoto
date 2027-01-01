import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/features/inicio/piezas_inicio.dart';
import 'package:soliciviajemoto/features/lugares/buscar_lugar_pantalla.dart';
import 'package:soliciviajemoto/features/lugares/lugar.dart';
import 'package:soliciviajemoto/features/lugares/mis_lugares.dart';
import 'package:soliciviajemoto/features/pedidos/pedido.dart';
import 'package:soliciviajemoto/features/perfil/transporte.dart';

import 'falsos.dart';
import 'pedidos_falso.dart';
import 'pedir_test.dart' show escribirDestino, opcion;

const hospital = LugarMapa(
  nombre: 'Hospital Viejo',
  punto: LatLng(22.41, -79.97),
  tipo: TipoLugar.hospital,
  zona: 'Centro',
);

Finder clave(String c) => find.byKey(Key(c));

Future<void> tocar(WidgetTester tester, String c) async {
  await tester.ensureVisible(clave(c));
  await tester.pumpAndSettle();
  await tester.tap(clave(c));
  await tester.pumpAndSettle();
}

/// Elige [lugar] en el buscador, sea como sea su pantalla.
Future<void> elegir(WidgetTester tester, LugarMapa? lugar) async {
  final buscador = find.byType(BuscarLugarPantalla);
  expect(buscador, findsOneWidget);
  Navigator.of(tester.element(buscador)).pop(lugar);
  await tester.pumpAndSettle();
}

Future<void> abrir(
  WidgetTester tester, {
  AuthFalso? auth,
  PedidosFalso? pedidos,
  Map<String, Object> memoria = const {},
  double escala = 1,
}) => arrancar(
  tester,
  auth ?? AuthFalso(conSesion: AuthFalso.yunior),
  pedidos: pedidos,
  memoria: memoria,
  escalaTexto: escala,
);

Future<void> irAMisLugares(WidgetTester tester) async {
  await tocar(tester, 'boton-pedir');
  await tocar(tester, 'mis-lugares');
}

Future<void> anadirCasa(WidgetTester tester) async {
  await tocar(tester, 'acceso-anadir-casa');
  await tocar(tester, 'buscar-lugar');
  await elegir(tester, hospital);
  await tocar(tester, 'boton-guardar-lugar');
}

void main() {
  testWidgets('«¿A dónde vas?» busca y abre Pedir con lo elegido', (
    tester,
  ) async {
    movil(tester);
    final pedidos = PedidosFalso();
    await abrir(tester, pedidos: pedidos);
    await tocar(tester, 'boton-pedir');
    await elegir(tester, hospital);
    await tocar(tester, 'boton-pedir-ofertas');
    final p = pedidos.pedidos.values.single;
    expect(p.destino, 'Hospital Viejo, Centro');
    expect(p.destinoPunto, hospital.punto);
  });

  testWidgets('volver del buscador sin elegir no abre nada', (tester) async {
    movil(tester);
    await abrir(tester);
    await tocar(tester, 'boton-pedir');
    await elegir(tester, null);
    expect(clave('buscar-destino'), findsNothing);
    expect(clave('boton-pedir'), findsOneWidget);
  });

  testWidgets(
    'en Pedir, el buscador pone el destino; escribir otro lleva el suyo',
    (tester) async {
      movil(tester);
      final pedidos = PedidosFalso();
      await abrir(tester, pedidos: pedidos);
      await irAPedir(tester);
      await tocar(tester, 'buscar-destino');
      await elegir(tester, hospital);
      expect(find.text('Hospital Viejo, Centro'), findsOneWidget);
      await escribirDestino(tester, 'Otro sitio');
      await tocar(tester, 'boton-pedir-ofertas');
      final p = pedidos.pedidos.values.single;
      expect(p.destino, 'Otro sitio');
      expect(p.destinoPunto, isNot(hospital.punto));
    },
  );

  testWidgets('Casa: se añade, se pide con un toque y al conductor le llega la '
      'dirección', (tester) async {
    movil(tester);
    final pedidos = PedidosFalso();
    await abrir(tester, pedidos: pedidos);
    await anadirCasa(tester);
    await tocar(tester, 'acceso-Casa');
    await tocar(tester, 'boton-pedir-ofertas');
    final p = pedidos.pedidos.values.single;
    expect(p.destino, 'Hospital Viejo, Centro');
    expect(p.destinoPunto, hospital.punto);
  });

  testWidgets('se guarda en el teléfono, se cambia y se borra preguntando', (
    tester,
  ) async {
    movil(tester);
    await abrir(tester);
    await anadirCasa(tester);
    final memoria = await guardado();
    await tester.pumpWidget(const SizedBox());
    await abrir(tester, memoria: memoria);
    expect(clave('acceso-Casa'), findsOneWidget);

    await irAMisLugares(tester);
    await tocar(tester, 'opciones-Casa');
    await tocar(tester, 'cambiar-Casa');
    await tester.enterText(clave('campo-direccion-lugar'), 'Maceo 9');
    await tocar(tester, 'boton-guardar-lugar');
    expect(find.text('Maceo 9'), findsOneWidget);

    await tocar(tester, 'opciones-Casa');
    await tocar(tester, 'borrar-Casa');
    await tocar(tester, 'confirmar-no');
    expect(clave('lugar-Casa'), findsOneWidget);
    await tocar(tester, 'opciones-Casa');
    await tocar(tester, 'borrar-Casa');
    await tocar(tester, 'confirmar-si');
    expect(clave('lugar-Casa'), findsNothing);
    expect(clave('anadir-casa'), findsOneWidget);
  });

  testWidgets('no se guarda sin sitio ni con un nombre repetido', (
    tester,
  ) async {
    movil(tester);
    await abrir(tester);
    await irAMisLugares(tester);
    await tocar(tester, 'boton-anadir-lugar');
    await tester.enterText(clave('campo-nombre-lugar'), 'casa');
    await tocar(tester, 'boton-guardar-lugar');
    expect(clave('falta-lugar'), findsOneWidget);
    await tocar(tester, 'buscar-lugar');
    await elegir(tester, hospital);
    await tocar(tester, 'boton-guardar-lugar');
    expect(find.textContaining('usa otro nombre'), findsOneWidget);
    await tester.enterText(clave('campo-nombre-lugar'), 'Mamá');
    await tocar(tester, 'boton-guardar-lugar');
    expect(clave('lugar-Mamá'), findsOneWidget);
  });

  testWidgets('al salir de la cuenta no queda nada', (tester) async {
    movil(tester);
    await abrir(tester);
    await anadirCasa(tester);
    expect((await guardado()).toString(), contains('Hospital Viejo'));
    await tocar(tester, 'destino-2');
    await tocar(tester, 'boton-salir');
    await tocar(tester, 'confirmar-si');
    expect((await guardado()).toString(), isNot(contains('Hospital Viejo')));
  });

  testWidgets('«Pedir otra vez»: mismo destino y transporte, en dos toques', (
    tester,
  ) async {
    movil(tester);
    final pedidos = PedidosFalso();
    await abrir(tester, pedidos: pedidos);
    await tocar(tester, 'boton-pedir');
    await elegir(tester, hospital);
    await opcion(tester, 'tipo', 'tipo-bicitaxi');
    await tocar(tester, 'boton-pedir-ofertas');

    // El viaje terminó y se vuelve a abrir la app.
    final id = pedidos.solicitudes.keys.single;
    pedidos.solicitudes[id] = pedidos.solicitudes[id]!.conEstado(
      EstadoSolicitud.cancelada,
    );
    final memoria = {...await guardado()}
      ..removeWhere((k, _) => k.contains('pedido'));
    await tester.pumpWidget(const SizedBox());
    await abrir(tester, pedidos: pedidos, memoria: memoria);

    await tocar(tester, 'pedir-otra-vez');
    // El id falso vuelve a empezar: sin esto sería el mismo pedido.
    pedidos.solicitudes.clear();
    pedidos.pedidos.clear();
    await tocar(tester, 'boton-pedir-ofertas');
    final p = pedidos.pedidos.values.single;
    expect(p.destino, 'Hospital Viejo, Centro');
    expect(p.destinoPunto, hospital.punto);
    expect(p.tipo, TipoTransporte.bicitaxi);
  });

  test('«Otra vez» no ofrece un destino de otra provincia', () {
    const destino = DestinoViaje(
      texto: 'Terminal, Santa Clara',
      punto: LatLng(22.4069, -79.9647),
    );
    expect(aMano(destino, const LatLng(22.41, -79.97)), isTrue);
    expect(aMano(destino, const LatLng(20.0217, -75.8294)), isFalse);
    // Sin saber dónde está, o sin el punto, no se quita.
    expect(aMano(destino, null), isTrue);
    expect(
      aMano(
        const DestinoViaje(texto: 'Terminal'),
        const LatLng(20.0217, -75.8294),
      ),
      isTrue,
    );
  });

  for (final (ancho, alto, escala) in [
    (360.0, 640.0, 1.4),
    (360.0, 640.0, 2.0),
    (640.0, 360.0, 1.4),
  ]) {
    testWidgets(
      'caben en ${ancho.round()} × ${alto.round()}, letra ${(escala * 100).round()} %',
      (tester) async {
        movil(tester, ancho: ancho, alto: alto);
        await abrir(tester, escala: escala);
        await anadirCasa(tester);
        expect(tester.takeException(), isNull);
        await irAMisLugares(tester);
        expect(tester.takeException(), isNull);
        await tocar(tester, 'opciones-Casa');
        expect(tester.takeException(), isNull);
        expect(
          tester.getSize(clave('borrar-Casa')).height,
          greaterThanOrEqualTo(48),
        );
      },
    );
  }

  testWidgets('«Usar lo que escribí» pide con ese texto, sin punto', (
    tester,
  ) async {
    movil(tester);
    await arrancar(
      tester,
      AuthFalso(conSesion: AuthFalso.yunior),
      lugares: LugaresFalso(),
      mapaInicio: null,
    );
    await tocar(tester, 'boton-pedir');
    await tester.enterText(
      find.byKey(const Key('campo-buscar-lugar')),
      'La bodega de Pepe',
    );
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpAndSettle();
    await tocar(tester, 'boton-usar-escrito');
    expect(tester.takeException(), isNull);
    expect(find.text('La bodega de Pepe'), findsOneWidget);
    expect(find.byKey(const Key('senalar-destino')), findsOneWidget);
  });

  group('los datos', () {
    const casa = LugarGuardado(
      clase: ClaseLugar.casa,
      etiqueta: 'Casa',
      lugar: hospital,
    );

    test('van y vuelven del teléfono', () {
      final vuelta = MisLugares.desde(
        const MisLugares(
          guardados: [casa],
          recientes: [
            DestinoViaje(texto: 'A mano', tipo: TipoTransporte.bicitaxi),
          ],
        ).aMapa(),
      );
      expect(vuelta.de(ClaseLugar.casa)!.lugar.punto, hospital.punto);
      expect(vuelta.de(ClaseLugar.casa)!.lugar.tipo, TipoLugar.hospital);
      expect(vuelta.recientes.single.punto, isNull);
      expect(vuelta.recientes.single.tipo, TipoTransporte.bicitaxi);
    });

    test('elegir «Casa» en el buscador da su dirección', () {
      const mios = MisLugares(guardados: [casa]);
      final destino = mios.destinoDe(mios.sugeridos.single);
      expect(destino.texto, 'Hospital Viejo, Centro');
      expect(destino.punto, hospital.punto);
    });

    test('lo escrito a mano no trae punto, salvo que sea uno guardado', () {
      const mios = MisLugares(guardados: [casa]);
      final aMano = mios.destinoDe(const LugarEscrito('La bodega de Pepe'));
      expect(aMano.texto, 'La bodega de Pepe');
      expect(aMano.punto, isNull);
      final escrita = mios.destinoDe(const LugarEscrito('casa'));
      expect(escrita.texto, 'Hospital Viejo, Centro');
      expect(escrita.punto, hospital.punto);
    });
  });
}
