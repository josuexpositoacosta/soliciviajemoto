import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soliciviajemoto/features/archivo/archivo_repositorio.dart';
import 'package:soliciviajemoto/features/conductores/conductores_repositorio.dart';
import 'package:soliciviajemoto/features/pedidos/ofertas_control.dart';
import 'package:soliciviajemoto/features/pedidos/pedido.dart';
import 'package:soliciviajemoto/features/pedidos/pedidos_repositorio.dart';

import 'archivo_falso.dart';
import 'conductor_test.dart' show cercana, conductor;
import 'conductores_falso.dart';
import 'falsos.dart';
import 'inicio_test.dart' as inicio;
import 'ofertas_test.dart' show conPedido, etiqueta, oferta;
import 'pedidos_falso.dart';
import 'pedir_test.dart' show tocar;

const sinPrecio = Oferta(
  id: 'oa',
  precio: null,
  moneda: null,
  llegaMin: 1,
  distancia: 100,
  nombre: 'Dayana Díaz',
);

const faltaPrecio = PedidoFallido(
  MotivoFallo.noValido,
  'La app de este cliente es antigua',
  faltaPrecio: true,
);

ViajePasado aAcordar({DateTime? cuando}) {
  final fecha = cuando ?? DateTime.now();
  return ViajePasado(
    id: 'v1',
    archivado: fecha.toUtc().toIso8601String(),
    estado: EstadoSolicitud.completada,
    fecha: fecha,
    soyConductor: true,
    nombre: 'Ana Torres',
    destino: 'Hospital',
    aAcordar: true,
  );
}

Future<void> perfil(
  WidgetTester tester,
  ConductoresFalso conductores, {
  PedidosFalso? pedidos,
  double escala = 1,
}) async {
  await arrancar(
    tester,
    AuthFalso(conSesion: AuthFalso.yunior),
    perfil: inicio.conductor(),
    conductores: conductores,
    pedidos: pedidos,
    escalaTexto: escala,
  );
  await tocar(tester, 'destino-2');
}

