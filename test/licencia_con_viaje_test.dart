import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soliciviajemoto/core/router/router.dart';
import 'package:soliciviajemoto/features/inicio/turno.dart';
import 'package:soliciviajemoto/features/licencia/licencia.dart';
import 'package:soliciviajemoto/features/pedidos/pedido.dart';

import 'conductor_test.dart' show cercana;
import 'conductores_falso.dart' show ConductoresFalso, yunior;
import 'falsos.dart';
import 'inicio_test.dart' as inicio;
import 'licencia_test.dart' show activa, caducada;
import 'ofertas_test.dart' show oferta;
import 'pedidos_falso.dart';
import 'pedir_test.dart' show tocar;

Finder clave(String c) => find.byKey(Key(c));
final licenciaPantalla = clave('titulo-licencia');

ProviderContainer caja(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(MaterialApp)));

/// La próxima comprobación dice que caducó.
Future<void> caduca(WidgetTester tester, LicenciaFalsa licencia) async {
  licencia.licencia = caducada;
  caja(tester).read(licenciaProvider.notifier).volverAComprobar().ignore();
  await tester.pumpAndSettle();
}

/// El cliente con el viaje s1 acordado. [recogida]: vacía = ahora mismo.
PedidosFalso delCliente(WidgetTester tester, {DateTime? recogida}) {
  final reloj = tester.binding.clock.now;
  final pedidos = PedidosFalso(reloj: reloj);
  final s = Solicitud(
    id: 's1',
    estado: EstadoSolicitud.asignada,
    caducaEn: reloj().add(const Duration(minutes: 20)),
    referencia: 'Portal verde',
    destino: 'Hospital',
    hora: recogida,
  );
  pedidos.solicitudes['s1'] = s;
  pedidos.viajes['s1'] = pedidos.viajeCon(oferta('o1', 150), s);
  return pedidos;
}

