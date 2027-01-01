import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'falsos.dart';
import 'inicio_test.dart' as inicio;
import 'pedidos_falso.dart';

const _canal = MethodChannel('soliciviajemoto/telefono');

void main() {
  late List<String> abiertos;

  Future<void> abrir(
    WidgetTester tester,
    String marca, {
    bool sinLimite = false,
    Map<String, Object> memoria = const {},
    double escala = 1,
  }) async {
    abiertos = [];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(_canal, (
      llamada,
    ) async {
      if (llamada.method == 'fondo') {
        return {'marca': marca, 'sinLimite': sinLimite};
      }
      if (llamada.method.startsWith('abrir')) {
        abiertos.add(llamada.method);
        return true;
      }
      return null;
    });
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        _canal,
        null,
      ),
    );
    movil(tester, alto: 640);
    await arrancar(
      tester,
      AuthFalso(conSesion: AuthFalso.yunior),
      perfil: inicio.conductor()..disponible = true,
      pedidos: PedidosFalso(),
      memoria: memoria,
      escalaTexto: escala,
    );
    await tester.pumpAndSettle();
  }

  Future<void> tocar(WidgetTester tester, String k) async {
    await tester.ensureVisible(find.byKey(Key(k)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(Key(k)));
    await tester.pumpAndSettle();
  }

  Finder clave(String k) => find.byKey(Key(k));

  testWidgets('falta la batería: botón, sin «Ya lo activé»', (tester) async {
    await abrir(tester, 'google');
    expect(clave('tarjeta-fondo'), findsOneWidget);
    expect(clave('fondo-inicio'), findsNothing);
    expect(clave('fondo-bateria-activado'), findsNothing);
    await tocar(tester, 'fondo-bateria');
    expect(abiertos, ['abrirBateria']);
  });

  testWidgets('ya puesto: no sale nada', (tester) async {
    await abrir(tester, 'google', sinLimite: true);
    expect(clave('tarjeta-fondo'), findsNothing);
  });

  testWidgets('Xiaomi sin saber: pregunta y recuerda «Ya lo activé»', (
    tester,
  ) async {
    await abrir(tester, 'xiaomi');
    // De uno en uno.
    expect(clave('fondo-inicio'), findsNothing);
    await tocar(tester, 'fondo-bateria-activado');
    expect(clave('fondo-bateria'), findsNothing);
    await tocar(tester, 'fondo-inicio');
    expect(abiertos, ['abrirInicio']);
    await tocar(tester, 'fondo-inicio-activado');
    expect(clave('tarjeta-fondo'), findsNothing);
  });

  testWidgets('«Ya lo activé» de antes no vuelve a salir', (tester) async {
    await abrir(
      tester,
      'samsung',
      sinLimite: true,
      memoria: {'marca.inicioActivado': 'u1'},
    );
    expect(clave('tarjeta-fondo'), findsNothing);
  });

  testWidgets('«Ahora no» la quita y se recuerda; letra al 200 % cabe', (
    tester,
  ) async {
    await abrir(tester, 'samsung', escala: 2);
    await tocar(tester, 'fondo-ahora-no');
    expect(clave('tarjeta-fondo'), findsNothing);
    expect(tester.takeException(), isNull);
    await abrir(tester, 'samsung', memoria: {'marca.fondoAhoraNo': 'u1'});
    expect(clave('tarjeta-fondo'), findsNothing);
  });

  testWidgets('si cerró la app, salen los mismos botones', (tester) async {
    await abrir(
      tester,
      'xiaomi',
      memoria: {'marca.turnoAbierto': 'u1', 'marca.fondoAhoraNo': 'u1'},
    );
    expect(clave('aviso-cortado'), findsOneWidget);
    expect(find.text('Abrir ajustes'), findsNothing);
    await tocar(tester, 'corte-bateria');
    await tocar(tester, 'corte-inicio');
    expect(abiertos, ['abrirBateria', 'abrirInicio']);
  });
}
