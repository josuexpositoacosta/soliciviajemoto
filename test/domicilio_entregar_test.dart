/// DO3 y DO4 · Llevar un domicilio, entregarlo y las cuentas, para el conductor y para quien lo manda.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/core/ui/estado_viaje.dart'
    show PasosViaje, TarjetaSiguiente;
import 'package:soliciviajemoto/features/archivo/archivo_repositorio.dart';
import 'package:soliciviajemoto/features/pedidos/compartir_viaje.dart';
import 'package:soliciviajemoto/features/pedidos/domicilio.dart';
import 'package:soliciviajemoto/features/pedidos/pedido.dart';
import 'package:soliciviajemoto/features/pedidos/pedidos_repositorio.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_domicilio.dart';

import 'archivo_falso.dart';
import 'conductor_test.dart' show conductor;
import 'domicilio_ofertar_test.dart' show solicitud;
import 'falsos.dart';
import 'ofertas_test.dart' show conPedido, oferta;
import 'pedidos_falso.dart';
import 'pedir_test.dart' show tocar;

const entero = Domicilio(
  tipo: 'Paquete',
  icono: 'paquete',
  tamano: 'Cabe en una mochila',
  cobro: 1500,
  recibe: 'Marta Gil',
  telefono: '50000000',
);

const deAna = '51111111';

Finder clave(String k) => find.byKey(Key(k));

PedidosFalso llevando(WidgetTester tester, {Domicilio domicilio = entero}) =>
    PedidosFalso(reloj: tester.binding.clock.now)
      ..cercanas = [solicitud('s1', domicilio: domicilio)]
      ..asignarme('s1', telefono: deAna);

String titulo(WidgetTester tester) =>
    switch (tester.widget(clave('estado-viaje'))) {
      // El conductor lo lleva en la hoja; el cliente, en la tarjeta del mapa.
      final Text t => t.data!,
      final w => (w as TarjetaSiguiente).titulo,
    };

Future<void> codigo(WidgetTester tester, String cifras) async {
  for (final c in cifras.split('')) {
    await tester.tap(clave('tecla-$c'));
    await tester.pump();
  }
  await tester.pumpAndSettle();
}

/// «Ya tengo el paquete» y que sí.
Future<void> recoger(WidgetTester tester) async {
  await tocar(tester, 'boton-ya-lo-tengo');
  await tocar(tester, 'confirmar-si');
}