/// F24 · Sin licencia se acaba el viaje ya acordado, y nada más (docs/08-tareas.md).
void main() {
  group('cliente', () {
    Future<void> abrir(
      WidgetTester tester,
      PedidosFalso pedidos,
      LicenciaFalsa licencia, {
      TelefonoFalso? telefono,
      Map<String, Object> memoria = const {},
    }) {
      movil(tester);
      return arrancar(
        tester,
        AuthFalso(conSesion: AuthFalso.yunior),
        pedidos: pedidos,
        licencia: licencia,
        telefono: telefono,
        memoria: memoria,
      );
    }

    testWidgets('caduca con el viaje delante: sigue ahí, y al acabar, a la '
        'licencia', (tester) async {
      final pedidos = delCliente(tester);
      final licencia = LicenciaFalsa(activa);
      final telefono = TelefonoFalso();
      await abrir(tester, pedidos, licencia, telefono: telefono);
      await tocar(tester, 'pedido-en-curso');
      expect(clave('viaje-nombre'), findsOneWidget);

      await caduca(tester, licencia);
      expect(clave('viaje-nombre'), findsOneWidget);
      expect(find.text('P123456'), findsOneWidget);
      await tocar(tester, 'boton-llamar');
      expect(telefono.llamadas, ['tel +53 5 123 4567']);

      // Se puede salir y volver a entrar.
      await tocar(tester, 'boton-volver');
      expect(licenciaPantalla, findsOneWidget);
      await tocar(tester, 'pedido-en-curso');
      await tocar(tester, 'mas-opciones');
      await tocar(tester, 'boton-terminar');
      await tocar(tester, 'confirmar-si');
      expect(pedidos.viajesTerminados, ['s1']);
      // Para pedir otro hace falta licencia.
      expect(clave('boton-volver-a-pedir'), findsNothing);
      await tocar(tester, 'boton-al-inicio');
      expect(licenciaPantalla, findsOneWidget);
      expect(clave('pedido-en-curso'), findsNothing);
    });

    testWidgets('con el viaje no se abre nada más', (tester) async {
      await abrir(tester, delCliente(tester), LicenciaFalsa(caducada));
      expect(licenciaPantalla, findsOneWidget);
      expect(clave('pedido-en-curso'), findsOneWidget);
      for (final ruta in [
        Rutas.inicio,
        Rutas.pedir,
        Rutas.ofertas,
        Rutas.buscarConductor,
        Rutas.viajeConductor('s1'),
      ]) {
        caja(tester).read(routerProvider).go(ruta);
        await tester.pumpAndSettle();
        expect(licenciaPantalla, findsOneWidget, reason: ruta);
      }
    });

    testWidgets('un pedido sin conductor, o un viaje olvidado, no la abren', (
      tester,
    ) async {
      final ahora = tester.binding.clock.now();
      final abierto = PedidosFalso()
        ..solicitudes['s1'] = Solicitud(
          id: 's1',
          estado: EstadoSolicitud.abierta,
          caducaEn: ahora.add(const Duration(minutes: 20)),
        );
      final olvidado = delCliente(
        tester,
        recogida: ahora.subtract(const Duration(hours: 13)),
      );
      for (final pedidos in [abierto, olvidado]) {
        await abrir(tester, pedidos, LicenciaFalsa(caducada));
        expect(licenciaPantalla, findsOneWidget);
        expect(clave('pedido-en-curso'), findsNothing);
        caja(tester).read(routerProvider).go(Rutas.viaje);
        await tester.pumpAndSettle();
        expect(licenciaPantalla, findsOneWidget);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('sin red vale lo guardado', (tester) async {
      final licencia = LicenciaFalsa(activa);
      await abrir(tester, delCliente(tester), licencia);
      await tocar(tester, 'pedido-en-curso');
      await caduca(tester, licencia);
      final memoria = await guardado();
      await tester.pumpWidget(const SizedBox());

      final telefono = TelefonoFalso();
      await abrir(
        tester,
        delCliente(tester)
          ..fallos['enCurso'] = [sinRed]
          ..fallos['solicitud'] = [sinRed],
        LicenciaFalsa()..sinRed = true,
        telefono: telefono,
        memoria: memoria,
      );
      expect(licenciaPantalla, findsOneWidget);
      await tocar(tester, 'pedido-en-curso');
      await tocar(tester, 'boton-llamar');
      expect(telefono.llamadas, ['tel +53 5 123 4567']);
    });

    testWidgets(
      'a «Mis conductores» se les llama, sin consultar, pedir ni quitar',
      (tester) async {
        movil(tester);
        final conductores = ConductoresFalso();
        final telefono = TelefonoFalso();
        await arrancar(
          tester,
          AuthFalso(conSesion: AuthFalso.yunior),
          licencia: LicenciaFalsa(caducada),
          conductores: conductores,
          telefono: telefono,
          memoria: {
            'copia.conductores': jsonEncode({
              'usuario': AuthFalso.yunior.id,
              'datos': {
                'hora': null,
                'lista': [yunior.aMapa()],
              },
            }),
          },
        );
        await tocar(tester, 'ver-mis-conductores');
        expect(find.text('Yunior Pérez Muñoz'), findsOneWidget);
        expect(find.text('Teléfono: +53 5 123 4567'), findsOneWidget);
        expect(clave('menu-conductor'), findsNothing);
        expect(clave('quitar-conductor'), findsNothing);
        expect(clave('pedirle'), findsNothing);
        await tocar(tester, 'boton-llamar');
        expect(telefono.llamadas, ['tel +53 5 123 4567']);
        expect(conductores.llamadas, isEmpty);
      },
    );
  });

  group('conductor', () {
    testWidgets('caduca con el viaje delante: llega y termina sin perder la '
        'posición; después, a la licencia', (tester) async {
      movil(tester);
      final pedidos = PedidosFalso(reloj: tester.binding.clock.now)
        ..cercanas = [cercana('s1')]
        ..asignarme('s1', telefono: '+53 5 765 4321');
      final licencia = LicenciaFalsa(activa);
      final servicio = ServicioTurnoFalso();
      final telefono = TelefonoFalso();
      await arrancar(
        tester,
        AuthFalso(conSesion: AuthFalso.yunior),
        perfil: inicio.conductor()..disponible = true,
        pedidos: pedidos,
        licencia: licencia,
        servicio: servicio,
        telefono: telefono,
      );
      await tocar(tester, 'viaje-s1');

      await caduca(tester, licencia);
      expect(find.text('Ana Torres'), findsOneWidget);
      expect(servicio.enMarcha, isTrue);
      expect(servicio.aviso, AvisoTurno.viaje);
      final consultas = pedidos.veces('cercanas');
      await tocar(tester, 'boton-llamar');
      expect(telefono.llamadas, ['tel +53 5 765 4321']);

      await tocar(tester, 'boton-volver');
      expect(licenciaPantalla, findsOneWidget);
      await tester.pump(const Duration(minutes: 3));
      await tester.pumpAndSettle();
      expect(pedidos.veces('cercanas'), consultas);
      await tocar(tester, 'viaje-s1');
      await tocar(tester, 'boton-ya-llegue');
      await tocar(tester, 'boton-terminar');
      await tocar(tester, 'confirmar-si');
      expect(pedidos.viajesTerminados, ['s1']);
      // Ve lo que le pagan, y de ahí solo se sale a la licencia.
      expect(clave('viaje-terminado'), findsOneWidget);
      expect(clave('ver-mi-dia'), findsNothing);
      await tocar(tester, 'boton-al-inicio');
      expect(licenciaPantalla, findsOneWidget);
      expect(clave('viaje-s1'), findsNothing);
      expect(servicio.enMarcha, isFalse);
    });

    testWidgets('con un viaje para luego, la posición espera a su hora', (
      tester,
    ) async {
      movil(tester);
      final reloj = tester.binding.clock.now;
      final pedidos = PedidosFalso(reloj: reloj)
        ..cercanas = [
          cercana('s1', hora: reloj().add(const Duration(hours: 2))),
        ]
        ..asignarme('s1');
      final servicio = ServicioTurnoFalso();
      await arrancar(
        tester,
        AuthFalso(conSesion: AuthFalso.yunior),
        perfil: inicio.conductor()..disponible = true,
        pedidos: pedidos,
        licencia: LicenciaFalsa(caducada),
        servicio: servicio,
      );
      expect(clave('viaje-s1'), findsOneWidget);
      expect(servicio.enMarcha, isFalse);
      await tester.pump(const Duration(minutes: 76));
      await tester.pumpAndSettle();
      expect(servicio.enMarcha, isTrue);
    });
  });
}
