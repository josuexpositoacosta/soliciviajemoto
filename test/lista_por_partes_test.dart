import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/lista_por_partes.dart';

/// Lo que la prueba cambia desde fuera.
class _Datos extends ChangeNotifier {
  List<int>? filas = [for (var i = 0; i < 20; i++) i];
  bool hayMas = true;
  bool pidiendoMas = false;
  bool refrescando = false;
  String? fallo;
  int pestana = 0;

  /// Tras qué fila se pidió cada vez.
  final pedidas = <int>[];

  /// Las filas construidas alguna vez.
  final construidas = <int>{};

  void poner(VoidCallback cambio) {
    cambio();
    notifyListeners();
  }
}

Future<void> _pintar(
  WidgetTester tester,
  _Datos d, {
  EdgeInsets? tarjeta,
}) async {
  tester.view
    ..physicalSize = const Size(360, 780)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  addTearDown(d.dispose);
  await tester.pumpWidget(
    MaterialApp(
      theme: Tema.oscuro,
      home: Scaffold(
        body: ListenableBuilder(
          listenable: d,
          builder: (context, _) => IndexedStack(
            index: d.pestana,
            children: [
              CustomScrollView(
                slivers: [
                  ListaPorPartes<int>(
                    filas: d.filas,
                    clave: (n) => n,
                    tarjeta: tarjeta,
                    separador: const SizedBox(height: 8),
                    fila: (context, n, _) {
                      d.construidas.add(n);
                      return SizedBox(height: 80, child: Text('fila $n'));
                    },
                    hayMas: d.hayMas,
                    pedirMas: d.pedidas.add,
                    pidiendoMas: d.pidiendoMas,
                    refrescando: d.refrescando,
                    fallo: d.fallo,
                    mientras: const Text('mirando'),
                    vacio: const Text('nada'),
                    fin: const Text('no hay más'),
                  ),
                ],
              ),
              const Text('otra pestaña'),
            ],
          ),
        ),
      ),
    ),
  );
  await tester.pump();
}

Future<void> _alFinal(WidgetTester tester) async {
  final lista = tester.state<ScrollableState>(find.byType(Scrollable)).position;
  // El largo se calcula sobre la marcha: hacen falta varias vueltas.
  for (var i = 0; i < 5; i++) {
    lista.jumpTo(lista.maxScrollExtent);
    await tester.pump();
  }
}

double _donde(WidgetTester tester) => tester
    .state<ScrollableState>(find.byType(Scrollable, skipOffstage: false))
    .position
    .pixels;

void main() {
  for (final tarjeta in [null, const EdgeInsets.symmetric(horizontal: 16)]) {
    testWidgets('con 1 000 filas se construyen menos de 40, '
        '${tarjeta == null ? 'sueltas' : 'en tarjeta'}', (tester) async {
      final d = _Datos()..filas = [for (var i = 0; i < 1000; i++) i];
      await _pintar(tester, d, tarjeta: tarjeta);
      expect(d.construidas, isNotEmpty);
      expect(d.construidas.length, lessThan(40));
      expect(d.pedidas, isEmpty);
    });
  }

  testWidgets('pide lo que sigue a la última, una sola vez', (tester) async {
    final d = _Datos();
    await _pintar(tester, d);
    expect(d.pedidas, isEmpty);
    await _alFinal(tester);
    expect(d.pedidas, [19]);
    // Volver a pintar o ir y venir no vuelve a pedir.
    await tester.drag(find.byType(CustomScrollView), const Offset(0, 300));
    await tester.pump();
    await _alFinal(tester);
    expect(d.pedidas, [19]);
    d.poner(() => d.pidiendoMas = true);
    await tester.pump();
    await _alFinal(tester);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    d.poner(() {
      d
        ..pidiendoMas = false
        ..filas = [for (var i = 0; i < 40; i++) i];
    });
    await tester.pump();
    await _alFinal(tester);
    expect(d.pedidas, [19, 39]);
    d.poner(() => d.hayMas = false);
    await tester.pump();
    await _alFinal(tester);
    expect(find.text('no hay más'), findsOneWidget);
    expect(d.pedidas, [19, 39]);
  });

  testWidgets('si falla, lo cargado se queda y «Reintentar» vuelve a pedir', (
    tester,
  ) async {
    final d = _Datos();
    await _pintar(tester, d);
    await _alFinal(tester);
    d.poner(() => d.fallo = 'Sin conexión');
    await tester.pump();
    await _alFinal(tester);
    expect(find.text('fila 19'), findsOneWidget);
    expect(find.text('Sin conexión'), findsOneWidget);
    expect(d.pedidas, [19]);
    await tester.tap(find.byKey(const Key('reintentar-mas')));
    expect(d.pedidas, [19, 19]);
  });

  testWidgets('mientras se refresca no pide; al acabar, sí', (tester) async {
    final d = _Datos()..refrescando = true;
    await _pintar(tester, d);
    await _alFinal(tester);
    expect(d.pedidas, isEmpty);
    d.poner(() => d.refrescando = false);
    await tester.pump();
    await tester.pump();
    expect(d.pedidas, [19]);
  });

  testWidgets('tapada no pide, y al volver sigue donde estaba', (tester) async {
    final d = _Datos()
      ..pestana = 1
      ..filas = [0, 1, 2];
    await _pintar(tester, d);
    expect(d.pedidas, isEmpty);
    d.poner(() => d.pestana = 0);
    await tester.pump();
    await tester.pump();
    expect(d.pedidas, [2]);

    d.poner(() => d.filas = [for (var i = 0; i < 100; i++) i]);
    await tester.pump();
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -900));
    await tester.pumpAndSettle();
    final antes = _donde(tester);
    expect(antes, greaterThan(500));
    d.poner(() => d.pestana = 1);
    await tester.pumpAndSettle();
    d.poner(() => d.pestana = 0);
    await tester.pumpAndSettle();
    expect(_donde(tester), antes);
  });

  testWidgets('sin saber, mirando; sin ninguna, vacía', (tester) async {
    final d = _Datos()..filas = null;
    await _pintar(tester, d);
    expect(find.text('mirando'), findsOneWidget);
    d.poner(() {
      d
        ..filas = []
        ..hayMas = false;
    });
    await tester.pump();
    expect(find.text('nada'), findsOneWidget);
    expect(d.pedidas, isEmpty);
  });
}
