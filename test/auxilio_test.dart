/// La ayuda entre conductores sin pantallas: la ficha, lo que se guarda, lo que se repite sin red y lo que llega por el canal.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soliciviajemoto/core/red/aviso_red.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/features/auxilio/auxilio.dart';
import 'package:soliciviajemoto/features/auxilio/auxilio_control.dart';
import 'package:soliciviajemoto/features/auxilio/auxilio_listas.dart';
import 'package:soliciviajemoto/features/funciones/funciones.dart';
import 'package:soliciviajemoto/features/pedidos/pedidos_repositorio.dart';
import 'package:soliciviajemoto/features/pedidos/pedidos_supabase.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';

import 'auxilio_falso.dart';
import 'falsos.dart';

const _aqui = LatLng(22.4067, -79.9647);
const _conectado = Aviso(TipoAviso.conectado);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AuxilioFalso servidor;
  late AvisoRedFalso red;
  late DateTime ahora;
  late int ids;

  setUp(() {
    SharedPreferences.setMockInitialValues(ayudaEncendida());
    ahora = DateTime(2027, 6, 1, 12);
    red = AvisoRedFalso();
    servidor = AuxilioFalso()..reloj = () => ahora;
    ids = 0;
  });

  /// La app recién abierta, con lo que haya en el teléfono.
  Future<ProviderContainer> abrir() async {
    final c = ProviderContainer(
      overrides: [
        usuarioConPerfilProvider.overrideWithValue('u1'),
        auxilioRepositorioProvider.overrideWithValue(servidor),
        relojProvider.overrideWithValue(() => ahora),
        avisoRedProvider.overrideWithValue(red),
        nuevoIdProvider.overrideWithValue(() => 'p${++ids}'),
      ],
    );
    addTearDown(c.dispose);
    c
      ..listen(funcionesProvider, (_, _) {})
      ..listen(auxilioProvider, (_, _) {});
    await pumpEventQueue();
    return c;
  }

  AuxilioEstado de(ProviderContainer c) => c.read(auxilioProvider);
  AuxilioControl control(ProviderContainer c) =>
      c.read(auxilioProvider.notifier);
  Future<PedidoFallido?> pedir(ProviderContainer c) => control(c).pedir(
    tipo: 'Ponche',
    icono: 'ponche',
    pago: true,
    nota: null,
    punto: _aqui,
  );
  Future<void> avisa(ProviderContainer c, Aviso a) async {
    control(c).alAvisar(a);
    await pumpEventQueue();
  }

  /// El servidor cambia la ficha y lo dice por el canal.
  Future<void> cambia(ProviderContainer c, Map<String, Object?> f) async {
    servidor.fichas['p1'] = {...servidor.fichas['p1']!, ...f};
    await avisa(c, const Aviso(TipoAviso.auxilio, 'p1'));
  }

  test('la ficha va y vuelve entera, con la hora de la posición', () {
    final f = Auxilio.desde(
      ficha(
        ahora,
        estado: 'en_camino',
        mas: {
          'nota': 'Rueda de atrás',
          'm': 1200,
          'con': {...yuniorAyuda, 'lat': 22.41, 'lon': -79.97, 'hace_s': 90},
        },
      ),
      ahora: ahora,
    );
    expect(f.con!.visto, ahora.subtract(const Duration(seconds: 90)));
    final otra = Auxilio.desde(
      f.aMapa(),
      ahora: ahora.add(const Duration(days: 1)),
    );
    expect(otra.aMapa(), f.aMapa());
    expect(otra.con!.visto, f.con!.visto);
    expect(otra.con!.chapa, 'P123456');
    // Un estado de una versión que esta app no conoce no se queda abierto.
    expect(
      Auxilio.desde({...f.aMapa(), 'estado': 'otro'}, ahora: ahora).vivo,
      isFalse,
    );
  });

  test('las listas: de fábrica con sus números, y las de control', () {
    expect(
      [for (final e in listasDeFabrica.emergencias) '${e.dato} ${e.nombre}'],
      ['104 Ambulancia', '105 Bomberos', '106 Policía'],
    );
    final leidas = leerListasAuxilio({
      'tipos': [
        {'nombre': 'Batería', 'icono': 'bateria'},
      ],
      'emergencias': [
        {'nombre': 'Sin número'},
        {'nombre': 'Tránsito', 'dato': '18806'},
      ],
      'v': 'x',
    })!;
    expect(leidas.emergencias.single.dato, '18806');
    // Sin ningún número no vale: quedan los de fábrica.
    expect(
      leerListasAuxilio({
        'tipos': [
          {'nombre': 'Batería'},
        ],
        'emergencias': <dynamic>[],
      }),
      isNull,
    );
  });

  test('el id de los dos avisos del canal', () {
    expect(
      solicitudDe({
        'payload': {'solicitud': 'a1'},
      }),
      'a1',
    );
    expect(
      solicitudDe({
        'payload': {'auxilio': 'a2', 'lat': 22.4, 'lon': -79.9},
      }),
      'a2',
    );
    expect(TipoAviso.auxilioPosicion.evento, 'auxilio_posicion');
    expect(TipoAviso.viaje.evento, 'viaje');
  });

  group('pedir', () {
    test('sin red se queda, y al volver sale con el mismo id', () async {
      servidor.caido = true;
      final c = await abrir();
      expect((await pedir(c))!.dudoso, isTrue);
      expect(de(c).noSalio, isTrue);
      expect(de(c).actual, isNull);
      await control(c).mandarPedido();
      servidor.caido = false;
      red.avisar();
      await pumpEventQueue();
      expect(de(c).pedido, isNull);
      expect(de(c).actual!.avisados, 6);
      expect(servidor.fichas.keys, ['p1']);
      expect(servidor.llamadas, everyElement(startsWith('pedir p1 ')));
      expect(servidor.llamadas, hasLength(3));
    });

    test('salió pero se perdió la respuesta: no hay dos avisos', () async {
      servidor.pierdeRespuesta = true;
      var c = await abrir();
      await pedir(c);
      expect(de(c).noSalio, isTrue);
      c.dispose();
      servidor.pierdeRespuesta = false;
      c = await abrir();
      expect(de(c).actual!.id, 'p1');
      expect(servidor.fichas, hasLength(1));
    });

    test('uno de hace rato no sale solo: su sitio ya no es de ahora', () async {
      servidor.caido = true;
      final c = await abrir();
      await pedir(c);
      servidor.caido = false;
      ahora = ahora.add(const Duration(minutes: 11));
      red.avisar();
      await pumpEventQueue();
      expect(control(c).pedidoVale, isFalse);
      expect(servidor.veces('pedir'), 1);
      expect(servidor.veces('actual p1'), 1);
      expect(servidor.fichas, isEmpty);
      // Al pedirlo otra vez sigue siendo el mismo.
      expect(await pedir(c), isNull);
      expect(servidor.fichas.keys, ['p1']);
    });

    test('«ya no hace falta» cancela también el que quizá salió', () async {
      servidor.pierdeRespuesta = true;
      final c = await abrir();
      await pedir(c);
      await control(c).olvidarPedido();
      expect(de(c).hay, isFalse);
      expect(servidor.fichas['p1']!['estado'], 'cancelado');
    });

    test('ya tenía una, de otro teléfono: la enseña', () async {
      servidor
        ..fichas['a9'] = ficha(ahora, id: 'a9')
        ..fallo = const PedidoFallido(
          MotivoFallo.yaNoSePuede,
          'Ya tienes un aviso abierto.',
          campo: 'en_marcha',
        );
      final c = await abrir();
      expect((await pedir(c))!.campo, 'en_marcha');
      expect(de(c).pedido, isNull);
      expect(de(c).actual!.id, 'a9');
    });
  });

  group('en marcha', () {
    test('cerrar la app: al volver sigue ahí, y pregunta una vez', () async {
      var c = await abrir();
      await pedir(c);
      c.dispose();
      servidor.fichas['p1'] = ficha(ahora, estado: 'en_camino');
      c = await abrir();
      expect(de(c).actual!.estado, EstadoAuxilio.buscando);
      await avisa(c, _conectado);
      expect(de(c).actual!.con!.nombre, 'Yunior Pérez');
      expect(servidor.veces('actual'), 1);
    });

    test('sin ayuda abierta solo pregunta una vez; apagada, nunca', () async {
      final c = await abrir();
      await avisa(c, _conectado);
      await avisa(c, _conectado);
      expect(servidor.llamadas, ['actual']);
      SharedPreferences.setMockInitialValues({});
      servidor.llamadas.clear();
      final apagada = await abrir();
      await avisa(apagada, _conectado);
      expect(servidor.llamadas, isEmpty);
    });

    test('la posición llega por el canal sin preguntar', () async {
      final c = await abrir();
      await pedir(c);
      await cambia(c, ficha(ahora, estado: 'en_camino'));
      final antes = servidor.llamadas.length;
      ahora = ahora.add(const Duration(minutes: 3));
      const punto = LatLng(22.41, -79.97);
      await avisa(c, const Aviso(TipoAviso.auxilioPosicion, 'p1', punto));
      expect(de(c).actual!.con!.punto, punto);
      expect(de(c).actual!.con!.visto, ahora);
      expect(de(c).actual!.con!.chapa, 'P123456');
      // La de otra ayuda no cuenta.
      await avisa(
        c,
        const Aviso(TipoAviso.auxilioPosicion, 'a9', LatLng(20, -75)),
      );
      expect(de(c).actual!.con!.punto, punto);
      expect(servidor.llamadas, hasLength(antes));
    });

    test('quien venía no puede: se vuelve a buscar y se dice', () async {
      final c = await abrir();
      await pedir(c);
      await cambia(c, ficha(ahora, estado: 'en_camino'));
      servidor.fichas['p1'] = ficha(ahora);
      await avisa(c, const Aviso(TipoAviso.auxilio, 'p1'));
      expect(de(c).actual!.estado, EstadoAuxilio.buscando);
      expect(de(c).seFue, 'Yunior Pérez');
      await cambia(c, ficha(ahora, estado: 'en_camino'));
      expect(de(c).seFue, isNull);
    });

    test('caducada: recuerda a cuántos se avisó', () async {
      final c = await abrir();
      await pedir(c);
      servidor.fichas['p1'] = ficha(ahora, estado: 'caducado');
      await avisa(c, const Aviso(TipoAviso.auxilio, 'p1'));
      expect(de(c).actual!.estado, EstadoAuxilio.caducado);
      expect(de(c).actual!.avisados, 6);
      control(c).visto();
      await pumpEventQueue();
      expect(de(c).hay, isFalse);
      // Vista, no vuelve a salir.
      await avisa(c, const Aviso(TipoAviso.auxilio, 'p1'));
      expect(de(c).hay, isFalse);
    });

    test('sin red se sabe que lo que se ve es de antes', () async {
      final c = await abrir();
      await pedir(c);
      servidor.caido = true;
      ahora = ahora.add(const Duration(minutes: 5));
      await avisa(c, _conectado);
      expect(de(c).sinRed, isTrue);
      expect(de(c).visto, ahora.subtract(const Duration(minutes: 5)));
      servidor.caido = false;
      red.avisar();
      await pumpEventQueue();
      expect(de(c).sinRed, isFalse);
    });
  });

  group('terminar', () {
    test('sin red se guarda y sale sola, aunque se cierre la app', () async {
      var c = await abrir();
      await pedir(c);
      await cambia(c, ficha(ahora, estado: 'en_camino'));
      servidor.caido = true;
      expect((await control(c).terminar())!.dudoso, isTrue);
      expect(de(c).actual!.estado, EstadoAuxilio.terminado);
      expect((await control(c).agradecer('Muy rápido'))!.dudoso, isTrue);
      expect(de(c).hay, isFalse);
      await pumpEventQueue();
      c.dispose();
      servidor
        ..caido = false
        ..llamadas.clear();
      c = await abrir();
      expect(servidor.llamadas, contains('cerrar p1 Muy rápido'));
      expect(de(c).cierre, isNull);
      expect(servidor.fichas['p1']!['gracias'], 'Muy rápido');
    });

    test('una respuesta de antes no la reabre', () async {
      final c = await abrir();
      await pedir(c);
      servidor.caido = true;
      await control(c).cancelar();
      await avisa(c, const Aviso(TipoAviso.auxilio, 'p1'));
      expect(de(c).hay, isFalse);
      expect(servidor.veces('actual'), 0);
    });

    test('quien ayuda: voy, llegué, lo ayudé, y las gracias después', () async {
      servidor.fichas['p1'] = ficha(ahora, soy: 'cerca');
      final c = await abrir();
      await avisa(c, const Aviso(TipoAviso.auxilio, 'p1'));
      expect(de(c).cerca!.id, 'p1');
      expect(de(c).hay, isFalse);
      expect(await control(c).voy('p1'), isNull);
      expect(de(c).cerca, isNull);
      expect(de(c).actual!.soy, SoyAuxilio.ayuda);
      expect(await control(c).llegue(), isNull);
      expect(de(c).actual!.llegadaEn, ahora);
      expect(await control(c).terminar(), isNull);
      control(c).visto();
      expect(de(c).hay, isFalse);
      await cambia(c, {'gracias': 'Muchas gracias'});
      expect(de(c).actual!.gracias, 'Muchas gracias');
    });

    test('«no puedo ir» la suelta', () async {
      servidor.fichas['p1'] = ficha(ahora, soy: 'ayuda', estado: 'en_camino');
      final c = await abrir();
      await avisa(c, _conectado);
      expect(await control(c).noPuedoIr(), isNull);
      expect(servidor.llamadas.last, 'dejar p1');
      expect(de(c).hay, isFalse);
    });
  });
}
