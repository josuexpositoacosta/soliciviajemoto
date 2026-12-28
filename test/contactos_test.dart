import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/features/licencia/licencia.dart';
import 'package:soliciviajemoto/features/uso/contactos.dart';

import 'conductores_falso.dart' show yunior;
import 'falsos.dart';
import 'pedidos_falso.dart' show TelefonoFalso;
import 'pedir_test.dart' show tocar;

void main() {
  group('los toques', () {
    var ahora = DateTime(2027, 6, 1, 12);
    Arranque? arranque;
    var enviados = <List<Map<String, dynamic>>>[];
    var falla = false;
    var usuario = 'u1';

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      ahora = DateTime(2027, 6, 1, 12);
      arranque = null;
      enviados = [];
      falla = false;
      usuario = 'u1';
    });

    Contactos crear() => Contactos(
      usuario: () => usuario,
      ahora: () => ahora,
      arranque: () async => arranque,
      enviar: (grupo) async {
        if (falla) throw Exception('sin red');
        enviados.add(grupo);
      },
    );

    void pasa(Duration d) => ahora = ahora.add(d);

    test('se mandan con su origen y cuánto hace, y una sola vez', () async {
      final c = crear();
      await c.apuntar(Medio.llamada, const Origen.ficha('abc'));
      pasa(const Duration(seconds: 30));
      await c.apuntar(Medio.sms, const Origen.viaje('s1'));
      pasa(const Duration(seconds: 10));
      await c.enviar();
      expect(enviados.single, [
        {'id': isNotEmpty, 'medio': 'llamada', 'hace_s': 40, 'ficha': 'abc'},
        {'id': isNotEmpty, 'medio': 'sms', 'hace_s': 10, 'viaje': 's1'},
      ]);
      await c.enviar();
      expect(enviados, hasLength(1));
    });

    test('dos toques a la vez no se pisan, ni reabriendo la app', () async {
      final c = crear();
      await Future.wait([
        c.apuntar(Medio.llamada, const Origen.guardado('g1')),
        c.apuntar(Medio.sms, const Origen.guardado('g1')),
      ]);
      await crear().enviar();
      expect(enviados.single, hasLength(2));
    });

    test('si falla se repite con el mismo id, pasado un rato', () async {
      final c = crear();
      await c.apuntar(Medio.llamada, const Origen.ficha('abc'));
      falla = true;
      await c.enviar();
      falla = false;
      await c.enviar();
      expect(enviados, isEmpty);
      final prefs = await SharedPreferences.getInstance();
      final id = prefs.getString('copia.contactos');
      pasa(Contactos.trasFallo);
      await c.enviar();
      expect(id, contains(enviados.single.single['id']));
    });

    test('de 50 en 50, y se guardan 100 como mucho', () async {
      final c = crear();
      for (var i = 0; i < 120; i++) {
        await c.apuntar(Medio.llamada, Origen.ficha('f$i'));
      }
      await c.enviar();
      await c.enviar();
      await c.enviar();
      expect([for (final g in enviados) g.length], [50, 50]);
      expect(enviados.first.first['ficha'], 'f20');
    });

    test('con la hora cambiada vale el reloj interno del teléfono', () async {
      final c = crear();
      arranque = (numero: 3, ms: 1000);
      await c.apuntar(Medio.llamada, const Origen.ficha('abc'));
      // Pasan 60 s y alguien adelanta el reloj un año.
      arranque = (numero: 3, ms: 61000);
      pasa(const Duration(days: 365));
      await c.enviar();
      expect(enviados.single.single['hace_s'], 60);
    });

    test('tras reiniciar se mide con la hora; atrasada, cuenta cero', () async {
      final c = crear();
      arranque = (numero: 3, ms: 900000);
      await c.apuntar(Medio.llamada, const Origen.ficha('abc'));
      arranque = (numero: 4, ms: 5000);
      pasa(const Duration(hours: 2));
      await c.enviar();
      expect(enviados.single.single['hace_s'], 7200);

      await c.apuntar(Medio.llamada, const Origen.ficha('abc'));
      arranque = (numero: 5, ms: 5000);
      pasa(const Duration(days: -3));
      await c.enviar();
      expect(enviados.last.single['hace_s'], 0);
    });

    test('pasada una semana se olvidan sin mandarse', () async {
      final c = crear();
      await c.apuntar(Medio.llamada, const Origen.ficha('abc'));
      pasa(const Duration(days: 8));
      await c.enviar();
      expect(enviados, isEmpty);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('copia.contactos'), contains('"lista":[]'));
    });

    test(
      'los de otra cuenta no se mandan; lo que no se entiende no rompe',
      () async {
        final c = crear();
        await c.apuntar(Medio.llamada, const Origen.ficha('abc'));
        usuario = 'u2';
        await c.enviar();
        expect(enviados, isEmpty);
        SharedPreferences.setMockInitialValues({
          'copia.contactos': jsonEncode({
            'usuario': 'u2',
            'datos': {'lista': 'otra cosa'},
          }),
        });
        await crear().enviar();
        expect(enviados, isEmpty);
      },
    );
  });

  testWidgets('llamar a un guardado apunta el toque, y se dice que se cuenta', (
    tester,
  ) async {
    movil(tester);
    const canal = MethodChannel('soliciviajemoto/telefono');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      canal,
      (llamada) async => {'numero': 7, 'ms': 1234},
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        canal,
        null,
      ),
    );
    final telefono = TelefonoFalso();
    await arrancar(
      tester,
      AuthFalso(conSesion: AuthFalso.yunior),
      telefono: telefono,
      arranque: arranqueDelTelefono,
      licencia: LicenciaFalsa(
        const Licencia(
          estado: EstadoLicencia.desactivada,
          tipo: TipoLicencia.prueba,
          dias: 0,
        ),
      ),
      memoria: {
        'copia.conductores': jsonEncode({
          'usuario': AuthFalso.yunior.id,
          'datos': {
            'hora': null,
            'lista': [yunior.aMapa()],
          },
        }),
      },
    );
    await tocar(tester, 'ver-mis-conductores');
    expect(find.textContaining('La app cuenta cuando tocas'), findsOneWidget);
    await tocar(tester, 'boton-llamar');
    expect(telefono.llamadas, ['tel +53 5 123 4567']);
    final prefs = await SharedPreferences.getInstance();
    final apuntado = prefs.getString('copia.contactos')!;
    expect(apuntado, contains('"medio":"llamada"'));
    expect(apuntado, contains('"clave":"guardado"'));
    expect(apuntado, contains('"de":"${yunior.id}"'));
    expect(apuntado, contains('"arranque":7,"ms":1234'));
  });
}
