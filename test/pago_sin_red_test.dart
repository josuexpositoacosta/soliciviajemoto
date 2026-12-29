/// 8B9 · El pago que no salió: PA5, PA6, el aviso del teléfono y salir de la cuenta. Todos los datos son inventados.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soliciviajemoto/features/inicio/inicio_pantalla.dart';
import 'package:soliciviajemoto/features/licencia/licencia.dart';
import 'package:soliciviajemoto/features/licencia/mi_licencia_pantalla.dart';
import 'package:soliciviajemoto/features/pago/aviso_pago.dart';
import 'package:soliciviajemoto/features/pago/en_espera.dart';
import 'package:soliciviajemoto/features/pago/ficha_pago.dart';
import 'package:soliciviajemoto/features/pago/hora_recordatorio.dart';
import 'package:soliciviajemoto/features/pago/mi_pago.dart';
import 'package:soliciviajemoto/features/pago/mis_pagos.dart';
import 'package:soliciviajemoto/features/pago/mis_pagos_pantalla.dart';
import 'package:soliciviajemoto/features/pago/pago_guardado.dart';
import 'package:soliciviajemoto/features/pago/recordatorios.dart';
import 'package:soliciviajemoto/features/pago/vista_pago.dart';

import 'esperar_sms_test.dart' show smsLista;
import 'falsos.dart' hide guardado;
import 'falsos.dart' as falsos show guardado;
import 'inicio_test.dart' as inicio;
import 'pago_servidor_test.dart' show buscando, porPagar;
import 'pago_test.dart' show clave, guardado, portapapeles, pulsar;
import 'pantallas_pago_test.dart' show Pago, activa, numero;
import 'pausa_test.dart' show pausa;

PagoGuardado con(List<FichaPago> fichas) =>
    PagoGuardado(cargado: true, fichas: fichas);

/// Con [n] confirmados desde el aviso [desde] hacia atrás.
List<Map<String, dynamic>> confirmados(int desde, int n) => [
  for (var i = desde; i > desde - n; i--)
    {
      'id': 'c$i',
      'aviso': i,
      'estado': 'confirmado',
      'importe': 500,
      'moneda': 'CUP',
      'en': DateTime.utc(2027, 1, i).toIso8601String(),
      'hasta': DateTime.utc(2027, 2, i).toIso8601String(),
    },
];

