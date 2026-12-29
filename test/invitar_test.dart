import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:soliciviajemoto/features/invitar/invitar.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

import 'falsos.dart';
import 'registro_test.dart' show rellenarTransporte, tocar;

class ServidorFalso {
  final llamadas = <String>[];
  bool sinRed = false;
  Map<String, dynamic>? meInvito;

  /// Lo de los premios (8D2), encima de la respuesta.
  Map<String, dynamic> extra = {};
  List<Map<String, dynamic>> filas = [
    {'nombre': 'Alexis', 'estado': 'apuntado', 'faltan': 3},
    {'nombre': 'Yadira', 'estado': 'apuntado'},
    {'nombre': 'Dayana', 'estado': 'cuenta'},
    {'nombre': 'Raúl', 'estado': 'no_cuenta', 'causa': 'anulado'},
    {'estado': 'no_cuenta', 'causa': 'cuenta_borrada'},
  ];

  Future<Object?> call(String funcion, Map<String, dynamic> datos) async {
    llamadas.add(funcion);
    if (sinRed) throw http.ClientException('sin red');
    switch (funcion) {
      case 'poner_codigo':
        if (datos['p_codigo'] == 'MALO') {
          return {'estado': 'no_existe', 'quedan': 9};
        }
        if (datos['p_codigo'] == 'PROPIO') {
          throw const PostgrestException(
            message: 'Ese código es el tuyo',
            code: '23514',
          );
        }
        return meInvito = {
          'estado': 'apuntado',
          'nombre': 'Ana',
          'viajes': 3,
          'faltan': 1,
          'hasta': '2030-02-26T12:00:00+00:00',
        };
      case 'quitar_codigo':
        meInvito = null;
        return null;
      default:
        return {
          'codigo': 'YP4K7M',
          'cuentan': 4,
          'me_invito': ?meInvito,
          if (meInvito == null) 'poner_hasta': '2030-01-01T00:00:00+00:00',
          'filas': filas,
          // Lo que traiga de más no estorba.
          'premios': [
            {'dias': 30},
          ],
          ...extra,
        };
    }
  }
}

Map<String, Object> _memoria({bool encendida = true}) => {
  'copia.funciones': jsonEncode({
    'usuario': 'u1',
    'datos': {
      'v': 'a',
      if (encendida)
        'referidos': {
          'ref_meta': 12,
          'ref_premio_dias': 15,
          'ref_viajes': 3,
          'ref_plazo': 40,
        },
    },
  }),
};

Finder _clave(String k) => find.byKey(Key(k));

PerfilFalso _conductor() => PerfilFalso()
  ..rol = Rol.conductor
  ..telefono = '+53 5 123 4567'
  ..telefonoVisible = true
  ..vehiculo = const Vehiculo(
    tipo: TipoTransporte.moto,
    marca: 'Suzuki',
    color: 'Rojo',
  );

Future<void> _arrancar(
  WidgetTester tester,
  ServidorFalso servidor, {
  Map<String, Object>? memoria,
  PerfilFalso? perfil,
  TelefonoPagoFalso? telefonoPago,
  AvisoRedFalso? red,
  double escala = 1,
}) => arrancar(
  tester,
  AuthFalso(conSesion: AuthFalso.yunior),
  perfil: perfil ?? _conductor(),
  memoria: memoria ?? _memoria(),
  invitar: servidor.call,
  telefonoPago: telefonoPago,
  red: red,
  escalaTexto: escala,
);

Future<void> _entrar(WidgetTester tester) async {
  await tester.tap(find.text('Perfil'));
  await tester.pumpAndSettle();
  await tocar(tester, 'boton-invitar');
}

