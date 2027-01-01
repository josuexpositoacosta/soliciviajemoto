import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soliciviajemoto/core/copia_local.dart';
import 'package:soliciviajemoto/core/router/rutas.dart';
import 'package:soliciviajemoto/features/inicio/inicio_pantalla.dart';
import 'package:soliciviajemoto/features/negocios/mi_negocio.dart';
import 'package:soliciviajemoto/features/negocios/negocio.dart';
import 'package:soliciviajemoto/features/negocios/negocios_pantalla.dart';
import 'package:soliciviajemoto/features/negocios/por_mandar.dart';
import 'package:soliciviajemoto/features/pedidos/telefono.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

import 'falsos.dart';
import 'inicio_test.dart' show conductor;
import 'pedidos_falso.dart';
import 'pedir_test.dart' show tocar;

/// Un punto, en base64.
const fotoDePrueba =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==';

class ServidorFalso {
  final llamadas = <(String, Map<String, dynamic>)>[];
  bool sinRed = false;
  PostgrestException? rechaza;
  List<Map<String, dynamic>> filas = [_fila];

  static const Map<String, dynamic> _fila = {
    'id': 'n1',
    'nombre': 'Taller Los Pinos',
    'categoria': 1,
    'lat': 22.4075,
    'lon': -79.9647,
    'horario': [
      {
        'dias': [1, 2, 3, 4, 5, 6, 7],
        'de': '00:00',
        'a': '24:00',
      },
    ],
    'articulo': {'nombre': 'Coger un ponche', 'precio': 200},
  };

  Iterable<String> get funciones => llamadas.map((l) => l.$1);

  Future<Object?> call(String funcion, Map<String, dynamic> datos) async {
    llamadas.add((funcion, datos));
    if (sinRed) throw http.ClientException('sin red');
    if (rechaza case final r?) throw r;
    return switch (funcion) {
      'negocio_listas' => {
        'v': '1',
        'categorias': [
          {'id': 1, 'nombre': 'Ponchera', 'icono': 'ponchera'},
          {'id': 2, 'nombre': 'Combustible', 'icono': 'combustible'},
        ],
        'km': [5, 20],
        'denuncias': [
          {'nombre': 'El precio no es ese', 'icono': 'dinero'},
        ],
      },
      'negocios_cerca' => {'filas': filas},
      'negocio' => {
        ..._fila,
        'direccion': 'Calle Maceo 320',
        'telefono': '50000000',
        'whatsapp': '5350000000',
        'domicilios': true,
        'foto': 'f1',
        'articulos': {
          'cuantos': 6,
          'filas': [
            {'nombre': 'Coger un ponche', 'precio': 200},
          ],
        },
      },
      'foto_negocio' => fotoDePrueba,
      _ => null,
    };
  }
}

Map<String, Object> _memoria({bool negocios = true, bool domicilio = false}) =>
    {
      'copia.funciones': jsonEncode({
        'usuario': 'u1',
        'datos': {
          'v': '1',
          if (negocios) 'negocios': <String, dynamic>{},
          if (domicilio) 'domicilio': {'dom_cobro_max': 5000},
        },
      }),
    };

Future<void> _abrir(
  WidgetTester tester,
  ServidorFalso servidor, {
  TelefonoFalso? telefono,
  Map<String, Object>? memoria,
  double escala = 1,
  AvisoRedFalso? red,
}) async {
  await arrancar(
    tester,
    AuthFalso(conSesion: AuthFalso.yunior),
    negocios: servidor.call,
    telefono: telefono,
    memoria: memoria ?? _memoria(),
    escalaTexto: escala,
    red: red,
  );
  await tocar(tester, 'servicio-negocios');
}