void main() {
  Future<void> abrir(
    WidgetTester tester,
    PagoFalso pago, {
    TelefonoPagoFalso? telefono,
    LectorSmsFalso? lector,
    AuthFalso? auth,
    Licencia? licencia,
    Map<String, Object> memoria = const {},
  }) async {
    movil(tester);
    await arrancar(
      tester,
      auth ?? AuthFalso(conSesion: AuthFalso.yunior),
      perfil: inicio.conductor(),
      licencia: LicenciaFalsa(licencia ?? pausa('sin_pagar')),
      pago: pago,
      telefonoPago: telefono,
      lectorSms: lector,
      memoria: memoria,
    );
  }

  Future<Map<String, Object>> apagar(WidgetTester tester) async {
    final antes = await falsos.guardado();
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    return antes;
  }

  Future<void> hastaLaPregunta(WidgetTester tester) async {
    await pulsar(tester, 'pagar-mi-plan');
    await pulsar(tester, 'empezar-a-pagar');
    for (final dato in ['tarjeta', 'importe', 'telefono']) {
      await pulsar(tester, 'copiar-$dato');
    }
    await pulsar(tester, 'abrir-transfermovil');
    salirYVolver(tester);
    await tester.pumpAndSettle();
  }

  group('a qué hora se recuerda', () {
    test('nunca de noche', () {
      expect(
        horaDeRecordar(DateTime(2027, 7, 1, 15, 20)),
        DateTime(2027, 7, 1, 15, 20),
      );
      expect(
        horaDeRecordar(DateTime(2027, 7, 1, 3)),
        DateTime(2027, 7, 1, 9),
      );
      expect(
        horaDeRecordar(DateTime(2027, 7, 31, 21)),
        DateTime(2027, 8, 1, 9),
      );
    });

    test('«No puedo ahora»: esta noche o, si ya es tarde, mañana', () {
      final tarde = DateTime(2027, 7, 1, 15);
      final noche = DateTime(2027, 7, 1, 20, 30);
      expect(horaDeLuego(tarde), DateTime(2027, 7, 1, 20));
      expect(horaDeLuego(noche), DateTime(2027, 7, 2, 9));
      expect(cuandoTexto(horaDeLuego(tarde), tarde), 'Hoy por la noche');
      expect(cuandoTexto(horaDeLuego(noche), noche), 'Mañana por la mañana');
      expect(cuandoTexto(tarde, noche), isNull);
      expect(cuandoTexto(null, noche), isNull);
    });
  });

  group('un aviso por pago', () {
    final hora = DateTime(2027, 7, 1, 20);
    FichaPago ficha({
      RespuestaPago? respuesta,
      String numero = '',
      bool porMandar = false,
      ServidorPago servidor = ServidorPago.nada,
      EnEspera? espera,
      String? numeroServidor,
    }) => FichaPago(
      id: 'p1',
      orden: 1,
      pasos: const {PasoPago.abrir},
      respuesta: respuesta,
      numero: numero,
      porMandar: porMandar,
      servidor: servidor,
      espera: espera,
      numeroServidor: numeroServidor,
      recordar: hora,
    );
    String? titulo(FichaPago f) => recordatorioPago(con([f]))?.titulo;

    test('qué dice según en qué quedó', () {
      expect(titulo(ficha()), '¿Llegaste a pagar?');
      expect(
        titulo(ficha(respuesta: RespuestaPago.si, porMandar: true)),
        'Tu pago está sin mandar',
      );
      expect(titulo(ficha(numero: numero)), 'Tu pago está sin mandar');
      expect(
        titulo(
          ficha(respuesta: RespuestaPago.si, servidor: ServidorPago.loTiene),
        ),
        'Busca el número de tu pago',
      );
      expect(recordatorioPago(con([ficha()]))?.cuando, hora);
    });

    test('se quita cuando ya no depende de él', () {
      for (final f in [
        ficha(respuesta: RespuestaPago.no, porMandar: true),
        ficha(
          respuesta: RespuestaPago.si,
          numero: numero,
          numeroServidor: numero,
          servidor: ServidorPago.loTiene,
        ),
        ficha(
          respuesta: RespuestaPago.si,
          servidor: ServidorPago.loTiene,
          espera: const EnEspera(PasoEspera.encontrado),
        ),
      ]) {
        expect(titulo(f), isNull);
      }
      expect(recordatorioPago(con(const [])), isNull);
    });

    test('la hora se guarda, y lo que no se entienda no rompe nada', () {
      final f = ficha();
      final leida = FichaPago.leer('p1', f.aTexto());
      expect(leida.recordar, hora);
      final rota = FichaPago.leer(
        'p1',
        f.aTexto().replaceFirst(hora.toIso8601String(), 'ayer'),
      );
      expect(rota.recordar, isNull);
      expect(rota.respuesta, isNull);
    });

    test('la franja del inicio dice una sola cosa', () {
      FranjaPago? franja(List<FichaPago> fichas, DateTime ahora) =>
          FranjaPago.de(con(fichas), ahora);
      final antes = hora.subtract(const Duration(hours: 1));
      final despues = hora.add(const Duration(hours: 1));
      expect(franja([ficha()], antes), FranjaPago.contestar);
      expect(
        franja([ficha(respuesta: RespuestaPago.si, porMandar: true)], antes),
        FranjaPago.sinMandar,
      );
      final avisado = ficha(
        respuesta: RespuestaPago.si,
        servidor: ServidorPago.loTiene,
      );
      // Recién avisado no se le pide nada; llegada la hora, sí, aunque el teléfono no deje avisar.
      expect(franja([avisado], antes), isNull);
      expect(franja([avisado], despues), FranjaPago.porBuscar);
      expect(franja(const [], despues), isNull);
    });
  });

  group('PA5', () {
    FichaPago noSe({Set<String> pasos = const {}, bool porMandar = false}) =>
        FichaPago(
          id: 'p1',
          orden: 1,
          pasos: pasos,
          respuesta: RespuestaPago.noSe,
          porMandar: porMandar,
          servidor: porMandar ? ServidorPago.nada : ServidorPago.loTiene,
        );

    test('qué se ve, y con el servidor de antes todo sigue igual', () {
      final nuevo = MiPago.desde(porPagar);
      VistaPago ver(FichaPago f, MiPago? p) =>
          vistaPago(pago: p, guardado: con([f]));
      expect(ver(noSe(), nuevo), VistaPago.noSe);
      expect(ver(noSe(porMandar: true), nuevo), VistaPago.noSe);
      expect(ver(noSe(pasos: {PasoPago.luego}), nuevo), VistaPago.luego);
      const viejo = MiPago(debe: true);
      expect(ver(noSe(), viejo), VistaPago.esperando);
      expect(ver(noSe(porMandar: true), viejo), VistaPago.guardado);
    });

    testWidgets('«No puedo ahora»: se recuerda una vez, sigue ahí al reabrir y '
        'se quita al encontrarlo', (tester) async {
      portapapeles(tester);
      final telefono = TelefonoPagoFalso();
      final pago = Pago();
      await abrir(tester, pago, telefono: telefono);
      await hastaLaPregunta(tester);
      expect(telefono.recordado?.titulo, '¿Llegaste a pagar?');
      pago.datos = buscando([
        {'id': 'p1', 'estado': 'esperando'},
      ]);
      await pulsar(tester, 'no-se');
      await pulsar(tester, 'ahora-no');
      expect(find.text('Te lo recordamos una vez'), findsOneWidget);
      expect(find.text('Sigue trabajando'), findsOneWidget);
      final aviso = telefono.recordado!;
      expect(aviso.titulo, 'Busca el número de tu pago');
      expect(aviso.cuando.hour, anyOf(20, 9));

      final memoria = await apagar(tester);
      final otro = TelefonoPagoFalso();
      final lector = LectorSmsFalso();
      await abrir(
        tester,
        pago,
        telefono: otro,
        lector: lector,
        memoria: memoria,
      );
      expect(otro.recordado, aviso);
      await pulsar(tester, 'pagar-mi-plan');
      expect(clave('pasos-luego'), findsOneWidget);
      await pulsar(tester, 'buscar-pago');
      await pulsar(tester, 'marcar');
      lector.llegaTexto(smsLista);
      await tester.pumpAndSettle();
      await pulsar(tester, 'sms-es-mio');
      expect(pago.conIds.last['p_numero'], numero);
      expect(otro.recordado, isNull);
    });

    testWidgets('no contestó: «Probar más tarde» también lo recuerda', (
      tester,
    ) async {
      portapapeles(tester);
      final pago = Pago();
      await abrir(tester, pago);
      await hastaLaPregunta(tester);
      pago.datos = buscando([
        {'id': 'p1', 'estado': 'esperando'},
      ]);
      await pulsar(tester, 'si-pague');
      await pulsar(tester, 'comprobar-pago');
      await pulsar(tester, 'buscar-pago');
      expect(clave('buscar-luego'), findsNothing);
      await pulsar(tester, 'marcar');
      await pulsar(tester, 'buscar-luego');
      expect(clave('pasos-luego'), findsOneWidget);
    });

    testWidgets('a quien no puede trabajar no se le dice que sigue', (
      tester,
    ) async {
      portapapeles(tester, hay: numero);
      final pago = Pago()
        ..respuesta = {'estado': 'rechazado', 'motivo': 'Motivo inventado'};
      await abrir(tester, pago);
      await pulsar(tester, 'pagar-mi-plan');
      await pulsar(tester, 'ya-esta-pagado');
      await pulsar(tester, 'pegar-sms');
      await pulsar(tester, 'sms-es-mio');
      await pulsar(tester, 'pagar-tras-rechazo');
      await pulsar(tester, 'empezar-a-pagar');
      for (final dato in ['tarjeta', 'importe', 'telefono']) {
        await pulsar(tester, 'copiar-$dato');
      }
      await pulsar(tester, 'abrir-transfermovil');
      salirYVolver(tester);
      await tester.pumpAndSettle();
      pago
        ..respuesta = {'estado': 'en_revision', 'espera': 'esperando'}
        ..datos = buscando([
          {'id': 'x9', 'estado': 'esperando'},
        ]);
      await pulsar(tester, 'no-se');
      expect(find.text('No pagues otra vez todavía'), findsOneWidget);
      expect(clave('sigues-trabajando'), findsNothing);
      await pulsar(tester, 'ahora-no');
      expect(find.text('Sigue trabajando'), findsNothing);
    });

    testWidgets('con el servidor de antes, como hoy', (tester) async {
      portapapeles(tester);
      await abrir(tester, PagoFalso());
      await hastaLaPregunta(tester);
      await pulsar(tester, 'no-se');
      expect(find.text('Guardado en tu teléfono'), findsOneWidget);
      expect(clave('ahora-no'), findsNothing);
    });
  });

  group('Mis pagos', () {
    test('lo del servidor y lo cobrado en efectivo, sin repetir', () {
      final (:avisos, :mas) = paginaAvisos({
        'mas': true,
        'filas': [
          {'id': 'e1', 'aviso': 9, 'estado': 'empezado'},
          {'id': 'aqui', 'aviso': 8, 'estado': 'esperando'},
          ...confirmados(7, 3),
          'no es una fila',
        ],
      });
      expect(mas, isTrue);
      final visto = MiPago.desde({
        'historial': [
          for (final (dia, hasta, medio) in [
            (28, 25, 'efectivo'),
            (8, 7, 'transferencia'),
            // Más viejo que lo cargado: sale al llegar allí.
            (2, 2, 'efectivo'),
          ])
            {
              'en': DateTime.utc(2027, 1, dia).toIso8601String(),
              'importe': 500,
              'moneda': 'CUP',
              'medio': medio,
              'hasta': DateTime.utc(2027, 2, hasta).toIso8601String(),
            },
        ],
      });
      final lista = pagosDeAntes(
        servidor: avisos,
        visto: visto,
        mas: mas,
        aqui: {'aqui'},
      );
      expect([for (final p in lista) p.corto], [null, 7, 6, 5]);
      expect(lista.first.efectivo, isTrue);
    });

    Future<void> verMisPagos(WidgetTester tester) async {
      MisPagosPantalla.abrir(tester.element(find.byType(InicioPantalla)));
      await tester.pumpAndSettle();
    }

    testWidgets('de 20 en 20, y solo al llegar al final', (tester) async {
      final pago = Pago()
        ..paginas[null] = {'mas': true, 'filas': confirmados(25, 20)}
        ..paginas[6] = {'filas': confirmados(5, 5)};
      await abrir(tester, pago, licencia: activa);
      expect(pago.desdes, isEmpty);
      await verMisPagos(tester);
      expect(pago.desdes, [null]);
      expect(find.textContaining('aviso 25'), findsOneWidget);
      expect(find.textContaining('aviso 6'), findsNothing);
      for (var i = 0; i < 12; i++) {
        await tester.drag(find.byType(CustomScrollView), const Offset(0, -600));
        await tester.pumpAndSettle();
      }
      expect(pago.desdes, [null, 6]);
      expect(find.textContaining(RegExp(r'aviso 1$')), findsOneWidget);
    });

    testWidgets('sin internet, lo último que se vio y sin inventar nada', (
      tester,
    ) async {
      final pago = Pago()..sinRed = true;
      await abrir(tester, pago, licencia: activa);
      await verMisPagos(tester);
      expect(clave('mis-pagos-sin-cargar'), findsOneWidget);
      expect(find.text('No pudimos mirar tus pagos'), findsOneWidget);
      expect(find.text('Confirmado'), findsNothing);
      pago
        ..sinRed = false
        ..paginas[null] = {'filas': confirmados(3, 1)};
      await pulsar(tester, 'reintentar-mis-pagos');
      expect(clave('mis-pagos-sin-cargar'), findsNothing);
      expect(find.text('Confirmado'), findsOneWidget);
    });

    testWidgets('con el servidor de antes no sale ningún fallo', (
      tester,
    ) async {
      await abrir(tester, PagoFalso(), licencia: activa);
      await verMisPagos(tester);
      expect(clave('mis-pagos-sin-cargar'), findsNothing);
      expect(find.text('Todavía no hay pagos'), findsOneWidget);
    });

    testWidgets('sin mandar: el inicio lo dice, y «Mandar ahora» una sola vez', (
      tester,
    ) async {
      portapapeles(tester);
      final pago = Pago();
      await abrir(tester, pago);
      await hastaLaPregunta(tester);
      pago.sinRed = true;
      await pulsar(tester, 'si-pague');
      final memoria = await apagar(tester);

      await abrir(tester, pago, licencia: activa, memoria: memoria);
      expect(find.textContaining('Pago sin mandar'), findsOneWidget);
      await pulsar(tester, 'aviso-pagar');
      expect(find.text('Sin mandar'), findsNWidgets(2));
      expect(find.text('500 CUP'), findsOneWidget);
      await pulsar(tester, 'mandar-ahora');
      expect(find.textContaining('No salió todavía'), findsOneWidget);
      expect(pago.conIds, isEmpty);

      pago
        ..sinRed = false
        ..paginas[null] = {
          'filas': [
            {
              'id': 'p1',
              'aviso': 30,
              'estado': 'esperando',
              'importe': 500,
              'moneda': 'CUP',
            },
          ],
        };
      await pulsar(tester, 'mandar-ahora');
      expect(pago.conIds, hasLength(1));
      expect(clave('mandar-ahora'), findsNothing);
      expect(find.text('Buscándolo'), findsOneWidget);
      expect(find.text('Sin mandar'), findsNothing);
    });

    testWidgets('se entra por «Mi plan», y solo si hay pagos', (tester) async {
      await abrir(
        tester,
        PagoFalso(),
        licencia: const Licencia(
          estado: EstadoLicencia.activa,
          tipo: TipoLicencia.prueba,
          dias: 30,
        ),
      );
      MiLicenciaPantalla.abrir(tester.element(find.byType(InicioPantalla)));
      await tester.pumpAndSettle();
      expect(clave('mis-pagos'), findsNothing);
      await apagar(tester);

      await abrir(tester, Pago(), licencia: activa);
      MiLicenciaPantalla.abrir(tester.element(find.byType(InicioPantalla)));
      await tester.pumpAndSettle();
      await pulsar(tester, 'mis-pagos');
      expect(find.byType(MisPagosPantalla), findsOneWidget);
    });
  });

  group('salir de la cuenta', () {
    testWidgets('sin mandar: se le dice; mandarlo y salir, una sola vez', (
      tester,
    ) async {
      portapapeles(tester);
      final telefono = TelefonoPagoFalso();
      final auth = AuthFalso(conSesion: AuthFalso.yunior);
      final pago = Pago();
      await abrir(tester, pago, telefono: telefono, auth: auth);
      await hastaLaPregunta(tester);
      pago.sinRed = true;
      await pulsar(tester, 'si-pague');
      await pulsar(tester, 'boton-volver');
      await pulsar(tester, 'salir-pausa');
      expect(find.text('Tienes un pago sin mandar'), findsOneWidget);
      await pulsar(tester, 'mandar-y-salir');
      expect(clave('salir-no-salio'), findsOneWidget);
      expect(auth.actual, isNotNull);
      pago.sinRed = false;
      await pulsar(tester, 'mandar-y-salir');
      expect(pago.conIds, hasLength(1));
      expect(auth.actual, isNull);
      expect(telefono.recordado, isNull);
    });

    testWidgets('salir de todas formas: queda guardado y sin aviso', (
      tester,
    ) async {
      portapapeles(tester);
      final telefono = TelefonoPagoFalso();
      final auth = AuthFalso(conSesion: AuthFalso.yunior);
      final pago = Pago();
      await abrir(tester, pago, telefono: telefono, auth: auth);
      await hastaLaPregunta(tester);
      pago.sinRed = true;
      await pulsar(tester, 'si-pague');
      await pulsar(tester, 'boton-volver');
      expect(telefono.recordado?.titulo, 'Tu pago está sin mandar');
      await pulsar(tester, 'salir-pausa');
      await pulsar(tester, 'confirmar-si');
      expect(auth.actual, isNull);
      expect(pago.conIds, isEmpty);
      expect(telefono.recordado, isNull);
      expect(await guardado(), contains('"por_mandar":true'));
    });

    testWidgets('a medias: se le deja terminarlo', (tester) async {
      portapapeles(tester);
      await abrir(tester, Pago());
      await hastaLaPregunta(tester);
      await pulsar(tester, 'boton-volver');
      await pulsar(tester, 'salir-pausa');
      expect(find.text('Tienes un pago a medias'), findsOneWidget);
      expect(clave('mandar-y-salir'), findsNothing);
      await pulsar(tester, 'terminar-pago');
      expect(find.text('¿Llegaste a pagar?'), findsOneWidget);
    });

    testWidgets('sin nada pendiente, la pregunta de siempre', (tester) async {
      await abrir(tester, Pago());
      await pulsar(tester, 'salir-pausa');
      expect(find.text('¿Salir de tu cuenta?'), findsOneWidget);
      expect(clave('salir-con-pago'), findsNothing);
    });
  });
}
