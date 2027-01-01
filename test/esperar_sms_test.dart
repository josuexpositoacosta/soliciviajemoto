/// PA3 · Esperar el SMS del pago. Todos los mensajes, números y tarjetas son inventados.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soliciviajemoto/core/hora_cuba.dart';
import 'package:soliciviajemoto/features/licencia/licencia.dart';
import 'package:soliciviajemoto/features/pago/ficha_pago.dart';
import 'package:soliciviajemoto/features/pago/lector_sms.dart';
import 'package:soliciviajemoto/features/pago/mi_pago.dart';
import 'package:soliciviajemoto/features/pago/sms_pago.dart';

import 'falsos.dart' hide guardado;
import 'falsos.dart' as falsos show guardado;
import 'inicio_test.dart' as inicio;
import 'pago_test.dart'
    show
        clave,
        elegirPago,
        guardado,
        pegarYMandar,
        portapapeles,
        pulsar,
        verDatos;
import 'pausa_test.dart' show pausa;

/// Tarda en decir qué se debe, mientras no se abra [puerta].
class PagoLento extends PagoFalso {
  Completer<void>? puerta;

  @override
  Future<Map<String, dynamic>> miPago({
    required bool adelantado,
    String? id,
    String? pasos,
  }) async {
    await puerta?.future;
    return super.miPago(adelantado: adelantado, id: id, pasos: pasos);
  }
}

/// Como el de una transferencia hecha, a la tarjeta que enseña `PagoFalso`. Muy por delante: siempre es de después de ir a
/// pagar.
String sms({
  String numero = 'FALSO00000001',
  String monto = '500.00',
  String fin = '3333',
}) =>
    'Banco Inventado: La Transferencia fue completada. Fecha: 01/07/2099 Beneficiario: 9200XXXXXXXX$fin '
    'Ordenante: CUP Monto: $monto CUP Nro. Transaccion: $numero Saldo restante: CR 77.00 CUP';

final enUsd = sms().replaceFirst('500.00 CUP', '500.00 USD');

const smsSaldo =
    'Banco Inventado: La consulta de saldo fue completada. Fecha: 01/07/2027 Cuenta: 0000XXXXXXXX1111 '
    'Saldo: CR 77.00 CUP Id. Transaccion: FALSO00000008';
const smsRecibido =
    'El titular del telefono 50000000 le ha realizado una transferencia a la cuenta 0000XXXXXXXX0000 de 500.00 CUP. '
    'Nro. Transaccion FALSO00000007. Fecha: 1/7/2027.';
const smsRecibidoSinTelefono =
    'Se ha realizado una transferencia a la cuenta 0000XXXXXXXX0000 de 500.00 CUP. '
    'Nro. Transaccion FALSO00000006. Fecha: 1/7/2027.';
const smsFallo =
    'Fallo la transferencia. (Banco Inventado): Operacion no permitida para este tipo de tarjeta o cuenta.';
const smsLista =
    'Ultimas operaciones: 01/07/2027 TRANSFERENCIA DB 500.00 CUP FALSO00000001; '
    '30/06/2027 TRANSFERENCIA CR 20.00 CUP FALSO00000005';

const smsDosIguales =
    'Ultimas operaciones: 01/07/2027 TRANSFERENCIA DB 500.00 CUP FALSO00000001; '
    '30/06/2027 TRANSFERENCIA DB 500.00 CUP FALSO00000002; '
    '29/06/2027 PAGO DB 35.00 CUP FALSO00000003 Saldo disponible: CR 77.00 CUP';
const smsSinEl =
    'Ultimas operaciones: 01/07/2027 PAGO DB 35.00 CUP FALSO00000003; '
    '30/06/2027 TRANSFERENCIA CR 500.00 CUP FALSO00000005';

/// Como las de BANDEC: el número va delante del importe.
const opEntra =
    '01/07/2027;Transferencia ATM Ref: AY700FALSO01;Cr;500.00;CUP; |';
const opRecarga =
    '30/06/2027;Banca Movil Recarga Ref: KW602FALSO02;Db;324.00;CUP; |';
const opPago =
    '29/06/2027;Banca Movil Transferencia Ref: KW603FALSO03;Db;500.00;CUP; |';

const noPermite = (como: RespuestaSms.no, texto: '');
const tarde = (como: RespuestaSms.tarde, texto: '');

/// Apunta en la misma lista que el lector cuándo se abre Transfermóvil.
class TelefonoConOrden extends TelefonoPagoFalso {
  new(this.orden);

  final List<String> orden;

  @override
  Future<bool> abrirTransfermovil() {
    orden.add('abrir');
    return super.abrirTransfermovil();
  }
}

/// Como el servidor de verdad: después del aviso, `mi_pago` ya dice que lo busca.
class PagoQueLoApunta extends PagoFalso {
  @override
  Future<Map<String, dynamic>> avisarPago(String? numero) {
    datos = {'estado': 'en_revision'};
    return super.avisarPago(numero);
  }
}