void main() {
  group('el conductor', () {
    testWidgets('«te eligió» dice que es un domicilio y cuánto cobrar', (
      tester,
    ) async {
      movil(tester);
      final avisos = AvisosFalsos();
      final pedidos = PedidosFalso(reloj: tester.binding.clock.now)
        ..cercanas = [solicitud('s1', domicilio: entero)];
      await conductor(tester, pedidos, avisos: avisos, escala: 2);
      // Sin subir la hoja del mapa.
      expect(find.textContaining('Cobras 1\u00A0500 CUP'), findsOneWidget);
      pedidos.asignarme('s1', telefono: deAna);
      avisos.emitir(const Aviso(TipoAviso.viaje, 's1'));
      await tester.pumpAndSettle();
      expect(clave('te-eligieron'), findsOneWidget);
      expect(find.text('Domicilio'), findsOneWidget);
      expect(find.text('Cóbrale 1\u00A0500 CUP'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('lo recoge, lo entrega con el código y lleva el dinero', (
      tester,
    ) async {
      movil(tester, alto: 1200);
      final pedidos = llevando(tester);
      final telefono = TelefonoFalso();
      final archivo = ArchivoFalso();
      await conductor(tester, pedidos, telefono: telefono, archivo: archivo);
      await tocar(tester, 'viaje-s1');
      expect(titulo(tester), 'Ve a recogerlo');
      // Aún no se habla de quien recibe, ni hay nada que «terminar».
      expect(find.text('Marta Gil'), findsNothing);
      for (final k in ['boton-ya-llegue', 'boton-terminar']) {
        expect(clave(k), findsNothing, reason: k);
      }
      expect(find.textContaining('viaje'), findsNothing);
      // En «Más» tampoco hay nada que terminar ni que cancelar.
      await tocar(tester, 'mas-opciones');
      for (final k in ['boton-terminar', 'boton-cancelar-viaje']) {
        expect(clave(k), findsNothing, reason: k);
      }
      expect(find.textContaining('viaje'), findsNothing);
      await tocar(tester, 'cerrar-mas');
      await tocar(tester, 'boton-llamar');
      // Un toque no basta: pregunta, y dice que después nadie cancela.
      await tocar(tester, 'boton-ya-lo-tengo');
      expect(
        find.textContaining('ni tú ni Ana podrán cancelar'),
        findsOneWidget,
      );
      await tocar(tester, 'confirmar-no');
      expect(pedidos.toques, isEmpty);
      await recoger(tester);
      expect(pedidos.toques, ['recogido 0']);

      expect(titulo(tester), 'Llévalo a Marta');
      expect(find.text('Cóbrale 1\u00A0500 CUP'), findsOneWidget);
      expect(clave('no-lo-llevo'), findsNothing);
      expect(tester.widget<PasosViaje>(find.byType(PasosViaje)).paso, 1);
      await tocar(tester, 'boton-llamar');
      expect(telefono.llamadas, ['tel $deAna', 'tel 50000000']);

      await tocar(tester, 'boton-entregar');
      expect(find.text('1. Cóbrale 1\u00A0500 CUP'), findsOneWidget);
      await codigo(tester, '4827');
      expect(pedidos.toques.last, 'entregar 4827 ahora');
      expect(find.text('Entregado a Marta'), findsOneWidget);
      expect(find.text('Le llevas a Ana'), findsOneWidget);
      expect(clave('por-aclarar'), findsNothing);

      // En el inicio queda a la vista hasta dar el dinero.
      await tocar(tester, 'boton-al-inicio');
      expect(find.text('Llévale 1\u00A0500 CUP a Ana'), findsOneWidget);
      await tocar(tester, 'entrega-s1');
      await tocar(tester, 'llegar-a-manda');
      expect(telefono.llamadas.last, startsWith('mapa 22.4067,-79.9647'));
      await tocar(tester, 'dinero-dado');
      expect(find.text('Listo con Ana'), findsOneWidget);
      await tocar(tester, 'deshacer-dinero');
      expect(find.text('Entregado a Marta'), findsOneWidget);
      await tocar(tester, 'dinero-dado');
      expect(pedidos.toques.skip(2), [
        'dinero si 0',
        'dinero no 0',
        'dinero si 0',
      ]);
      await tocar(tester, 'boton-al-inicio');
      expect(clave('entrega-s1'), findsNothing);
      expect(clave('viaje-s1'), findsNothing);
      expect(clave('noticia-conductor'), findsNothing);
    });

    testWidgets('sin internet se guarda, se dice claro y se manda al volver', (
      tester,
    ) async {
      movil(tester);
      final pedidos = llevando(tester);
      final red = AvisoRedFalso();
      await conductor(tester, pedidos, red: red);
      await tocar(tester, 'viaje-s1');
      pedidos.caido = true;
      await recoger(tester);
      expect(titulo(tester), 'Llévalo a Marta');
      await tocar(tester, 'boton-entregar');
      await codigo(tester, '4827');
      expect(find.text('Entregado y guardado'), findsOneWidget);
      expect(
        find.text(
          'No hay internet. El código se comprueba solo cuando vuelva.',
        ),
        findsOneWidget,
      );
      expect(clave('puedes-irte'), findsOneWidget);
      await tocar(tester, 'ver-lo-que-falta');
      expect(find.textContaining('aún no se ha comprobado'), findsOneWidget);

      pedidos.caido = false;
      await tester.pump(const Duration(seconds: 90));
      red.avisar();
      await tester.pumpAndSettle();
      expect(pedidos.toques, [
        startsWith('recogido 9'),
        startsWith('entregar 4827 9'),
      ]);
      expect(clave('sin-mandar'), findsNothing);
      expect(find.text('Entregado a Marta'), findsOneWidget);
    });

    testWidgets('tres códigos malos, y sin código siempre dice por qué', (
      tester,
    ) async {
      movil(tester);
      final pedidos = llevando(tester);
      final telefono = TelefonoFalso();
      await conductor(tester, pedidos, telefono: telefono);
      await tocar(tester, 'viaje-s1');
      await recoger(tester);
      await tocar(tester, 'boton-entregar');
      // Se ve desde el principio.
      expect(clave('sin-codigo'), findsOneWidget);
      await codigo(tester, '1111');
      expect(find.text('Ese código no es'), findsOneWidget);
      expect(find.textContaining('Te quedan 2 intentos'), findsOneWidget);
      await tocar(tester, 'llamar-manda');
      expect(telefono.llamadas, ['tel $deAna']);
      await tocar(tester, 'otro-codigo');
      await codigo(tester, '2222');
      expect(find.textContaining('Te queda 1 intento'), findsOneWidget);
      await tocar(tester, 'otro-codigo');
      await codigo(tester, '3333');
      expect(find.text('Ya no se puede probar más'), findsOneWidget);
      expect(clave('teclado-codigo'), findsNothing);

      await tocar(tester, 'sin-codigo');
      await tester.tap(clave('confirmar-entrega'));
      await tester.pumpAndSettle();
      expect(pedidos.toques.where((t) => t.contains('ahora')), hasLength(3));
      await tocar(tester, 'motivo-otra-persona');
      await tocar(tester, 'confirmar-entrega');
      expect(pedidos.toques.last, 'entregar otra_persona ahora');
      expect(clave('por-aclarar'), findsOneWidget);
      expect(find.textContaining('lo recibió otra persona'), findsOneWidget);
    });

    testWidgets('no lo lleva: dice por qué y lo deja', (tester) async {
      movil(tester);
      final pedidos = llevando(tester);
      await conductor(tester, pedidos);
      await tocar(tester, 'viaje-s1');
      await tocar(tester, 'no-lo-llevo');
      await tester.tap(clave('dejar-domicilio'));
      await tester.pumpAndSettle();
      expect(pedidos.viajesCancelados, isEmpty);
      await tocar(tester, 'prohibido');
      await tocar(tester, 'dejar-domicilio');
      expect(pedidos.motivos, {'s1': MotivoNoLlevar.prohibido});
      expect(clave('viaje-s1'), findsNothing);
      expect(clave('noticia-conductor'), findsNothing);
    });

    testWidgets('si Ana lo había cancelado se lo cuenta, con a quién llamar', (
      tester,
    ) async {
      movil(tester);
      final pedidos = llevando(tester);
      final telefono = TelefonoFalso();
      await conductor(tester, pedidos, telefono: telefono);
      await tocar(tester, 'viaje-s1');
      pedidos.cancelados.add('s1');
      pedidos.viajes.remove('s1');
      await recoger(tester);
      expect(find.text('Ana lo había cancelado'), findsOneWidget);
      await tocar(tester, 'llamar-manda');
      expect(telefono.llamadas, ['tel $deAna']);
      await tocar(tester, 'boton-volver');
      expect(find.text('Ana canceló el domicilio'), findsOneWidget);
      await tocar(tester, 'entrega-s1');
      await tocar(tester, 'quitar-cancelado');
      expect(clave('entrega-s1'), findsNothing);
    });

    testWidgets('después de cerrar la app sigue el dinero por llevar', (
      tester,
    ) async {
      movil(tester);
      final pedidos = llevando(tester);
      await conductor(tester, pedidos);
      await tocar(tester, 'viaje-s1');
      await recoger(tester);
      await tocar(tester, 'boton-entregar');
      await codigo(tester, '4827');
      final memoria = await guardado();
      await tester.pumpWidget(const SizedBox());
      await conductor(tester, pedidos, memoria: memoria);
      await tocar(tester, 'entrega-s1');
      expect(find.text('Entregado a Marta'), findsOneWidget);
      expect(clave('dinero-dado'), findsOneWidget);
    });

    for (final (letra, alto) in [(1.4, 640.0), (2.0, 640.0)]) {
      testWidgets('todo cabe a 360 dp con letra al ${letra * 100} %', (
        tester,
      ) async {
        movil(tester, alto: alto);
        final pedidos = llevando(
          tester,
          domicilio: entero.con({'paga': 'recibe'}),
        );
        void cabe(String donde) =>
            expect(tester.takeException(), isNull, reason: donde);
        await conductor(tester, pedidos, escala: letra);
        await tocar(tester, 'viaje-s1');
        cabe('recoger');
        await tocar(tester, 'no-lo-llevo');
        cabe('no lo llevo');
        await tocar(tester, 'seguir-domicilio');
        await recoger(tester);
        cabe('en camino');
        await tocar(tester, 'boton-entregar');
        cabe('código');
        await codigo(tester, '1111');
        cabe('código malo');
        await tocar(tester, 'sin-codigo');
        cabe('sin código');
        await tocar(tester, 'motivo-no-lo-tiene');
        pedidos.caido = true;
        await tocar(tester, 'confirmar-entrega');
        cabe('guardado');
        await tocar(tester, 'ver-lo-que-falta');
        cabe('cuentas');
        await tocar(tester, 'dinero-dado');
        cabe('dinero dado');
        await tocar(tester, 'boton-al-inicio');
        cabe('inicio');
      });
    }
  });

  group('las cuentas', () {
    Viaje con(Map<String, Object?> d, {double? precio = 200, String? moneda}) =>
        Viaje(
          id: 's1',
          estado: EstadoSolicitud.asignada,
          soyConductor: true,
          nombre: 'Ana',
          precio: precio,
          moneda: precio == null ? null : moneda ?? 'CUP',
          recogidaEn: DateTime(2027),
          recogida: const LatLng(22, -79),
          domicilio: entero.con(d),
        );

    test('lo que se cobra a quien recibe', () {
      expect(queCobrar(con({})), '1\u00A0500 CUP');
      expect(queCobrar(con({'cobro': null})), isNull);
      expect(queCobrar(con({'paga': 'recibe'})), '1\u00A0700 CUP');
      expect(
        queCobrar(con({'paga': 'recibe'}, precio: 5, moneda: 'USD')),
        '1\u00A0500 CUP y 5 USD',
      );
      expect(queCobrar(con({'paga': 'recibe', 'cobro': null})), '200 CUP');
      expect(
        queCobrar(con({'paga': 'recibe'}, precio: null)),
        '1\u00A0500 CUP y el envío',
      );
    });

    test('al compartir no se dice a dónde va', () {
      final v = Viaje.desde({...con({}).aMapa(), 'destino': 'Calle Maceo 14'});
      final texto = textoParaCompartir(v, de24: true);
      expect(texto, startsWith('Mando un domicilio con Ana'));
      expect(texto, isNot(contains('Maceo')));
      expect(texto, isNot(contains('Marta')));
    });
  });

  group('quien lo manda', () {
    late PedidosFalso pedidos;
    late AvisosFalsos avisos;

    void cambiar(EstadoSolicitud estado, Map<String, Object?> d) {
      final s = pedidos.solicitudes['s1']!;
      pedidos.solicitudes['s1'] = Solicitud.desde({
        ...s.aMapa(),
        'estado': estado.name,
        if (estado == EstadoSolicitud.cancelada) 'cancelada_por': 'conductor',
        'domicilio': s.domicilio!.con(d).aMapa(),
      });
    }

    Future<void> elegido(
      WidgetTester tester, {
      TelefonoFalso? telefono,
      double escala = 1,
    }) async {
      avisos = AvisosFalsos();
      pedidos = PedidosFalso()
        ..ofertas['s1'] = [oferta('o1', 200)]
        ..solicitudes['s1'] = Solicitud(
          id: 's1',
          estado: EstadoSolicitud.abierta,
          caducaEn: tester.binding.clock.now().add(const Duration(minutes: 28)),
          destino: 'Terminal',
          domicilio: entero.con({'codigo': '4827'}),
        );
      await conPedido(
        tester,
        pedidos,
        avisos: avisos,
        telefono: telefono,
        escala: escala,
      );
      await tocar(tester, 'elegir-o1');
    }

    Future<void> avisa(WidgetTester tester) async {
      avisos.emitir(const Aviso(TipoAviso.viaje));
      await tester.pumpAndSettle();
    }

    final hora = DateTime(2027, 6, 1, 16, 12).toUtc().toIso8601String();

    testWidgets('lo da, lo ve en camino y ve las cuentas', (tester) async {
      movil(tester, alto: 1200);
      final telefono = TelefonoFalso();
      await elegido(tester, telefono: telefono);
      expect(clave('dale-el-paquete'), findsOneWidget);
      expect(clave('mas-opciones'), findsNothing);
      expect(clave('boton-terminar'), findsNothing);
      expect(clave('boton-cancelar-viaje'), findsOneWidget);
      expect(find.textContaining('por ti'), findsNothing);

      cambiar(EstadoSolicitud.asignada, {'recogido_en': hora});
      await avisa(tester);
      expect(
        tester.widget<Text>(clave('estado-titulo')).data,
        endsWith('lleva tu paquete'),
      );
      expect(clave('mandar-codigo'), findsOneWidget);
      expect(clave('boton-cancelar-viaje'), findsNothing);
      expect(clave('dale-el-paquete'), findsNothing);

      cambiar(EstadoSolicitud.completada, {
        'entrega': 'entregado',
        'entregado_en': hora,
        'codigo': null,
      });
      await avisa(tester);
      expect(find.text('Marta ya lo recibió'), findsOneWidget);
      expect(find.textContaining('con el código'), findsOneWidget);
      expect(find.text('1\u00A0500 CUP'), findsOneWidget);
      expect(find.text('Tú le pagas el envío'), findsOneWidget);
      // El problema con el dinero se habla: no se manda nada al servidor.
      final antes = pedidos.llamadas.length;
      await tocar(tester, 'problema-dinero');
      await tocar(tester, 'problema-sms');
      expect(telefono.llamadas.single, startsWith('sms '));
      expect(pedidos.llamadas, hasLength(antes));
      await tocar(tester, 'boton-al-inicio');
      expect(clave('pedido-en-curso'), findsNothing);
    });

    testWidgets('por aclarar: dice el motivo y no que lo recibió', (
      tester,
    ) async {
      movil(tester);
      await elegido(tester);
      cambiar(EstadoSolicitud.completada, {
        'entrega': 'por_aclarar',
        'entregado_en': hora,
        'motivo': 'no_contesta',
      });
      await avisa(tester);
      expect(find.textContaining('dice que lo entregó'), findsOneWidget);
      expect(find.textContaining('no se pudo pedir el código'), findsOneWidget);
      expect(find.textContaining('ya lo recibió'), findsNothing);
    });

    testWidgets('si el conductor lo deja, sabe por qué', (tester) async {
      movil(tester);
      await elegido(tester);
      cambiar(EstadoSolicitud.cancelada, {'motivo': 'prohibido'});
      await avisa(tester);
      expect(find.textContaining('no puede llevarlo'), findsOneWidget);
      expect(find.textContaining('no se puede llevar'), findsOneWidget);
      expect(clave('boton-volver-a-pedir'), findsOneWidget);
    });

    testWidgets('entregado con la app cerrada: al abrirla están las cuentas', (
      tester,
    ) async {
      movil(tester);
      await elegido(tester);
      final memoria = await guardado();
      cambiar(EstadoSolicitud.completada, {
        'entrega': 'entregado',
        'entregado_en': hora,
      });
      await tester.pumpWidget(const SizedBox());
      await arrancar(
        tester,
        AuthFalso(conSesion: AuthFalso.yunior),
        pedidos: pedidos,
        memoria: memoria,
      );
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pumpAndSettle();
      expect(find.text('Tu domicilio se entregó'), findsOneWidget);
      await tocar(tester, 'pedido-en-curso');
      expect(find.text('Marta ya lo recibió'), findsOneWidget);
    });

    for (final letra in [1.4, 2.0]) {
      testWidgets('todo cabe a 360 dp con letra al ${letra * 100} %', (
        tester,
      ) async {
        movil(tester, alto: 640);
        await elegido(tester, escala: letra);
        expect(tester.takeException(), isNull);
        cambiar(EstadoSolicitud.asignada, {'recogido_en': hora});
        await avisa(tester);
        expect(tester.takeException(), isNull);
        cambiar(EstadoSolicitud.completada, {
          'entrega': 'por_aclarar',
          'motivo': 'no_lo_tiene',
          'entregado_en': hora,
        });
        await avisa(tester);
        expect(tester.takeException(), isNull);
        await tocar(tester, 'problema-dinero');
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('la espera de ofertas', () {
    for (final conOferta in [false, true]) {
      testWidgets(
        'cabe a 360×640 con letra al 200 %, ${conOferta ? 'con' : 'sin'} ofertas',
        (tester) async {
          movil(tester, alto: 640);
          final pedidos = PedidosFalso()
            ..ofertas['s1'] = [if (conOferta) oferta('o1', 200)]
            ..solicitudes['s1'] = Solicitud(
              id: 's1',
              estado: EstadoSolicitud.abierta,
              caducaEn: tester.binding.clock.now().add(
                const Duration(minutes: 28),
              ),
              referencia: 'Portal verde, frente a la farmacia',
              destino: 'Calle Maceo entre Colón y Unión',
              domicilio: entero,
            );
          await conPedido(tester, pedidos, escala: 2);
          expect(tester.takeException(), isNull);
        },
      );
    }
  });

  group('en el archivo', () {
    ViajePasado pasado(Map<String, Object?> d, {bool conductor = true}) {
      final fecha = DateTime.now().subtract(const Duration(days: 2));
      return ViajePasado.deFila({
        'id': 'v1',
        'archivado': fecha.toUtc().toIso8601String(),
        'estado': 'completada',
        'fecha': fecha.toUtc().toIso8601String(),
        'conductor': conductor,
        'nombre': 'Ana Torres',
        'desde': 'Portal verde',
        'destino': 'Calle Maceo 14',
        'precio': 200,
        'moneda': 'CUP',
        'domicilio': {
          'tipo': 'Paquete',
          'cobro': 1500,
          'paga': 'manda',
          'entregado_en': fecha.toUtc().toIso8601String(),
          ...d,
        },
      });
    }

    testWidgets('se sabe cómo se entregó, sin la dirección de quien recibió', (
      tester,
    ) async {
      movil(tester, alto: 1600);
      final v = pasado({'entrega': 'por_aclarar', 'motivo': 'otra_persona'});
      expect(v.aMapa().toString(), isNot(contains('Maceo')));
      expect(ViajePasado.deFila(v.aMapa()).domicilio!.motivo, 'otra_persona');
      final archivo = ArchivoFalso()..viajes = [v];
      await conductor(tester, PedidosFalso(), archivo: archivo);
      await tocar(tester, 'destino-1');
      if (clave('ir-a-mi-dia').evaluate().isNotEmpty) {
        await tocar(tester, 'ir-a-mi-dia');
      }
      expect(find.textContaining('cuenta solo tu envío'), findsOneWidget);
      expect(find.text('Domicilio · Paquete'), findsOneWidget);
      expect(find.text('Por aclarar'), findsOneWidget);
      await tocar(tester, 'viaje-pasado-v1');
      expect(find.text('Tu domicilio'), findsOneWidget);
      expect(find.text('Lo recibió otra persona.'), findsOneWidget);
      expect(clave('viaje-pedir-otra-vez'), findsNothing);
    });
  });
}
