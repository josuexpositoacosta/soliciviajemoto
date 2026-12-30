import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soliciviajemoto/core/copia_local.dart';
import 'package:soliciviajemoto/core/router/rutas.dart';
import 'package:soliciviajemoto/features/perfil/borrar_cuenta.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

import 'falsos.dart';
import 'licencia_con_viaje_test.dart' show delCliente;
import 'pedidos_falso.dart';
import 'pedir_test.dart' show tocar;

Finder _clave(String k) => find.byKey(Key(k));

/// Lo que hay suyo en el teléfono, y lo de otra cuenta que lo usó antes. El pago que no se entiende cuenta como a medias.
const _pago = {'diario_pago.u1.f1': '{'};
const _deOtro = {
  'diario_pago.u2.f1': '{',
  'copia.entregas': '{"usuario":"u2","datos":{"pendiente":true}}',
};

/// Lo que contesta el servidor, y cuántas veces se le llamó.
class _Servidor {
  Exception? fallo;
  int veces = 0;

  Future<void> borrar() async {
    veces++;
    if (fallo case final fallo?) throw fallo;
  }
}

Future<AuthFalso> _abrir(
  WidgetTester tester,
  _Servidor servidor, {
  PerfilFalso? perfil,
  PedidosFalso? pedidos,
  Map<String, Object> memoria = const {},
  double escala = 1,
}) async {
  movil(tester);
  final auth = AuthFalso(conSesion: AuthFalso.yunior);
  await arrancar(
    tester,
    auth,
    perfil: perfil,
    pedidos: pedidos,
    memoria: memoria,
    escalaTexto: escala,
    borrarCuenta: servidor.borrar,
  );
  await tester.tap(find.text('Perfil'));
  await tester.pumpAndSettle();
  await tocar(tester, 'boton-borrar-cuenta');
  return auth;
}

Future<List<String>> _suyo() async => [
  for (final MapEntry(:key, :value) in (await guardado()).entries)
    if (key.startsWith('diario_pago.u1.') ||
        '$value'.contains('"u1"') ||
        value == 'u1')
      key,
];

PerfilFalso _conductor() => PerfilFalso()
  ..rol = Rol.conductor
  ..telefono = '+53 5 123 4567'
  ..telefonoVisible = true
  ..vehiculo = const Vehiculo(
    tipo: TipoTransporte.moto,
    marca: 'Suzuki',
    color: 'Rojo',
  );

