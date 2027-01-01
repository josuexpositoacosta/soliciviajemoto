import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soliciviajemoto/features/actividades/avisos.dart';
import 'package:soliciviajemoto/features/auxilio/auxilio.dart';
import 'package:soliciviajemoto/features/avisos/avisos_firebase.dart';
import 'package:soliciviajemoto/features/funciones/funciones.dart';
import 'package:soliciviajemoto/features/inicio/compartir_posicion.dart';
import 'package:soliciviajemoto/features/pedidos/pedido.dart';

import 'auxilio_falso.dart';
import 'conductor_test.dart' show cercana;
import 'falsos.dart';
import 'inicio_test.dart' as inicio;
import 'pedidos_falso.dart';
import 'viajes_acordados_test.dart' show clave, conDos;

void main() {
  test('la respuesta a una posición trae la ayuda, los cerrados o nada', () {
    expect(leerPosicion(null).cerrados, isEmpty);
    expect(leerPosicion(null).auxilio, isNull);
    final r = leerPosicion({
      'cerrados': ['s1'],
    });
    expect(r.cerrados, ['s1']);
    expect(r.auxilio, isNull);
  });

  testWidgets(
    'con la app escondida, al conductor le suena que cancelaron, en la misma llamada de la posición y una sola vez',
    (tester) async {
      movil(tester);
      final pedidos = PedidosFalso()
        ..cercanas = [cercana('s1'), cercana('s2')]
        ..asignarme('s1')
        ..asignarme('s2');
      final servicio = ServicioTurnoFalso();
      final auxilio = AuxilioFalso();
      final perfil = inicio.conductor()..disponible = true;
      final puestos = <List<AvisoTelefono>>[];
      await arrancar(
        tester,
        AuthFalso(conSesion: AuthFalso.yunior),
        perfil: perfil,
        pedidos: pedidos,
        servicio: servicio,
        auxilio: auxilio,
        avisarViajes: (a) async => puestos.add(a),
      );
      expect(puestos.last.map((a) => a.clave), ['s1', 's2']);
      esconder(tester);
      await tester.pump();
      final consultas = pedidos.veces('viajes');
      pedidos.viajes.remove('s1');
      auxilio.cerrados.add('s1');
      final antes = auxilio.viajesMirados.length;
      final envios = perfil.intentosPosicion;
      // Parado, cada 10 min dice «sigo aquí».
      for (var i = 0; i < 21; i++) {
        await tester.pump(const Duration(minutes: 1));
      }
      expect(auxilio.viajesMirados[antes], ['s1', 's2']);
      expect(auxilio.viajesMirados.last, ['s2']);
      expect(servicio.viajesCerrados, 1);
      // Ni una consulta más por enterarse.
      expect(pedidos.veces('viajes'), consultas);
      expect(
        perfil.intentosPosicion - envios,
        auxilio.viajesMirados.length - antes,
      );
      // Y ya no se le recuerda.
      expect(puestos.last.map((a) => a.clave), ['s2']);
      volver(tester);
      await tester.pumpAndSettle();
      expect(find.textContaining('ya no está en curso'), findsOneWidget);
    },
  );

  testWidgets('sin viajes, la posición se manda como siempre', (tester) async {
    movil(tester);
    final auxilio = AuxilioFalso();
    final perfil = inicio.conductor()..disponible = true;
    await arrancar(
      tester,
      AuthFalso(conSesion: AuthFalso.yunior),
      perfil: perfil,
      auxilio: auxilio,
      servicio: ServicioTurnoFalso(),
    );
    final caja = ProviderScope.containerOf(
      tester.element(find.byType(MaterialApp)),
    );
    expect(caja.read(viajesQueLlevaProvider), isEmpty);
    expect(perfil.posiciones, isNotEmpty);
    expect(auxilio.viajesMirados, isEmpty);
  });

  testWidgets(
    'si el conductor cancela con la app del cliente delante, el inicio lo dice sin abrir el viaje',
    (tester) async {
      movil(tester);
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        canalAvisos,
        (_) async => null,
      );
      final p = conDos(tester);
      await arrancar(
        tester,
        AuthFalso(conSesion: AuthFalso.yunior),
        pedidos: p,
      );
      await ProviderScope.containerOf(tester.element(find.byType(MaterialApp)))
          .read(almacenFuncionesProvider)
          .recibir('u1', funciones: {'v': '1', 'avisos': <String, dynamic>{}});
      await tester.pumpAndSettle();
      p.solicitudes['viejo'] = Solicitud.desde({
        ...p.solicitudes['viejo']!.aMapa(),
        'estado': 'cancelada',
        'cancelada_por': 'conductor',
      });
      await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
        canalAvisos.name,
        const StandardMethodCodec().encodeMethodCall(
          const MethodCall('llegado'),
        ),
        (_) {},
      );
      await tester.pumpAndSettle();
      expect(find.text('Yunior canceló el viaje'), findsOneWidget);
      expect(clave('llamar-viejo'), findsNothing);
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        canalAvisos,
        null,
      );
    },
  );

  testWidgets('sin Firebase, al volver a la app tras un rato se mira', (
    tester,
  ) async {
    movil(tester);
    final p = conDos(tester);
    await arrancar(tester, AuthFalso(conSesion: AuthFalso.yunior), pedidos: p);
    salirYVolver(tester);
    await tester.pumpAndSettle();
    expect(p.veces('enCurso'), 1);
    await tester.pump(const Duration(minutes: 16));
    p.solicitudes.remove('viejo');
    salirYVolver(tester);
    await tester.pumpAndSettle();
    expect(p.veces('enCurso'), 2);
    expect(clave('llamar-viejo'), findsNothing);
    expect(clave('llamar-nuevo'), findsOneWidget);
  });
}
