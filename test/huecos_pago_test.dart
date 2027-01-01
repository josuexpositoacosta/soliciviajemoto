/// Lo que se buscó romper en el pago (docs/18, L26). Todos los datos son inventados.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:soliciviajemoto/core/fallos.dart';
import 'package:soliciviajemoto/features/licencia/licencia.dart';
import 'package:soliciviajemoto/features/pago/en_espera.dart';
import 'package:soliciviajemoto/features/pago/ficha_pago.dart';
import 'package:soliciviajemoto/features/pago/mi_pago.dart';
import 'package:soliciviajemoto/features/pago/numero_sms.dart';
import 'package:soliciviajemoto/features/pago/pago_guardado.dart';
import 'package:soliciviajemoto/features/pago/vista_pago.dart';
import 'package:soliciviajemoto/features/pedidos/pedidos_supabase.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    show AuthRetryableFetchException, PostgrestException;

import 'falsos.dart' hide guardado;
import 'inicio_test.dart' as inicio;
import 'pago_servidor_test.dart' show buscando, porPagar;
import 'pago_test.dart' show clave, hastaLaPregunta, portapapeles, pulsar;
import 'pantallas_pago_test.dart' show Pago, activa, conUnaParte, numero;
import 'pausa_test.dart' show pausa;

const sinTarifa = PostgrestException(
  message: 'Todavía no hay una tarifa puesta: escríbenos',
  code: 'PT409',
);
const muchas = PostgrestException(
  message: 'Espera un minuto y vuelve a intentarlo',
  code: 'PT429',
  details: 'muchas_peticiones',
);

/// Contesta con [fallo] a `mi_pago`.
class PagoOcupado extends Pago {
  Exception? fallo;

  @override
  Future<Map<String, dynamic>> miPago({
    required bool adelantado,
    String? id,
    String? pasos,
  }) async => fallo == null
      ? await super.miPago(adelantado: adelantado, id: id, pasos: pasos)
      : throw fallo!;
}