void main() {
  for (final (quien, perfil) in [
    ('cliente', PerfilFalso()),
    ('conductor', _conductor()),
  ]) {
    testWidgets(
      '$quien: dos veces que sí, se borra, se vacía el teléfono y se sale',
      (tester) async {
        final servidor = _Servidor();
        final auth = await _abrir(
          tester,
          servidor,
          perfil: perfil,
          memoria: _deOtro,
        );
        expect(_clave('que-se-borra'), findsOneWidget);
        expect(_clave('que-se-queda'), findsOneWidget);
        expect(await _suyo(), isNotEmpty);
        await tocar(tester, 'borrar-cuenta');
        expect(servidor.veces, 0);
        await tocar(tester, 'confirmar-si');
        expect(servidor.veces, 1);
        expect(auth.actual, isNull);
        expect(find.text('Tu cuenta está borrada.'), findsOneWidget);
        expect(_clave('boton-google'), findsOneWidget);
        expect(await _suyo(), isEmpty);
        // Lo de la otra cuenta no es suyo.
        expect((await guardado()).keys, containsAll(_deOtro.keys));
      },
    );
  }

  testWidgets('quedarse, en cualquiera de las dos, no borra nada', (
    tester,
  ) async {
    final servidor = _Servidor();
    final auth = await _abrir(tester, servidor);
    await tocar(tester, 'borrar-cuenta');
    // El «no» va primero: donde estaba el dedo no queda «borrar».
    expect(
      tester.getTopLeft(_clave('confirmar-no')).dy,
      lessThan(tester.getTopLeft(_clave('confirmar-si')).dy),
    );
    await tocar(tester, 'confirmar-no');
    await tocar(tester, 'quedarme');
    expect(_clave('perfil'), findsOneWidget);
    expect(servidor.veces, 0);
    expect(auth.actual, isNotNull);
    expect(await _suyo(), isNotEmpty);
  });

  testWidgets(
    'sin internet lo dice y no quita nada del teléfono; al repetir, se borra',
    (tester) async {
      final servidor = _Servidor()..fallo = const SocketException('sin red');
      final auth = await _abrir(tester, servidor);
      final antes = await _suyo();
      await tocar(tester, 'borrar-cuenta');
      await tocar(tester, 'confirmar-si');
      expect(find.textContaining('Sin conexión'), findsOneWidget);
      expect(auth.actual, isNotNull);
      expect(await _suyo(), antes);

      servidor.fallo = null;
      await tocar(tester, 'borrar-cuenta');
      await tocar(tester, 'confirmar-si');
      expect(auth.actual, isNull);
      expect(await _suyo(), isEmpty);
    },
  );

  testWidgets('con un viaje en marcha no se ofrece borrar y se le lleva a él', (
    tester,
  ) async {
    final servidor = _Servidor();
    await _abrir(tester, servidor, pedidos: delCliente(tester));
    expect(_clave('borrar-en-marcha'), findsOneWidget);
    expect(_clave('borrar-cuenta'), findsNothing);
    await tocar(tester, 'ir-a-lo-que-hay');
    expect(_clave('viaje-nombre'), findsOneWidget);
    expect(servidor.veces, 0);
  });

  testWidgets(
    'si es el servidor quien dice que no, se dice por qué y no se borra nada',
    (tester) async {
      final servidor = _Servidor()
        ..fallo = const PostgrestException(
          message: 'No',
          code: 'PT409',
          details: 'admin',
          hint: '',
        );
      final auth = await _abrir(tester, servidor);
      await tocar(tester, 'borrar-cuenta');
      await tocar(tester, 'confirmar-si');
      expect(find.textContaining('Eres administrador'), findsOneWidget);
      expect(_clave('ir-a-lo-que-hay'), findsNothing);
      expect(auth.actual, isNotNull);
      expect(await _suyo(), isNotEmpty);
    },
  );

  testWidgets(
    'con un pago sin confirmar avisa antes; si borra igual, su diario se va',
    (tester) async {
      final servidor = _Servidor();
      await _abrir(tester, servidor, perfil: _conductor(), memoria: _pago);
      expect(_clave('borrar-con-pago'), findsOneWidget);
      await tocar(tester, 'borrar-cuenta');
      expect(find.text('Tienes un pago sin confirmar'), findsOneWidget);
      await tocar(tester, 'confirmar-no');
      expect(servidor.veces, 0);
      await tocar(tester, 'borrar-cuenta');
      await tocar(tester, 'confirmar-si');
      expect(servidor.veces, 1);
      expect(await _suyo(), isEmpty);
    },
  );

  testWidgets('cabe con la letra al 200 %', (tester) async {
    final servidor = _Servidor();
    final auth = await _abrir(
      tester,
      servidor,
      perfil: _conductor(),
      memoria: _pago,
      escala: 2,
    );
    await tocar(tester, 'borrar-cuenta');
    expect(tester.takeException(), isNull);
    await tocar(tester, 'confirmar-si');
    expect(tester.takeException(), isNull);
    expect(auth.actual, isNull);
  });

  testWidgets(
    'borrada desde otro teléfono: este sale y se vacía, con copia o sin ella',
    (tester) async {
      movil(tester);
      for (final conCopia in [false, true]) {
        if (conCopia) {
          await arrancar(tester, AuthFalso(conSesion: AuthFalso.yunior));
          await tester.pumpWidget(const SizedBox());
        }
        final auth = AuthFalso(conSesion: AuthFalso.yunior);
        await arrancar(
          tester,
          auth,
          perfil: PerfilFalso(falloLeer: const CuentaBorrada()),
          memoria: {if (conCopia) ...await guardado(), ..._pago},
        );
        expect(auth.actual, isNull, reason: 'con copia: $conCopia');
        expect(_clave('boton-google'), findsOneWidget);
        expect(await _suyo(), isEmpty);
        await tester.pumpWidget(const SizedBox());
      }
    },
  );

  test('a dónde lleva cada cosa que lo impide', () {
    Impide? de(String detalle, [String pista = '']) => impideDe(
      PostgrestException(
        message: 'No',
        code: 'PT409',
        details: detalle,
        hint: pista,
      ),
    );
    expect(de('viaje')!.ruta, Rutas.viaje);
    expect(de('viaje', 's1')!.ruta, Rutas.viajeConductor('s1'));
    expect(de('dinero', 's1')!.ruta, Rutas.viajeConductor('s1'));
    expect(de('ayuda')!.ruta, Rutas.ayuda);
    expect(de('otra cosa'), isNull);
    expect(impideDe(const SocketException('sin red')), isNull);
  });

  test(
    'del teléfono se va también lo que se guarda al salir, y solo lo suyo',
    () async {
      SharedPreferences.setMockInitialValues({
        'copia.auxilio': '{"usuario":"u1","datos":{"pendiente":true}}',
        'marca.fichaPorApagar': 'u1',
        'marca.pideDomicilio': 'u2',
        'inicio_mapa_abierto': true,
        ..._deOtro,
      });
      expect(await const CopiaLocal().borrarCuenta('u1'), isTrue);
      expect(
        (await guardado()).keys,
        unorderedEquals([
          'marca.pideDomicilio',
          'inicio_mapa_abierto',
          ..._deOtro.keys,
        ]),
      );
    },
  );
}
