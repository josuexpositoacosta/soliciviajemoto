import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soliciviajemoto/core/fallos.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/features/auth/auth_repositorio.dart';
import 'package:soliciviajemoto/features/cerca/buscar_guardados.dart';
import 'package:soliciviajemoto/features/cerca/cerca.dart';
import 'package:soliciviajemoto/features/cerca/cerca_control.dart';
import 'package:soliciviajemoto/features/cerca/ficha.dart';
import 'package:soliciviajemoto/features/inicio/cercania.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';

import 'falsos.dart';

const yo = LatLng(22.4, -79.96);
final hora = DateTime(2026, 12, 22, 18, 40);

TransporteEnMapa a(
  double metros, {
  int hace = 0,
  String? ficha,
  TipoTransporte tipo = TipoTransporte.moto,
}) => TransporteEnMapa(
  LatLng(yo.latitude + metros / 110750, yo.longitude),
  metros,
  haceMin: hace,
  ficha: ficha,
  tipo: tipo,
);

Ficha ficha(String id, String nombre) =>
    Ficha(id: id, nombre: nombre, tipo: TipoTransporte.moto, marca: 'Suzuki');

Cerca cerca(List<TransporteEnMapa> t, [List<Ficha> fichas = const []]) => Cerca(
  transportes: t,
  hora: hora,
  ciudad: 'Santa Clara',
  desdePunto: yo,
  fichas: {for (final f in fichas) f.id: FichaGuardada(f, hora)},
);