void main() {
  Future<void> abrir(
    WidgetTester tester,
    Pago pago, {
    Licencia? licencia,
    String boton = 'pagar-mi-plan',
  }) async {
    movil(tester, alto: 780);
    await arrancar(
      tester,
      AuthFalso(conSesion: AuthFalso.yunior),
      perfil: inicio.conductor(),
      licencia: LicenciaFalsa(licencia ?? pausa('sin_pagar')),
      pago: pago,
    );
    await pulsar(tester, boton);
  }

  group('salió a pagar y el servidor dice que ahora no debe', () {
    final vistos = DatosVistos.de(MiPago.desde(porPagar), adelantado: false);
    final ficha = const FichaPago(
      id: 'f1',
      orden: 1,
    ).conPaso(PasoPago.abrir, vistos);
    final noDebe = {...porPagar, 'debe': false}..remove('cobro');

    test('no es un pago: se le sigue preguntando', () {
      final p = MiPago.desde(noDebe);
      final f = ficha.conMiPago(p, aceptaId: true);
      expect(f, isNotNull);
      expect(
        vistaPago(
          pago: p,
          guardado: PagoGuardado(cargado: true, fichas: [f!]),
        ),
        VistaPago.pregunta,
      );
    });

    test('con un pago nuevo confirmado, sí se cierra', () {
      final p = MiPago.desde({
        ...noDebe,
        'historial': [
          {
            'en': '2027-07-03T16:00:00+00:00',
            'importe': 500,
            'moneda': 'CUP',
            'medio': 'transferencia',
          },
        ],
      });
      expect(ficha.conMiPago(p, aceptaId: true), isNull);
    });

    test('quien solo miró o copió no tiene nada pendiente', () {
      final f = const FichaPago(
        id: 'f1',
        orden: 1,
      ).conPaso(PasoPago.tarjeta, vistos);
      expect(f.conMiPago(MiPago.desde(noDebe), aceptaId: true), isNull);
    });
  });

  group('la fecha del teléfono muy mal', () {
    for (final porque in [
      'certificate is not yet valid',
      'certificate has expired',
    ]) {
      final error = HandshakeException(
        'Handshake error in client (OS Error: \n\tCERTIFICATE_VERIFY_FAILED: '
        '$porque(../../flutter/inventado.cc:393))',
      );
      test(porque, () {
        for (final e in <Exception>[
          error,
          AuthRetryableFetchException(message: '$error'),
        ]) {
          expect(Fallo.de(e).mensaje, contains('la fecha y la hora'));
          expect(falloDe(e).mensaje, contains('la fecha y la hora'));
        }
        expect(registroFallido(error).mensaje, contains('la fecha y la hora'));
      });
    }

    test('otros fallos de la conexión segura siguen siendo de la red', () {
      const cortada = HandshakeException(
        'Connection terminated during handshake',
      );
      expect(Fallo.de(cortada), Fallo.red);
      expect(falloDe(cortada).mensaje, contains('Sin conexión'));
    });

    test('la sesión caducada por la hora no manda a salir y entrar', () {
      const e = PostgrestException(message: 'JWT expired', code: 'PGRST303');
      expect(falloDe(e).mensaje, contains('la fecha y la hora'));
      expect(registroFallido(e).mensaje, contains('la fecha y la hora'));
    });

    testWidgets('«Ya pagué» se queda guardado, lo dice y sale al volver', (
      tester,
    ) async {
      portapapeles(tester);
      final pago = Pago();
      await abrir(tester, pago);
      await hastaLaPregunta(tester);
      pago.no = const PostgrestException(
        message: 'JWT expired',
        code: 'PGRST303',
      );
      await pulsar(tester, 'si-pague');
      expect(find.textContaining('Mira la fecha y la hora'), findsOneWidget);
      expect(find.textContaining('internet'), findsNothing);
      pago.no = null;
      esconder(tester);
      volver(tester);
      await tester.pumpAndSettle();
      expect(pago.conIds.single['p_respuesta'], 'si');
    });
  });

  group('un «no» pasajero no es un rechazo', () {
    for (final (nombre, error) in [
      ('sin tarifa', sinTarifa),
      ('muchas peticiones', muchas),
    ]) {
      testWidgets('$nombre: queda guardado y sale solo', (tester) async {
        portapapeles(tester);
        final pago = Pago();
        await abrir(tester, pago);
        await hastaLaPregunta(tester);
        pago.no = error;
        await pulsar(tester, 'si-pague');
        expect(find.text('Tu aviso no salió todavía'), findsNothing);
        expect(clave('se-manda-solo'), findsOneWidget);
        expect(find.textContaining('internet'), findsNothing);
        expect(find.textContaining('o pagues otra vez'), findsWidgets);

        pago.no = null;
        await tester.pump(const Duration(seconds: 61));
        await tester.pumpAndSettle();
        expect(pago.conIds.single['p_respuesta'], 'si');
        expect(clave('se-manda-solo'), findsNothing);
      });

      testWidgets('$nombre: si sigue, no insiste cada minuto', (tester) async {
        portapapeles(tester);
        final pago = PagoContado();
        await abrir(tester, pago);
        await hastaLaPregunta(tester);
        pago.no = error;
        await pulsar(tester, 'si-pague');
        for (var i = 0; i < 10; i++) {
          await tester.pump(const Duration(minutes: 1));
        }
        expect(pago.intentos, 2);
      });
    }

    testWidgets('al mirar el pago: se dice que espere', (tester) async {
      final pago = PagoOcupado()..fallo = muchas;
      await abrir(tester, pago);
      expect(find.textContaining('Espera un minuto'), findsOneWidget);
      pago.fallo = null;
      await pulsar(tester, 'reintentar-pago');
      expect(find.text('500 CUP'), findsOneWidget);
    });
  });

  test('el número sale aunque el SMS traiga la «ó» cambiada', () {
    for (final letra in ['o', 'ó', '?', '�', '¢', 'Ó']) {
      expect(
        numeroDelSms(
          'La Transferencia fue completada. Beneficiario: 9200XXXXXXXX3333 '
          'Monto: 500.00 CUP Nro. Transacci${letra}n: $numero Fecha: 3/7/2027',
        ),
        numero,
        reason: letra,
      );
    }
  });

  testWidgets('lo que se dice de un fallo son palabras, no un código', (
    tester,
  ) async {
    final pago = PagoOcupado()..fallo = const SocketException('sin red');
    await abrir(tester, pago);
    expect(find.textContaining('Fallo.'), findsNothing);
    expect(find.textContaining('Activa los datos'), findsOneWidget);
  });

  // Un servidor de antes no dice por qué, y uno de después puede decir otra cosa.
  for (final por in [null, 'avisos', 'inventado']) {
    testWidgets(
      'en pausa al acabarse los días, por ${por ?? 'no se sabe'}: se dice antes',
      (tester) async {
        await abrir(
          tester,
          Pago(
            buscando([
              {
                'id': 'x1',
                'estado': 'esperando',
                'numero': numero,
                'pausa': 'al_vencer',
                'pausa_por': ?por,
              },
            ]),
          ),
          boton: 'aviso-pagar',
          licencia: const Licencia(
            estado: EstadoLicencia.activa,
            tipo: TipoLicencia.suscripcion,
            dias: 3,
            espera: EnEspera(PasoEspera.esperando, pausa: 'al_vencer'),
          ),
        );
        expect(clave('pausa-al-vencer'), findsOneWidget);
        expect(find.textContaining('otra tarjeta'), findsNothing);
      },
    );
  }

  for (final por in [null, 'avisos', 'inventado']) {
    testWidgets(
      'en pausa ya, por ${por ?? 'no se sabe'}: lo buscamos, sin hablar '
      'de tarjetas',
      (tester) async {
        portapapeles(tester);
        final pago = Pago()
          ..respuesta = {
            'estado': 'en_revision',
            'espera': 'esperando',
            'pausa': 'ya',
            'pausa_por': ?por,
          };
        await abrir(tester, pago);
        await hastaLaPregunta(tester);
        await pulsar(tester, 'si-pague');
        expect(find.text('Tu cuenta está en pausa'), findsOneWidget);
        expect(find.textContaining('Estamos buscando tu pago'), findsOneWidget);
        expect(find.textContaining('tarjeta'), findsNothing);
        expect(clave('ver-solicitudes'), findsNothing);
        expect(pago.conIds, hasLength(1));
      },
    );
  }

  testWidgets('dos toques seguidos en «Ya pagué» mandan un aviso', (
    tester,
  ) async {
    portapapeles(tester);
    final pago = PagoContado();
    await abrir(tester, pago);
    await hastaLaPregunta(tester);
    await tester.tap(clave('si-pague'));
    await tester.tap(clave('si-pague'));
    await tester.pumpAndSettle();
    expect(pago.intentos, 1);
  });

  group('antes de que se empiece a cobrar', () {
    Future<Pago> conAviso(WidgetTester tester) async {
      final ahora = tester.binding.clock.now();
      final pago = Pago({...porPagar, 'debe': false});
      movil(tester, alto: 780);
      await arrancar(
        tester,
        AuthFalso(conSesion: AuthFalso.yunior),
        perfil: inicio.conductor(),
        licencia: LicenciaFalsa(
          Licencia(
            estado: EstadoLicencia.activa,
            tipo: TipoLicencia.prueba,
            dias: 30,
            cobroDesde: ahora.add(const Duration(days: 2)),
            pagarAntes: ahora.add(const Duration(days: 30)),
          ),
        ),
        pago: pago,
      );
      return pago;
    }

    for (final boton in ['aviso-licencia', 'aviso-pagar']) {
      testWidgets('«$boton» lleva a elegir el banco', (tester) async {
        final pago = await conAviso(tester);
        expect(find.textContaining('se empieza a pagar'), findsOneWidget);
        await pulsar(tester, boton);
        expect(clave('elegir-banco'), findsOneWidget);
        // Que se sepa que aún no le toca.
        expect(find.textContaining('Pago por adelantado'), findsOneWidget);
        expect(pago.pedidos, [true]);
      });
    }
  });

  testWidgets('una parte avisada: espera, y al contarse dice cuánto mandar', (
    tester,
  ) async {
    final pago = Pago(
      buscando([
        {
          'id': 'x1',
          'estado': 'esperando',
          'numero': numero,
          'no_cuadra': {'importe': 300},
        },
      ]),
    );
    await abrir(
      tester,
      pago,
      boton: 'aviso-pagar',
      licencia: Licencia(
        estado: activa.estado,
        tipo: activa.tipo,
        dias: activa.dias,
        espera: const EnEspera(PasoEspera.esperando),
      ),
    );
    expect(find.textContaining('No mandes lo que falta'), findsOneWidget);
    expect(clave('pagar-lo-que-falta'), findsNothing);
    pago.datos = conUnaParte;
    await pulsar(tester, 'comprobar-pago');
    expect(find.textContaining('No mandes lo que falta'), findsNothing);
    expect(clave('pagar-lo-que-falta'), findsOneWidget);
  });
}

/// Cuenta los avisos que llegan, también los que no acepta.
class PagoContado extends Pago {
  int intentos = 0;

  @override
  Future<Map<String, dynamic>> avisarConId(Map<String, dynamic> datos) {
    intentos++;
    return super.avisarConId(datos);
  }
}
