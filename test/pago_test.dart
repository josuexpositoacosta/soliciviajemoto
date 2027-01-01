/// P5 y P6 · «Pagar mi plan» y los avisos antes de vencer. Todos los mensajes, tarjetas y teléfonos son inventados.
library;

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soliciviajemoto/features/licencia/licencia.dart';
import 'package:soliciviajemoto/features/pago/numero_sms.dart';
import 'package:soliciviajemoto/features/pago/recordatorios.dart';

import 'falsos.dart';
import 'inicio_test.dart' as inicio;
import 'pausa_test.dart' show pausa;

const smsConTelefono =
    'El titular del telefono 50000000 le ha realizado una transferencia a la cuenta 0000XXXXXXXX0000 de 500.00 CUP. '
    'Nro. Transaccion FALSO00000001. Fecha: 1/7/2027.';

Finder clave(String c) => find.byKey(Key(c));

Future<void> pulsar(WidgetTester tester, String c) async {
  await tester.ensureVisible(clave(c));
  await tester.pumpAndSettle();
  await tester.tap(clave(c));
  await tester.pumpAndSettle();
}

/// Lo que queda escrito en el portapapeles.
List<String> portapapeles(WidgetTester tester, {String? hay}) {
  final copiado = <String>[];
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    SystemChannels.platform,
    (llamada) async {
      if (llamada.method == 'Clipboard.setData') {
        copiado.add((llamada.arguments as Map)['text'] as String);
      }
      if (llamada.method == 'Clipboard.getData') {
        return hay == null ? null : {'text': hay};
      }
      return null;
    },
  );
  addTearDown(
    () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      null,
    ),
  );
  return copiado;
}

Future<void> abrirPago(
  WidgetTester tester,
  PagoFalso pago, {
  TelefonoPagoFalso? telefono,
  double escala = 1,
  Map<String, Object> memoria = const {},
}) async {
  await arrancar(
    tester,
    AuthFalso(conSesion: AuthFalso.yunior),
    perfil: inicio.conductor(),
    licencia: LicenciaFalsa(pausa('sin_pagar')),
    pago: pago,
    telefonoPago: telefono,
    escalaTexto: escala,
    memoria: memoria,
  );
  await pulsar(tester, 'pagar-mi-plan');
}

/// Desde el primer paso: pega lo que haya copiado y dice que es su pago.
Future<void> pegarYMandar(WidgetTester tester) async {
  await pulsar(tester, 'ya-esta-pagado');
  await pulsar(tester, 'pegar-sms');
  await pulsar(tester, 'sms-es-mio');
}

/// Todo lo guardado en el teléfono, junto.
Future<String> guardado() async {
  final prefs = await SharedPreferences.getInstance();
  return [for (final k in prefs.getKeys()) '${prefs.get(k)}'].join('\n');
}