void main() {
  group('leer el SMS', () {
    test('una transferencia hecha: número, importe, fecha y tarjeta', () {
      final r = leerSms(sms());
      expect(r.tipo, TipoSms.pago);
      expect(r.numero, 'FALSO00000001');
      expect(r.importe, 500);
      expect(r.moneda, 'CUP');
      expect(r.fecha, momentoEnCuba(2099, 7, 1));
      expect(r.tarjetaFin, '3333');
    });

    test('con acentos, saltos y sin algún dato', () {
      final r = leerSms(
        'Banco Inventado: La Transferencia fue completada. Monto: 500.00 CUP,\n'
        'Nro. Transacción: falso00000003,\nSaldo restante: 0.00',
      );
      expect(r.tipo, TipoSms.pago);
      expect(r.numero, 'FALSO00000003');
      expect(r.importe, 500);
      expect(r.fecha, isNull);
      expect(r.tarjetaFin, isNull);
    });

    test('el saldo nunca se toma por el importe', () {
      final r = leerSms(
        'La Transferencia fue completada. Saldo restante: CR 77.00 CUP Nro. Transaccion: FALSO00000001',
      );
      expect(r.tipo, TipoSms.pago);
      expect(r.importe, isNull);
    });

    test('los importes, escritos de cada forma', () {
      for (final (escrito, vale) in [
        ('500', 500),
        ('500.5', 500.5),
        ('1,500.00', 1500),
        ('1.500,25', 1500.25),
        ('1,500', 1500),
      ]) {
        expect(leerSms(sms(monto: escrito)).importe, vale, reason: escrito);
      }
    });

    test('lo que no es un pago suyo', () {
      for (final texto in [
        smsSaldo,
        smsRecibido,
        smsRecibidoSinTelefono,
        smsLista,
        'Recarga realizada. Nro. Transaccion: FALSO00000004',
        'Hola, tu clave es 0000',
        '',
      ]) {
        final r = leerSms(texto);
        expect(r.tipo, TipoSms.otro, reason: texto);
        expect(r.numero, isEmpty);
      }
    });

    test('un intento que no salió, con su motivo y sin números', () {
      final r = leerSms(smsFallo);
      expect(r.tipo, TipoSms.fallo);
      expect(
        r.motivo,
        'Operacion no permitida para este tipo de tarjeta o cuenta',
      );
      expect(leerSms('Falló la transferencia').tipo, TipoSms.fallo);
      expect(leerSms('Falló la transferencia').motivo, isNull);
      expect(
        leerSms('Fallo la transferencia: cuenta 0000111122223333').motivo,
        isNot(contains('0000')),
      );
    });

    test('de una transferencia, pero sin número o con dos', () {
      expect(
        leerSms('La Transferencia fue completada. Monto: 500.00 CUP').tipo,
        TipoSms.sinEntender,
      );
      expect(
        leerSms('${sms()} ${sms(numero: 'FALSO00000002')}').tipo,
        // Dos mensajes juntos: no se adivina cuál es.
        TipoSms.sinEntender,
      );
    });

    test('lo que no coincide con lo que se debe', () {
      const vistos = DatosVistos(importe: 500, moneda: 'CUP', tarjetaFin: '3333');
      expect(descuadre(leerSms(sms()), vistos), isNull);
      expect(descuadre(leerSms(sms(monto: '400.00')), vistos), (
        importe: 400,
        moneda: null,
        tarjetaFin: null,
      ));
      expect(descuadre(leerSms(sms(fin: '9999')), vistos), (
        importe: null,
        moneda: null,
        tarjetaFin: '9999',
      ));
      // Sin saber qué debía, no se dice nada.
      expect(descuadre(leerSms(sms(fin: '9999')), const DatosVistos()), isNull);
      // Otra de quien cobra no es un fallo.
      expect(
        descuadre(
          leerSms(sms(fin: '9999')),
          const DatosVistos(tarjetaFin: '3333', tarjetas: {'3333', '9999'}),
        ),
        isNull,
      );
      expect(descuadre(leerSms(enUsd), vistos), (
        importe: 500,
        moneda: 'USD',
        tarjetaFin: null,
      ));
    });

    test('cada cosa que no cuadra se dice, sin mandar pagar otra vez', () {
      const casos = <(Descuadre, List<Desajuste>, String)>[
        (
          (importe: 300, moneda: null, tarjetaFin: null),
          [Desajuste.deMenos],
          'faltan 200 CUP',
        ),
        (
          (importe: 600.5, moneda: null, tarjetaFin: null),
          [Desajuste.deMas],
          'sobran 100.5 CUP',
        ),
        (
          (importe: 500, moneda: 'USD', tarjetaFin: null),
          [Desajuste.otraMoneda],
          'fue en USD y tu plan es en CUP',
        ),
        (
          (importe: 300, moneda: null, tarjetaFin: '9999'),
          [Desajuste.otraTarjeta, Desajuste.deMenos],
          'acabada en 9999. La nuestra acaba en 3333',
        ),
      ];
      for (final (d, cuales, dice) in casos) {
        final r = explicarDescuadre(
          d,
          debe: 500,
          moneda: 'CUP',
          tarjetaFin: '3333',
        );
        expect([for (final (que, _) in r) que], cuales);
        expect(r.first.$2, contains(dice));
        for (final (_, texto) in r) {
          expect(texto, contains('No pagues otra vez'));
        }
      }
    });

    test('a qué tarjeta fue, solo si el SMS lo deja claro', () {
      String? fin(String destino) => leerSms(
        'La Transferencia fue completada. $destino Monto: 500.00 CUP Nro. Transaccion: FALSO00000001',
      ).tarjetaFin;
      for (final destino in [
        'Beneficiario: 9200XXXXXXXX3333',
        'Beneficiario: 9200000000003333 Ordenante: CUP',
        'Beneficiario 9200 **** **** 3333.',
        'Beneficiario: 9200-0000-0000-3333',
        // La suya no es a la que fue.
        'Ordenante: 9200XXXXXXXX1111 Beneficiario: 9200XXXXXXXX3333',
      ]) {
        expect(fin(destino), '3333', reason: destino);
      }
      for (final destino in [
        // El final tapado o recortado.
        'Beneficiario: 9200XXXXXXXXXX33',
        'Beneficiario: 920000003333XXXX',
        'Beneficiario: 9200XXXXXXXX333',
        'Beneficiario: XXXXXXXXXXXX3333',
        // Una cuenta, un teléfono o un nombre no son la tarjeta.
        'Beneficiario: 0598XXXXXXXX3333',
        'Beneficiario: 5350003333',
        'Beneficiario: Nombre Inventado 9200XXXXXXXX3333',
        // La de quien paga.
        'Ordenante: 9200XXXXXXXX1111',
        'Cuenta: 9200XXXXXXXX1111',
        // Dos distintas.
        'Beneficiario: 9200XXXXXXXX3333 Beneficiario: 9200XXXXXXXX9999',
      ]) {
        expect(fin(destino), isNull, reason: destino);
      }
    });

    test('con el saldo de varias cuentas detrás, sigue siendo su pago', () {
      final r = leerSms(
        '${sms()}; Cuenta: 0000XXXXXXXX2222 CR 5.00 USD; Cuenta: 0000XXXXXXXX1111 DB 900.00 CUP',
      );
      expect((r.tipo, r.importe, r.moneda), (TipoSms.pago, 500, 'CUP'));
      expect(r.tarjetaFin, '3333');
    });

    test('la tarjeta que se retira a mitad del pago sigue siendo buena', () {
      MiPago con(String tarjeta, {List<String> valen = const []}) =>
          MiPago.desde({
            'debe': true,
            'plan': {'importe': 500, 'moneda': 'CUP', 'dias': 30},
            'cobro': {'tarjeta': tarjeta},
            'tarjetas_valen': valen,
          });
      DatosVistos vistos(MiPago p) => DatosVistos.de(p, adelantado: false);
      final antes = vistos(con('0000111122223333'));
      final ahora = vistos(con('0000111122224444'));
      const f = FichaPago(id: 'x', orden: 1);
      for (final ficha in [
        // Copió la de antes y después el importe, con la nueva ya puesta.
        f.conPaso('tarjeta', antes).conPaso('importe', ahora),
        // Solo la miró y volvió a abrir.
        f.conVista(antes).conVista(ahora),
      ]) {
        final leida = FichaPago.leer('x', ficha.aTexto());
        expect(leida.datos.tarjetaFin, '4444');
        expect(descuadre(leerSms(sms()), leida.datos), isNull);
        expect(
          descuadre(leerSms(sms(fin: '9999')), leida.datos)?.tarjetaFin,
          '9999',
        );
      }
      // Ni la vio en este teléfono: lo dice el servidor.
      expect(descuadre(leerSms(sms()), ahora)?.tarjetaFin, '3333');
      final dicha = con('0000111122224444', valen: ['3333']);
      expect(descuadre(leerSms(sms()), vistos(dicha)), isNull);
    });

    test('solo se deja de preguntar si se sabe todo y cuadra', () {
      DatosVistos tras(String? ultimoPago) => DatosVistos(
        importe: 500,
        moneda: 'CUP',
        tarjetaFin: '3333',
        ultimoPago: ultimoPago,
      );
      final vistos = tras('');
      final desde = momentoEnCuba(2099, 7, 1, 23);
      bool solo(String texto, [DatosVistos? v, DateTime? cuando]) =>
          cuadra(leerSms(texto), v ?? vistos, desde: cuando ?? desde);
      expect(solo(sms()), isTrue);
      for (final (que, texto) in [
        ('de menos', sms(monto: '300.00')),
        ('de más', sms(monto: '700.00')),
        ('otra tarjeta', sms(fin: '9999')),
        ('otra moneda', enUsd),
        ('sin tarjeta', sms().replaceFirst('Beneficiario', 'Para')),
        ('sin moneda', sms().replaceFirst('500.00 CUP', '500.00')),
        ('sin fecha', sms().replaceFirst('01/07/2099', '')),
      ]) {
        expect(solo(texto), isFalse, reason: que);
      }
      expect(solo(sms(), const DatosVistos(importe: 500)), isFalse);
      // De antes de ir a pagar, o sin saber cuándo fue.
      expect(solo(sms(), vistos, momentoEnCuba(2099, 7, 2)), isFalse);
      expect(cuadra(leerSms(sms()), vistos, desde: null), isFalse);
      // El de su último pago, pegado otra vez, no es el de ahora: tampoco si se confirmó ese mismo día.
      String pago(int mes, int dia) =>
          momentoEnCuba(2099, mes, dia, 12).toUtc().toIso8601String();
      expect(solo(sms(), tras(pago(7, 3))), isFalse);
      expect(solo(sms(), tras(pago(7, 1))), isFalse);
      expect(solo(sms(), tras(null)), isFalse);
      expect(solo(sms(), tras(pago(6, 1))), isTrue);
    });
  });

  group('leer sus últimas operaciones', () {
    const vistos = DatosVistos(importe: 500, moneda: 'CUP');

    test('solo lo que salió, con su importe, fecha y número', () {
      final r = leerLista(smsDosIguales)!;
      expect(
        [for (final s in r) s.numero],
        ['FALSO00000001', 'FALSO00000002', 'FALSO00000003'],
      );
      expect([for (final s in r) s.importe], [500, 500, 35]);
      expect(r.first.fecha, DateTime(2027, 7));
      expect(r[1].fecha, DateTime(2027, 6, 30));
      expect([for (final s in leerLista(smsLista)!) s.numero], ['FALSO00000001']);
    });

    test('BANDEC: cada una con su número; lo que entró no se ofrece', () {
      List<String> numeros(String t) => [
        for (final s in leerLista(t)!) s.numero,
      ];
      expect(numeros(opPago), ['KW603FALSO03']);
      expect(numeros('$opRecarga$opPago'), ['KW602FALSO02', 'KW603FALSO03']);
      expect(numeros('$opEntra$opRecarga$opPago'), [
        'KW602FALSO02',
        'KW603FALSO03',
      ]);
      expect(numeros(opEntra), isEmpty);
      final ultima = leerLista('$opEntra$opRecarga$opPago')!.last;
      expect((ultima.importe, ultima.fecha), (500, DateTime(2027, 6, 29)));
    });

    test('el saldo de varias cuentas no es una lista, ni con «DB»', () {
      const cuentas =
          'Cuenta: 0000XXXXXXXX1111 CR 77.00 CUP; Cuenta: 0000XXXXXXXX2222 DB 500.00 CUP';
      for (final texto in [
        'Consulta de saldo. $cuentas',
        'Consulta de saldo. Fecha: 01/07/2027 $cuentas',
      ]) {
        expect(leerLista(texto), isNull, reason: texto);
      }
    });

    test('lo que no es una lista, no', () {
      for (final texto in [
        sms(),
        smsSaldo,
        smsRecibido,
        smsRecibidoSinTelefono,
        smsFallo,
        'Hola',
        '',
      ]) {
        expect(leerLista(texto), isNull, reason: texto);
      }
    });

    test('las que cuadran: por importe, sin las ya dadas ni las de antes', () {
      final lista = leerLista(smsDosIguales)!;
      List<String> cuales(DatosVistos v, {Set<String> usados = const {}}) => [
        for (final s in lasQueCuadran(lista, v, usados: usados)) s.numero,
      ];
      expect(cuales(vistos), ['FALSO00000001', 'FALSO00000002']);
      expect(cuales(vistos, usados: {'FALSO00000001'}), ['FALSO00000002']);
      expect(cuales(const DatosVistos()), isEmpty);
      expect(
        cuales(
          DatosVistos(
            importe: 500,
            moneda: 'CUP',
            ultimoPago: DateTime(2027, 7, 1, 9).toUtc().toIso8601String(),
          ),
        ),
        ['FALSO00000001'],
      );
      // Todas de antes: se enseñan igual.
      expect(
        cuales(
          DatosVistos(
            importe: 500,
            moneda: 'CUP',
            ultimoPago: DateTime(2027, 8).toUtc().toIso8601String(),
          ),
        ),
        hasLength(2),
      );
    });
  });

  test('sin el canal de Android no se rompe nada', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    const lector = LectorSmsAndroid();
    expect(await lector.esperar('u1/p1'), InicioEspera.noPuede);
    expect((await lector.estado()).clave, isNull);
    expect((await lector.preguntar()).como, RespuestaSms.tarde);
    await lector.dejar();
  });

  test('lo que contesta Android se entiende', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    const canal = MethodChannel('soliciviajemoto/sms');
    final mensajero =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    addTearDown(() => mensajero.setMockMethodCallHandler(canal, null));
    mensajero.setMockMethodCallHandler(
      canal,
      (llamada) async => switch (llamada.method) {
        'esperar' => llamada.arguments == 'u1/p1' ? 'esperando' : 'llego',
        'renovar' => 'llego',
        'estado' => {'clave': 'u1/p1', 'llego': true, 'viva': false},
        'preguntar' => {'como': 'permitido', 'texto': 'inventado'},
        _ => null,
      },
    );
    const lector = LectorSmsAndroid();
    expect(await lector.esperar('u1/p1'), InicioEspera.esperando);
    expect(await lector.esperar('u1/p2'), InicioEspera.llego);
    expect(await lector.esperar('u1/p1', deNuevo: true), InicioEspera.llego);
    expect(await lector.estado(), (clave: 'u1/p1', llego: true, viva: false));
    expect(
      await lector.preguntar(),
      (como: RespuestaSms.permitido, texto: 'inventado'),
    );
  });

  Future<void> arrancarPago(
    WidgetTester tester,
    LectorSmsFalso lector, {
    PagoFalso? pago,
    TelefonoPagoFalso? telefono,
    AuthFalso? auth,
    Licencia? licencia,
    double escala = 1,
    Map<String, Object> memoria = const {},
  }) => arrancar(
    tester,
    auth ?? AuthFalso(conSesion: AuthFalso.yunior),
    perfil: inicio.conductor(),
    licencia: LicenciaFalsa(licencia ?? pausa('sin_pagar')),
    pago: pago,
    telefonoPago: telefono,
    lectorSms: lector,
    escalaTexto: escala,
    memoria: memoria,
  );

  /// Con Transfermóvil abierta y la espera en marcha.
  Future<void> pagando(
    WidgetTester tester,
    LectorSmsFalso lector, {
    PagoFalso? pago,
    TelefonoPagoFalso? telefono,
    double escala = 1,
    String? copiado,
  }) async {
    movil(tester);
    portapapeles(tester, hay: copiado);
    await arrancarPago(
      tester,
      lector,
      pago: pago,
      telefono: telefono,
      escala: escala,
    );
    await pulsar(tester, 'pagar-mi-plan');
    await elegirPago(tester);
    await pulsar(tester, 'abrir-transfermovil');
  }

  Future<void> llega(WidgetTester tester, void Function() mandar) async {
    mandar();
    await tester.pumpAndSettle();
  }

  /// La app de cero, con lo que quedó escrito en el teléfono.
  Future<Map<String, Object>> apagar(WidgetTester tester) async {
    final antes = await falsos.guardado();
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    return antes;
  }

  testWidgets('primero se escribe, luego se espera y al final se abre', (
    tester,
  ) async {
    final lector = LectorSmsFalso();
    lector.alEsperar = () async =>
        expect(await guardado(), contains('esperar_sms'));
    final telefono = TelefonoConOrden(lector.pedido);
    await pagando(tester, lector, telefono: telefono);
    expect(lector.pedido, ['esperar u1/p1', 'abrir']);
    expect(find.textContaining('Esperando tu SMS'), findsOneWidget);
  });

  testWidgets('si el SMS ya estaba, no se abre Transfermóvil otra vez', (
    tester,
  ) async {
    final lector = LectorSmsFalso();
    final telefono = TelefonoPagoFalso();
    await pagando(tester, lector, telefono: telefono);
    // Llegó y Android no avisó.
    lector
      ..respuestas.add((como: RespuestaSms.permitido, texto: sms()))
      ..llego = true;
    await pulsar(tester, 'abrir-transfermovil');
    expect(telefono.aperturas, 1);
    expect(find.text('Tu pago quedó registrado'), findsOneWidget);
  });

  testWidgets('al copiar ya se espera, por si abre Transfermóvil él', (
    tester,
  ) async {
    movil(tester);
    portapapeles(tester);
    final lector = LectorSmsFalso();
    await arrancarPago(tester, lector);
    await pulsar(tester, 'pagar-mi-plan');
    expect(lector.pedido, isEmpty);
    await elegirPago(tester);
    await verDatos(tester);
    await pulsar(tester, 'copiar-tarjeta');
    expect(lector.clave, 'u1/p1');
  });

  testWidgets('permite y cuadra: se manda sin preguntar, y no se guarda el '
      'mensaje ni el saldo', (tester) async {
    final lector = LectorSmsFalso();
    final pago = PagoFalso();
    await pagando(tester, lector, pago: pago);
    await llega(tester, () => lector.llegaTexto(sms()));
    expect(find.text('¿Es este tu pago?'), findsNothing);
    expect(find.textContaining('77'), findsNothing);
    expect(await guardado(), isNot(contains('77.00')));
    expect(await guardado(), isNot(contains('Beneficiario')));
    expect(pago.avisados, ['FALSO00000001']);
    expect(await guardado(), contains('"origen":"sms"'));
    expect(find.text('Tu pago quedó registrado'), findsOneWidget);
    expect(lector.clave, isNull);
  });

  testWidgets('sin internet al mandarlo: el número se queda y se dice', (
    tester,
  ) async {
    final lector = LectorSmsFalso();
    final pago = PagoFalso();
    await pagando(tester, lector, pago: pago);
    pago.sinRed = true;
    await llega(tester, () => lector.llegaTexto(sms()));
    expect(clave('se-manda-solo'), findsOneWidget);
    expect(find.text('No pagues otra vez.'), findsOneWidget);
    expect(find.text('FALSO00000001'), findsOneWidget);
    expect(await guardado(), contains('FALSO00000001'));
  });

  testWidgets('«No es este»: se quita y se sigue esperando', (tester) async {
    final lector = LectorSmsFalso();
    final pago = PagoFalso();
    await pagando(tester, lector, pago: pago);
    await llega(tester, () => lector.llegaTexto(sms(monto: '35.00')));
    await pulsar(tester, 'sms-no-es');
    expect(await guardado(), isNot(contains('FALSO00000001')));
    expect(find.textContaining('Esperando tu SMS'), findsOneWidget);
    expect(lector.clave, 'u1/p1');
    expect(pago.avisados, isEmpty);
    // El bueno llega después.
    await llega(tester, () => lector.llegaTexto(sms(numero: 'FALSO00000002')));
    expect(pago.avisados, ['FALSO00000002']);
  });

  testWidgets('dice que no: no se insiste y queda pegarlo', (tester) async {
    final lector = LectorSmsFalso();
    await pagando(tester, lector, copiado: sms());
    await llega(tester, () => lector.llega(noPermite));
    expect(find.textContaining('Está bien'), findsOneWidget);
    expect(clave('sms-seguir'), findsOneWidget);
    final antes = [...lector.pedido];
    salirYVolver(tester);
    await tester.pumpAndSettle();
    expect(lector.pedido, antes);

    await pulsar(tester, 'sms-pegar');
    expect(find.text('Tu pago quedó registrado'), findsOneWidget);
    expect(find.text('FALSO00000001'), findsOneWidget);
  });

  testWidgets('al salir a pagar empieza de nuevo; al copiar o volver, no', (
    tester,
  ) async {
    movil(tester);
    portapapeles(tester);
    final lector = LectorSmsFalso();
    await arrancarPago(tester, lector);
    await pulsar(tester, 'pagar-mi-plan');
    await elegirPago(tester);
    await verDatos(tester);
    await pulsar(tester, 'copiar-tarjeta');
    expect(lector.clave, 'u1/p1');
    expect(lector.renovadas, 0);
    await pulsar(tester, 'boton-volver');
    await pulsar(tester, 'boton-volver');
    await pulsar(tester, 'abrir-transfermovil');
    expect(lector.renovadas, 1);
    salirYVolver(tester);
    await tester.pumpAndSettle();
    expect(lector.renovadas, 1);
    await pulsar(tester, 'abrir-transfermovil');
    expect(lector.renovadas, 2);
  });

  testWidgets('«No permitir» en otro mensaje: sigue esperando con un toque', (
    tester,
  ) async {
    final lector = LectorSmsFalso();
    await pagando(tester, lector);
    await llega(tester, () => lector.llega(noPermite));
    // El del pago llega antes del toque: no se pregunta solo, y tampoco se pierde.
    await llega(tester, () => lector.llegaTexto(sms()));
    salirYVolver(tester);
    await tester.pumpAndSettle();
    expect(lector.pedido.where((p) => p == 'preguntar'), hasLength(1));
    await pulsar(tester, 'sms-seguir-esperando');
    expect(find.text('Tu pago quedó registrado'), findsOneWidget);
  });

  testWidgets('«No permitir» y seguir: espera, con pegar a la vista', (
    tester,
  ) async {
    final lector = LectorSmsFalso();
    await pagando(tester, lector);
    await llega(tester, () => lector.llega(noPermite));
    expect(lector.viva, isFalse);
    await pulsar(tester, 'sms-seguir-esperando');
    expect(lector.viva, isTrue);
    expect(find.textContaining('Esperando tu SMS'), findsOneWidget);
    expect(clave('pegar-sms'), findsOneWidget);
    await llega(tester, () => lector.llegaTexto(sms()));
    expect(find.text('Tu pago quedó registrado'), findsOneWidget);
  });

  testWidgets(
    'el del pago llega con la pregunta de otro delante: no se pierde',
    (tester) async {
      final lector = LectorSmsFalso();
      await pagando(tester, lector);
      await llega(tester, lector.llega);
      expect(find.text('Llegó el SMS de tu pago'), findsOneWidget);
      await llega(tester, () => lector.llegaTexto(sms()));
      lector.abierta!.complete((como: RespuestaSms.permitido, texto: smsSaldo));
      await tester.pumpAndSettle();
      expect(find.text('Tu pago quedó registrado'), findsOneWidget);
    },
  );

  testWidgets('tocó tarde: el mensaje sigue en el teléfono', (tester) async {
    final lector = LectorSmsFalso();
    await pagando(tester, lector);
    await llega(tester, () => lector.llega(tarde));
    expect(find.text('Ya no podemos leer ese SMS'), findsOneWidget);
    await pulsar(tester, 'sms-escribir');
    await tester.ensureVisible(clave('numero-transaccion'));
    await tester.pumpAndSettle();
    expect(clave('numero-transaccion').hitTestable(), findsOneWidget);
  });

  testWidgets('el tiempo de Google se acaba: ni se nota ni cuenta atrás', (
    tester,
  ) async {
    final lector = LectorSmsFalso();
    await pagando(tester, lector);
    // Android la dio por perdida; al volver empieza otra.
    final veces = lector.pedido.where((p) => p.startsWith('esperar')).length;
    salirYVolver(tester);
    await tester.pumpAndSettle();
    expect(
      lector.pedido.where((p) => p.startsWith('esperar')).length,
      greaterThan(veces),
    );
    expect(find.textContaining('Esperando tu SMS'), findsOneWidget);
    expect(find.textContaining('5 minutos'), findsNothing);
    expect(clave('ya-termine'), findsOneWidget);
  });

  for (final (que, texto) in [
    ('el del saldo', smsSaldo),
    ('dinero que le mandaron', smsRecibido),
  ]) {
    testWidgets('llega $que: se dice y se sigue esperando', (tester) async {
      final lector = LectorSmsFalso();
      await pagando(tester, lector);
      await llega(tester, () => lector.llegaTexto(texto));
      expect(find.textContaining('no era el de tu pago'), findsOneWidget);
      expect(lector.clave, 'u1/p1');
      expect(await guardado(), isNot(contains('FALSO')));
    });
  }

  testWidgets('sus últimas operaciones: se usa solo la línea de su pago', (
    tester,
  ) async {
    final lector = LectorSmsFalso();
    final pago = PagoFalso();
    await pagando(tester, lector, pago: pago);
    await llega(tester, () => lector.llegaTexto(smsLista));
    expect(find.text('¿Es este tu pago?'), findsOneWidget);
    expect(find.text('FALSO00000001'), findsOneWidget);
    expect(await guardado(), contains('"origen":"lista"'));
    expect(await guardado(), isNot(contains('FALSO00000005')));
    await pulsar(tester, 'sms-es-mio');
    expect(pago.avisados, ['FALSO00000001']);
  });

  testWidgets('dos iguales en la lista: elige él, o ninguna', (tester) async {
    final lector = LectorSmsFalso();
    final pago = PagoFalso();
    await pagando(tester, lector, pago: pago);
    await llega(tester, () => lector.llegaTexto(smsDosIguales));
    expect(find.text('Hay 2 de 500 CUP'), findsOneWidget);
    expect(clave('sms-opcion-FALSO00000003'), findsNothing);
    // Hasta que elige no se apunta ninguno.
    expect(await guardado(), isNot(contains('FALSO')));
    await pulsar(tester, 'sms-opcion-FALSO00000002');
    expect(find.text('¿Es este tu pago?'), findsOneWidget);
    await pulsar(tester, 'sms-no-es');
    expect(await guardado(), isNot(contains('FALSO')));

    await llega(tester, () => lector.llegaTexto(smsDosIguales));
    await pulsar(tester, 'sms-ninguna');
    expect(find.text('No está entre las 10 últimas'), findsOneWidget);
    expect(pago.avisados, isEmpty);
  });

  testWidgets('no está en la lista: no quiere decir que no pagara', (
    tester,
  ) async {
    final lector = LectorSmsFalso();
    await pagando(tester, lector);
    await llega(tester, () => lector.llegaTexto(smsSinEl));
    expect(find.text('No está entre las 10 últimas'), findsOneWidget);
    expect(find.text('No pagues otra vez todavía.'), findsOneWidget);
    expect(await guardado(), isNot(contains('FALSO')));
    // Por detrás se espera el siguiente.
    expect(lector.clave, 'u1/p1');
    await pulsar(tester, 'sms-buscar');
    expect(clave('titulo-buscar'), findsOneWidget);
  });

  testWidgets('dos juntos: el segundo se pregunta después del primero', (
    tester,
  ) async {
    final lector = LectorSmsFalso();
    await pagando(tester, lector);
    // Llega el otro mientras se lee el primero.
    var otro = true;
    lector.alEsperar = () async {
      if (!otro) return;
      otro = false;
      lector.clave = 'u1/p1';
      lector.llegaTexto(sms());
    };
    await llega(tester, () => lector.llegaTexto(smsSaldo));
    expect(find.text('Tu pago quedó registrado'), findsOneWidget);
  });

  testWidgets('el de un pago ya mandado no se usa', (tester) async {
    final lector = LectorSmsFalso();
    final pago = PagoFalso()
      ..respuesta = {'estado': 'rechazado', 'motivo': 'Motivo inventado'};
    await pagando(
      tester,
      lector,
      pago: pago,
      copiado: 'FALSO00000001',
    );
    await pulsar(tester, 'boton-volver');
    await pegarYMandar(tester);
    // Vuelve a pagar: es otra ficha.
    await pulsar(tester, 'pagar-tras-rechazo');
    await elegirPago(tester);
    await pulsar(tester, 'abrir-transfermovil');
    expect(lector.clave, 'u1/p2');
    await llega(tester, () => lector.llegaTexto(sms()));
    expect(find.textContaining('un pago que ya nos diste'), findsOneWidget);
    expect(pago.avisados, ['FALSO00000001']);
  });

  testWidgets('cuadra y ya estaba pagado con otro: se manda una sola vez', (
    tester,
  ) async {
    final lector = LectorSmsFalso();
    final pago = PagoLento()..conId = true;
    await pagando(tester, lector, pago: pago);
    final puerta = pago.puerta = Completer<void>();
    pago.respuesta = {'estado': 'esperando', 'de_mas': true};
    lector.llegaTexto(sms());
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    puerta.complete();
    await tester.pumpAndSettle();
    expect(pago.conIds.single['p_numero'], 'FALSO00000001');
  });

  testWidgets('otro importe: se explica, no se apunta solo y se puede mandar', (
    tester,
  ) async {
    final lector = LectorSmsFalso();
    final pago = PagoFalso();
    await pagando(tester, lector, pago: pago);
    await llega(tester, () => lector.llegaTexto(sms(monto: '400.00')));
    expect(find.textContaining('y tu plan es de 500 CUP: faltan'), findsOneWidget);
    expect(find.text('400 CUP'), findsOneWidget);
    expect(await guardado(), isNot(contains('FALSO00000001')));
    await pulsar(tester, 'sms-es-mio');
    expect(pago.avisados, ['FALSO00000001']);
  });

  testWidgets('otra tarjeta: se explica con las dos y se puede mandar', (
    tester,
  ) async {
    final lector = LectorSmsFalso();
    final pago = PagoFalso();
    await pagando(tester, lector, pago: pago);
    await llega(tester, () => lector.llegaTexto(sms(fin: '9999')));
    expect(find.textContaining('fue a otra tarjeta, acabada en 9999'), findsOneWidget);
    expect(find.text('termina en 3333'), findsOneWidget);
    expect(find.text('termina en 9999'), findsOneWidget);
    await pulsar(tester, 'sms-es-mio');
    expect(pago.avisados, ['FALSO00000001']);
    // Ya mandado se sigue diciendo, y no se le enseña a dónde pagar.
    expect(find.text('Ese pago fue a otra tarjeta'), findsOneWidget);
    expect(find.text('termina en 9999'), findsOneWidget);
    expect(clave('abrir-transfermovil'), findsNothing);
  });

  testWidgets('en la lista está con otro importe: se le ofrece, y se explica', (
    tester,
  ) async {
    final lector = LectorSmsFalso();
    final pago = PagoFalso();
    await pagando(tester, lector, pago: pago);
    final hoy = DateTime.now();
    final fecha =
        '${'${hoy.day}'.padLeft(2, '0')}/${'${hoy.month}'.padLeft(2, '0')}/${hoy.year}';
    await llega(
      tester,
      () => lector.llegaTexto(
        'Ultimas operaciones: $fecha TRANSFERENCIA DB 300.00 CUP FALSO00000009',
      ),
    );
    expect(find.text('No vemos uno de 500 CUP'), findsOneWidget);
    expect(await guardado(), isNot(contains('FALSO')));
    await pulsar(tester, 'sms-opcion-FALSO00000009');
    expect(find.textContaining('y tu plan es de 500 CUP: faltan'), findsOneWidget);
    expect(await guardado(), isNot(contains('FALSO')));
    await pulsar(tester, 'sms-es-mio');
    expect(pago.avisados, ['FALSO00000009']);
    expect(find.text('Faltan 200 CUP'), findsOneWidget);
  });

  testWidgets('el banco dice que falló: el motivo, y se vuelve a pagar', (
    tester,
  ) async {
    final lector = LectorSmsFalso();
    await pagando(tester, lector);
    await llega(tester, () => lector.llegaTexto(smsFallo));
    expect(find.text('Ese intento no se cobró'), findsOneWidget);
    expect(find.textContaining('Operacion no permitida'), findsOneWidget);
    // Por detrás ya se espera el del siguiente intento.
    expect(lector.clave, 'u1/p1');
    await pulsar(tester, 'sms-volver-a-pagar');
    expect(clave('abrir-transfermovil'), findsOneWidget);
    expect(await guardado(), isNot(contains('Operacion')));
  });

  testWidgets('no se entiende: se escribe el número', (tester) async {
    final lector = LectorSmsFalso();
    await pagando(tester, lector);
    await llega(
      tester,
      () => lector.llegaTexto('La Transferencia fue completada. Gracias.'),
    );
    expect(find.text('No entendimos ese mensaje'), findsOneWidget);
    await pulsar(tester, 'sms-escribir');
    await tester.ensureVisible(clave('numero-transaccion'));
    await tester.pumpAndSettle();
    expect(clave('numero-transaccion').hitTestable(), findsOneWidget);
  });

  testWidgets('sin servicios de Google: se dice y se paga igual', (
    tester,
  ) async {
    final lector = LectorSmsFalso()..puede = false;
    final telefono = TelefonoPagoFalso();
    await pagando(tester, lector, telefono: telefono);
    expect(telefono.aperturas, 1);
    expect(
      find.textContaining('no puede leer el SMS solo'),
      findsOneWidget,
    );
    expect(clave('ya-termine'), findsOneWidget);
  });

  testWidgets('llega con la app detrás: se pregunta al volver', (tester) async {
    final lector = LectorSmsFalso();
    await pagando(tester, lector);
    tester.binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.hidden)
      ..handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await llega(tester, () => lector.llegaTexto(sms()));
    expect(lector.pedido, isNot(contains('preguntar')));
    tester.binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.hidden)
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('Tu pago quedó registrado'), findsOneWidget);
  });

  testWidgets('en otra pantalla: al permitir se abre la del pago', (
    tester,
  ) async {
    final lector = LectorSmsFalso();
    await pagando(tester, lector);
    // Primero por donde vino (su paso, lo que va a hacer y su banco), y después fuera.
    for (var i = 0; i < 3; i++) {
      await pulsar(tester, 'boton-volver');
    }
    expect(clave('pagar-mi-plan'), findsOneWidget);
    await llega(tester, () => lector.llegaTexto(sms(monto: '400.00')));
    expect(find.text('¿Es este tu pago?'), findsOneWidget);
    // Salir sin contestar no lo pierde.
    await pulsar(tester, 'boton-volver');
    await pulsar(tester, 'pagar-mi-plan');
    expect(find.text('¿Es este tu pago?'), findsOneWidget);
  });

  testWidgets('Android cierra la app y el SMS llega después', (tester) async {
    final lector = LectorSmsFalso();
    await pagando(tester, lector);
    final memoria = await apagar(tester);
    final pago = PagoQueLoApunta();
    lector
      ..respuestas.add((como: RespuestaSms.permitido, texto: sms()))
      ..llego = true;
    await arrancarPago(tester, lector, pago: pago, memoria: memoria);
    if (clave('titulo-pago').evaluate().isEmpty &&
        clave('pagar-mi-plan').evaluate().isNotEmpty) {
      await pulsar(tester, 'pagar-mi-plan');
    }
    expect(find.text('Tu pago quedó registrado'), findsOneWidget);
  });

  testWidgets('Android cierra la app con el número elegido: sigue escrito', (
    tester,
  ) async {
    final lector = LectorSmsFalso();
    await pagando(tester, lector);
    await llega(tester, () => lector.llegaTexto(smsLista));
    final memoria = await apagar(tester);
    await arrancarPago(tester, LectorSmsFalso(), memoria: memoria);
    await pulsar(tester, 'pagar-mi-plan');
    expect(find.text('¿Es este tu pago?'), findsOneWidget);
    expect(find.text('FALSO00000001'), findsOneWidget);
  });

  testWidgets('un SMS sin pago que lo espere: ni pregunta ni se queda mirando', (
    tester,
  ) async {
    movil(tester);
    final lector = LectorSmsFalso()..llego = true;
    await arrancarPago(tester, lector);
    await pulsar(tester, 'pagar-mi-plan');
    expect(lector.pedido, isNot(contains('preguntar')));
    expect(clave('sms-titulo'), findsNothing);
  });

  testWidgets('la espera de otra cuenta no se usa', (tester) async {
    movil(tester);
    final lector = LectorSmsFalso()
      ..clave = 'otra/p1'
      ..llego = true
      ..respuestas.add((como: RespuestaSms.permitido, texto: sms()));
    await arrancarPago(tester, lector);
    expect(lector.pedido, ['dejar']);
    await pulsar(tester, 'pagar-mi-plan');
    expect(clave('sms-titulo'), findsNothing);
    expect(await guardado(), isNot(contains('FALSO00000001')));
  });

  testWidgets('sale de la cuenta con la pregunta delante: no se usa', (
    tester,
  ) async {
    movil(tester);
    portapapeles(tester);
    final lector = LectorSmsFalso();
    final auth = AuthFalso(conSesion: AuthFalso.yunior);
    await arrancarPago(tester, lector, auth: auth);
    await pulsar(tester, 'pagar-mi-plan');
    await elegirPago(tester);
    await pulsar(tester, 'abrir-transfermovil');
    await llega(tester, lector.llega);
    expect(find.text('Llegó el SMS de tu pago'), findsOneWidget);
    await auth.salir();
    await tester.pumpAndSettle();
    expect(lector.pedido, contains('dejar'));
    lector.abierta!.complete((como: RespuestaSms.permitido, texto: sms()));
    await tester.pumpAndSettle();
    expect(await guardado(), isNot(contains('FALSO00000001')));
    expect(find.text('¿Es este tu pago?'), findsNothing);
  });

  testWidgets('sin nada que pagar no se espera ni se ve nada', (tester) async {
    movil(tester);
    final lector = LectorSmsFalso();
    await arrancar(
      tester,
      AuthFalso(conSesion: AuthFalso.yunior),
      perfil: inicio.conductor(),
      lectorSms: lector,
    );
    salirYVolver(tester);
    await tester.pumpAndSettle();
    expect(lector.pedido, isEmpty);
  });

  final finales = <String, void Function(LectorSmsFalso l)>{
    'preguntando': (l) => l.llega(),
    'cuadra': (l) => l.llegaTexto(sms()),
    'revisar': (l) => l.llegaTexto(smsLista),
    'revisar, nada cuadra': (l) =>
        l.llegaTexto(sms(monto: '1400.00', fin: '9999')),
    'no permitió': (l) => l.llega(noPermite),
    'tarde': (l) => l.llega(tarde),
    'falló': (l) => l.llegaTexto(smsFallo),
    'no se entiende': (l) => l.llegaTexto('La Transferencia fue completada.'),
    'otro mensaje': (l) => l.llegaTexto(smsSaldo),
    'la lista, dos iguales': (l) => l.llegaTexto(smsDosIguales),
    'la lista, no está': (l) => l.llegaTexto(smsSinEl),
  };
  for (final MapEntry(key: nombre, value: mandar) in finales.entries) {
    testWidgets('ningún final dice que no pagó, y todos tienen salida: $nombre', (
      tester,
    ) async {
      final lector = LectorSmsFalso();
      await pagando(tester, lector);
      await llega(tester, () => mandar(lector));
      for (final t in tester.widgetList<Text>(find.byType(Text))) {
        expect(
          (t.data ?? '').toLowerCase(),
          isNot(anyOf(contains('no pagaste'), contains('no has pagado'))),
        );
      }
      expect(clave('boton-volver'), findsOneWidget);
    });

    for (final brillo in Brightness.values) {
      for (final escala in [1.4, 2.0]) {
        testWidgets(
          '$nombre en 360 dp, letra al ${(escala * 100).round()} %, ${brillo.name}',
          (tester) async {
            tester.platformDispatcher.platformBrightnessTestValue = brillo;
            addTearDown(
              tester.platformDispatcher.clearPlatformBrightnessTestValue,
            );
            final lector = LectorSmsFalso();
            await pagando(tester, lector, escala: escala);
            await llega(tester, () => mandar(lector));
            expect(tester.takeException(), isNull);
          },
        );
      }
    }
  }

  test('nunca se pide el permiso de leer los SMS', () {
    for (final f in Directory('android/app/src').listSync(recursive: true)) {
      if (f is! File || !f.path.endsWith('AndroidManifest.xml')) continue;
      expect(
        f.readAsStringSync(),
        isNot(matches(RegExp(r'uses-permission[^>]*_SMS"'))),
        reason: f.path,
      );
    }
  });
}