void main() {
  testWidgets('apagada: ni fila ni consulta', (tester) async {
    movil(tester);
    final servidor = ServidorFalso();
    await _arrancar(tester, servidor, memoria: _memoria(encendida: false));
    await tester.tap(find.text('Perfil'));
    await tester.pumpAndSettle();
    expect(_clave('boton-invitar'), findsNothing);
    expect(servidor.llamadas, isEmpty);
  });

  testWidgets('solo consulta al entrar, con las metas de los ajustes, y manda el código por WhatsApp', (
    tester,
  ) async {
    movil(tester, alto: 1400);
    final servidor = ServidorFalso();
    final telefono = TelefonoPagoFalso();
    await _arrancar(tester, servidor, telefonoPago: telefono);
    await tester.tap(find.text('Perfil'));
    await tester.pumpAndSettle();
    expect(find.text('Gana 15 días gratis'), findsOneWidget);
    expect(servidor.llamadas, isEmpty);

    await tocar(tester, 'boton-invitar');
    expect(servidor.llamadas, ['mis_referidos']);
    for (final t in [
      '4 de 12',
      '15 días gratis',
      'Te faltan 8. Un invitado cuenta cuando termina 3 viajes en 40 días.',
      'YP4K7M',
      'Le faltan 3 viajes',
      'Se apuntó',
      'Ya cuenta',
      'Borró su cuenta',
      'Cuenta borrada',
    ]) {
      expect(find.text(t), findsOneWidget, reason: t);
    }
    expect(find.textContaining(RegExp('referid', caseSensitive: false)), findsNothing);
    expect(telefono.mensajes, isEmpty);

    await tocar(tester, 'mandar-whatsapp');
    expect(telefono.mensajes.single, contains('pon mi código: YP4K7M'));
  });

  testWidgets('sin red: lo último visto con su hora y el código para compartirlo', (
    tester,
  ) async {
    movil(tester);
    final servidor = ServidorFalso()..sinRed = true;
    await _arrancar(
      tester,
      servidor,
      memoria: {
        ..._memoria(),
        'copia.invitar': jsonEncode({
          'usuario': 'u1',
          'datos': {
            'visto': '2020-03-18T16:12:00',
            'datos': {'codigo': 'YP4K7M', 'cuentan': 2, 'filas': <Object>[]},
          },
        }),
      },
    );
    await _entrar(tester);
    expect(find.textContaining('Sin conexión.'), findsOneWidget);
    expect(find.textContaining('18 mar 2020'), findsOneWidget);
    expect(find.text('YP4K7M'), findsOneWidget);
    expect(_clave('mandar-whatsapp'), findsOneWidget);
  });

  testWidgets('código mal: se dice cuántos quedan y no se borra; bien, y se puede quitar confirmando', (
    tester,
  ) async {
    movil(tester);
    final servidor = ServidorFalso();
    await _arrancar(tester, servidor);
    await _entrar(tester);
    await tocar(tester, 'fila-poner-codigo');
    await tester.enterText(_clave('texto-codigo-invitar'), 'MALO');
    await tocar(tester, 'boton-usar-codigo');
    expect(find.textContaining('Te quedan 9 intentos.'), findsOneWidget);
    expect(find.text('MALO'), findsOneWidget);
    expect(find.text('Corregir el código'), findsOneWidget);

    await tester.enterText(_clave('texto-codigo-invitar'), 'PROPIO');
    await tester.pumpAndSettle();
    await tocar(tester, 'boton-usar-codigo');
    expect(find.text('Ese código es el tuyo'), findsOneWidget);

    await tester.enterText(_clave('texto-codigo-invitar'), 'BUENO');
    await tester.pumpAndSettle();
    await tocar(tester, 'boton-usar-codigo');
    expect(find.text('Te invitó Ana'), findsOneWidget);
    expect(find.text('2 de 3'), findsOneWidget);

    await tocar(tester, 'quitar-codigo');
    expect(find.textContaining('Se pierden los 2 viajes'), findsOneWidget);
    await tocar(tester, 'confirmar-no');
    expect(servidor.llamadas, isNot(contains('quitar_codigo')));
    await tocar(tester, 'quitar-codigo');
    await tocar(tester, 'confirmar-si');
    expect(servidor.llamadas, contains('quitar_codigo'));
    expect(find.text('Te invitó Ana'), findsNothing);
    expect(_clave('boton-usar-codigo'), findsOneWidget);
  });

  testWidgets('sin red el código queda guardado y sale solo al volver', (
    tester,
  ) async {
    movil(tester);
    final servidor = ServidorFalso();
    final red = AvisoRedFalso();
    await _arrancar(tester, servidor, red: red);
    await _entrar(tester);
    await tocar(tester, 'fila-poner-codigo');
    servidor.sinRed = true;
    await tester.enterText(_clave('texto-codigo-invitar'), 'BUENO');
    await tocar(tester, 'boton-usar-codigo');
    expect(_clave('codigo-guardado'), findsOneWidget);
    expect(find.text('BUENO'), findsOneWidget);

    servidor.sinRed = false;
    red.avisar();
    await tester.pump(const Duration(milliseconds: 1));
    await tester.pumpAndSettle();
    expect(find.text('Te invitó Ana'), findsOneWidget);
    expect((await guardado()).keys, isNot(contains('copia.invitarPendiente')));
  });

  for (final encendida in [true, false]) {
    testWidgets('al registrarse un conductor, función ${encendida ? 'encendida: pregunta una vez y se salta' : 'apagada: nada'}', (
      tester,
    ) async {
      movil(tester);
      final servidor = ServidorFalso();
      await _arrancar(
        tester,
        servidor,
        perfil: PerfilFalso(registroCompleto: false),
        memoria: _memoria(encendida: encendida),
      );
      await tocar(tester, 'opcion-conductor');
      await rellenarTransporte(tester);
      await tocar(tester, 'casilla-telefono');
      await tocar(tester, 'boton-guardar-transporte');
      expect(
        find.text('¿Te invitó alguien?'),
        encendida ? findsOneWidget : findsNothing,
      );
      if (encendida) {
        await tocar(tester, 'seguir-sin-codigo');
        expect(find.text('¿Te invitó alguien?'), findsNothing);
      }
      expect(servidor.llamadas, isEmpty);
      expect((await guardado()).keys, isNot(contains('marca.preguntarInvito')));
    });
  }

  testWidgets('con 1000 invitados solo se construyen los que se ven', (
    tester,
  ) async {
    movil(tester);
    final servidor = ServidorFalso()
      ..filas = [
        for (var i = 0; i < 1000; i++) {'nombre': 'N$i', 'estado': 'cuenta'},
      ];
    await _arrancar(tester, servidor);
    await _entrar(tester);
    expect(find.text('Ya cuenta').evaluate().length, inExclusiveRange(0, 40));
  });

  for (final escala in [1.4, 2.0]) {
    testWidgets('cabe a 360 dp con letra al ${(escala * 100).round()} %', (
      tester,
    ) async {
      movil(tester);
      final servidor = ServidorFalso();
      await _arrancar(tester, servidor, escala: escala);
      await _entrar(tester);
      expect(tester.takeException(), isNull);
      await tocar(tester, 'fila-poner-codigo');
      await tester.enterText(_clave('texto-codigo-invitar'), 'BUENO');
      await tocar(tester, 'boton-usar-codigo');
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('con «gana.faltan» el avance sale de él, no de cuántos cuentan', (
    tester,
  ) async {
    movil(tester, alto: 1400);
    final servidor = ServidorFalso()
      ..extra = {
        'gana': {'meta': 10, 'dias': 30, 'faltan': 7},
        'descuento': {'meta': 50, 'porciento': 10, 'faltan': 46},
        'premios': <Object>[],
      };
    await _arrancar(tester, servidor);
    await _entrar(tester);
    expect(find.text('3 de 10'), findsOneWidget);
    expect(find.textContaining('Te faltan 7.'), findsOneWidget);
    expect(_clave('segunda-meta'), findsNothing);
    await tocar(tester, 'boton-volver');
    expect(find.text('3 de 10 para 30 días gratis'), findsOneWidget);
  });

  testWidgets('premio ganado: ni barra de la primera meta ni «Gana», y cada premio según su estado', (
    tester,
  ) async {
    movil(tester, alto: 2000);
    final servidor = ServidorFalso()
      ..extra = {
        'gana': {'meta': 10, 'dias': 30},
        'descuento': {'meta': 50, 'porciento': 10, 'faltan': 40},
        'premios': [
          {'dias': 30, 'estado': 'guardado'},
          {'dias': 30, 'estado': 'en_espera'},
          {
            'dias': 30,
            'estado': 'sumado',
            'desde': '2020-01-03T12:00:00+00:00',
            'hasta': '2020-02-02T12:00:00+00:00',
          },
          {'dias': 30, 'estado': 'quitado'},
        ],
      };
    await _arrancar(tester, servidor);
    await _entrar(tester);
    for (final t in [
      '¡Ganaste 30 días gratis!',
      'Premio de 30 días gratis: guardado. Empieza cuando haya que pagar.',
      'Premio de 30 días gratis: se quitó.',
      'Invitar a otro',
      '10 de 50',
    ]) {
      expect(find.text(t), findsOneWidget, reason: t);
    }
    expect(find.textContaining('aún no está sumado'), findsOneWidget);
    expect(find.textContaining('del 3 de enero'), findsOneWidget);
    expect(find.textContaining('Gana '), findsNothing);
    expect(_clave('invitar-cuantos'), findsNothing);
    await tocar(tester, 'boton-volver');
    expect(find.textContaining('Gana '), findsNothing);
    expect(find.text('Tu código y tus invitados'), findsOneWidget);
  });

  for (final (descuento, dice) in [
    ({'meta': 50, 'porciento': 10, 'tiene': true}, 'Conseguido: tienes un 10 %'),
    ({'meta': 50, 'porciento': 10}, 'vuelve en cuanto llegues al mínimo'),
  ]) {
    testWidgets('segunda meta: $dice', (tester) async {
      movil(tester, alto: 1400);
      final servidor = ServidorFalso()
        ..extra = {
          'gana': {'meta': 10, 'dias': 30},
          'descuento': descuento,
        };
      await _arrancar(tester, servidor);
      await _entrar(tester);
      expect(find.textContaining(dice), findsOneWidget);
    });
  }

  for (final escala in [1.4, 2.0]) {
    testWidgets('los premios caben a 360 dp con letra al ${(escala * 100).round()} %', (
      tester,
    ) async {
      movil(tester);
      final servidor = ServidorFalso()
        ..extra = {
          'gana': {'meta': 10, 'dias': 30, 'faltan': 7, 'repetir': true},
          'descuento': {'meta': 50, 'porciento': 10, 'faltan': 40},
          'premios': [
            {'dias': 30, 'estado': 'en_espera'},
          ],
        };
      await _arrancar(tester, servidor, escala: escala);
      await _entrar(tester);
      await tester.drag(find.byType(Scrollable).last, const Offset(0, -600));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }

  test('lo que no se entiende se ignora', () {
    expect(MiInvitar.leer(null), isNull);
    final m = MiInvitar.leer({
      'codigo': 'A',
      'cuentan': 'muchos',
      'filas': [1, {'estado': 'raro', 'extra': true}],
    })!;
    expect((m.cuentan, m.filas.length, m.meInvito), (0, 1, null));
  });

  test('la invitación dice cómo conseguir la app, con enlace cuando lo haya', () {
    expect(textoInvitar('Ana', 'ABC'), contains('Pídeme la app'));
    expect(
      textoInvitar('Ana', 'ABC', enlace: 'sitio/app'),
      contains('Descarga la app: sitio/app . Al registrarte'),
    );
  });
}
