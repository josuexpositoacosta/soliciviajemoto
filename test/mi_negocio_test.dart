import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soliciviajemoto/core/hora_cuba.dart';
import 'package:soliciviajemoto/core/router/rutas.dart';
import 'package:soliciviajemoto/features/funciones/funciones.dart';
import 'package:soliciviajemoto/features/inicio/inicio_pantalla.dart';
import 'package:soliciviajemoto/features/negocios/foto_negocio.dart';
import 'package:soliciviajemoto/features/negocios/mi_negocio.dart';
import 'package:soliciviajemoto/features/negocios/negocio.dart';
import 'package:soliciviajemoto/features/negocios/negocios_repositorio.dart';
import 'package:soliciviajemoto/features/negocios/por_mandar.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

import 'falsos.dart';
import 'negocios_test.dart' show fotoDePrueba;
import 'pedir_test.dart' show escribir, tocar;

String _dia(DateTime d) => d.toIso8601String().substring(0, 10);

const Map<String, dynamic> _listas = {
  'v': '1',
  'categorias': [
    {
      'id': 1,
      'nombre': 'Ponchera',
      'icono': 'ponchera',
      'pide': ['horario'],
      'servicios_primero': true,
    },
    {
      'id': 2,
      'nombre': 'Comida',
      'pide': ['precio'],
    },
    {
      'id': 3,
      'nombre': 'Combustible',
      'pide': ['papeles'],
    },
  ],
  'km': [5, 20],
  'otras': 2,
  'dias_precio': 15,
  'ofertas': {'caben': 1, 'dias': 30},
  'foto': true,
  'denuncias': [
    {'nombre': 'El precio no es ese'},
  ],
};

/// Un negocio completo, como en `mis_negocios`.
Map<String, dynamic> _fila(
  String estado, [
  Map<String, dynamic> mas = const {},
]) => {
  'id': 'n1',
  'estado': estado,
  'nombre': 'Taller Los Pinos',
  'categoria': 1,
  'otras': <int>[],
  'lat': 22.4,
  'lon': -79.96,
  'direccion': 'Calle Maceo',
  'ciudad': 'Santa Clara',
  'telefono': '50000000',
  'whatsapp': '5350000000',
  'horario': [
    {
      'a': '18:00',
      'de': '08:00',
      'dias': [1, 2, 3],
    },
  ],
  'articulos': {'cuantos': 3, 'servicios': 1, 'precios': 2},
  'semana': {'visitas': 48, 'llamadas': 9},
  ...mas,
};

/// Lo que hace el servidor con el negocio de uno.
class ServidorDueno {
  final llamadas = <(String, Map<String, dynamic>)>[];
  final filas = <String, Map<String, dynamic>>{};
  bool sinRed = false;

  bool conFotos = true;

  /// Lo que contesta a una foto que no quiere.
  PostgrestException? sinFoto;

  /// Esta la hace, pero la respuesta no llega.
  String? seCorta;

  Iterable<Map<String, dynamic>> de(String funcion) => [
    for (final l in llamadas)
      if (l.$1 == funcion) l.$2,
  ];

  Future<Object?> call(String funcion, Map<String, dynamic> datos) async {
    llamadas.add((funcion, datos));
    if (sinRed) throw http.ClientException('sin red');
    final r = _hacer(funcion, datos);
    if (seCorta == funcion) {
      seCorta = null;
      throw http.ClientException('se cortó');
    }
    return r;
  }

  Object? _hacer(String funcion, Map<String, dynamic> datos) {
    final id = datos['p_id'] as String?;
    Map<String, dynamic> poner(Map<String, dynamic> cambios) =>
        filas[id!] = {...?filas[id], ...cambios}
          ..removeWhere((_, v) => v == null);
    switch (funcion) {
      case 'negocio_listas':
        return {..._listas, 'foto': conFotos};
      case 'negocios_cerca':
        return {'filas': <Object>[]};
      case 'mis_negocios':
        return {
          'puede_otro': filas.isEmpty,
          'filas': filas.values.toList(),
        };
      case 'negocio':
        return {
          ...?filas[id],
          'articulos': {
            'cuantos': 3,
            'filas': [
              for (final n in ['Ponche', 'Parche', 'Cámara'])
                {'nombre': n, 'precio': 200},
            ],
          },
        };
      case 'guardar_negocio':
        final d = datos['p_datos'] as Map<String, dynamic>;
        final publicado = filas[id]?['estado'] == 'publicado';
        return poner({
          'id': id,
          'estado': filas[id]?['estado'] ?? 'borrador',
          ...d,
          if (publicado && d.containsKey('nombre')) 'cambios': 'sin_enviar',
        });
      case 'guardar_articulos':
        return poner({
          'articulos': {'cuantos': (datos['p_lote'] as List).length},
        })['articulos'];
      case 'enviar_negocio':
        return filas[id]!['estado'] == 'publicado'
            ? poner({'cambios': 'por_revisar'})
            : poner({'estado': 'por_revisar', 'motivo': null});
      case subirFoto:
        if (sinFoto case final no?) throw no;
        return poner({
          'foto': datos['p_foto'],
          'foto_motivo': null,
          if (filas[id]!['estado'] == 'publicado') 'cambios': 'por_revisar',
        });
      case traerFoto:
        return fotoDePrueba;
      case 'pausar_negocio':
        return poner({
          'estado': 'pausado',
          'pausa': {'hasta': ?datos['p_hasta']},
        });
      case 'abrir_negocio' || 'renovar_negocio':
        return poner({'estado': 'publicado', 'pausa': null, 'renovar': null});
      case 'confirmar_precios':
        return {'cuantos': 3, 'precios': 2, 'hasta': '2015-01-16'};
      case 'poner_oferta_negocio':
        return poner({
          'ofertas': [
            {
              'id': datos['p_oferta'],
              'texto': datos['p_texto'],
              'hasta': datos['p_hasta'],
            },
          ],
        })['ofertas'];
      case 'quitar_oferta_negocio':
        poner({'ofertas': null});
        return null;
      case 'borrar_negocio':
        filas.remove(id);
        return null;
    }
    return null;
  }
}

