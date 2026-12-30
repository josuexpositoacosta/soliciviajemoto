import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soliciviajemoto/features/conductores/conductores_repositorio.dart';
import 'package:soliciviajemoto/features/conductores/mis_conductores.dart';

import 'conductores_falso.dart';
import 'falsos.dart';
import 'mis_conductores_test.dart' show abrir, clave;
import 'pedidos_falso.dart' show sinRed;
import 'pedir_test.dart' show tocar;

/// El que se guardó hace [n] días.
ConductorGuardado _uno(int n) => ConductorGuardado(
  id: 'm$n',
  nombre: 'Conductor $n',
  telefono: '+53 5 000 ${'$n'.padLeft(4, '0')}',
  ficha: 'ficha$n',
  disponible: true,
  guardadoEn: DateTime.utc(2026, 12).subtract(Duration(days: n)).toIso8601String(),
);

ConductoresFalso _con(int cuantos) =>
    ConductoresFalso()..lista = [for (var n = 0; n < cuantos; n++) _uno(n)];

/// Los que hay en la copia del teléfono, en orden.
Future<List<String>> _enCopia() async => [
  for (final m in RegExp(
    r'"id":"(m\d+)"',
  ).allMatches('${(await guardado())[clave]}'))
    m.group(1)!,
];

List<String> _hasta(int cuantos) => [for (var n = 0; n < cuantos; n++) 'm$n'];

Future<void> _bajar(WidgetTester tester, Finder f) async {
  await tester.scrollUntilVisible(
    f,
    400,
    maxScrolls: 200,
    scrollable: find.descendant(
      of: find.byKey(const Key('mis-conductores')),
      matching: find.byType(Scrollable),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('la primera vez llegan todos, de veinte en veinte y sin repetir', (
    tester,
  ) async {
    movil(tester);
    final conductores = _con(45);
    await abrir(tester, conductores);
    expect(conductores.llamadas, ['lista', 'lista m19', 'lista m39']);
    expect(await _enCopia(), _hasta(45));

    // Sin red se puede llamar también al último, aunque no se bajara hasta él.
    conductores.sinConexion = true;
    await abrir(tester, conductores, memoria: await guardado());
    await _bajar(tester, find.text('Conductor 44'));
    expect(await _enCopia(), _hasta(45));
  });

  testWidgets('el mismo día solo los primeros; los demás, al bajar', (
    tester,
  ) async {
    movil(tester);
    final conductores = _con(45);
    await abrir(tester, conductores);
    conductores.llamadas.clear();
    // Desde ayer quitó a dos en otro teléfono y uno ya no enseña el suyo.
    conductores.lista = [
      for (final c in conductores.lista)
        if (c.id == 'm30')
          ConductorGuardado(
            id: c.id,
            nombre: c.nombre,
            guardadoEn: c.guardadoEn,
          )
        else if (c.id != 'm5' && c.id != 'm25')
          c,
    ];
    await abrir(tester, conductores, memoria: await guardado());
    expect(conductores.llamadas, ['lista']);
    // El que falta entre los primeros se borra ya; el resto sigue estando.
    expect(await _enCopia(), _hasta(45)..remove('m5'));
    // De los que no se han preguntado no se dice si están disponibles.
    await _bajar(tester, find.text('Conductor 44'));
    expect(conductores.llamadas, ['lista', 'lista m20', 'lista m41']);
    expect(
      await _enCopia(),
      _hasta(45)
        ..remove('m5')
        ..remove('m25'),
    );
    expect('${(await guardado())[clave]}', isNot(contains('000 0030')));
  });

  testWidgets('pasado un día se repasan todos', (tester) async {
    movil(tester);
    final conductores = _con(25);
    await abrir(tester, conductores);
    conductores.llamadas.clear();
    await tocar(tester, 'destino-0');
    await tester.pump(const Duration(hours: 23));
    await tocar(tester, 'destino-1');
    expect(conductores.llamadas, ['lista']);
    await tocar(tester, 'destino-0');
    await tester.pump(const Duration(hours: 2));
    await tocar(tester, 'destino-1');
    expect(conductores.llamadas, ['lista', 'lista', 'lista m19']);
  });

  testWidgets('si se corta a mitad no se pierde a nadie, y «Reintentar» sigue '
      'donde iba', (tester) async {
    movil(tester);
    final conductores = _con(45);
    await abrir(tester, conductores);
    // La copia de la versión anterior de la app: ni cuándo se guardó cada uno ni cuándo llegó entera.
    final vieja = await guardado();
    vieja[clave] = '${vieja[clave]}'
        .replaceAll(RegExp(',"guardado_en":"[^"]*"'), '')
        .replaceAll(RegExp(r',"entera":\d+'), '');
    expect('${vieja[clave]}', isNot(anyOf(contains('entera'), contains('guardado_en'))));

    conductores
      ..llamadas.clear()
      ..falloMas = sinRed;
    await abrir(tester, conductores, memoria: vieja);
    expect(conductores.llamadas, ['lista', 'lista m19']);
    expect(await _enCopia(), _hasta(45));
    await _bajar(tester, find.byKey(const Key('reintentar-mas')));
    expect(find.text('Conductor 44'), findsOneWidget);

    conductores.falloMas = null;
    await tocar(tester, 'reintentar-mas');
    expect(find.byKey(const Key('fallo-mas')), findsNothing);
    expect(conductores.llamadas.reversed.take(2), ['lista m39', 'lista m19']);
    expect(await _enCopia(), _hasta(45));
  });

  testWidgets('quitar al último que llegó no se salta al siguiente', (
    tester,
  ) async {
    movil(tester);
    final conductores = _con(45);
    await abrir(tester, conductores);
    await abrir(tester, conductores, memoria: await guardado());
    conductores.llamadas.clear();
    ProviderScope.containerOf(
      tester.element(find.byKey(const Key('mis-conductores'))),
    ).read(misConductoresProvider.notifier).quitar(_uno(19));
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    await _bajar(tester, find.text('Conductor 44'));
    expect(conductores.llamadas, contains('quitar m19'));
    expect(await _enCopia(), _hasta(45)..remove('m19'));
  });

  for (final escala in const [1.4, 2.0]) {
    testWidgets('el corte cabe con letra al ${(escala * 100).round()} %', (
      tester,
    ) async {
      await tester.runAsync(letraReal);
      movil(tester);
      await abrir(tester, _con(25)..falloMas = sinRed, escala: escala);
      await _bajar(tester, find.byKey(const Key('reintentar-mas')));
      expect(tester.takeException(), isNull);
    });
  }
}