void main() {
  test(
    'el horario: abierto, cerrado, el que pasa de medianoche y cuándo abre',
    () {
      final h = Horario.leer([
        {
          'dias': [1, 2, 3, 4, 5, 6],
          'de': '08:00',
          'a': '18:00',
        },
      ]);
      // El 8 de marzo de 2027 es lunes.
      expect(h.abierto(DateTime(2027, 3, 8, 8)), isTrue);
      expect(h.abierto(DateTime(2027, 3, 8, 18)), isFalse);
      expect(h.abierto(DateTime(2027, 3, 14, 12)), isFalse);
      expect(
        h.proximaApertura(DateTime(2027, 3, 8, 19), de24: true),
        'Abre mañana a las 8:00',
      );
      expect(
        h.proximaApertura(DateTime(2027, 3, 13, 19), de24: true),
        'Abre el lunes a las 8:00',
      );
      expect(h.resumen(de24: true), 'Lunes a sábado, de 8:00 a 18:00');

      final noche = Horario.leer([
        {
          'dias': [1],
          'de': '20:00',
          'a': '02:00',
        },
      ]);
      expect(noche.abierto(DateTime(2027, 3, 8, 23)), isTrue);
      expect(noche.abierto(DateTime(2027, 3, 9, 1)), isTrue);
      expect(noche.abierto(DateTime(2027, 3, 8, 1)), isFalse);
    },
  );

  test('de cuándo es un precio, y el enlace de WhatsApp', () {
    final ahora = DateTime(2027, 3, 8, 9);
    expect(edadDePrecio(DateTime(2027, 3, 8), ahora), 'de hoy');
    expect(edadDePrecio(DateTime(2027, 3, 5), ahora), 'de hace 3 días');
    expect(
      '${uriWhatsapp('50000000', 'Información')}',
      'https://wa.me/5350000000?text=Informaci%C3%B3n',
    );
    expect(
      '${uriWhatsapp('+53 5000 0000', 'Hola')}',
      'https://wa.me/5350000000?text=Hola',
    );
    expect(
      '${uriSms('50000000', '¿Está?')}',
      'sms:50000000?body=%C2%BFEsta%3F',
    );
  });

  group('visitas y llamadas', () {
    late DateTime ahora;
    late ServidorFalso servidor;
    late PorMandar porMandar;

    setUp(() {
      TestWidgetsFlutterBinding.ensureInitialized();
      SharedPreferences.setMockInitialValues({});
      ahora = DateTime(2027);
      servidor = ServidorFalso();
      porMandar = PorMandar(
        usuario: () => 'u1',
        servidor: servidor.call,
        ahora: () => ahora,
        arranque: () async => null,
      );
    });

    test('se juntan: no sale una petición por toque', () async {
      await porMandar.apuntar('n1', 'visita');
      await porMandar.enviar();
      expect(servidor.llamadas, isEmpty);
      ahora = ahora.add(const Duration(minutes: 11));
      await porMandar.apuntar('n1', 'llamada');
      await porMandar.enviar();
      expect(servidor.llamadas.single.$2['p_lote'], [
        {'negocio': 'n1', 'que': 'visita', 'hace_s': 660},
        {'negocio': 'n1', 'que': 'llamada', 'hace_s': 0},
      ]);
      await porMandar.enviar();
      expect(servidor.llamadas, hasLength(1));
    });

    test('apagado, se tiran', () async {
      await porMandar.apuntar('n1', 'visita');
      ahora = ahora.add(const Duration(minutes: 11));
      servidor.rechaza = const PostgrestException(message: '', code: 'PT410');
      await porMandar.enviar();
      servidor.rechaza = null;
      ahora = ahora.add(const Duration(minutes: 11));
      await porMandar.enviar();
      expect(servidor.llamadas, hasLength(1));
    });

    test('la denuncia sin red sale al volver', () async {
      await porMandar.apuntarDenuncia({'p_id': 'd1', 'p_negocio': 'n1'});
      servidor.sinRed = true;
      await porMandar.enviar();
      servidor.sinRed = false;
      ahora = ahora.add(const Duration(minutes: 11));
      await porMandar.enviar();
      await porMandar.enviar();
      expect(servidor.funciones, ['denunciar_negocio', 'denunciar_negocio']);
    });

    test('la denuncia espera a su cuenta aunque se cierre la sesión', () async {
      String? sesion = 'u1';
      final cola = PorMandar(
        usuario: () => sesion,
        servidor: servidor.call,
        ahora: () => ahora,
        arranque: () async => null,
      );
      await cola.apuntarDenuncia({'p_id': 'd1', 'p_negocio': 'n1'});
      sesion = null;
      await const CopiaLocal().borrar();
      sesion = 'u2';
      await cola.enviar();
      expect(servidor.llamadas, isEmpty, reason: 'no es suya');
      sesion = 'u1';
      await cola.enviar();
      await cola.enviar();
      expect(servidor.funciones, ['denunciar_negocio']);
      await const CopiaLocal().borrar();
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getKeys(), isEmpty, reason: 'mandada, ya no se queda');
    });

    test('cambiar de cuenta a mitad del envío no toca lo de la otra', () async {
      var sesion = 'u1';
      late final PorMandar cola;
      var vez = 0;
      cola = PorMandar(
        usuario: () => sesion,
        servidor: (funcion, datos) async {
          if (++vez > 1) return null;
          sesion = 'u2';
          await cola.apuntarDenuncia({'p_id': 'd2', 'p_negocio': 'n1'});
          return null;
        },
        ahora: () => ahora,
        arranque: () async => null,
      );
      await cola.apuntarDenuncia({'p_id': 'd1', 'p_negocio': 'n1'});
      await cola.enviar();
      await cola.enviar();
      expect(vez, 2, reason: 'la de la segunda cuenta también sale');
    });

    // De sesión o pasajero: se queda. Lo que el servidor no quiere: se tira.
    for (final (codigo, veces) in [
      ('PGRST303', 2),
      ('401', 2),
      ('42501', 2),
      ('503', 2),
      ('57014', 2),
      ('PT404', 1),
      ('PT409', 1),
      ('23514', 1),
      ('PT410', 1),
    ]) {
      test('la denuncia que falla con $codigo', () async {
        await porMandar.apuntarDenuncia({'p_id': 'd1', 'p_negocio': 'n1'});
        servidor.rechaza = PostgrestException(message: '', code: codigo);
        await porMandar.enviar();
        servidor.rechaza = null;
        ahora = ahora.add(const Duration(minutes: 11));
        await porMandar.enviar();
        await porMandar.enviar();
        expect(servidor.llamadas, hasLength(veces));
      });
    }
  });

  testWidgets('apagados no se ve nada', (tester) async {
    movil(tester);
    final servidor = ServidorFalso();
    await arrancar(
      tester,
      AuthFalso(conSesion: AuthFalso.yunior),
      negocios: servidor.call,
      memoria: _memoria(negocios: false, domicilio: true),
    );
    expect(find.byKey(const Key('servicio-negocios')), findsNothing);
    expect(find.textContaining('Negocios'), findsNothing);
    expect(servidor.llamadas, isEmpty);
  });

  testWidgets('se busca, se abre la ficha, se llama y se denuncia', (
    tester,
  ) async {
    movil(tester);
    final servidor = ServidorFalso();
    final telefono = TelefonoFalso();
    await _abrir(tester, servidor, telefono: telefono);
    expect(find.text('Taller Los Pinos'), findsOneWidget);
    expect(find.text('Abierto'), findsOneWidget);
    expect(find.text('Coger un ponche 200 CUP'), findsOneWidget);

    await tocar(tester, 'categoria-1');
    expect(servidor.llamadas.last.$2['p_categoria'], 1);
    await tocar(tester, 'buscar-mas-lejos');
    expect(servidor.llamadas.last.$2['p_lejos'], isTrue);

    await tocar(tester, 'negocio-n1');
    expect(find.text('Ver todo (6)'), findsOneWidget);
    // Sin Domicilio encendido no se ofrece.
    expect(find.byKey(const Key('pedir-domicilio-negocio')), findsNothing);
    await tocar(tester, 'llamar-negocio');
    await tocar(tester, 'whatsapp-negocio');
    expect(telefono.llamadas, [
      'tel 50000000',
      'whatsapp 5350000000 Hola, vi tu negocio «Taller Los Pinos» en SoliciViajeMoto. ¿Me puedes dar información?',
    ]);

    await tocar(tester, 'denunciar-negocio');
    await tocar(tester, 'motivo-El precio no es ese');
    await tocar(tester, 'mandar-denuncia');
    expect(servidor.llamadas.last.$2['p_motivo'], 'El precio no es ese');
    expect(find.text('Gracias por avisar'), findsOneWidget);
  });

  testWidgets('la foto se baja solo al tocar «Ver foto», y una vez', (
    tester,
  ) async {
    movil(tester);
    final servidor = ServidorFalso();
    await _abrir(tester, servidor);
    await tocar(tester, 'negocio-n1');
    expect(servidor.funciones, isNot(contains('foto_negocio')));
    servidor.sinRed = true;
    await tocar(tester, 'ver-foto-negocio');
    expect(
      find.text('Sin internet no se puede traer la foto.'),
      findsOneWidget,
    );
    servidor.sinRed = false;
    await tocar(tester, 'reintentar-foto');
    expect(find.byKey(const Key('foto-del-negocio')), findsOneWidget);
    expect(servidor.llamadas.last.$2, {'p_id': 'n1', 'p_foto': 'f1'});
    Navigator.of(tester.element(find.byKey(const Key('foto-del-negocio'))))
        .pop();
    await tester.pumpAndSettle();
    final antes = servidor.llamadas.length;
    await tocar(tester, 'ver-foto-negocio');
    expect(find.byKey(const Key('foto-del-negocio')), findsOneWidget);
    expect(servidor.llamadas, hasLength(antes));
  });

  testWidgets('pedir a domicilio pone la recogida en el negocio', (
    tester,
  ) async {
    movil(tester);
    await _abrir(tester, ServidorFalso(), memoria: _memoria(domicilio: true));
    // Con Domicilio encendido tampoco hay que elegir: tiene su botón en el inicio.
    await tocar(tester, 'negocio-n1');
    await tocar(tester, 'pedir-domicilio-negocio');
    expect(find.byKey(const Key('fichas-tipo')), findsOneWidget);
    expect(find.text('Taller Los Pinos'), findsWidgets);
  });

  testWidgets('sin internet se enseña lo último, diciendo de cuándo es', (
    tester,
  ) async {
    movil(tester);
    final servidor = ServidorFalso();
    await _abrir(tester, servidor);
    Navigator.of(tester.element(find.text('Taller Los Pinos'))).pop();
    await tester.pumpAndSettle();
    servidor.sinRed = true;
    // Con la copia, la hoja del inicio la enseña sin pedir nada; la lista entera está en «Todos».
    final antes = servidor.llamadas.length;
    await tocar(tester, 'servicio-negocios');
    expect(find.byKey(const Key('buscar-negocio')), findsOneWidget);
    expect(find.byKey(const Key('marca-n1')), findsOneWidget);
    expect(servidor.llamadas, hasLength(antes));
    await tocar(tester, 'todos-negocios');
    expect(find.byKey(const Key('negocios-guardados')), findsOneWidget);
    expect(find.textContaining('Sin internet. Esto es de '), findsOneWidget);
    expect(find.text('¿Abierto?'), findsOneWidget);
    expect(find.byKey(const Key('buscar-otra-vez')), findsOneWidget);
  });

  testWidgets('al volver la red se busca sola y se quita «Sin internet»', (
    tester,
  ) async {
    movil(tester);
    final servidor = ServidorFalso();
    final red = AvisoRedFalso();
    await _abrir(tester, servidor, red: red);
    Navigator.of(tester.element(find.text('Taller Los Pinos'))).pop();
    await tester.pumpAndSettle();
    servidor.sinRed = true;
    await tocar(tester, 'servicio-negocios');
    await tocar(tester, 'todos-negocios');
    expect(find.byKey(const Key('negocios-guardados')), findsOneWidget);
    servidor.sinRed = false;
    red.avisar();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('negocios-guardados')), findsNothing);
    expect(find.text('Taller Los Pinos'), findsOneWidget);
  });

  testWidgets('al abrir uno que ya no está, sale de la lista', (tester) async {
    movil(tester);
    final servidor = ServidorFalso();
    await _abrir(tester, servidor);
    servidor.rechaza = const PostgrestException(message: 'no', code: 'PT404');
    await tocar(tester, 'negocio-n1');
    expect(find.byKey(const Key('negocio-no-esta')), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('negocio-n1')), findsNothing);
    expect((await guardado())['copia.negocios'], isNot(contains('Los Pinos')));
  });

  testWidgets('el borrado sale de lo ya buscado y de lo guardado', (
    tester,
  ) async {
    movil(tester);
    await _abrir(tester, ServidorFalso());
    final app = ProviderScope.containerOf(
      tester.element(find.byType(NegociosPantalla)),
    );
    unawaited(app.read(misNegociosProvider.notifier).borrar('n1'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('negocio-n1')), findsNothing);
    expect((await guardado())['copia.negocios'], isNot(contains('Los Pinos')));
  });

  testWidgets('con el teclado abierto, lo encontrado se ve', (tester) async {
    movil(tester);
    // Antes de arrancar: `arrancar` toma las medidas una vez. Sin texto escrito no cambia nada.
    tester.view.viewInsets = const FakeViewPadding(bottom: 320);
    await arrancar(
      tester,
      AuthFalso(conSesion: AuthFalso.yunior),
      negocios: ServidorFalso().call,
      memoria: _memoria(),
    );
    // Sin pasar por el inicio: con el teclado abierto no hay sitio para su selector.
    GoRouter.of(tester.element(find.byType(InicioPantalla)))
        .push(Rutas.negocios)
        .ignore();
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('campo-buscar-negocio')),
      'ponche',
    );
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('categorias-negocio')), findsNothing);
    expect(find.byKey(const Key('buscar-mas-lejos')), findsNothing);
    expect(
      tester.getBottomLeft(find.byKey(const Key('negocio-n1'))).dy,
      lessThanOrEqualTo(780 - 320),
    );
  });

  testWidgets('en el mapa, el no elegido lleva aro', (tester) async {
    movil(tester);
    final servidor = ServidorFalso();
    servidor.filas = [
      ...servidor.filas,
      {...servidor.filas.single, 'id': 'n2', 'lat': 22.41},
    ];
    await _abrir(tester, servidor);
    await tester.tap(find.text('Mapa'));
    await tester.pumpAndSettle();
    BoxBorder? aro(String id) =>
        (tester.widget<DecoratedBox>(find.byKey(Key('aro-$id'))).decoration
                as BoxDecoration)
            .border;
    expect(aro('n1'), isNull);
    expect(aro('n2'), isNotNull);
  });

  testWidgets('vacío y sin internet sin nada guardado', (tester) async {
    movil(tester);
    final servidor = ServidorFalso()..filas = [];
    await _abrir(tester, servidor);
    expect(find.text('No hay ninguno a menos de 5 km'), findsOneWidget);
    servidor.sinRed = true;
    await tocar(tester, 'categoria-2');
    expect(find.text('Sin internet'), findsOneWidget);
  });

  for (final escala in [1.4, 2.0]) {
    testWidgets(
      'a 360 con letra al ${(escala * 100).round()} %, lista, mapa y ficha caben',
      (tester) async {
        movil(tester, alto: 640);
        await _abrir(
          tester,
          ServidorFalso(),
          memoria: _memoria(domicilio: true),
          escala: escala,
        );
        expect(tester.takeException(), isNull);
        await traer(tester, 'negocio-n1');
        await tocar(tester, 'negocio-n1');
        expect(tester.takeException(), isNull);
        await traer(tester, 'denunciar-negocio');
        await tocar(tester, 'denunciar-negocio');
        expect(tester.takeException(), isNull);
        Navigator.of(tester.element(find.byKey(const Key('mandar-denuncia'))))
          ..pop()
          ..pop();
        await tester.pumpAndSettle();
        await traer(tester, 'lista-o-mapa');
        await tester.tap(find.text('Mapa'));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('marca-n1')), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('el conductor entra igual desde su inicio', (tester) async {
    movil(tester);
    final servidor = ServidorFalso();
    await arrancar(
      tester,
      AuthFalso(conSesion: AuthFalso.yunior),
      perfil: conductor(),
      negocios: servidor.call,
      memoria: _memoria(),
    );
    await tocar(tester, 'ir-negocios');
    expect(find.text('Taller Los Pinos'), findsOneWidget);
  });
}