void main() {
  group('el número del SMS', () {
    test('sale de las tres formas de mensaje', () {
      expect(numeroDelSms(smsConTelefono), 'FALSO00000001');
      expect(
        numeroDelSms(
          'Se ha realizado una transferencia a la cuenta 0000XXXXXXXX0000 de 500.00 CUP. '
          'Nro. Transaccion FALSO00000002. Fecha: 1/7/2027.',
        ),
        'FALSO00000002',
      );
      expect(
        numeroDelSms(
          'Banco Inventado: La Transferencia fue completada. Monto: 500.00 CUP,\n'
          'Nro. Transacción: falso00000003,\nSaldo restante: 0.00',
        ),
        'FALSO00000003',
      );
    });

    test('solo el número, también con espacios', () {
      expect(numeroDelSms(' falso 0000 0004 '), 'FALSO00000004');
      expect(numeroValido('FALSO-00000004'), 'FALSO00000004');
    });

    test('lo que no lo es, no', () {
      expect(numeroDelSms('hola'), isNull);
      expect(numeroDelSms('ABCDEFGHIJ'), isNull);
      expect(numeroDelSms('1234567'), isNull);
      // Una tarjeta entera no es un número de transacción.
      expect(numeroDelSms('9200 0000 0000 9999'), isNull);
      expect(numeroValido('9200000000009999'), isNull);
      expect(
        numeroDelSms('Su saldo es 500.00 CUP y vence el 1/7/2027. Gracias.'),
        isNull,
      );
      // Dos mensajes a la vez: no se adivina.
      expect(
        numeroDelSms(
          '$smsConTelefono Nro. Transaccion FALSO00000009. Fecha: 2/7/2027.',
        ),
        isNull,
      );
    });
  });

  test('los avisos del teléfono: dos como mucho, y solo si hay que pagar', () {
    final ahora = DateTime(2027, 6, 10, 12);
    Licencia l({DateTime? antes}) => Licencia(
      estado: EstadoLicencia.activa,
      tipo: TipoLicencia.prueba,
      dias: 7,
      pagarAntes: antes,
    );
    final fecha = DateTime(2027, 6, 17, 18);
    expect(
      [
        for (final a in recordatorios(
          l(antes: fecha),
          ahora,
          enRevision: false,
        ))
          a.cuando,
      ],
      [DateTime(2027, 6, 14, 10), DateTime(2027, 6, 16, 10)],
    );
    expect(
      recordatorios(
        l(antes: fecha),
        DateTime(2027, 6, 16, 11),
        enRevision: false,
      ),
      isEmpty,
    );
    expect(recordatorios(l(), ahora, enRevision: false), isEmpty);
    expect(recordatorios(l(antes: fecha), ahora, enRevision: true), isEmpty);
    expect(
      recordatorios(pausa('sin_pagar'), ahora, enRevision: false),
      isEmpty,
    );
  });

  testWidgets('por pagar: pasos, copiar y Transfermóvil; la tarjeta no se '
      'guarda', (tester) async {
    movil(tester);
    final copiado = portapapeles(tester);
    final pago = PagoFalso();
    final telefono = TelefonoPagoFalso();
    await abrirPago(tester, pago, telefono: telefono);
    expect(pago.pedidos, [false]);
    expect(find.text('500 CUP'), findsOneWidget);
    expect(find.text('Paso 1 de 4: prepara'), findsOneWidget);
    await pulsar(tester, 'empezar-a-pagar');
    expect(find.text('Paso 2 de 4: rellena'), findsOneWidget);
    expect(find.text('0000 1111 2222 3333'), findsOneWidget);

    await pulsar(tester, 'copiar-tarjeta');
    await pulsar(tester, 'copiar-importe');
    await pulsar(tester, 'copiar-telefono');
    expect(copiado, ['0000111122223333', '500', '50000000']);
    await pulsar(tester, 'abrir-transfermovil');
    expect(telefono.aperturas, 1);
    // Al volver no se pide otra vez: se le pregunta.
    salirYVolver(tester);
    await tester.pumpAndSettle();
    expect(pago.pedidos, [false]);
    expect(find.text('¿Llegaste a pagar?'), findsOneWidget);
    expect(await guardado(), isNot(contains('0000111122223333')));
    expect(await guardado(), isNot(contains('Titular Inventado')));
  });

  testWidgets('sin Transfermóvil se dice', (tester) async {
    movil(tester);
    await abrirPago(
      tester,
      PagoFalso(),
      telefono: TelefonoPagoFalso()..transfermovil = false,
    );
    await pulsar(tester, 'empezar-a-pagar');
    expect(clave('sin-transfermovil'), findsOneWidget);
    expect(clave('abrir-transfermovil'), findsNothing);
  });

  testWidgets('«Pegar mi SMS» deja solo el número, y solo él se envía', (
    tester,
  ) async {
    movil(tester);
    portapapeles(tester, hay: smsConTelefono);
    final pago = PagoFalso();
    await abrirPago(tester, pago);
    await pulsar(tester, 'ya-esta-pagado');
    await pulsar(tester, 'pegar-sms');
    expect(find.text('¿Es este tu pago?'), findsOneWidget);
    expect(find.text('FALSO00000001'), findsOneWidget);
    expect(await guardado(), isNot(contains('titular del telefono')));
    expect(pago.avisados, isEmpty);
    await pulsar(tester, 'sms-es-mio');
    expect(pago.avisados, ['FALSO00000001']);
    expect(find.text('Tu pago está apuntado'), findsOneWidget);
    expect(find.text('0000 1111 2222 3333'), findsNothing);
    expect(clave('comprobar-pago'), findsOneWidget);
  });

  testWidgets('el SMS pegado en la casilla se cambia por su número', (
    tester,
  ) async {
    movil(tester);
    await abrirPago(tester, PagoFalso());
    await pulsar(tester, 'ya-esta-pagado');
    await tester.ensureVisible(clave('numero-transaccion'));
    await tester.enterText(clave('numero-transaccion'), smsConTelefono);
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextField, 'FALSO00000001'), findsOneWidget);
    expect(await guardado(), isNot(contains('titular del telefono')));
  });

  testWidgets('sin número también se avisa', (tester) async {
    movil(tester);
    final pago = PagoFalso();
    await abrirPago(tester, pago);
    await pulsar(tester, 'ya-esta-pagado');
    expect(pago.avisados, isEmpty);
    await pulsar(tester, 'no-lo-tengo');
    expect(pago.avisados, [null]);
  });

  testWidgets('confirmado dice hasta cuándo, y rechazado, por qué', (
    tester,
  ) async {
    movil(tester);
    portapapeles(tester, hay: 'FALSO00000001');
    final pago = PagoFalso()
      ..respuesta = {'estado': 'rechazado', 'motivo': 'Motivo inventado'};
    await abrirPago(tester, pago);
    await pegarYMandar(tester);
    expect(find.text('No pudimos confirmarlo'), findsOneWidget);
    expect(find.textContaining('Motivo inventado.'), findsOneWidget);

    pago.respuesta = {
      'estado': 'confirmado',
      'hasta': '2027-08-01T16:00:00+00:00',
    };
    await pulsar(tester, 'pegar-sms');
    // El mismo de antes no se manda otra vez.
    await pulsar(tester, 'pegar-sms');
    expect(find.textContaining('ya nos lo diste'), findsOneWidget);
    await tester.enterText(clave('numero-transaccion'), 'FALSO00000002');
    await tester.pumpAndSettle();
    await pulsar(tester, 'revisar-numero');
    await pulsar(tester, 'sms-es-mio');
    expect(pago.avisados, ['FALSO00000001', 'FALSO00000002']);
    expect(find.text('Pago confirmado'), findsOneWidget);
    expect(find.text('Los 4 pasos, hechos'), findsOneWidget);
    expect(find.textContaining('1 de agosto'), findsOneWidget);
    await pulsar(tester, 'ver-solicitudes');
    expect(clave('titulo-pago'), findsNothing);
  });

  testWidgets('sin internet se dice que hace falta una vez', (tester) async {
    movil(tester);
    final pago = PagoFalso();
    await abrirPago(tester, pago);
    await pulsar(tester, 'boton-volver');
    pago.sinRed = true;
    await pulsar(tester, 'pagar-mi-plan');
    expect(clave('pago-sin-cargar'), findsOneWidget);
    expect(find.text('Conéctate una vez'), findsOneWidget);
    expect(find.text('0000 1111 2222 3333'), findsNothing);
    pago.sinRed = false;
    await pulsar(tester, 'reintentar-pago');
    expect(find.text('500 CUP'), findsOneWidget);
  });

  testWidgets('antes de tiempo, la tarjeta se pide con p_pagar', (
    tester,
  ) async {
    movil(tester);
    final pago = PagoFalso();
    pago.datos = {...pago.datos}
      ..remove('debe')
      ..remove('cobro');
    await abrirPago(tester, pago);
    expect(find.text('Todavía no te toca pagar'), findsOneWidget);
    await pulsar(tester, 'pagar-antes');
    expect(pago.pedidos, [false, true]);
    // Sin tarjeta puesta no se le ofrece pagar.
    expect(find.text('Aún no hay tarjeta donde pagar'), findsOneWidget);
    expect(clave('empezar-a-pagar'), findsNothing);
  });

  testWidgets('el aviso lleva a pagar; mientras es gratis no hay ninguno', (
    tester,
  ) async {
    movil(tester);
    final telefono = TelefonoPagoFalso();
    await arrancar(
      tester,
      AuthFalso(conSesion: AuthFalso.yunior),
      perfil: inicio.conductor(),
      licencia: LicenciaFalsa(
        Licencia(
          estado: EstadoLicencia.activa,
          tipo: TipoLicencia.prueba,
          dias: 5,
          pagarAntes: tester.binding.clock.now().add(const Duration(days: 5)),
        ),
      ),
      telefonoPago: telefono,
    );
    expect(telefono.recordados, hasLength(2));
    await pulsar(tester, 'aviso-pagar');
    expect(find.text('Paso 1 de 4: prepara'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    final gratis = TelefonoPagoFalso();
    await arrancar(
      tester,
      AuthFalso(conSesion: AuthFalso.yunior),
      perfil: inicio.conductor(),
      telefonoPago: gratis,
    );
    expect(clave('aviso-pagar'), findsNothing);
    expect(gratis.recordados ?? const [], isEmpty);
  });

  testWidgets('actualizar con un pago a medias: sigue donde iba, y salir no lo '
      'borra', (tester) async {
    movil(tester);
    final auth = AuthFalso(conSesion: AuthFalso.yunior);
    await arrancar(
      tester,
      auth,
      perfil: inicio.conductor(),
      licencia: LicenciaFalsa(pausa('sin_pagar')),
      memoria: {
        // Así lo guardaba la versión anterior, hace mucho.
        'copia.pago': jsonEncode({
          'usuario': AuthFalso.yunior.id,
          'datos': {
            'pagando': 1,
            'adelantado': false,
            'hechos': ['tarjeta'],
            'numero': 'FALSO00000001',
          },
        }),
      },
    );
    expect(find.text('Seguir pagando'), findsOneWidget);
    await pulsar(tester, 'pagar-mi-plan');
    expect(find.text('¿Es este tu pago?'), findsOneWidget);
    expect(find.text('FALSO00000001'), findsOneWidget);
    await auth.salir();
    await tester.pumpAndSettle();
    expect(await guardado(), contains('FALSO00000001'));
  });

  testWidgets('sin red, el número sale solo al volver y la pantalla lo dice', (
    tester,
  ) async {
    movil(tester);
    portapapeles(tester, hay: 'FALSO00000001');
    final pago = PagoFalso();
    final red = AvisoRedFalso();
    await arrancar(
      tester,
      AuthFalso(conSesion: AuthFalso.yunior),
      perfil: inicio.conductor(),
      licencia: LicenciaFalsa(pausa('sin_pagar')),
      pago: pago,
      red: red,
    );
    await pulsar(tester, 'pagar-mi-plan');
    await pulsar(tester, 'ya-esta-pagado');
    await pulsar(tester, 'pegar-sms');
    pago.sinRed = true;
    await pulsar(tester, 'sms-es-mio');
    expect(find.text('Guardado en tu teléfono'), findsOneWidget);
    expect(find.text('No pagues otra vez.'), findsOneWidget);
    expect(pago.avisados, isEmpty);

    pago
      ..sinRed = false
      ..datos = {...pago.datos, 'estado': 'en_revision'};
    red.avisar();
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(pago.avisados, ['FALSO00000001']);
    expect(find.text('Tu pago está apuntado'), findsOneWidget);
  });

  for (final brillo in Brightness.values) {
    for (final escala in [1.4, 2.0]) {
      testWidgets(
        'en 360 dp, letra al ${(escala * 100).round()} %, ${brillo.name}',
        (tester) async {
          movil(tester, alto: 640);
          tester.platformDispatcher.platformBrightnessTestValue = brillo;
          addTearDown(
            tester.platformDispatcher.clearPlatformBrightnessTestValue,
          );
          final pago = PagoFalso();
          pago.datos = {
            ...pago.datos,
            'historial': [
              {
                'en': '2027-06-01T16:00:00+00:00',
                'importe': 500,
                'moneda': 'CUP',
                'medio': 'efectivo',
                'hasta': '2027-07-02T16:00:00+00:00',
              },
            ],
          };
          await abrirPago(tester, pago, escala: escala);
          expect(tester.takeException(), isNull);
          await tester.ensureVisible(clave('ya-esta-pagado'));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        },
      );
    }
  }
}
