/// Los toques del conductor en un domicilio, sin internet: guardados con su hora, en orden y sin perderse.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soliciviajemoto/core/copia_local.dart';
import 'package:soliciviajemoto/core/red/aviso_red.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/features/pedidos/domicilio.dart';
import 'package:soliciviajemoto/features/pedidos/entregas.dart';
import 'package:soliciviajemoto/features/pedidos/pedido.dart';
import 'package:soliciviajemoto/features/pedidos/pedidos_repositorio.dart';
import 'package:soliciviajemoto/features/pedidos/pedidos_supabase.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';

import 'falsos.dart';
import 'pedidos_falso.dart';

const d = Domicilio(
  tipo: 'Paquete',
  cobro: 1500,
  cerca: 'Calle Colón',
  recibe: 'Marta Gil',
  telefono: '50000000',
);

final viaje = Viaje(
  id: 's1',
  estado: EstadoSolicitud.asignada,
  soyConductor: true,
  nombre: 'Ana Torres',
  telefono: '51111111',
  precio: 200,
  moneda: 'CUP',
  recogidaEn: DateTime(2027, 6, 1, 12),
  recogida: const LatLng(22.4067, -79.9647),
  destino: 'Calle Maceo 14',
  destinoPunto: const LatLng(22.37, -79.96),
  domicilio: d,
);

