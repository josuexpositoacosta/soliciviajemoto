import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';
import 'package:soliciviajemoto/features/perfil/telefono_cliente.dart';

import 'falsos.dart';
import 'pedidos_falso.dart';
import 'pedir_test.dart' show escribir, escribirDestino, tocar;

Finder _clave(String k) => find.byKey(Key(k));

/// Como un cliente al que aún no se le ha preguntado.
const _sinPreguntar = {'marca.telefonoPreguntado': ''};

Future<void> _pedir(
  WidgetTester tester, {
  required PerfilFalso perfil,
  PedidosFalso? pedidos,
  double escala = 1,
}) async {
  movil(tester);
  await arrancar(
    tester,
    AuthFalso(conSesion: AuthFalso.yunior),
    perfil: perfil,
    pedidos: pedidos,
    memoria: _sinPreguntar,
    escalaTexto: escala,
  );
  await irAPedir(tester);
  await escribirDestino(tester, 'Terminal');
  await tocar(tester, 'boton-pedir-ofertas');
}

Future<AuthFalso> _perfil(
  WidgetTester tester, {
  PerfilFalso? perfil,
  double escala = 1,
}) async {
  movil(tester);
  final auth = AuthFalso(conSesion: AuthFalso.yunior);
  await arrancar(tester, auth, perfil: perfil, escalaTexto: escala);
  await tester.tap(find.text('Perfil'));
  await tester.pumpAndSettle();
  return auth;
}

void main() {
  test(
    'el teléfono: los de Cuba y los de fuera; lo que no es un número, no',
    () {
      for (final (escrito, queda) in [
        ('5 123 4567', '51234567'),
        ('63123456', '63123456'),
        ('+53 5 123-4567', '+5351234567'),
        ('0053 51234567', '+5351234567'),
        ('53 51234567', '+5351234567'),
        // Fijos: con área y sin ella.
        ('(7) 832-1234', '78321234'),
        ('422 123', '422123'),
        ('+34 600 123 456', '+34600123456'),
      ]) {
        expect(telefonoEscrito(escrito), queda, reason: escrito);
      }
      for (final mal in [
        '',
        '12345',
        'cinco',
        '5123456789',
        '+53 1234',
        '*99#',
      ]) {
        expect(telefonoEscrito(mal), isNull, reason: mal);
      }
    },
  );

  testWidgets('en el primer pedido se pide, y se guarda', (tester) async {
    final perfil = PerfilFalso();
    final pedidos = PedidosFalso();
    await _pedir(tester, perfil: perfil, pedidos: pedidos);
    // El pedido ya salió: no se obliga a nada para pedir.
    expect(pedidos.pedidos, hasLength(1));
    expect(
      find.text('Para que tu conductor te llame si no te encuentra'),
      findsOneWidget,
    );
    expect(find.byType(Campo), findsOneWidget);

    await tocar(tester, 'guardar-telefono');
    expect(perfil.telefono, isNull, reason: 'vacío no se guarda');
    await escribir(tester, 'campo-telefono-cliente', '5 123 4567');
    await tocar(tester, 'guardar-telefono');
    expect(perfil.telefono, '51234567');
    expect(find.text('Esperando precios'), findsOneWidget);
  });

  testWidgets('«Ahora no»: sigue a las ofertas y no se vuelve a preguntar', (
    tester,
  ) async {
    final perfil = PerfilFalso();
    await _pedir(tester, perfil: perfil);
    await tocar(tester, 'telefono-ahora-no');
    expect(perfil.telefono, isNull);
    expect(find.text('Esperando precios'), findsOneWidget);
    expect((await guardado())['marca.telefonoPreguntado'], 'u1');
  });

  testWidgets('con teléfono ya puesto no se pregunta', (tester) async {
    await _pedir(tester, perfil: PerfilFalso()..telefono = '51234567');
    expect(_clave('guardar-telefono'), findsNothing);
    expect(find.text('Esperando precios'), findsOneWidget);
  });

  testWidgets('se pone, se cambia y se quita en Perfil', (tester) async {
    final perfil = PerfilFalso();
    await _perfil(tester, perfil: perfil);
    await tocar(tester, 'boton-telefono');
    await escribir(tester, 'campo-telefono-cliente', '+53 5 123 4567');
    await tocar(tester, 'guardar-telefono');
    expect(perfil.telefono, '+5351234567');
    expect(find.text('+5351234567'), findsOneWidget);
    await tocar(tester, 'boton-telefono');
    await tocar(tester, 'quitar-telefono');
    expect(perfil.telefono, isNull);
  });

  testWidgets('el conductor no tiene aquí su teléfono: va en su transporte', (
    tester,
  ) async {
    await _perfil(
      tester,
      perfil: PerfilFalso()
        ..rol = Rol.conductor
        ..vehiculo = const Vehiculo(
          tipo: TipoTransporte.moto,
          marca: 'Suzuki',
          color: 'Roja',
        ),
    );
    expect(_clave('boton-telefono'), findsNothing);
  });

  testWidgets('al entrar: la edad y la privacidad, sin cuenta ni internet', (
    tester,
  ) async {
    movil(tester);
    await arrancar(tester, AuthFalso());
    expect(find.textContaining('mayores de 18 años'), findsOneWidget);
    await tocar(tester, 'ver-privacidad');
    for (final parte in [
      'privacidad-que',
      'privacidad-quien',
      'privacidad-cuanto',
      'privacidad-borrar',
    ]) {
      await traer(tester, parte);
      expect(_clave(parte), findsOneWidget);
    }
    expect(find.textContaining('No vendemos tus datos'), findsOneWidget);
    expect(find.textContaining('durante 90 días'), findsOneWidget);
    await tocar(tester, 'boton-volver');
    expect(_clave('boton-google'), findsOneWidget);
  });

  testWidgets('la privacidad también está en Perfil', (tester) async {
    await _perfil(tester);
    await tocar(tester, 'boton-privacidad');
    expect(_clave('privacidad-que'), findsOneWidget);
  });

  testWidgets('cerrar en los demás teléfonos: pregunta, y en este se sigue', (
    tester,
  ) async {
    final auth = await _perfil(tester);
    await tocar(tester, 'boton-cerrar-otros');
    await tocar(tester, 'confirmar-no');
    expect(auth.cerradosOtros, 0);
    await tocar(tester, 'boton-cerrar-otros');
    await tocar(tester, 'confirmar-si');
    expect(auth.cerradosOtros, 1);
    expect(auth.actual, isNotNull);
    expect(find.textContaining('hasta una hora'), findsOneWidget);
  });

  testWidgets('sin red no se cierra nada, y se dice', (tester) async {
    final auth = await _perfil(tester);
    auth.falloCerrarOtros = Exception('sin red');
    await tocar(tester, 'boton-cerrar-otros');
    await tocar(tester, 'confirmar-si');
    expect(find.textContaining('No se pudo'), findsOneWidget);
  });

  for (final escala in [1.4, 2.0]) {
    testWidgets('con la letra al ${(escala * 100).round()} % cabe', (
      tester,
    ) async {
      await _pedir(tester, perfil: PerfilFalso(), escala: escala);
      expect(tester.takeException(), isNull);
      await tocar(tester, 'telefono-ahora-no');
      await tester.pumpWidget(const SizedBox());
      await arrancar(tester, AuthFalso(), escalaTexto: escala);
      await tocar(tester, 'ver-privacidad');
      expect(tester.takeException(), isNull);
    });
  }
}
