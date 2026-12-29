import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soliciviajemoto/core/copia_local.dart';
import 'package:soliciviajemoto/core/router/rutas.dart';
import 'package:soliciviajemoto/features/inicio/inicio_pantalla.dart';
import 'package:soliciviajemoto/features/negocios/cola_articulos.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

import 'falsos.dart';
import 'pedir_test.dart' show escribir, tocar;

/// El catálogo de un negocio como lo lleva el servidor.
class _Servidor {
  final articulos = <String, Map<String, dynamic>>{
    'a1': {'id': 'a1', 'nombre': 'Arroz', 'precio': 320, 'unidad': 'la libra'},
    'a2': {'id': 'a2', 'nombre': 'Café molido', 'precio': 900, 'hay': false},
    'a3': {
      'id': 'a3',
      'nombre': 'Detergente',
      'precio': 10,
      'oculto': 'El precio no es de verdad',
    },
  };
  final lotes = <List<dynamic>>[];
  bool sinRed = false;

  /// Lo que no quiere, por el id del artículo.
  final malos = <String, PostgrestException>{};

  /// Cuántos caben.
  int tope = 100;

  Map<String, dynamic> get _resumen => {
    'cuantos': articulos.length,
    'precios': articulos.values.where((a) => a['precio'] != null).length,
  };

  Future<Object?> call(String funcion, Map<String, dynamic> datos) async {
    if (sinRed) throw http.ClientException('sin red');
    switch (funcion) {
      case 'negocio_listas':
        return {
          'v': '1',
          'categorias': [
            {
              'id': 1,
              'nombre': 'Tienda',
              'pide': ['precio'],
            },
          ],
          'productos': tope,
        };
      case 'mis_negocios':
        return {
          'puede_otro': false,
          'filas': [
            {
              'id': 'n1',
              'estado': 'publicado',
              'nombre': 'La Esquina',
              'categoria': 1,
              'articulos': _resumen,
            },
          ],
        };
      case 'negocio_articulos':
        final clase = datos['p_clase'];
        return {
          'filas': [
            for (final a in articulos.values)
              if ((a['clase'] ?? 'producto') == clase) {...a},
          ],
        };
      case 'guardar_articulos':
        final lote = datos['p_lote'] as List<dynamic>;
        lotes.add(lote);
        for (final e in lote.cast<Map<String, dynamic>>()) {
          if (malos[e['id']] case final error?) throw error;
        }
        for (final e in lote.cast<Map<String, dynamic>>()) {
          final id = e['id'] as String;
          if (e['borrar'] == true) {
            articulos.remove(id);
          } else {
            articulos[id] = aplicarCambio(articulos[id], e);
          }
        }
        return _resumen;
    }
    return null;
  }
}

Finder _clave(String c) => find.byKey(Key(c));

Future<void> _lista(
  WidgetTester tester,
  _Servidor servidor, {
  AvisoRedFalso? red,
  double escala = 1,
}) async {
  await arrancar(
    tester,
    AuthFalso(conSesion: AuthFalso.yunior),
    negocios: servidor.call,
    escalaTexto: escala,
    red: red,
    memoria: {
      'copia.funciones': jsonEncode({
        'usuario': 'u1',
        'datos': {'v': '1', 'negocios': <String, dynamic>{}},
      }),
    },
  );
  GoRouter.of(tester.element(find.byType(InicioPantalla)))
      .push(Rutas.miNegocio)
      .ignore();
  await tester.pumpAndSettle();
  await tocar(tester, 'lo-que-vendo');
}

