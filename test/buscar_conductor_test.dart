import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/features/cerca/ficha.dart';
import 'package:soliciviajemoto/features/conductores/buscar_conductor_pantalla.dart';
import 'package:soliciviajemoto/features/conductores/conductores_repositorio.dart';
import 'package:soliciviajemoto/features/inicio/cercania.dart';
import 'package:soliciviajemoto/features/inicio/inicio_pantalla.dart';
import 'package:soliciviajemoto/features/niveles/insignia.dart';
import 'package:soliciviajemoto/features/pedidos/pedidos_repositorio.dart';
import 'package:soliciviajemoto/features/perfil/transporte.dart';

import 'conductores_falso.dart';
import 'falsos.dart';
import 'pedidos_falso.dart';
import 'pedir_test.dart' show tocar;

/// La ficha de Yunior, que también está en «Mis conductores».
final fichaYunior = Ficha(
  id: yunior.ficha!,
  nombre: yunior.nombre,
  tipo: TipoTransporte.moto,
  marca: yunior.marca,
  color: yunior.color,
  disponible: true,
);

const rosa = Ficha(
  id: 'f-rosa',
  nombre: 'Rosa María Peña',
  tipo: TipoTransporte.bicitaxi,
  color: 'Verde',
  disponible: true,
);

const lejana = Ficha(
  id: 'f-lejana',
  nombre: 'Yunieski Mora',
  tipo: TipoTransporte.moto,
);

CercaniaFalsa cercania() => CercaniaFalsa()
  ..transportes = [
    TransporteEnMapa(
      const LatLng(22.409, -79.961),
      400,
      haceMin: 3,
      ficha: fichaYunior.id,
    ),
    TransporteEnMapa(
      const LatLng(22.403, -79.968),
      900,
      tipo: TipoTransporte.bicitaxi,
      ficha: rosa.id,
    ),
  ]
  ..activas = [fichaYunior, rosa];

/// Desde «Mis conductores», con el campo delante.
Future<ConductoresFalso> abrir(
  WidgetTester tester, {
  TelefonoFalso? telefono,
  double escala = 1,
  Map<String, Object> memoria = const {},
}) async {
  final conductores = ConductoresFalso()..lista = [yunior, dayana];
  await arrancar(
    tester,
    AuthFalso(conSesion: AuthFalso.yunior),
    cercania: cercania(),
    conductores: conductores,
    telefono: telefono,
    escalaTexto: escala,
    memoria: memoria,
  );
  await tocar(tester, 'destino-1');
  // Con el teléfono tumbado y la letra muy grande, el botón queda bajo el título y el «?»: hay que bajar.
  await tester.scrollUntilVisible(
    find.byKey(const Key('buscar-conductor')),
    50,
    scrollable: find.descendant(
      of: find.byKey(const Key('mis-conductores')),
      matching: find.byType(Scrollable),
    ),
  );
  await tocar(tester, 'buscar-conductor');
  return conductores;
}

Future<void> escribir(WidgetTester tester, String texto) async {
  await traer(tester, 'campo-buscar-conductor');
  await tester.enterText(
    find.byKey(const Key('campo-buscar-conductor')),
    texto,
  );
  await tester.pumpAndSettle();
}

Finder en(String clave, String que) => find.descendant(
  of: find.byKey(Key('hallado-$clave')),
  matching: find.byKey(Key(que)),
);