void main() {
  group('lo guardado', () {
    test('edades: normal, hace rato y fuera', () {
      final c = cerca([a(100), a(200, hace: 25), a(300, hace: 29)]);
      List<EdadPosicion> a10(int min) => [
        for (final v in c.vistos(ahora: hora.add(Duration(minutes: min))))
          v.estado,
      ];
      expect(a10(0), everyElement(EdadPosicion.reciente));
      expect(a10(10), [
        EdadPosicion.reciente,
        EdadPosicion.haceRato,
        EdadPosicion.haceRato,
      ]);
      expect(a10(95), [EdadPosicion.haceRato, EdadPosicion.haceRato]);
      expect(a10(121), isEmpty);
      expect(EdadPosicion.de(const Duration(minutes: 30)).name, 'reciente');
      expect(EdadPosicion.de(const Duration(hours: 2)).name, 'haceRato');
    });

    test('un reloj atrasado no da edades negativas', () {
      final v = cerca([a(100, hace: 3)])
          .vistos(ahora: hora.subtract(const Duration(days: 1)));
      expect(v.single.edad, const Duration(minutes: 3));
    });

    test('al moverse cambian distancia y orden, sin red', () {
      final c = cerca([a(300), a(2000)]);
      expect([for (final v in c.vistos(ahora: hora)) v.distancia], [300, 2000]);
      final alla = LatLng(yo.latitude + 2000 / 110750, yo.longitude);
      final v = c.vistos(ahora: hora, yo: alla);
      expect(v.first.transporte.punto, c.transportes.last.punto);
      expect(v.first.distancia, 0);
      expect(v.last.distancia, closeTo(1700, 100));
    });

    test('casi sin moverse valen las distancias del servidor', () {
      // La distancia de esta no es la de su punto: si se recalculara, se notaría.
      final c = cerca([const TransporteEnMapa(LatLng(22.5, -79.96), 700)]);
      final v = c.vistos(ahora: hora, yo: const LatLng(22.4002, -79.96));
      expect(v.single.distancia, 700);
    });

    test('filtra por distancia y tipo', () {
      final c = cerca([a(300), a(900, tipo: TipoTransporte.bicitaxi), a(4000)]);
      int quedan(FiltroCerca f) => c.vistos(ahora: hora, filtro: f).length;
      expect(quedan(const FiltroCerca()), 3);
      expect(quedan(const FiltroCerca(metros: 1000)), 2);
      expect(quedan(const FiltroCerca(tipos: {TipoTransporte.bicitaxi})), 1);
      expect(
        quedan(
          const FiltroCerca(metros: 500, tipos: {TipoTransporte.bicitaxi}),
        ),
        0,
      );
    });

    test('ampliar abre lo justo: antes la distancia que los tipos', () {
      final todos = cerca([a(900, tipo: TipoTransporte.bicitaxi), a(4000)])
          .todos(ahora: hora);
      FiltroCerca? ampliado(
        int metros, [
        Set<TipoTransporte> tipos = const {},
      ]) => FiltroCerca(metros: metros, tipos: tipos).ampliado(todos);
      expect(ampliado(1000), isNull, reason: 'ya sale uno');
      expect(ampliado(500)!.metros, 1000);
      final moto = ampliado(500, {TipoTransporte.moto})!;
      expect(moto.metros, 5000);
      expect(moto.tipos, {TipoTransporte.moto});
      expect(ampliado(1000, {TipoTransporte.auto})!.tipos, isEmpty);
      expect(const FiltroCerca(metros: 500).ampliado(const []), isNull);
    });

    test('la última parada es hasta donde llega un pedido', () {
      expect(const FiltroCerca().paradas, [500, 1000, 2000, 3000, 5000, 10000]);
      const lejos = FiltroCerca(tope: 25000);
      expect(lejos.metros, 25000);
      expect(lejos.paradas.last, 25000);
      expect(const FiltroCerca(tope: 5000).paradas, [
        500,
        1000,
        2000,
        3000,
        5000,
      ]);
      final todos = cerca([a(20000)]).todos(ahora: hora);
      expect(lejos.con(metros: 500).ampliado(todos)!.metros, 25000);
      expect(const FiltroCerca(metros: 500).ampliado(todos), isNull);
    });

    test('el elegido se reconoce después de otra consulta', () {
      final c = cerca([a(300, ficha: 'f1'), a(900), a(900)]);
      final vistos = c.todos(ahora: hora);
      final conFicha = ElegidoCerca.de(vistos.first, c);
      // Dos iguales en el mismo sitio.
      final segundo = ElegidoCerca.de(vistos.last, c);
      expect(c.donde(segundo), 2);
      final otra = c.con(
        transportes: [
          a(900),
          a(500, ficha: 'f1'),
        ],
        hora: hora.add(const Duration(minutes: 1)),
        desdePunto: yo,
      );
      expect(otra.donde(conFicha), 1, reason: 'se movió');
      expect(otra.donde(segundo), 0);
      expect(otra.donde(ElegidoCerca.deFicha(ficha('f9', 'Ana'))), isNull);
    });

    test('va y vuelve del teléfono con sus fichas', () {
      final v = Cerca.desde(
        cerca([a(300, hace: 4, ficha: 'f1')], [ficha('f1', 'Yunior')]).aMapa(),
      );
      expect(v.hora, hora);
      expect(v.desdePunto, yo);
      final c = v.vistos(ahora: hora).single;
      expect(c.ficha!.nombre, 'Yunior');
      expect(c.ficha!.marca, 'Suzuki');
      expect(c.edad, const Duration(minutes: 4));
    });
  });

  group('las fichas', () {
    test('solo se piden las que faltan o caducaron', () {
      final c = cerca(
        [a(1, ficha: 'f1'), a(2, ficha: 'f2'), a(3), a(4, ficha: 'f2')],
        [ficha('f1', 'Yunior')],
      );
      expect(c.fichasQueFaltan(hora), ['f2']);
      expect(c.fichasQueFaltan(hora.add(const Duration(days: 8))), [
        'f1',
        'f2',
      ]);
    });

    test('quien no sale en la consulta nueva desaparece del teléfono', () {
      final c =
          cerca(
            [a(1, ficha: 'f1'), a(2, ficha: 'f2')],
            [ficha('f1', 'Yunior'), ficha('f2', 'Ana')],
          ).con(
            transportes: [a(1, ficha: 'f1')],
            hora: hora,
            desdePunto: yo,
          );
      expect(c.fichas.keys, ['f1']);
    });

    test('la que el servidor no devuelve se borra y no se vuelve a pedir', () {
      final c = cerca(
        [a(1, ficha: 'f1'), a(2, ficha: 'f2')],
        [ficha('f1', 'Yunior')],
      ).conFichas(['f1', 'f2'], [ficha('f2', 'Ana')], hora);
      expect(c.fichas.keys, ['f2']);
      expect(c.transportes.first.ficha, isNull);
      expect(c.fichasQueFaltan(hora), isEmpty);
    });
  });

  group('buscar sin red', () {
    test('por nombre, con faltas y en cualquier orden', () {
      List<String> busca(String t) => buscarPorNombre(t, const [
        'Yunior Pérez Muñoz',
        'Juana Díaz',
        'Yuniel Sosa',
        'Ana Valdés',
      ], (n) => n);
      expect(busca('yunier peres'), ['Yunior Pérez Muñoz']);
      expect(busca('perez yunior'), ['Yunior Pérez Muñoz']);
      expect(busca('baldes'), ['Ana Valdés']);
      expect(busca('ana'), ['Ana Valdés'], reason: 'y no Juana');
      expect(busca('Yunior').first, 'Yunior Pérez Muñoz');
      expect(busca('pedro'), isEmpty);
      expect(busca('yu'), isEmpty, reason: 'menos de tres letras');
    });

    test('un número no se busca por nombre', () {
      expect(ClaseBusqueda.de('P 123456'), ClaseBusqueda.numero);
      expect(ClaseBusqueda.de(' ana '), ClaseBusqueda.nombre);
      expect(ClaseBusqueda.de(' a '), ClaseBusqueda.corta);
      for (final t in ['+53 5 123-4567', '005351234567', '51234567']) {
        expect(telefonoNormal(t), '51234567');
      }
      expect(telefonoNormal('53123456'), '53123456');
    });

    test('entre los guardados, solo con ficha y a cualquier distancia', () {
      final c = cerca(
        [a(300, ficha: 'f1'), a(200)],
        [ficha('f1', 'Yunior Pérez')],
      );
      final v = c.buscar(
        'yunior',
        ahora: hora,
        yo: LatLng(yo.latitude + 0.3, yo.longitude),
      );
      expect(v.single.ficha!.id, 'f1');
      expect(v.single.distancia, greaterThan(10000));
      expect(
        c.buscar('yunior', ahora: hora.add(const Duration(hours: 3))),
        isEmpty,
      );
    });
  });

  test('«Sin conexión desde…»', () {
    String t(DateTime ahora, {DateTime? desde, bool de24 = true}) =>
        sinConexionTexto(desde ?? hora, ahora, de24: de24);
    expect(t(hora), 'Sin conexión desde las 18:40');
    expect(t(hora, de24: false), 'Sin conexión desde las 6:40 p. m.');
    expect(
      t(hora, desde: DateTime(2026, 12, 22, 13, 5), de24: false),
      'Sin conexión desde la 1:05 p. m.',
    );
    expect(
      t(hora.add(const Duration(hours: 8))),
      'Sin conexión desde ayer a las 18:40',
    );
    expect(
      t(hora.add(const Duration(days: 3))),
      'Sin conexión desde el 22/12 a las 18:40',
    );
  });

  group('al consultar', () {
    late CercaniaFalsa servidor;
    late DateTime ahora;

    Future<ProviderContainer> abrir({
      Map<String, Object> memoria = const {},
      String ciudad = 'Santa Clara',
    }) async {
      SharedPreferences.setMockInitialValues(memoria);
      final caja = ProviderContainer(
        overrides: [
          authRepositorioProvider.overrideWithValue(
            AuthFalso(conSesion: AuthFalso.yunior),
          ),
          perfilRepositorioProvider.overrideWithValue(
            PerfilFalso()..ciudad = ciudad,
          ),
          cercaniaProvider.overrideWithValue(servidor),
          relojProvider.overrideWithValue(() => ahora),
        ],
      );
      addTearDown(caja.dispose);
      caja.listen(cercaProvider, (_, _) {});
      for (var i = 0; i < 50; i++) {
        await Future<void>.delayed(Duration.zero);
      }
      return caja;
    }

    EstadoCerca estado(ProviderContainer c) => c.read(cercaProvider).value!;
    Future<void> consultar(ProviderContainer c) =>
        c.read(cercaProvider.notifier).consultar(yo);

    setUp(() {
      ahora = hora;
      servidor = CercaniaFalsa()
        ..transportes = [a(300, ficha: 'f1'), a(900)]
        ..activas = [ficha('f1', 'Yunior')];
    });

    test('pide a todos, hasta donde diga el servidor; las fichas, aparte y una sola vez', () async {
      final c = await abrir();
      expect(servidor.consultas, 0, reason: 'nunca sola');
      await consultar(c);
      expect(servidor.ultimoRadio, FiltroCerca.sinTope);
      expect(servidor.fichasPedidas, isEmpty);
      await c.read(cercaProvider.notifier).pedirFichas();
      await consultar(c);
      await c.read(cercaProvider.notifier).pedirFichas();
      expect(servidor.fichasPedidas, [
        ['f1'],
      ]);
      expect(
        estado(c).guardado!.vistos(ahora: ahora).first.ficha!.nombre,
        'Yunior',
      );
    });

    test(
      '«sin conexión desde» es el primer fallo, también al reabrir',
      () async {
        var c = await abrir();
        await consultar(c);
        servidor.sinRed = true;
        ahora = hora.add(const Duration(minutes: 5));
        await consultar(c);
        final primero = ahora;
        ahora = hora.add(const Duration(minutes: 9));
        await consultar(c);
        expect(estado(c).fallo, Fallo.red);
        expect(estado(c).sinConexionDesde, primero);
        expect(estado(c).guardado!.hora, hora, reason: 'lo guardado sigue');

        await Future<void>.delayed(Duration.zero);
        c = await abrir(memoria: await guardado());
        expect(estado(c).fallo, isNull, reason: 'aún no se ha intentado');
        expect(estado(c).sinConexionDesde, primero);
        expect(estado(c).guardado!.transportes, hasLength(2));

        servidor.sinRed = false;
        await consultar(c);
        expect(estado(c).sinConexionDesde, isNull);
        expect(estado(c).fallo, isNull);
      },
    );

    test('si el servidor contesta mal, conexión hay', () async {
      final c = await abrir();
      servidor.caido = true;
      await consultar(c);
      expect(estado(c).fallo, Fallo.servidor);
      expect(estado(c).sinConexionDesde, isNull);
    });

    test('lo de otra ciudad o de otra cuenta no se enseña', () async {
      var c = await abrir();
      await consultar(c);
      await Future<void>.delayed(Duration.zero);
      final memoria = await guardado();
      c = await abrir(memoria: memoria, ciudad: 'Placetas');
      expect(estado(c).guardado, isNull);
      c = await abrir(
        memoria: {
          'copia.cerca': (memoria['copia.cerca']! as String).replaceFirst(
            '"usuario":"u1"',
            '"usuario":"otro"',
          ),
        },
      );
      expect(estado(c).guardado, isNull);
    });
  });
}