void main() {
  group('la cola', () {
    late _Servidor servidor;
    var ahora = DateTime.utc(2026, 12, 29, 12);
    ColaArticulos cola() =>
        ColaArticulos(() => 'u1', const CopiaLocal(), () => ahora);

    setUp(() {
      TestWidgetsFlutterBinding.ensureInitialized();
      SharedPreferences.setMockInitialValues({});
      servidor = _Servidor();
    });

    test('sin red se guarda, se junta y sale una sola vez', () async {
      servidor.sinRed = true;
      await cola().apuntar('n1', {'id': 'a1', 'hay': false});
      await cola().apuntar('n1', {'id': 'a1', 'precio': 350});
      await expectLater(
        cola().enviar(servidor.call),
        throwsA(isA<http.ClientException>()),
      );
      // Otra, como tras cerrar la app.
      servidor.sinRed = false;
      final c = cola();
      await Future.wait([c.enviar(servidor.call), c.enviar(servidor.call)]);
      await c.enviar(servidor.call);
      expect(servidor.lotes, [
        [
          {'id': 'a1', 'hay': false, 'precio': 350},
        ],
      ]);
      expect(await c.leer('n1'), isEmpty);
    });

    test('lo que no quiere se aparta con su motivo y el resto sale', () async {
      servidor.malos['a3'] = const PostgrestException(
        message: 'Este artículo está oculto y no se puede quitar',
        code: 'PT409',
        details: 'oculto',
        hint: 'a3',
      );
      final c = cola();
      await c.apuntar('n1', {'id': 'a1', 'hay': false});
      await c.apuntar('n1', {'id': 'a3', 'borrar': true});
      await c.enviar(servidor.call);
      expect(servidor.articulos['a1']!['hay'], false);
      final quedan = await c.leer('n1');
      expect(quedan.keys, ['a3']);
      expect(quedan['a3']!['motivo'], contains('oculto'));
      // Ya no insiste.
      await c.enviar(servidor.call);
      expect(servidor.lotes, hasLength(2));
    });

    test('si falla el servidor, sigue pendiente', () async {
      servidor.malos['a1'] = const PostgrestException(
        message: 'algo',
        code: 'XX000',
      );
      final c = cola();
      await c.apuntar('n1', {'id': 'a1', 'hay': false});
      await expectLater(
        c.enviar(servidor.call),
        throwsA(isA<PostgrestException>()),
      );
      expect((await c.leer('n1'))['a1']!['motivo'], isNull);
    });

    test('lo nuevo que no llegó a salir se quita sin mandar nada', () async {
      final c = cola();
      await c.apuntar('n1', {'id': 'x', 'nombre': 'Pan'}, nuevo: true);
      await c.apuntar('n1', {'id': 'x', 'borrar': true});
      await c.enviar(servidor.call);
      expect(servidor.lotes, isEmpty);
    });

    test('quitar espera al «Deshacer», y olvidar lo tira todo', () async {
      final c = cola();
      await c.apuntar(
        'n1',
        {'id': 'a1', 'borrar': true},
        tras: ahora.add(const Duration(seconds: 6)),
      );
      await c.enviar(servidor.call);
      expect(servidor.lotes, isEmpty);
      ahora = ahora.add(const Duration(seconds: 7));
      await c.enviar(servidor.call);
      expect(servidor.articulos.keys, isNot(contains('a1')));
      await c.apuntar('n1', {'id': 'a2', 'hay': true});
      await c.olvidar('n1');
      expect(await c.leer('n1'), isEmpty);
    });
  });

  testWidgets('«No hay» sin internet: se ve sin mandar y sale al volver', (
    tester,
  ) async {
    movil(tester);
    final servidor = _Servidor();
    final red = AvisoRedFalso();
    await _lista(tester, servidor, red: red);
    servidor.sinRed = true;
    await tocar(tester, 'hay-a1');
    expect(find.text('Sin mandar'), findsOneWidget);
    expect(_clave('sin-mandar'), findsOneWidget);
    expect(tester.widget<Switch>(_clave('hay-a1')).value, isFalse);

    servidor.sinRed = false;
    red.avisar();
    await tester.pumpAndSettle();
    expect(servidor.lotes, [
      [
        {'id': 'a1', 'hay': false},
      ],
    ]);
    expect(find.text('Sin mandar'), findsNothing);
    expect(tester.widget<Switch>(_clave('hay-a1')).value, isFalse);
  });

  testWidgets('cambiar un precio manda solo el precio', (tester) async {
    movil(tester);
    final servidor = _Servidor();
    await _lista(tester, servidor);
    await tocar(tester, 'cambiar-a1');
    await escribir(tester, 'precio-articulo', '350');
    await tocar(tester, 'guardar-articulo');
    expect(servidor.lotes.single, [
      {'id': 'a1', 'precio': 350},
    ]);
    expect(find.text('350 CUP la libra'), findsOneWidget);
  });

  testWidgets('quitar se puede deshacer; si no, sale a los 6 segundos', (
    tester,
  ) async {
    movil(tester);
    final servidor = _Servidor();
    await _lista(tester, servidor);
    await tocar(tester, 'cambiar-a1');
    await tocar(tester, 'quitar-de-mi-lista');
    expect(find.text('Arroz'), findsNothing);
    await tester.tap(find.text('Deshacer'));
    await tester.pumpAndSettle();
    expect(find.text('Arroz'), findsOneWidget);
    await tester.pump(const Duration(seconds: 8));
    expect(servidor.lotes, isEmpty);

    await tocar(tester, 'cambiar-a1');
    await tocar(tester, 'quitar-de-mi-lista');
    await tester.pump(const Duration(seconds: 7));
    await tester.pumpAndSettle();
    expect(servidor.lotes.single, [
      {'id': 'a1', 'borrar': true},
    ]);
  });

  testWidgets('el oculto se ve con su motivo y sin «Quitar»', (tester) async {
    movil(tester);
    await _lista(tester, _Servidor());
    await traer(tester, 'cambiar-a3');
    expect(
      find.textContaining('El precio no es de verdad'),
      findsOneWidget,
    );
    expect(_clave('hay-a3'), findsNothing);
    await tocar(tester, 'cambiar-a3');
    expect(_clave('articulo-oculto'), findsOneWidget);
    expect(_clave('quitar-de-mi-lista'), findsNothing);
  });

  testWidgets('añadir dice lo que falta, y lo rechazado se queda a la vista', (
    tester,
  ) async {
    movil(tester);
    final servidor = _Servidor();
    await _lista(tester, servidor);
    await tocar(tester, 'anadir-a-mi-lista');
    await tocar(tester, 'guardar-articulo');
    expect(find.text('Escribe qué es.'), findsOneWidget);
    await escribir(tester, 'nombre-articulo', 'Aceite');
    await escribir(tester, 'precio-articulo', '1,5');
    await tocar(tester, 'guardar-articulo');
    expect(
      find.text('Solo el número, en CUP y sin centavos.'),
      findsOneWidget,
    );
    await escribir(tester, 'precio-articulo', '1250');
    servidor.sinRed = true;
    await tocar(tester, 'guardar-articulo');
    expect(find.text('Aceite'), findsOneWidget);
    expect(find.text('Sin mandar'), findsOneWidget);

    servidor.sinRed = false;
    // El que sea: su id lo pone el teléfono.
    await tocar(tester, 'hay-a1');
    expect(servidor.articulos.values.map((a) => a['nombre']), contains('Aceite'));
    servidor.malos['a1'] = const PostgrestException(
      message: 'Nombre: no vale',
      code: '23514',
      hint: 'a1',
    );
    await tocar(tester, 'hay-a1');
    expect(find.text('No se guardó: Nombre: no vale'), findsOneWidget);
    await tocar(tester, 'descartar-a1');
    expect(find.textContaining('No se guardó'), findsNothing);
  });

  testWidgets('con el tope lleno no deja añadir y lo dice', (tester) async {
    movil(tester);
    await _lista(tester, _Servidor()..tope = 3);
    expect(find.textContaining('Ya tienes 3 de 3'), findsOneWidget);
    await tocar(tester, 'anadir-a-mi-lista');
    expect(_clave('nombre-articulo'), findsNothing);
  });

  for (final escala in [1.4, 2.0]) {
    testWidgets(
      'a 360 con letra al ${(escala * 100).round()} %, la lista y el formulario caben',
      (tester) async {
        movil(tester, alto: 640);
        final servidor = _Servidor();
        await _lista(tester, servidor, escala: escala);
        servidor.sinRed = true;
        await tocar(tester, 'hay-a1');
        await traer(tester, 'cambiar-a3');
        expect(tester.takeException(), isNull);
        await tocar(tester, 'cambiar-a3');
        await traer(tester, 'detalle-articulo');
        expect(tester.takeException(), isNull);
        Navigator.of(tester.element(_clave('detalle-articulo'))).pop();
        await tester.pumpAndSettle();
        await tocar(tester, 'anadir-a-mi-lista');
        await traer(tester, 'hay-ahora');
        expect(tester.takeException(), isNull);
      },
    );
  }
}
