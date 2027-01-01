/// Las reglas del pago (docs/15, «Las reglas del pago (L19)») en las pantallas: una parte, y la pausa por un pago sin aclarar.
library;

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:soliciviajemoto/features/licencia/licencia.dart';
import 'package:soliciviajemoto/features/licencia/licencia_copia.dart';
import 'package:soliciviajemoto/features/licencia/licencia_pantalla.dart';
import 'package:soliciviajemoto/features/licencia/mi_licencia_pantalla.dart';
import 'package:soliciviajemoto/features/pago/ayuda_pago_pantalla.dart';
import 'package:soliciviajemoto/features/pago/en_espera.dart';
import 'package:soliciviajemoto/features/pago/ficha_pago.dart';
import 'package:soliciviajemoto/features/pago/mi_pago.dart';
import 'package:soliciviajemoto/features/pago/mis_pagos.dart';
import 'package:soliciviajemoto/features/pago/pago_guardado.dart';

import 'falsos.dart';
import 'inicio_test.dart' as inicio;
import 'pago_servidor_test.dart' show buscando, porPagar;
import 'pago_test.dart' show clave, hastaLaPregunta, portapapeles, pulsar;
import 'pantallas_pago_test.dart'
    show Pago, aOtraTarjeta, activa, conUnaParte, numero;
import 'pausa_test.dart' show pausa;

const motivo = 'Motivo que escribió el servidor';