void main() {
  testWidgets('al escribir salen los del teléfono, con faltas y sin repetir, y '
      'no se pregunta al servidor', (tester) async {
    movil(tester);
    final telefono = TelefonoFalso();
    final conductores = await abrir(tester, telefono: telefono);
    await escribir(tester, 'yunyor');
    // Está en «Mis conductores» y entre los cercanos: una sola tarjeta con las dos cosas.
    expect(find.text('Yunior Pérez Muñoz'), findsOneWidget);
    expect(find.text('Rosa María Peña'), findsNothing);
    expect(find.text('En tu teléfono'), findsOneWidget);
    expect(find.textContaining('visto hace 3 min'), findsOneWidget);
    expect(en('g1', 'ver-en-mapa'), findsOneWidget);
    await tester.ensureVisible(en('g1', 'boton-llamar'));
    await tester.tap(en('g1', 'boton-llamar'));
    await tester.tap(en('g1', 'boton-sms'));
    await tester.pumpAndSettle();
    expect(telefono.llamadas, [
      'tel +53 5 123 4567',
      'sms +53 5 123 4567 Hola, soy Yunior, vi tu contacto en SoliciViajeMoto. ¿Puedes llevarme?',
    ]);
    expect(conductores.veces('buscar'), 0);
  });

  testWidgets('de un cercano no se sabe el teléfono, y «Ver en el mapa» '
      'abre su tarjeta en el inicio', (tester) async {
    movil(tester);
    await abrir(tester);
    await escribir(tester, 'rosa');
    expect(find.text('Rosa María Peña'), findsOneWidget);
    expect(find.byKey(const Key('boton-llamar')), findsNothing);
    // Lo guardado no sabe si está disponible ahora.
    expect(find.text('Disponible ahora'), findsNothing);
    await tester.ensureVisible(en('f-rosa', 'ver-en-mapa'));
    await tester.pumpAndSettle();
    await tester.tap(en('f-rosa', 'ver-en-mapa'));
    await tester.pumpAndSettle();
    expect(find.byType(BuscarConductorPantalla), findsNothing);
    expect(find.byType(InicioPantalla), findsOneWidget);
    expect(find.byKey(const Key('pedir-a')).hitTestable(), findsOneWidget);
    expect(find.text('¿A dónde te lleva?'), findsOneWidget);
  });

  testWidgets(
    'desde el inicio: uno lejano y disponible también se puede pedir',
    (tester) async {
      movil(tester);
      final conductores = ConductoresFalso()
        ..encontrados = [
          const Ficha(
            id: 'f-lejos',
            nombre: 'Berta Lima',
            tipo: TipoTransporte.moto,
            disponible: true,
          ),
          lejana,
        ];
      await arrancar(
        tester,
        AuthFalso(conSesion: AuthFalso.yunior),
        cercania: cercania(),
        conductores: conductores,
      );
      final entrada = find.byKey(const Key('inicio-buscar-conductor'));
      await tester.ensureVisible(entrada);
      await tester.pumpAndSettle();
      await tester.tap(entrada);
      await tester.pumpAndSettle();
      await escribir(tester, 'berta');
      await tocar(tester, 'boton-buscar');
      // De quien no está disponible no hay nada que hacer.
      expect(en('f-lejana', 'ver-en-mapa'), findsNothing);
      // Lejos no hay dónde señalarle, pero se le puede pedir.
      expect(en('f-lejos', 'ver-en-mapa'), findsNothing);
      expect(en('f-lejana', 'pedirle'), findsNothing);
      final boton = en('f-lejos', 'pedirle');
      await tester.ensureVisible(boton);
      await tester.pumpAndSettle();
      await tester.tap(boton);
      await tester.pumpAndSettle();
      expect(find.text('Lo ve primero'), findsOneWidget);
      expect(find.textContaining('Berta'), findsWidgets);
    },
  );

  testWidgets(
    'el servidor solo con «Buscar» o la tecla; lo suyo va aparte y se '
    'quita al cambiar el texto',
    (tester) async {
      movil(tester);
      final conductores = await abrir(tester)
        ..encontrados = [fichaYunior, lejana];
      await escribir(tester, 'yuni');
      expect(conductores.veces('buscar'), 0);
      await tocar(tester, 'boton-buscar');
      expect(conductores.llamadas.last, 'buscar yuni');
      expect(find.text('Encontrados en Santa Clara'), findsOneWidget);
      expect(find.text('Yunior Pérez Muñoz'), findsOneWidget);
      expect(find.byKey(const Key('hallado-f-lejana')), findsOneWidget);
      expect(find.text('No disponible ahora'), findsOneWidget);
      expect(en('f-lejana', 'ver-en-mapa'), findsNothing);
      expect(en('f-lejana', 'boton-llamar'), findsNothing);

      await escribir(tester, 'yunie');
      expect(find.text('Encontrados en Santa Clara'), findsNothing);
      expect(conductores.veces('buscar'), 1);
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      expect(conductores.veces('buscar'), 2);
    },
  );

  for (final escala in [1.4, 2.0]) {
    testWidgets('sale el nivel del que lo enseña, con letra al ${(escala * 100).round()} %', (
      tester,
    ) async {
      movil(tester);
      final conductores =
          await abrir(
              tester,
              escala: escala,
              memoria: {
                'copia.funciones': jsonEncode({
                  'usuario': 'u1',
                  'datos': {'v': 'a', 'niveles': <String, dynamic>{}},
                }),
              },
            )
            ..encontrados = [
              Ficha.desde({
                'id': 'f-lejana',
                'nombre': 'Yunieski Mora',
                'tipo': 'moto',
                'nivel': 'Plata',
              }),
              rosa,
            ];
      await escribir(tester, 'yunieski');
      await tocar(tester, 'boton-buscar');
      expect(conductores.veces('buscar'), 1);
      await traer(tester, 'hallado-f-lejana');
      expect(find.byType(InsigniaNivel), findsOneWidget);
      expect(find.text('Plata'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('los números, de uno en uno y al tocar; no se guardan', (
    tester,
  ) async {
    movil(tester);
    final telefono = TelefonoFalso();
    final conductores = await abrir(tester, telefono: telefono)
      ..encontrados = [fichaYunior, lejana]
      ..numerosDe['f-lejana'] = const NumerosFicha(
        telefono: '+53 5 999 0000',
        chapa: 'P777777',
      )
      ..numerosDe[fichaYunior.id] = const NumerosFicha(
        telefono: '+53 5 123 4567',
        chapa: 'P123456',
      );
    await escribir(tester, 'yuni');
    await tocar(tester, 'boton-buscar');
    expect(conductores.veces('numeros'), 0);
    Future<void> ver(String clave) async {
      await tester.ensureVisible(en(clave, 'ver-numeros'));
      await tester.pumpAndSettle();
      await tester.tap(en(clave, 'ver-numeros'));
      await tester.pumpAndSettle();
    }

    await ver('f-lejana');
    expect(conductores.llamadas.last, 'numeros f-lejana');
    expect(find.text('P777777'), findsOneWidget);
    await tester.ensureVisible(en('f-lejana', 'boton-llamar'));
    await tester.pumpAndSettle();
    await tester.tap(en('f-lejana', 'boton-llamar'));
    await tester.pumpAndSettle();
    expect(telefono.llamadas, ['tel +53 5 999 0000']);
    // El de «Mis conductores» ya enseñaba su teléfono: no sale dos veces.
    await ver('g1');
    expect(en('g1', 'boton-llamar'), findsOneWidget);
    expect(find.text('P123456'), findsOneWidget);
    expect(conductores.veces('numeros'), 2);
    final todo = '${await guardado()}';
    for (final t in ['999 0000', 'P777777', 'P123456']) {
      expect(todo, isNot(contains(t)), reason: t);
    }
  });

  testWidgets('si no enseña ninguno, o falla, lo dice', (tester) async {
    movil(tester);
    final conductores = await abrir(tester)
      ..encontrados = [lejana];
    await escribir(tester, 'yunieski');
    await tocar(tester, 'boton-buscar');
    conductores.fallo = sinRed;
    await tocar(tester, 'ver-numeros');
    await tocar(tester, 'reintentar-numeros');
    expect(find.byKey(const Key('sin-numeros')), findsOneWidget);
    expect(conductores.veces('numeros'), 2);
  });

  testWidgets('el tope por hora se explica', (tester) async {
    movil(tester);
    final conductores = await abrir(tester)
      ..encontrados = [lejana];
    await escribir(tester, 'yunieski');
    await tocar(tester, 'boton-buscar');
    conductores.fallo = const PedidoFallido(
      MotivoFallo.yaNoSePuede,
      'Has abierto muchas fichas: espera un rato',
    );
    await tocar(tester, 'ver-numeros');
    expect(find.byKey(const Key('numeros-tope')), findsOneWidget);
  });

  testWidgets('la respuesta de lo que ya no está escrito no se enseña', (
    tester,
  ) async {
    movil(tester);
    final conductores = await abrir(tester)
      ..encontrados = [lejana]
      ..freno = Completer();
    await escribir(tester, 'yunieski');
    await tester.tap(find.byKey(const Key('boton-buscar')));
    await tester.pump();
    // Dos toques no gastan dos búsquedas.
    await tester.tap(
      find.byKey(const Key('boton-buscar')),
      warnIfMissed: false,
    );
    await tester.pump();
    expect(conductores.veces('buscar'), 1);
    await tester.enterText(
      find.byKey(const Key('campo-buscar-conductor')),
      'marta',
    );
    conductores.freno!.complete();
    await tester.pumpAndSettle();
    expect(find.text('Yunieski Mora'), findsNothing);
    expect(find.byKey(const Key('no-aparece')), findsNothing);
    expect(find.byKey(const Key('toca-buscar')), findsOneWidget);
  });

  testWidgets('un teléfono guardado se encuentra sin red, pero solo entero', (
    tester,
  ) async {
    movil(tester);
    final conductores = await abrir(tester)
      ..sinConexion = true;
    await escribir(tester, '5123');
    expect(find.byKey(const Key('aviso-entero')), findsOneWidget);
    expect(find.byKey(const Key('hallado-g1')), findsNothing);
    for (final t in ['51234567', '+53 5 123-4567']) {
      await escribir(tester, t);
      expect(find.byKey(const Key('hallado-g1')), findsOneWidget, reason: t);
    }
    // Una chapa que acaba igual que su teléfono no es su teléfono.
    await escribir(tester, 'P51234567');
    expect(find.byKey(const Key('hallado-g1')), findsNothing);
    await tocar(tester, 'boton-buscar');
    expect(find.textContaining('solo se pueden buscar con internet'), findsOne);
    expect(find.byKey(const Key('no-aparece')), findsNothing);
    await escribir(tester, 'marta');
    expect(find.byKey(const Key('fallo-buscar')), findsNothing);
    await tocar(tester, 'boton-buscar');
    expect(
      find.textContaining('entre los que ya están en tu teléfono'),
      findsOneWidget,
    );
    expect(conductores.veces('buscar'), 2);
  });

  testWidgets('por la chapa de uno guardado sale con su teléfono', (
    tester,
  ) async {
    movil(tester);
    final conductores = await abrir(tester)
      ..encontrados = [fichaYunior];
    await escribir(tester, 'P123456');
    expect(find.byKey(const Key('hallado-g1')), findsNothing);
    await tocar(tester, 'boton-buscar');
    expect(en('g1', 'boton-llamar'), findsOneWidget);
    expect(conductores.veces('buscar'), 1);
  });

  testWidgets('sin escribir enseña los guardados: tocar uno lo busca', (
    tester,
  ) async {
    movil(tester);
    final conductores = await abrir(tester);
    await tocar(tester, 'mio-g1');
    expect(find.byKey(const Key('hallado-g1')), findsOneWidget);
    expect(conductores.veces('buscar'), 0);
  });

  testWidgets('«No sale nadie» no distingue el motivo, y nada de lo buscado se '
      'guarda', (tester) async {
    movil(tester);
    await abrir(tester);
    final antes = await guardado();
    await escribir(tester, '59876543');
    await tocar(tester, 'boton-buscar');
    expect(find.text('No sale nadie con «59876543»'), findsOneWidget);
    expect(
      find.textContaining('no use la app o no enseñe su ficha o ese número'),
      findsOneWidget,
    );
    expect('${await guardado()}', isNot(contains('59876543')));
    expect((await guardado()).keys, antes.keys);

    expect(find.byKey(const Key('pedir-a-todos')), findsOneWidget);

    // Con alguno del teléfono delante, lo que no hay es nadie más.
    await escribir(tester, 'dayana');
    await tocar(tester, 'boton-buscar');
    expect(find.text('Dayana Díaz'), findsOneWidget);
    expect(find.byKey(const Key('no-aparece')), findsNothing);
    expect(find.byKey(const Key('nadie-mas')), findsOneWidget);
  });

  testWidgets('dice que no quedan búsquedas, y lo que contesta el servidor', (
    tester,
  ) async {
    movil(tester);
    final conductores = await abrir(tester)
      ..fallo = const PedidoFallido(
        MotivoFallo.yaNoSePuede,
        'Has buscado muchas veces: espera un rato',
      );
    await escribir(tester, 'yunior');
    await tocar(tester, 'boton-buscar');
    expect(find.textContaining('Espera un rato'), findsOneWidget);
    // Los del teléfono siguen ahí.
    expect(find.byKey(const Key('hallado-g1')), findsOneWidget);

    conductores.fallo = const PedidoFallido(
      MotivoFallo.noValido,
      'Tu licencia no está activa: no puedes buscar',
    );
    await tocar(tester, 'boton-buscar');
    expect(find.textContaining('Tu licencia no está activa'), findsOneWidget);
  });

  testWidgets('con pocas o demasiadas letras no se puede buscar', (
    tester,
  ) async {
    movil(tester);
    final conductores = await abrir(tester);
    bool activo() =>
        tester.widget<Boton>(find.byKey(const Key('boton-buscar'))).alPulsar !=
        null;
    expect(find.byKey(const Key('boton-buscar')), findsNothing);
    for (final t in ['yu', '  y ', 'a' * 61]) {
      await escribir(tester, t);
      expect(activo(), isFalse, reason: t);
      expect(find.byKey(const Key('aviso-letras')), findsOneWidget, reason: t);
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
    }
    expect(conductores.veces('buscar'), 0);
    await escribir(tester, 'yun');
    expect(activo(), isTrue);
    await tocar(tester, 'boton-borrar-busqueda');
    expect(
      find.textContaining('Solo salen los que enseñan su ficha'),
      findsOneWidget,
    );
  });

  for (final tema in Brightness.values) {
    for (final (escala, alto) in [
      (1.4, 640.0),
      (2.0, 780.0),
      (1.4, 360.0),
      (2.0, 360.0),
    ]) {
      testWidgets(
        'cabe con letra al ${(escala * 100).round()} % en '
        '${alto < 480 ? 'horizontal' : '360 × ${alto.round()}'}, tema ${tema.name}',
        (tester) async {
          final ancho = alto < 480 ? 780.0 : 360.0;
          movil(tester, alto: alto, ancho: ancho);
          tester.platformDispatcher.platformBrightnessTestValue = tema;
          addTearDown(
            tester.platformDispatcher.clearPlatformBrightnessTestValue,
          );
          final conductores = await abrir(tester, escala: escala);
          expect(tester.takeException(), isNull);
          conductores.encontrados = [fichaYunior, lejana];
          // Lo que deja libre el teclado abierto.
          tester.view.physicalSize = Size(ancho, alto - 200);
          await escribir(tester, 'yuni');
          expect(tester.takeException(), isNull);
          tester.view.physicalSize = Size(ancho, alto);
          await tocar(tester, 'boton-buscar');
          expect(tester.takeException(), isNull);
          for (final c in ['ver-en-mapa', 'boton-llamar', 'boton-sms']) {
            // La tarjeta solo se construye al acercarse.
            if (en('g1', c).evaluate().isEmpty) {
              await tester.scrollUntilVisible(
                en('g1', c),
                80,
                scrollable: find
                    .descendant(
                      of: find.byType(CustomScrollView),
                      matching: find.byType(Scrollable),
                    )
                    .first,
              );
            }
            expect(
              tester.getSize(en('g1', c)).height,
              greaterThanOrEqualTo(48),
              reason: c,
            );
          }
          conductores.encontrados = const [];
          await escribir(tester, 'P999999');
          await tocar(tester, 'boton-buscar');
          expect(
            find.byKey(const Key('no-aparece'), skipOffstage: false),
            findsOneWidget,
          );
          conductores.sinConexion = true;
          await escribir(tester, 'P999998');
          await tocar(tester, 'boton-buscar');
          expect(
            find.byKey(const Key('fallo-buscar'), skipOffstage: false),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);
        },
      );
    }
  }
}