void main() {
  late PedidosFalso pedidos;
  late AvisoRedFalso red;
  late DateTime ahora;
  Arranque? arranque;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    ahora = DateTime(2027, 6, 1, 12);
    arranque = (numero: 7, ms: 1000000);
    red = AvisoRedFalso();
    pedidos = PedidosFalso(reloj: () => ahora)
      ..viajes['s1'] = viaje
      ..solicitudes['s1'] = Solicitud(
        id: 's1',
        estado: EstadoSolicitud.asignada,
        caducaEn: DateTime(2100),
      );
  });

  /// La app recién abierta, con lo que haya en el teléfono.
  Future<ProviderContainer> abrir() async {
    final c = ProviderContainer(
      overrides: [
        usuarioConPerfilProvider.overrideWithValue('u1'),
        pedidosRepositorioProvider.overrideWithValue(pedidos),
        relojProvider.overrideWithValue(() => ahora),
        arranqueProvider.overrideWithValue(() async => arranque),
        avisoRedProvider.overrideWithValue(red),
      ],
    );
    addTearDown(c.dispose);
    c.listen(entregasProvider, (_, _) {});
    await pumpEventQueue();
    return c;
  }

  EntregaLocal? la(ProviderContainer c) => c.read(entregasProvider)['s1'];
  EntregasControl control(ProviderContainer c) =>
      c.read(entregasProvider.notifier);

  void pasa(Duration t) {
    ahora = ahora.add(t);
    arranque = (numero: arranque!.numero, ms: arranque!.ms + t.inMilliseconds);
  }

  test('sin red se guarda, sobrevive a cerrar y se manda en orden', () async {
    pedidos.caido = true;
    var c = await abrir();
    await control(c).recogido(viaje);
    await pumpEventQueue();
    pasa(const Duration(minutes: 20));
    expect(await control(c).entregar(viaje, codigo: '4827'), isTrue);
    expect(la(c)!.entregada, isTrue);
    expect(la(c)!.sinComprobar, isTrue);
    // No se finge que el código es bueno.
    expect(la(c)!.domicilio.entrega, isNull);
    pasa(const Duration(minutes: 10));
    await control(c).dinero('s1', devuelto: true);
    await pumpEventQueue();
    expect(pedidos.toques, isEmpty);
    c.dispose();

    // Alguien cambió la hora del teléfono: el contador dice lo que de verdad pasó.
    pasa(const Duration(minutes: 5));
    ahora = ahora.subtract(const Duration(days: 40));
    pedidos.caido = false;
    c = await abrir();
    await pumpEventQueue();
    expect(pedidos.toques, [
      'recogido ${35 * 60}',
      'entregar 4827 ${15 * 60}',
      'dinero si ${5 * 60}',
    ]);
    expect(la(c)!.pendientes, isEmpty);
    expect(la(c)!.domicilio.entrega, Entrega.entregado);
    expect(la(c)!.porHacer, isFalse);
  });

  test('con el teléfono reiniciado y la hora atrasada, cero y no más', () async {
    pedidos.caido = true;
    final c = await abrir();
    await control(c).recogido(viaje);
    await pumpEventQueue();
    arranque = (numero: 8, ms: 50);
    ahora = ahora.subtract(const Duration(days: 1));
    pedidos.caido = false;
    await control(c).mandar();
    expect(pedidos.toques, ['recogido 0']);
  });

  test('se manda solo al volver la red, y repetirlo no lo repite', () async {
    pedidos.caido = true;
    final c = await abrir();
    await control(c).recogido(viaje);
    await pumpEventQueue();
    pedidos.caido = false;
    red.avisar();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(pedidos.toques, ['recogido 0']);
    await control(c).mandar();
    await control(c).recogido(viaje);
    expect(pedidos.toques, hasLength(1));
  });

  test('el código malo gasta un intento y se puede probar otro', () async {
    final c = await abrir();
    expect(await control(c).entregar(viaje, codigo: '1111'), isFalse);
    expect(la(c)!.domicilio.quedan, 2);
    expect(la(c)!.entregada, isFalse);
    expect(la(c)!.pendientes, isEmpty);
    expect(await control(c).entregar(viaje, codigo: '4827'), isTrue);
    expect(la(c)!.domicilio.entrega, Entrega.entregado);
    // Con él delante, sin decir hace cuánto: si no, el servidor lo cerraría sin dejar probar.
    expect(pedidos.toques, ['entregar 1111 ahora', 'entregar 4827 ahora']);
  });

  test('un repaso en marcha no manda la entrega que se está haciendo', () async {
    pedidos.caido = true;
    final c = await abrir();
    await control(c).recogido(viaje);
    await pumpEventQueue();
    pedidos.caido = false;
    final repaso = control(c).mandar();
    final entrega = control(c).entregar(viaje, codigo: '1111');
    await repaso;
    expect(await entrega, isFalse);
    expect(pedidos.toques, ['recogido 0', 'entregar 1111 ahora']);
  });

  test('el código malo sin red queda por aclarar', () async {
    pedidos.caido = true;
    final c = await abrir();
    expect(await control(c).entregar(viaje, codigo: '1111'), isTrue);
    pedidos.caido = false;
    await control(c).mandar();
    expect(la(c)!.domicilio.entrega, Entrega.porAclarar);
    expect(la(c)!.domicilio.motivo, 'codigo');
    expect(la(c)!.entregada, isTrue);
  });

  test('de quien recibe, al entregar, solo queda el nombre', () async {
    final c = await abrir();
    await control(c).entregar(viaje, codigo: '4827');
    final copia = '${await guardado()}';
    expect(copia, contains('Marta'));
    for (final suyo in ['Gil', '50000000', 'Maceo', 'Colón', '-79.96,']) {
      expect(copia, isNot(contains(suyo)), reason: suyo);
    }
    // El de quien lo manda hace falta para llevarle el dinero.
    expect(copia, contains('51111111'));
  });

  test('si lo habían cancelado, se dice y no se manda nada más', () async {
    pedidos.caido = true;
    final c = await abrir();
    await control(c).recogido(viaje);
    await control(c).entregar(viaje, motivo: MotivoSinCodigo.noLoTiene);
    pedidos
      ..caido = false
      ..cancelados.add('s1');
    await control(c).mandar();
    expect(la(c)!.rechazo, Rechazo.cancelado);
    expect(la(c)!.pendientes, isEmpty);
    expect(la(c)!.porHacer, isTrue);
    expect(pedidos.veces('entregar'), 0);
    await control(c).olvidar('s1');
    expect(la(c), isNull);
    expect(await guardado(), isEmpty);
  });

  test('«pronto» deshace el recogido y se puede volver a tocar', () async {
    pedidos.fallos['recogido'] = [
      const PedidoFallido(MotivoFallo.noValido, 'Aún es pronto', campo: 'pronto'),
    ];
    final c = await abrir();
    await control(c).recogido(viaje);
    await pumpEventQueue();
    expect(la(c)!.rechazo, Rechazo.pronto);
    expect(la(c)!.domicilio.recogidoEn, isNull);
    await control(c).recogido(viaje);
    await pumpEventQueue();
    expect(la(c)!.rechazo, isNull);
    expect(la(c)!.domicilio.recogidoEn, isNotNull);
  });

  test('sin permiso para entregar sin código, sigue sin entregar', () async {
    pedidos.fallos['entregar'] = [
      const PedidoFallido(
        MotivoFallo.yaNoSePuede,
        'Pide el código',
        campo: 'sin_codigo',
      ),
    ];
    final c = await abrir();
    await expectLater(
      control(c).entregar(viaje, motivo: MotivoSinCodigo.noLoTiene),
      throwsA(isA<PedidoFallido>()),
    );
    expect(la(c)!.entregada, isFalse);
    expect(la(c)!.pendientes, isEmpty);
    expect(la(c)!.domicilio.sinCodigo, isFalse);
  });

  test('deshacer el dinero: vale lo último que se tocó', () async {
    final c = await abrir();
    await control(c).entregar(viaje, codigo: '4827');
    pedidos.caido = true;
    await control(c).dinero('s1', devuelto: true);
    expect(la(c)!.debeDinero, isFalse);
    await control(c).dinero('s1', devuelto: false);
    await pumpEventQueue();
    expect(la(c)!.debeDinero, isTrue);
    pedidos.caido = false;
    await control(c).mandar();
    expect(pedidos.toques.last, 'dinero no 0');
    expect(pedidos.veces('dinero'), 1);
  });

  test('salir de la cuenta no pierde lo que falta por mandar', () async {
    pedidos.caido = true;
    final c = await abrir();
    await control(c).recogido(viaje);
    await pumpEventQueue();
    await c.read(copiaLocalProvider).borrar();
    expect('${await guardado()}', contains('recogido'));
    pedidos.caido = false;
    await control(c).mandar();
    await c.read(copiaLocalProvider).borrar();
    expect(await guardado(), isEmpty);
  });

  test('salir de la cuenta guarda el cierre de una ayuda sin mandar', () async {
    SharedPreferences.setMockInitialValues({});
    const copia = CopiaLocal();
    const cierre = {
      'cierre': <String, dynamic>{'id': 'a1'},
    };
    await copia.guardar('u1', ParteCopia.auxilio, {
      'pendiente': true,
      ...cierre,
    });
    await copia.borrar();
    expect(
      await copia.leer('u1', ParteCopia.auxilio),
      containsPair('pendiente', true),
    );
    expect(await copia.leer('u2', ParteCopia.auxilio), isNull);
    // Sin nada por mandar, se va.
    await copia.guardar('u1', ParteCopia.auxilio, {'visto': 'ya'});
    await copia.borrar();
    expect(await copia.leer('u1', ParteCopia.auxilio), isNull);
  });

  test('lo mandado se olvida a los siete días; lo que falta, no', () async {
    var c = await abrir();
    await control(c).entregar(viaje, codigo: '4827');
    c.dispose();
    ahora = ahora.add(const Duration(days: 8));
    c = await abrir();
    expect(la(c), isNull);
  });

  test('lo que contesta el servidor', () {
    expect(leerEntrega({'estado': 'codigo_mal', 'quedan': 1}).entrega, isNull);
    expect(leerEntrega({'estado': 'codigo_mal', 'quedan': 1}).quedan, 1);
    expect(
      leerEntrega({'estado': 'entregado', 'en': '2027-06-01T12:00:00Z'}).entrega,
      Entrega.entregado,
    );
    // Uno que esta app no conozca no se da por comprobado.
    expect(leerEntrega({'estado': 'otro'}).entrega, Entrega.porAclarar);
  });
}