void main() {
  test('sin precio, o el «0 A ACORDAR» de una app anterior, es a acordar', () {
    for (final f in <Map<String, dynamic>>[
      {'id': 'o'},
      {'id': 'o', 'precio': 0, 'moneda': 'A ACORDAR'},
    ]) {
      final o = Oferta.desde(f);
      expect((o.precio, o.moneda), (null, null));
    }
    final g = Ganado.desde({
      'viajes_hoy': 1,
      'ganado_hoy': 0,
      'viajes_semana': 1,
      'ganado_semana': 0,
    });
    expect(g.moneda, isNull);
  });

  test('con precio primero; por llegada manda la hora', () {
    final lista = [sinPrecio, oferta('o1', 150)];
    expect(ordenarOfertas(lista).map((o) => o.id), ['o1', 'oa']);
    expect(ordenarOfertas(lista, Orden.antes).map((o) => o.id), ['oa', 'o1']);
  });

  test('lo cobrado se apunta durante 7 días', () {
    final v = aAcordar(cuando: DateTime(2026, 12, 1));
    expect(v.sePuedeApuntar(DateTime(2026, 12, 7)), isTrue);
    expect(v.sePuedeApuntar(DateTime(2026, 12, 9)), isFalse);
    final apuntado = v.cobrado(250, 'CUP');
    expect(apuntado.precio, 250);
    expect(apuntado.sePuedeApuntar(DateTime(2026, 12, 2)), isFalse);
  });

  test('la tarifa se lee entera; las copias anteriores no la traen', () {
    final t = Tarifa.desde({'importe': 250, 'moneda': 'CUP', 'por': 'km'});
    expect(t!.texto, '250 CUP por km');
    expect(
      Tarifa.desde({'importe': null, 'moneda': null, 'por': null}),
      isNull,
    );
    final p = Permisos.desde({
      'ficha': true,
      'telefono': true,
      'chapa': true,
      'guardarme': true,
    });
    expect((p.verTarifa, p.tarifa), (true, null));
  });

  for (final escala in [1.0, 2.0]) {
    testWidgets('ofertar a acordar no manda precio (letra $escala)', (
      tester,
    ) async {
      movil(tester);
      final pedidos = PedidosFalso()..cercanas = [cercana('s1')];
      await conductor(
        tester,
        pedidos,
        lista: true,
        escala: escala,
        memoria: {'oferta_moneda': 'USD', 'oferta_precio': 20.0},
      );
      await tocar(tester, 'ofrecer-s1');
      await tocar(tester, 'a-acordar');
      expect(find.text('Enviar oferta · a acordar'), findsOneWidget);
      await tocar(tester, 'boton-enviar-oferta');
      final o = pedidos.ofertasEnviadas.values.single;
      expect((o.precio, o.moneda), (null, null));
      expect(find.text('Precio a acordar'), findsOneWidget);
      // El precio de la última vez no se pierde.
      expect((await guardado())['oferta_precio'], 20.0);
    });
  }

  testWidgets('si el cliente necesita precio, lo pide sin perder lo escrito', (
    tester,
  ) async {
    movil(tester);
    final pedidos = PedidosFalso()
      ..cercanas = [cercana('s1')]
      ..fallos['enviarOferta'] = [faltaPrecio];
    await conductor(tester, pedidos, lista: true);
    await tocar(tester, 'ofrecer-s1');
    await tester.enterText(find.byKey(const Key('campo-precio')), '175');
    await tester.pumpAndSettle();
    await tocar(tester, 'a-acordar');
    await tocar(tester, 'boton-enviar-oferta');
    expect(find.textContaining('necesita que le pongas'), findsOneWidget);
    expect(find.byKey(const Key('a-acordar')), findsNothing);
    expect(find.text('Enviar oferta · 175 CUP'), findsOneWidget);
  });

  testWidgets('sin permiso no se ofrece «a acordar»', (tester) async {
    movil(tester);
    final pedidos = PedidosFalso()
      ..cercanas = [cercana('s1')]
      ..opciones = const OpcionesConductor(aAcordar: false);
    await conductor(tester, pedidos, lista: true);
    await tocar(tester, 'ofrecer-s1');
    expect(find.byKey(const Key('campo-precio')), findsOneWidget);
    expect(find.byKey(const Key('a-acordar')), findsNothing);
  });

  for (final escala in [1.0, 2.0]) {
    testWidgets('antes de elegir sin precio se avisa (letra $escala)', (
      tester,
    ) async {
      movil(tester, alto: 1600);
      final pedidos = PedidosFalso()
        ..ofertas['s1'] = [sinPrecio, oferta('o1', 150)];
      await conPedido(tester, pedidos, escala: escala);
      expect(etiqueta('oa', 'Precio a acordar'), findsOneWidget);
      expect(find.text('Más barata'), findsOneWidget);
      await tocar(tester, 'elegir-oa');
      expect(
        find.text('Acuerda el precio con el conductor antes de subir'),
        findsOneWidget,
      );
      expect(pedidos.veces('aceptar'), 0);
      await tocar(tester, 'confirmar-si');
      expect(pedidos.veces('aceptar'), 1);
      expect(find.byKey(const Key('acordar-precio')), findsOneWidget);
    });
  }

  for (final escala in [1.0, 2.0]) {
    testWidgets('lo cobrado se apunta desde el archivo (letra $escala)', (
      tester,
    ) async {
      movil(tester);
      final pedidos = PedidosFalso()
        ..ganado = const [
          Ganado(
            moneda: null,
            viajesHoy: 1,
            hoy: 0,
            viajesSemana: 1,
            semana: 0,
          ),
        ];
      final archivo = ArchivoFalso()..viajes = [aAcordar()];
      await conductor(
        tester,
        pedidos,
        archivo: archivo,
        lista: true,
        escala: escala,
      );
      await tocar(tester, 'destino-1');
      if (find.byKey(const Key('ir-a-mi-dia')).evaluate().isNotEmpty) {
        await tocar(tester, 'ir-a-mi-dia');
      }
      expect(find.textContaining('no suma dinero'), findsWidgets);
      await tester.scrollUntilVisible(
        find.byKey(const Key('viaje-pasado-v1')),
        300,
        scrollable: find.byType(Scrollable).hitTestable().last,
      );
      expect(find.text('Apuntar precio'), findsOneWidget);
      await tocar(tester, 'viaje-pasado-v1');
      // Con la letra grande queda debajo y aún no está construido.
      await tester.scrollUntilVisible(
        find.byKey(const Key('campo-cobrado')),
        200,
        scrollable: find.byType(Scrollable).hitTestable().last,
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('campo-cobrado')), '250');
      await tester.pumpAndSettle();
      await tocar(tester, 'guardar-cobrado');
      expect(pedidos.cobrados['v1'], (250.0, 'CUP'));
      expect(find.text('Lo que cobraste'), findsOneWidget);
      expect(find.text('250\u00A0CUP'), findsOneWidget);
      expect((await guardado())['copia.archivo'], contains('250'));
    });
  }

  for (final escala in [1.0, 2.0]) {
    testWidgets('el conductor pone su tarifa (letra $escala)', (tester) async {
      movil(tester);
      final conductores = ConductoresFalso()..ficha = true;
      await perfil(tester, conductores, escala: escala);
      await tocar(tester, 'poner-tarifa');
      await tester.enterText(find.byKey(const Key('campo-tarifa')), '250');
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Por km'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Por km'));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Tarifa orientativa: 250 CUP por km. El precio final lo acuerdan ustedes.',
        ),
        findsOneWidget,
      );
      await tocar(tester, 'guardar-tarifa');
      expect(conductores.tarifa?.texto, '250 CUP por km');
      expect(find.byKey(const Key('interruptor-tarifa')), findsOneWidget);
      await tocar(tester, 'interruptor-tarifa');
      expect(conductores.verTarifa, isFalse);
    });
  }

  testWidgets('con la tarifa apagada desde control no se enseña nada', (
    tester,
  ) async {
    movil(tester);
    final conductores = ConductoresFalso()..ficha = true;
    await perfil(
      tester,
      conductores,
      pedidos: PedidosFalso()
        ..opciones = const OpcionesConductor(tarifa: false),
    );
    expect(find.byKey(const Key('poner-tarifa')), findsNothing);
  });
}