Map<String, Object> _memoria({bool encendida = true, bool aviso = false}) => {
  'copia.funciones': jsonEncode({
    'usuario': 'u1',
    'datos': {'v': '1', if (encendida) 'negocios': <String, dynamic>{}},
  }),
  if (aviso)
    'copia.novedades': jsonEncode({
      'usuario': 'u1',
      'datos': {
        'ultima': 1,
        'textos': [
          {'id': 1, 'tipo': 'negocios', 'texto': 'Tu negocio ya se ve.'},
        ],
      },
    }),
};

Future<void> _app(
  WidgetTester tester,
  ServidorDueno servidor, {
  Map<String, Object>? memoria,
  double escala = 1,
  GpsFalso? gps,
  TelefonoPagoFalso? telefono,
}) => arrancar(
  tester,
  AuthFalso(conSesion: AuthFalso.yunior),
  negocios: servidor.call,
  memoria: memoria ?? _memoria(),
  escalaTexto: escala,
  gps: gps,
  telefonoPago: telefono,
);

Future<void> _miNegocio(
  WidgetTester tester,
  ServidorDueno servidor, {
  double escala = 1,
  Map<String, Object>? memoria,
  TelefonoPagoFalso? telefono,
}) async {
  await _app(
    tester,
    servidor,
    escala: escala,
    memoria: memoria,
    telefono: telefono,
  );
  GoRouter.of(tester.element(find.byType(InicioPantalla)))
      .push(Rutas.miNegocio)
      .ignore();
  await tester.pumpAndSettle();
}

Finder _clave(String c, {bool enEscena = true}) =>
    find.byKey(Key(c), skipOffstage: enEscena);

/// Lo que se elige en el selector de Android; null, nada.
void _elige(Uint8List? foto) {
  const canal = MethodChannel('soliciviajemoto/foto');
  final mensajero =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        ..setMockMethodCallHandler(canal, (_) async => foto);
  addTearDown(() => mensajero.setMockMethodCallHandler(canal, null));
}

/// Hasta «Revisa: así te verán».
Future<void> _rellenar(WidgetTester tester) async {
  await escribir(tester, 'nombre-negocio', 'Taller Los Pinos');
  await tocar(tester, 'cuadro-1');
  expect(tester.takeException(), isNull);
  await tocar(tester, 'seguir-negocio');
  await escribir(tester, 'telefono-negocio', '5000 0000');
  expect(tester.takeException(), isNull);
  await tocar(tester, 'seguir-negocio');
  expect(find.text('Pon a qué hora abres.'), findsOneWidget);
  await tocar(tester, 'horario-negocio');
  expect(tester.takeException(), isNull);
  await tocar(tester, 'listo-horario');
  await tocar(tester, 'seguir-negocio');
  await tocar(tester, 'anadir-articulo');
  await escribir(tester, 'nombre-articulo', 'Coger un ponche');
  await escribir(tester, 'precio-articulo', '200');
  expect(tester.takeException(), isNull);
  await tocar(tester, 'guardar-articulo');
  expect(find.text('200 CUP'), findsOneWidget);
  await tocar(tester, 'seguir-negocio');
  expect(find.text('Revisa: así te verán'), findsOneWidget);
  expect(tester.takeException(), isNull);
}