void main() {
  Future<void> abrir(
    WidgetTester tester,
    Pago pago, {
    Licencia? licencia,
    TelefonoPagoFalso? telefono,
    String boton = 'pagar-mi-plan',
  }) async {
    movil(tester, alto: 2400);
    await arrancar(
      tester,
      AuthFalso(conSesion: AuthFalso.yunior),
      perfil: inicio.conductor(),
      licencia: LicenciaFalsa(licencia ?? pausa('sin_pagar')),
      pago: pago,
      telefonoPago: telefono,
    );
    await pulsar(tester, boton);
  }

  group('una parte', () {
    testWidgets('dice cuánto falta y se paga con un toque, ya con ese importe', (
      tester,
    ) async {
      await abrir(tester, Pago(conUnaParte));
      expect(find.text('Recibimos 300 de 500 CUP'), findsOneWidget);
      expect(find.textContaining('Te faltan 200 CUP.'), findsOneWidget);
      expect(find.text('Pagar los 200 que faltan'), findsOneWidget);
      await pulsar(tester, 'pagar-lo-que-falta');
      expect(clave('elegir-banco'), findsOneWidget);
      expect(find.text('200 CUP'), findsOneWidget);
      expect(find.textContaining('lo que falta de tu plan'), findsOneWidget);
    });

    testWidgets('al avisar, una parte no es «Pago confirmado»', (tester) async {
      portapapeles(tester);
      final pago = Pago();
      await abrir(tester, pago);
      await hastaLaPregunta(tester);
      pago
        ..respuesta = {'estado': 'confirmado', 'falta': 200}
        ..datos = conUnaParte;
      await pulsar(tester, 'si-pague');
      expect(find.text('Recibimos 300 de 500 CUP'), findsOneWidget);
      expect(find.textContaining('Ya puedes trabajar'), findsNothing);
    });

    test('se guarda para verla sin internet, y rota no rompe', () {
      final guardado = jsonDecode(jsonEncode(MiPago.sinTarjeta(conUnaParte)));
      final p = MiPago.desde(guardado as Map<String, dynamic>);
      expect(p.partes?.falta, 200);
      expect(p.historial.single.parte, isTrue);
      expect(MiPago.desde(porPagar).partes, isNull);
      expect(
        MiPago.desde({
          ...porPagar,
          'partes': {'total': '500'},
        }).partes,
        isNull,
      );
    });

    test('en Mis pagos sale aparte, una vez y con lo que llegó', () {
      final lista = pagosDeAntes(
        servidor: paginaAvisos({
          'filas': [
            {
              'id': 'a1',
              'aviso': 7,
              'estado': 'confirmado',
              'importe': 500,
              'moneda': 'CUP',
              'en': '2027-07-03T15:00:00+00:00',
              'falta': 200,
            },
          ],
        }).avisos,
        visto: MiPago.desde(conUnaParte),
      );
      final p = lista.single;
      expect((p.parte, p.importe, p.falta, p.abierto), (true, 300, 200, true));
    });
  });

  group('en pausa por su pago', () {
    testWidgets('a otra tarjeta: la ayuda primero, y no se le manda a trabajar', (
      tester,
    ) async {
      await abrir(tester, Pago(aOtraTarjeta('ya')));
      expect(find.textContaining('en pausa hasta aclararlo'), findsOneWidget);
      expect(find.textContaining('rabajando'), findsNothing);
      expect(clave('ver-solicitudes'), findsNothing);
      await pulsar(tester, 'pedir-ayuda');
      expect(find.byType(AyudaPagoPantalla), findsOneWidget);
    });

    testWidgets('sin contactos, WhatsApp con el mensaje ya escrito', (
      tester,
    ) async {
      final telefono = TelefonoPagoFalso();
      await abrir(
        tester,
        Pago(aOtraTarjeta('ya')..remove('contactos')),
        telefono: telefono,
      );
      await pulsar(tester, 'pedir-ayuda');
      expect(telefono.mensajes.single, contains('termina en 9999'));
    });

    testWidgets('con días todavía: avisa de la pausa y sigue pudiendo trabajar', (
      tester,
    ) async {
      await abrir(
        tester,
        Pago(aOtraTarjeta('al_vencer')),
        boton: 'aviso-pagar',
        licencia: const Licencia(
          estado: EstadoLicencia.activa,
          tipo: TipoLicencia.suscripcion,
          dias: 3,
          espera: EnEspera(PasoEspera.aMano, pausa: 'al_vencer'),
        ),
      );
      expect(
        find.textContaining('antes de que se acaben tus días'),
        findsOneWidget,
      );
      expect(clave('pedir-ayuda'), findsOneWidget);
    });

    testWidgets('por avisos anteriores: lo dice el servidor al contestar', (
      tester,
    ) async {
      portapapeles(tester);
      final pago = Pago()
        ..respuesta = {
          'estado': 'en_revision',
          'espera': 'esperando',
          'pausa': 'ya',
        };
      await abrir(tester, pago);
      await hastaLaPregunta(tester);
      expect(find.textContaining('vuelves a trabajar'), findsNothing);
      await pulsar(tester, 'si-pague');
      expect(find.text('Tu cuenta está en pausa'), findsOneWidget);
      expect(find.textContaining('Sigue trabajando'), findsNothing);
      expect(find.textContaining('tarjeta'), findsNothing);
      expect(clave('ver-solicitudes'), findsNothing);
      expect(clave('pegar-sms'), findsOneWidget);
    });

    testWidgets('ya dio su número: el motivo del servidor y la ayuda', (
      tester,
    ) async {
      await abrir(
        tester,
        Pago({
          ...buscando([
            {
              'id': 'x1',
              'estado': 'a_mano',
              'numero': numero,
              'pausa': 'ya',
            },
          ]),
          'whatsapp': '5350000001',
        }),
        licencia: pausa('pago_en_revision', motivo: motivo),
      );
      expect(find.textContaining('$motivo.'), findsOneWidget);
      expect(clave('pedir-ayuda'), findsOneWidget);
      expect(clave('comprobar-pago'), findsWidgets);
    });

    test('la pantalla de pausa usa el motivo; sin él, como siempre', () {
      for (final causa in ['pago_en_revision', 'sin_pagar']) {
        final (_, texto) = LicenciaPantalla.textos(pausa(causa, motivo: motivo));
        expect(texto, startsWith('$motivo. '));
        expect(texto, isNot(contains('no tienes que pagar otra vez')));
      }
      expect(
        LicenciaPantalla.textos(pausa('pago_en_revision')).$2,
        contains('no tienes que pagar otra vez'),
      );
    });

    test('la espera con pausa se guarda; la de una versión anterior se lee', () {
      const e = EnEspera(PasoEspera.esperando, pausa: 'ya');
      final ida = jsonDecode(jsonEncode(e.aMapa())) as Map<String, dynamic>;
      expect(EnEspera.desde(ida)!.enPausa, isTrue);
      expect(EnEspera.desde({'estado': 'esperando'})!.pausa, isNull);
      expect(EnEspera.desde({'estado': 'esperando', 'pausa': 7})!.pausa, isNull);
      PagoGuardado con(EnEspera espera) => PagoGuardado(
        fichas: [
          FichaPago(
            id: 'x',
            orden: 1,
            servidor: ServidorPago.loTiene,
            espera: espera,
          ),
        ],
      );
      expect(con(e).sigueTrabajando(pausa('sin_pagar')), isFalse);
      expect(
        con(const EnEspera(PasoEspera.esperando))
            .sigueTrabajando(pausa('sin_pagar')),
        isTrue,
      );
    });

    test('sin red, lo que lo para al vencer no le regala días', () {
      final t0 = DateTime(2027, 7, 7, 10);
      final copia = CopiaLicencia.nueva(
        Licencia(
          estado: EstadoLicencia.activa,
          tipo: TipoLicencia.suscripcion,
          dias: 0,
          pagarAntes: t0.add(const Duration(hours: 5)),
        ),
        t0,
      ).conEspera(const EnEspera(PasoEspera.aMano, pausa: 'al_vencer'));
      expect(copia.a(t0).licencia?.valida, isTrue);
      expect(
        copia.a(t0.add(const Duration(hours: 20))).licencia?.valida,
        isFalse,
      );
      expect(
        MiLicenciaPantalla.textos(copia.a(t0).licencia!, t0).$1,
        'Hay que aclarar tu pago',
      );
      expect(activa.porAclarar, isFalse);
    });
  });
}
