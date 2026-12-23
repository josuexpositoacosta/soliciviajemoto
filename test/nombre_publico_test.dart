import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soliciviajemoto/features/conductores/nombre_publico.dart';
import 'package:soliciviajemoto/features/uso/uso.dart';

/// Los mismos casos que supabase/tests/16_nombre_publico.sql.
const _casos = {
  'Yunior': 'Yunior',
  'Yunior Pérez': 'Yunior Pérez',
  'Josué Expósito Acosta': 'Josué Expósito',
  'Juan Carlos Pérez': 'Juan Carlos Pérez',
  'Juan Carlos Pérez García': 'Juan Carlos Pérez',
  'Ana de la Cruz Mora': 'Ana de la Cruz',
  'María de la Caridad Ruiz': 'María de la Caridad Ruiz',
  '  JOSÉ   MARÍA  Peña Díaz ': 'JOSÉ MARÍA Peña',
  'Pedro Muñoz de la Rosa': 'Pedro Muñoz',
  'Yunior Pérez Muñoz': 'Yunior Pérez',
  '': '',
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('en la ficha pública sale un solo apellido', () {
    _casos.forEach((entero, publico) => expect(nombrePublico(entero), publico));
  });

  test('el teléfono y el servidor usan la misma lista y los mismos casos', () {
    final sql = File('supabase/migrations/20261223140000_nombre_publico.sql')
        .readAsStringSync();
    final lista = RegExp(r'array\[(.*?)\];', dotAll: true).firstMatch(sql)![1]!;
    expect(
      RegExp("'([a-z]+)'").allMatches(lista).map((m) => m[1]).toSet(),
      segundosNombres,
    );
    final pruebas = File('supabase/tests/16_nombre_publico.sql')
        .readAsStringSync();
    _casos.forEach((e, p) => expect(pruebas, contains("('$e', '$p')")));
  });

  group('identificador del teléfono', () {
    const canal = MethodChannel('soliciviajemoto/telefono');
    final mensajero =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    tearDown(() => mensajero.setMockMethodCallHandler(canal, null));

    test('al reinstalar es el mismo', () async {
      mensajero.setMockMethodCallHandler(canal, (_) async => 'ab' * 16);
      SharedPreferences.setMockInitialValues({});
      expect(await SupabaseUso.instalacionId(), 'ab' * 16);
      SharedPreferences.setMockInitialValues({});
      expect(await SupabaseUso.instalacionId(), 'ab' * 16);
    });

    test('quien ya tenía uno lo conserva', () async {
      mensajero.setMockMethodCallHandler(canal, (_) async => 'ab' * 16);
      SharedPreferences.setMockInitialValues({'instalacion_id': 'el-de-antes'});
      expect(await SupabaseUso.instalacionId(), 'el-de-antes');
    });

    test('si Android no lo da, uno al azar que no cambia', () async {
      mensajero.setMockMethodCallHandler(canal, (_) async => null);
      SharedPreferences.setMockInitialValues({});
      final uno = await SupabaseUso.instalacionId();
      expect(uno, matches(RegExp(r'^[0-9a-f]{32}$')));
      expect(await SupabaseUso.instalacionId(), uno);
    });

    test('dos a la vez en el primer arranque dan el mismo', () async {
      mensajero.setMockMethodCallHandler(canal, (_) async => null);
      SharedPreferences.setMockInitialValues({});
      final ids = await Future.wait([
        SupabaseUso.instalacionId(),
        SupabaseUso.instalacionId(),
      ]);
      expect(ids.toSet(), hasLength(1));
    });
  });
}