void main() {
  group('el borrador', () {
    final listas = ListasNegocios.leer(_listas)!;

    test('lo que falta, según lo que pide su categoría', () {
      const b = BorradorNegocio(id: 'n1');
      expect(b.errores(listas).keys, [
        'nombre',
        'categoria',
        'sitio',
        'direccion',
        'telefono',
      ]);
      final comida = b.con(datos: {'categoria': 2});
      expect(comida.errores(listas), contains('precio'));
      expect(comida.errores(listas, precios: 1), isNot(contains('precio')));
      expect(
        b.con(datos: {'telefono': '5000'}).errores(listas)['telefono'],
        'El teléfono lleva 8 números.',
      );
    });

    test('solo se manda lo que cambia, y el sitio entero', () {
      final b = BorradorNegocio.de(MiNegocio(_fila('publicado')));
      expect(b.sinCambios, isTrue);
      final c = b.con(datos: {...b.datos, 'lat': 22.5}..remove('whatsapp'));
      expect(c.cambios, {'lat': 22.5, 'lon': -79.96, 'whatsapp': null});
      expect(c.hayQueRevisar, isTrue);
      expect(
        b.con(datos: {...b.datos, 'telefono': '50000001'}).hayQueRevisar,
        isFalse,
      );
    });

    test('el horario ida y vuelta queda igual', () {
      final h = _fila('publicado')['horario'];
      expect(jsonEncode(Horario.leer(h).crudo), jsonEncode(h));
    });

    test('los números, como los escriba', () {
      expect(BorradorNegocio.cifrasTelefono('+53 5000 0000'), '50000000');
      expect(BorradorNegocio.cifrasWhatsapp('5000-0000'), '5350000000');
      expect(BorradorNegocio.cifrasTelefono(' '), isNull);
    });
  });

  group('mandarlo', () {
    late ServidorDueno servidor;

    setUp(() {
      TestWidgetsFlutterBinding.ensureInitialized();
      SharedPreferences.setMockInitialValues({});
      servidor = ServidorDueno();
    });

    /// Cada una es la app recién abierta.
    ProviderContainer app() {
      final c = ProviderContainer(
        overrides: [
          usuarioConPerfilProvider.overrideWithValue('u1'),
          servidorNegociosProvider.overrideWithValue(servidor.call),
          porMandarProvider.overrideWithValue(PorMandar(usuario: () => 'u1')),
        ],
      );
      addTearDown(c.dispose);
      c.listen(misNegociosProvider, (_, _) {});
      return c;
    }

    const borrador = BorradorNegocio(
      id: 'b1',
      datos: {'nombre': 'Taller'},
      articulos: [
        {'id': 'a1', 'nombre': 'Ponche', 'precio': 200, 'clase': 'servicio'},
      ],
    );

    test('se corta y se repite, también tras cerrar la app: no hay dos', () async {
      servidor.seCorta = 'guardar_negocio';
      await expectLater(
        app().read(misNegociosProvider.notifier).mandar(borrador),
        throwsA(isA<http.ClientException>()),
      );
      final otra = app();
      final control = otra.read(misNegociosProvider.notifier);
      await control.leido();
      final guardado = otra.read(misNegociosProvider).empezado!;
      expect(guardado.datos, borrador.datos);
      await control.mandar(guardado);
      expect(servidor.filas.keys, ['b1']);
      expect(servidor.filas['b1']!['estado'], 'por_revisar');
      expect(otra.read(misNegociosProvider).borradores, isEmpty);
    });

    test('lo que se quita después de intentarlo se borra allí', () async {
      servidor.seCorta = 'guardar_articulos';
      final c = app();
      final control = c.read(misNegociosProvider.notifier);
      await expectLater(
        control.mandar(borrador),
        throwsA(isA<http.ClientException>()),
      );
      await control.mandar(borrador.con(datos: {}, articulos: []));
      expect(servidor.de('guardar_negocio').last['p_datos'], {'nombre': null});
      expect(servidor.de('guardar_articulos').last['p_lote'], [
        {'id': 'a1', 'borrar': true},
      ]);
    });

    test('borrar uno que nunca se mandó no llama al servidor', () async {
      final c = app();
      final control = c.read(misNegociosProvider.notifier);
      await control.escribir(borrador);
      await control.borrar('b1');
      expect(servidor.llamadas, isEmpty);
      expect(c.read(misNegociosProvider).hay, isFalse);
    });

    test('sin ninguno sin publicar, se va el aviso de que no se publicaba', () async {
      final almacen = AlmacenFunciones();
      await almacen.recibir(
        'u1',
        novedades: [
          {
            'id': 1,
            'tipo': 'negocios',
            'texto': '«Taller» todavía no se publica. Mira por qué en «Mi negocio».',
          },
        ],
      );
      servidor.filas['n1'] = _fila('rechazado');
      final control = app().read(misNegociosProvider.notifier);
      await control.pedir();
      expect(await almacen.novedades('u1'), hasLength(1));
      servidor.filas['n1'] = _fila('publicado');
      await control.pedir();
      expect(await almacen.novedades('u1'), isEmpty);
    });

    test('los cambios de uno que ya no está no lo crean otra vez', () async {
      servidor.filas['n1'] = _fila('publicado');
      final c = app();
      final control = c.read(misNegociosProvider.notifier);
      await control.pedir();
      final b = BorradorNegocio.de(c.read(misNegociosProvider).filas.single);
      await control.escribir(b.con(datos: {...b.datos, 'nombre': 'Otro'}));
      expect(c.read(misNegociosProvider).borradores, hasLength(1));
      servidor.filas.clear();
      await control.pedir();
      expect(c.read(misNegociosProvider).borradores, isEmpty);
    });
  });

  group('la foto sin subir', () {
    late ServidorDueno servidor;
    late ColaFotos fotos;
    final jpg = Uint8List.fromList([1, 2, 3]);

    setUp(() async {
      TestWidgetsFlutterBinding.ensureInitialized();
      SharedPreferences.setMockInitialValues({});
      servidor = ServidorDueno()..filas['n1'] = _fila('publicado');
      fotos = PorMandar(usuario: () => 'u1').fotos;
      await fotos.poner('n1', 'f1', jpg);
    });

    test('espera a que se guarde el formulario', () async {
      await fotos.enviar(servidor.call);
      expect(servidor.llamadas, isEmpty);
      await fotos.soltar('n1');
      await fotos.enviar(servidor.call);
      expect(servidor.de(subirFoto).single, {
        'p_id': 'n1',
        'p_foto': 'f1',
        'p_jpg': base64Encode(jpg),
      });
      expect(await fotos.leer('n1'), isNull);
    });

    test('se corta y se repite, también tras cerrar la app: es la misma', () async {
      await fotos.soltar('n1');
      servidor.seCorta = subirFoto;
      await expectLater(
        fotos.enviar(servidor.call),
        throwsA(isA<http.ClientException>()),
      );
      final otra = PorMandar(usuario: () => 'u1').fotos;
      await otra.enviar(servidor.call);
      await otra.enviar(servidor.call);
      expect([for (final d in servidor.de(subirFoto)) d['p_foto']], ['f1', 'f1']);
      expect(await otra.leer('n1'), isNull);
    });

    test('si no la quieren no insiste, y al guardar otra vez sí', () async {
      await fotos.soltar('n1');
      servidor.sinFoto = const PostgrestException(
        message: 'Prueba mañana',
        code: 'PT409',
      );
      await fotos.enviar(servidor.call);
      await fotos.enviar(servidor.call);
      expect(servidor.de(subirFoto), hasLength(1));
      expect((await fotos.leer('n1'))?.motivo, 'Prueba mañana');
      servidor.sinFoto = null;
      await fotos.soltar('n1');
      await fotos.enviar(servidor.call);
      expect(await fotos.leer('n1'), isNull);
    });

    test('elegir otra mientras sube no pierde la nueva', () async {
      await fotos.soltar('n1');
      await fotos.enviar((funcion, datos) async {
        await fotos.poner('n1', 'f2', jpg);
        return servidor.call(funcion, datos);
      });
      final queda = await fotos.leer('n1');
      expect(queda?.id, 'f2');
      expect(queda?.lista, isFalse);
    });

    test('la de otra cuenta no sale con esta', () async {
      await fotos.soltar('n1');
      await PorMandar(usuario: () => 'u2').fotos.enviar(servidor.call);
      expect(servidor.llamadas, isEmpty);
    });

    test('ponerla no viaja con los datos; quitarla, sí', () {
      final b = BorradorNegocio.de(
        MiNegocio(_fila('publicado', {'foto': 'f0'})),
      );
      expect(b.sinCambios, isTrue);
      final sin = b.con(datos: {...b.datos}..remove('foto'));
      expect(sin.cambios, {'foto': null});
      expect(sin.hayQueRevisar, isFalse);
      expect(b.con(intentados: {'foto'}).cambios, isEmpty);
    });
  });

  testWidgets('poner la foto: lo demás se guarda aunque ella no llegue, y sale sola después', (
    tester,
  ) async {
    movil(tester);
    final servidor = ServidorDueno()..filas['n1'] = _fila('publicado');
    _elige(base64Decode(fotoDePrueba));
    await _miNegocio(tester, servidor);
    await tocar(tester, 'cambiar-datos');
    await escribir(tester, 'telefono-negocio', '50000001');
    expect(find.text('Guardar'), findsOneWidget);
    await tocar(tester, 'foto-negocio');
    expect(find.text('Tu foto está puesta'), findsOneWidget);
    expect(find.text('Guardar y mandar a revisar'), findsOneWidget);
    expect(servidor.de(subirFoto), isEmpty);
    servidor.seCorta = subirFoto;
    await tocar(tester, 'seguir-negocio');
    expect(servidor.filas['n1']!['telefono'], '50000001');
    expect(_clave('foto-sin-subir'), findsOneWidget);

    // Al volver a entrar sale la misma.
    final antes = await guardado();
    await tester.pumpWidget(const SizedBox());
    await _miNegocio(tester, servidor, memoria: antes);
    expect(_clave('foto-sin-subir'), findsNothing);
    expect(find.textContaining('Estamos revisando tus cambios'), findsOneWidget);
    expect({for (final d in servidor.de(subirFoto)) d['p_foto']}, hasLength(1));
  });

  testWidgets('la foto puesta: verla, dejar la de antes y quitarla', (
    tester,
  ) async {
    movil(tester);
    final servidor = ServidorDueno()
      ..filas['n1'] = _fila('publicado', {'foto': 'f0'});
    _elige(base64Decode(fotoDePrueba));
    await _miNegocio(tester, servidor);
    await tocar(tester, 'cambiar-datos');
    expect(servidor.de(traerFoto), isEmpty);
    await tocar(tester, 'foto-negocio');
    await tocar(tester, 'foto-ver');
    expect(servidor.de(traerFoto), hasLength(1));
    Navigator.of(tester.element(_clave('foto-del-negocio'))).pop();
    await tester.pumpAndSettle();

    await tocar(tester, 'foto-negocio');
    await tocar(tester, 'foto-otra');
    expect(find.text('Guardar y mandar a revisar'), findsOneWidget);
    await tocar(tester, 'foto-negocio');
    expect(find.text('Dejar la de antes'), findsOneWidget);
    await tocar(tester, 'foto-quitar');
    expect(find.text('Guardar'), findsOneWidget);

    await tocar(tester, 'foto-negocio');
    await tocar(tester, 'foto-quitar');
    expect(find.text('Poner una foto'), findsOneWidget);
    await tocar(tester, 'seguir-negocio');
    expect(servidor.de('guardar_negocio').single['p_datos'], {'foto': null});
    expect(servidor.de(subirFoto), isEmpty);
    expect(servidor.de('enviar_negocio'), isEmpty);
  });

  testWidgets('si le quitaron la foto lee por qué, y pone otra desde ahí', (
    tester,
  ) async {
    movil(tester);
    final servidor = ServidorDueno()
      ..filas['n1'] = _fila('publicado', {
        'foto_motivo': 'La foto no es del negocio.',
      });
    _elige(null);
    await _miNegocio(tester, servidor, escala: 2);
    // Si no elige ninguna, todo sigue igual.
    await tocar(tester, 'otra-foto');
    expect(
      find.textContaining('La foto no es del negocio.', skipOffstage: false),
      findsOneWidget,
    );
    expect(servidor.de(subirFoto), isEmpty);
    expect(_clave('foto-quitada', enEscena: false), findsOneWidget);

    _elige(base64Decode(fotoDePrueba));
    servidor.sinRed = true;
    await tocar(tester, 'otra-foto');
    // Sin internet espera en el teléfono, y ya no se le pide otra.
    expect(_clave('foto-quitada', enEscena: false), findsNothing);
    expect(_clave('foto-sin-subir', enEscena: false), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('puesta la otra foto, el motivo desaparece', (tester) async {
    movil(tester);
    final servidor = ServidorDueno()
      ..filas['n1'] = _fila('publicado', {'foto_motivo': 'No se ve.'});
    _elige(base64Decode(fotoDePrueba));
    await _miNegocio(tester, servidor);
    await tocar(tester, 'otra-foto');
    expect(servidor.de(subirFoto), hasLength(1));
    expect(_clave('foto-quitada', enEscena: false), findsNothing);
    expect(_clave('foto-sin-subir', enEscena: false), findsNothing);
    expect(find.textContaining('Estamos revisando tus cambios'), findsOneWidget);
  });

  testWidgets('con las fotos apagadas no se ofrecen', (tester) async {
    movil(tester);
    final servidor = ServidorDueno()
      ..conFotos = false
      ..filas['n1'] = _fila('publicado');
    await _miNegocio(tester, servidor);
    await tocar(tester, 'cambiar-datos');
    expect(_clave('nombre-negocio', enEscena: false), findsOneWidget);
    expect(_clave('foto-negocio', enEscena: false), findsNothing);
  });

  testWidgets('apagada no se ve nada ni se pide nada', (tester) async {
    movil(tester);
    final servidor = ServidorDueno();
    await _miNegocio(tester, servidor, memoria: _memoria(encendida: false));
    expect(find.text('Esto ya no está disponible'), findsOneWidget);
    expect(servidor.llamadas, isEmpty);
  });

  testWidgets('se pone desde la búsqueda y se manda a revisar', (tester) async {
    movil(tester);
    final servidor = ServidorDueno();
    await _app(tester, servidor);
    await tocar(tester, 'servicio-negocios');
    expect(find.text('¿Tienes uno? Ponlo aquí'), findsOneWidget);
    await tocar(tester, 'poner-negocio');
    // Sin nada escrito dice qué falta y no pasa.
    await tocar(tester, 'seguir-negocio');
    expect(find.text('Escribe cómo se llama.'), findsOneWidget);
    expect(find.text('Elige qué es.'), findsOneWidget);
    await _rellenar(tester);
    expect(servidor.filas, isEmpty);

    // Sin internet no se pierde nada, y al repetir es el mismo.
    servidor.sinRed = true;
    await tocar(tester, 'seguir-negocio');
    expect(
      find.textContaining('está guardado en este teléfono'),
      findsOneWidget,
    );
    servidor.sinRed = false;
    await tocar(tester, 'seguir-negocio');
    expect(find.text('Lo estamos revisando'), findsOneWidget);
    expect(
      {for (final d in servidor.de('guardar_negocio')) d['p_id']},
      hasLength(1),
    );
    final n = servidor.filas.values.single;
    expect(n['direccion'], 'Calle Independencia 52');
    expect(n['ciudad'], 'Santa Clara');
    expect(n['telefono'], '50000000');
    expect(n['whatsapp'], '5350000000');
    expect(servidor.de('guardar_articulos').single['p_lote'], [
      containsPair('clase', 'servicio'),
    ]);
    // El tope es 1: recién puesto, no se ofrece otro.
    expect(_clave('poner-otro', enEscena: false), findsNothing);

    await tocar(tester, 'ver-mi-ficha');
    expect(_clave('saldran-articulos'), findsOneWidget);
    expect(_clave('denunciar-negocio'), findsNothing);
    expect(servidor.de('negocio'), isEmpty);
  });

  testWidgets('lo escrito sigue al cerrar la app, sin internet', (tester) async {
    movil(tester);
    final servidor = ServidorDueno()..sinRed = true;
    await _miNegocio(tester, servidor);
    await escribir(tester, 'nombre-negocio', 'Ponchera de Ana');
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    final antes = await guardado();
    await tester.pumpWidget(const SizedBox());

    await _miNegocio(tester, servidor, memoria: antes);
    expect(find.text('Sin terminar'), findsOneWidget);
    expect(find.text('Ponchera de Ana'), findsOneWidget);
    await tocar(tester, 'seguir-borrador');
    expect(find.text('Ponchera de Ana'), findsOneWidget);
    Navigator.of(tester.element(_clave('nombre-negocio'))).pop();
    await tester.pumpAndSettle();
    await tocar(tester, 'borrar-negocio');
    await tocar(tester, 'confirmar-si');
    expect(find.byType(InicioPantalla), findsOneWidget);
  });

  testWidgets('sin saber dónde está, lo marca en el mapa', (tester) async {
    movil(tester);
    await _app(
      tester,
      ServidorDueno(),
      gps: GpsFalso(fallo: GpsFalso.sinPermiso),
    );
    GoRouter.of(tester.element(find.byType(InicioPantalla)))
        .push(Rutas.miNegocio)
        .ignore();
    await tester.pumpAndSettle();
    await escribir(tester, 'nombre-negocio', 'Taller');
    await tocar(tester, 'cuadro-1');
    await tocar(tester, 'seguir-negocio');
    expect(find.text('Marcar el sitio en el mapa'), findsOneWidget);
    await tocar(tester, 'seguir-negocio');
    expect(find.text('Marca dónde está en el mapa.'), findsOneWidget);
  });

  group('cada estado', () {
    final estados = <String, (Map<String, dynamic>, String, String?)>{
      'borrador': (_fila('borrador'), 'Sin terminar', 'seguir-borrador'),
      'en revisión': (_fila('por_revisar'), 'Lo estamos revisando', null),
      'publicado': (
        _fila('publicado', {'hasta': '2015-03-20T12:00:00Z'}),
        'Publicado',
        'precios-igual',
      ),
      'con cambios rechazados': (
        _fila('publicado', {'cambios': 'rechazados', 'motivo': 'No es ahí.'}),
        'Publicado',
        'precios-igual',
      ),
      'por vencer': (
        _fila('publicado', {'hasta': '2015-01-05T12:00:00Z', 'renovar': true}),
        'Está por vencer',
        'renovar-negocio',
      ),
      'rechazado': (
        _fila('rechazado', {
          'motivo': 'El sitio no es ese.',
          'ayuda': '5350000001',
        }),
        'No se publicó',
        'corregir-negocio',
      ),
      'cerrado': (
        _fila('pausado', {
          'pausa': {'hasta': '2015-01-05'},
        }),
        'Cerrado hasta el 5 de enero',
        'abrir-negocio',
      ),
      'pausado por nosotros': (
        _fila('pausado', {
          'pausa': {'motivo': 'Llegaron muchas quejas.'},
        }),
        'Lo pausamos nosotros',
        null,
      ),
      'vencido': (
        _fila('vencido', {'hasta': '2014-12-30T12:00:00Z', 'renovar': true}),
        'Ya no se ve',
        'renovar-negocio',
      ),
    };
    for (final MapEntry(key: nombre, value: (fila, titulo, boton))
        in estados.entries) {
      for (final escala in [1.4, 2.0]) {
        testWidgets('$nombre, a 360 con letra al ${(escala * 100).round()} %', (
          tester,
        ) async {
          movil(tester, alto: 640);
          final servidor = ServidorDueno()..filas['n1'] = fila;
          await _miNegocio(tester, servidor, escala: escala);
          expect(find.text(titulo), findsOneWidget);
          if (fila['motivo'] case final String motivo) {
            expect(find.textContaining(motivo), findsOneWidget);
          }
          if (boton != null) expect(_clave(boton), findsOneWidget);
          expect(
            _clave('ayuda-negocio'),
            nombre == 'rechazado' ? findsOneWidget : findsNothing,
          );
          if (nombre == 'pausado por nosotros') {
            expect(_clave('abrir-negocio'), findsNothing);
          }
          await traer(tester, 'borrar-negocio');
          expect(tester.takeException(), isNull);
        });
      }
    }
  });

  testWidgets('rechazado: pregunta por WhatsApp, si hay a quién', (
    tester,
  ) async {
    movil(tester, alto: 1200);
    final telefono = TelefonoPagoFalso();
    final servidor = ServidorDueno()
      ..filas['n1'] = _fila('rechazado', {
        'motivo': 'El sitio no es ese.',
        'ayuda': '5350000001',
      });
    await _miNegocio(tester, servidor, telefono: telefono);
    await tocar(tester, 'ayuda-negocio');
    expect(telefono.mensajes, [
      '5350000001 Hola. Mi negocio «Taller Los Pinos» no se publicó y tengo una duda. Me dieron este motivo: El sitio no es ese.',
    ]);
    telefono.hayWhatsapp = false;
    await tocar(tester, 'ayuda-negocio');
    expect(find.textContaining('Escríbenos al +5350000001'), findsOneWidget);
    // Sin número, o ya mandado otra vez, no sale.
    expect(MiNegocio(_fila('rechazado')).ayuda, isNull);
    expect(
      MiNegocio(_fila('por_revisar', {'ayuda': '5350000001'})).ayuda,
      isNull,
    );
  });

  testWidgets('publicado: visitas, precios al día, cerrar y abrir', (
    tester,
  ) async {
    movil(tester);
    final servidor = ServidorDueno()..filas['n1'] = _fila('publicado');
    await _miNegocio(tester, servidor);
    expect(find.text('48'), findsOneWidget);
    expect(find.text('9'), findsOneWidget);
    expect(find.text('2 productos y 1 servicio'), findsOneWidget);
    await tocar(tester, 'precios-igual');
    expect(find.text('Precios al día'), findsOneWidget);
    expect(find.textContaining('hasta el 16 de enero'), findsOneWidget);

    await tocar(tester, 'cerrar-unos-dias');
    await tocar(tester, 'vuelve-noSabe');
    servidor.sinRed = true;
    await tocar(tester, 'cerrar-negocio');
    expect(_clave('error-cerrar'), findsOneWidget);
    servidor.sinRed = false;
    await tocar(tester, 'cerrar-negocio');
    expect(servidor.de('pausar_negocio').last['p_hasta'], isNull);
    expect(find.text('Cerrado por ahora'), findsOneWidget);
    await tocar(tester, 'abrir-negocio');
    expect(find.text('Publicado'), findsOneWidget);
  });

  testWidgets('los días son los de Cuba, no los del teléfono', (tester) async {
    movil(tester);
    final deLaMaquina = cambiosDeHora;
    addTearDown(() => cambiosDeHora = deLaMaquina);
    // La prueba empieza el 1-1-2015 a las 0:00 UTC: en Cuba aún es 31.
    cambiosDeHora = [-300];
    final servidor = ServidorDueno()..filas['n1'] = _fila('publicado');
    await _miNegocio(tester, servidor);
    await tocar(tester, 'cerrar-unos-dias');
    expect(find.text('1 de enero de 2015'), findsOneWidget);
    await tocar(tester, 'vuelve-otroDia');
    await tester.tap(
      find
          .descendant(
            of: find.byType(DatePickerDialog),
            matching: find.byType(TextButton),
          )
          .last,
    );
    await tester.pumpAndSettle();
    await tocar(tester, 'cerrar-negocio');
    expect(servidor.de('pausar_negocio').single['p_hasta'], '2015-01-02');
    expect(find.text('Cerrado hasta el 2 de enero de 2015'), findsOneWidget);
  });

  testWidgets('cambiar datos: lo que va al momento y lo que se revisa', (
    tester,
  ) async {
    movil(tester);
    final servidor = ServidorDueno()..filas['n1'] = _fila('publicado');
    await _miNegocio(tester, servidor);
    await tocar(tester, 'cambiar-datos');
    expect(_clave('cambia-al-momento'), findsOneWidget);
    expect(_clave('se-revisa-antes'), findsOneWidget);
    await escribir(tester, 'telefono-negocio', '50000001');
    expect(find.text('Guardar'), findsOneWidget);
    await tocar(tester, 'seguir-negocio');
    expect(servidor.de('guardar_negocio').single['p_datos'], {
      'telefono': '50000001',
      'whatsapp': '5350000001',
    });
    expect(servidor.de('enviar_negocio'), isEmpty);

    await tocar(tester, 'cambiar-datos');
    await escribir(tester, 'nombre-negocio', 'Ponchera Los Pinos');
    expect(find.text('Guardar y mandar a revisar'), findsOneWidget);
    await tocar(tester, 'seguir-negocio');
    expect(servidor.de('enviar_negocio'), hasLength(1));
    expect(find.textContaining('Estamos revisando tus cambios'), findsOneWidget);
  });

  testWidgets('una oferta: ponerla, verla en la ficha y quitarla', (
    tester,
  ) async {
    movil(tester);
    final servidor = ServidorDueno()..filas['n1'] = _fila('publicado');
    await _miNegocio(tester, servidor);
    await tocar(tester, 'poner-oferta');
    await tocar(tester, 'publicar-oferta');
    expect(find.text('Escribe qué ofreces.'), findsOneWidget);
    await escribir(tester, 'texto-oferta', 'Ponche a 150 CUP');
    expect(_clave('asi-se-vera'), findsOneWidget);
    servidor.seCorta = 'poner_oferta_negocio';
    await tocar(tester, 'publicar-oferta');
    expect(_clave('error-oferta'), findsOneWidget);
    await tocar(tester, 'publicar-oferta');
    final puestas = servidor.de('poner_oferta_negocio').toList();
    expect(puestas, hasLength(2));
    expect(puestas.first['p_oferta'], puestas.last['p_oferta']);
    expect(
      puestas.last['p_hasta'],
      _dia(tester.binding.clock.now().add(const Duration(days: 7))),
    );
    expect(_clave('poner-oferta'), findsNothing);

    await tocar(tester, 'precios-igual');
    await tocar(tester, 'ver-mi-ficha');
    expect(_clave('oferta-negocio'), findsOneWidget);
    // Con oferta se ven dos precios en vez de tres.
    expect(find.text('Parche'), findsOneWidget);
    expect(find.text('Cámara'), findsNothing);
    expect(_clave('denunciar-negocio'), findsNothing);
    Navigator.of(tester.element(_clave('oferta-negocio'))).pop();
    await tester.pumpAndSettle();

    await tocar(tester, 'oferta-${puestas.last['p_oferta']}');
    await tocar(tester, 'quitar-oferta');
    await tocar(tester, 'confirmar-si');
    expect(servidor.de('quitar_oferta_negocio'), hasLength(1));
    expect(_clave('poner-oferta'), findsOneWidget);
  });

  testWidgets('borrarlo pregunta antes', (tester) async {
    movil(tester);
    final servidor = ServidorDueno()..filas['n1'] = _fila('publicado');
    await _miNegocio(tester, servidor);
    await tocar(tester, 'borrar-negocio');
    await tocar(tester, 'confirmar-no');
    expect(servidor.filas, hasLength(1));
    await tocar(tester, 'borrar-negocio');
    await tocar(tester, 'confirmar-si');
    expect(servidor.filas, isEmpty);
    expect(find.byType(InicioPantalla), findsOneWidget);
  });

  testWidgets('sin internet, lo último visto; y el acceso arriba', (
    tester,
  ) async {
    movil(tester);
    final servidor = ServidorDueno()..filas['n1'] = _fila('publicado');
    await _miNegocio(tester, servidor);
    final antes = await guardado();
    await tester.pumpWidget(const SizedBox());
    servidor.sinRed = true;
    await _app(tester, servidor, memoria: antes);
    await tocar(tester, 'servicio-negocios');
    expect(_clave('poner-negocio'), findsNothing);
    await tocar(tester, 'mi-negocio');
    expect(_clave('mi-negocio-guardado'), findsOneWidget);
    expect(find.text('Publicado'), findsOneWidget);
  });

  testWidgets('el aviso lleva a su negocio', (tester) async {
    movil(tester);
    final servidor = ServidorDueno()..filas['n1'] = _fila('publicado');
    await _app(tester, servidor, memoria: _memoria(aviso: true));
    await tocar(tester, 'novedades');
    await tocar(tester, 'novedades-mi-negocio');
    expect(find.text('Publicado'), findsOneWidget);
  });

  for (final escala in [1.4, 2.0]) {
    testWidgets(
      'a 360 con letra al ${(escala * 100).round()} %, los pasos, los datos, la oferta y el cierre caben',
      (tester) async {
        movil(tester, alto: 640);
        final servidor = ServidorDueno();
        await _miNegocio(tester, servidor, escala: escala);
        await _rellenar(tester);
        await tocar(tester, 'seguir-negocio');
        servidor.filas.clear();
        servidor.filas['n1'] = _fila('publicado', {'foto': 'f0'});
        await tester.pumpWidget(const SizedBox());
        await _miNegocio(tester, servidor, escala: escala);
        for (final (entrada, dentro) in [
          ('cambiar-datos', 'foto-negocio'),
          ('poner-oferta', 'dia-oferta'),
          ('cerrar-unos-dias', 'vuelve-noSabe'),
        ]) {
          await tocar(tester, entrada);
          await traer(tester, dentro);
          expect(tester.takeException(), isNull);
          Navigator.of(tester.element(_clave(dentro))).pop();
          await tester.pumpAndSettle();
        }
        await tocar(tester, 'cambiar-datos');
        await tocar(tester, 'foto-negocio');
        expect(tester.takeException(), isNull);
        servidor.sinRed = true;
        await tocar(tester, 'foto-ver');
        expect(_clave('reintentar-foto'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
