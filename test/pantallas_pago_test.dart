/// 8B4 · PA1, PA2 y PA4: cada sitio de «Tu pago» y cómo se llega y se vuelve. Todos los datos son inventados.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soliciviajemoto/features/licencia/licencia.dart';
import 'package:soliciviajemoto/features/pago/ayuda_pago_pantalla.dart';
import 'package:soliciviajemoto/features/pago/eleccion_pago.dart';
import 'package:soliciviajemoto/features/pago/en_espera.dart';
import 'package:soliciviajemoto/features/pago/ficha_pago.dart';
import 'package:soliciviajemoto/features/pago/mi_pago.dart';
import 'package:soliciviajemoto/features/pago/pago_guardado.dart';
import 'package:soliciviajemoto/features/pago/vista_pago.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

import 'esperar_sms_test.dart' show smsFallo, smsLista;
import 'falsos.dart' hide guardado;
import 'falsos.dart' as falsos show guardado;
import 'inicio_test.dart' as inicio;
import 'pago_servidor_test.dart' show buscando, porPagar;
import 'pago_test.dart'
    show
        clave,
        elegirPago,
        guardado,
        hastaLaPregunta,
        irYVolver,
        portapapeles,
        pulsar,
        verDatos,
        yaEstaPagado;
import 'pausa_test.dart' show pausa;

const numero = 'FALSO00000001';

/// Pagó 300 de 500: el servidor ya los contó.
final conUnaParte = <String, dynamic>{
  ...porPagar,
  'plan': {'nombre': 'Normal', 'importe': 200, 'moneda': 'CUP', 'dias': 30},
  'partes': {'total': 500, 'pagado': 300, 'falta': 200, 'moneda': 'CUP'},
  'whatsapp': '5350000001',
  'historial': [
    {
      'en': '2027-07-03T16:00:00+00:00',
      'importe': 300,
      'moneda': 'CUP',
      'medio': 'transferencia',
      'parte': true,
    },
  ],
};

/// Su SMS dice otra tarjeta, y el servidor, si eso lo para.
Map<String, dynamic> aOtraTarjeta(String? pausa) => {
  ...buscando([
    {
      'id': 'x1',
      'estado': 'a_mano',
      'numero': numero,
      'no_cuadra': {'tarjeta': '9999'},
      'pausa': ?pausa,
    },
  ]),
  'whatsapp': '5350000001',
  'contactos': [
    {'canal': 'sms', 'dato': '5350000009'},
  ],
};

/// El servidor de verdad, que entiende el id de cada pago. [no]: con qué rechaza los avisos.
class Pago extends PagoFalso {
  new([Map<String, dynamic>? datos]) {
    conId = true;
    this.datos = datos ?? {...porPagar, 'whatsapp': '5350000001'};
    respuesta = {'estado': 'en_revision', 'espera': 'esperando'};
  }

  PostgrestException? no;

  @override
  Future<Map<String, dynamic>> avisarConId(Map<String, dynamic> datos) {
    if (no != null) throw no!;
    return super.avisarConId(datos);
  }
}

const activa = Licencia(
  estado: EstadoLicencia.activa,
  tipo: TipoLicencia.suscripcion,
  dias: 3,
);

void main() {
  Future<void> abrir(
    WidgetTester tester,
    PagoFalso pago, {
    TelefonoPagoFalso? telefono,
    LectorSmsFalso? lector,
    double escala = 1,
    double alto = 780,
    Map<String, Object> memoria = const {},
  }) async {
    movil(tester, alto: alto);
    await arrancar(
      tester,
      AuthFalso(conSesion: AuthFalso.yunior),
      perfil: inicio.conductor(),
      licencia: LicenciaFalsa(pausa('sin_pagar')),
      pago: pago,
      telefonoPago: telefono,
      lectorSms: lector,
      escalaTexto: escala,
      memoria: memoria,
    );
    await pulsar(tester, 'pagar-mi-plan');
  }

  /// La app de cero, con lo que quedó escrito.
  Future<Map<String, Object>> apagar(WidgetTester tester) async {
    final antes = await falsos.guardado();
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    return antes;
  }

  /// Por código, hasta poder transferir.
  Future<void> dentroDelBanco(WidgetTester tester) async {
    await elegirPago(tester, porCodigo: true);
    await pulsar(tester, 'empezar-a-pagar');
    await pulsar(tester, 'marcar');
    await pulsar(tester, 'si-entro');
  }

  group('qué se ve', () {
    final debe = MiPago.desde(porPagar);
    PagoGuardado con(FichaPago f, {bool escrito = true}) => PagoGuardado(
      cargado: true,
      fichas: [f],
      sinEscribir: escrito ? const {} : {f.id},
    );
    FichaPago ficha({
      Set<String> pasos = const {PasoPago.tarjeta, PasoPago.abrir},
      RespuestaPago? respuesta,
      String numero = '',
      bool porMandar = false,
      String? negado,
      ServidorPago servidor = ServidorPago.nada,
    }) => FichaPago(
      id: 'p1',
      orden: 1,
      pasos: pasos,
      respuesta: respuesta,
      numero: numero,
      porMandar: porMandar,
      negado: negado,
      servidor: servidor,
    );

    test('por dónde iba, también sin internet', () {
      VistaPago ver(FichaPago f, {MiPago? pago, bool escrito = true}) =>
          vistaPago(pago: pago, guardado: con(f, escrito: escrito), sinRed: true);
      expect(ver(ficha()), VistaPago.pregunta);
      expect(ver(ficha(respuesta: RespuestaPago.noSe)), VistaPago.pregunta);
      expect(ver(ficha(numero: numero)), VistaPago.revisar);
      expect(
        ver(ficha(respuesta: RespuestaPago.si, porMandar: true)),
        VistaPago.guardado,
      );
      expect(
        ver(
          ficha(respuesta: RespuestaPago.si, porMandar: true),
          escrito: false,
        ),
        VistaPago.noGuardado,
      );
      expect(
        ver(ficha(respuesta: RespuestaPago.si, negado: '22023')),
        VistaPago.negado,
      );
      expect(ver(ficha(servidor: ServidorPago.loTiene)), VistaPago.esperando);
      // Solo copió la tarjeta: sigue copiando, y sin tenerla hace falta internet.
      final copiando = ficha(pasos: {PasoPago.tarjeta});
      expect(ver(copiando, pago: debe), VistaPago.copiar);
      expect(ver(copiando), VistaPago.sinRed);
      expect(
        ver(ficha(pasos: {PasoPago.codigoEntrar}), pago: debe),
        VistaPago.banco,
      );
      // Con su banco y su forma, a su paso.
      VistaPago sabiendo(FichaPago f, FormaPago? forma) => vistaPago(
        pago: debe,
        guardado: con(f),
        entrada: VistaPago.resumen,
        forma: forma,
      );
      expect(sabiendo(copiando, FormaPago.app), VistaPago.paso);
      expect(sabiendo(copiando, FormaPago.codigo), VistaPago.codigo);
      expect(
        sabiendo(ficha(pasos: {PasoPago.codigoEntrar}), null),
        VistaPago.codigo,
      );
      expect(
        sabiendo(ficha(pasos: {PasoPago.otroTelefono}), FormaPago.app),
        VistaPago.otroTelefono,
      );
    });

    test('por código, en qué tramo está', () {
      TramoCodigo tramo(
        Set<String> hechos, {
        bool hayEntrar = true,
        bool dentro = false,
      }) => tramoCodigo(hechos, hayEntrar: hayEntrar, dentro: dentro);
      expect(tramo({}), TramoCodigo.entrar);
      expect(tramo({}, hayEntrar: false), TramoCodigo.transferir);
      expect(tramo({PasoPago.codigoEntrar}), TramoCodigo.entraste);
      expect(
        tramo({PasoPago.codigoDentro}, dentro: true),
        TramoCodigo.transferir,
      );
      // Entró, pero no acaba de decirlo: el banco lo saca solo.
      expect(tramo({PasoPago.codigoDentro}), TramoCodigo.entraste);
      expect(tramo({PasoPago.codigoTransferir}), TramoCodigo.entraste);
      expect(
        tramo({PasoPago.codigoTransferir}, hayEntrar: false),
        TramoCodigo.transferir,
      );
    });

    test('con un pago en el servidor nunca se vuelve a pagar', () {
      final guardado = con(ficha(servidor: ServidorPago.loTiene));
      for (final a in [
        ...VistaPago.values.where((v) => v.pagando),
        VistaPago.pregunta,
      ]) {
        expect(
          vistaPago(pago: debe, guardado: guardado, elegida: a),
          VistaPago.esperando,
        );
      }
    });

    test('sin nada empezado', () {
      VistaPago ver(MiPago? p, {bool cargando = false, bool red = true}) =>
          vistaPago(
            pago: p,
            guardado: const PagoGuardado(cargado: true),
            cargando: cargando,
            sinRed: !red,
          );
      expect(ver(debe), VistaPago.banco);
      expect(ver(null, cargando: true), VistaPago.cargando);
      expect(ver(null, red: false), VistaPago.sinRed);
      expect(ver(const MiPago(gratis: true)), VistaPago.gratis);
      expect(ver(const MiPago()), VistaPago.noToca);
      expect(ver(const MiPago(debe: true)), VistaPago.sinCobro);
      expect(ver(const MiPago(debe: true), red: false), VistaPago.sinRed);
      expect(ver(const MiPago(estado: 'rechazado')), VistaPago.rechazado);
    });
  });

  testWidgets('«Sí»: lo sabe el servidor y puede seguir trabajando', (
    tester,
  ) async {
    portapapeles(tester);
    final pago = Pago();
    await abrir(tester, pago);
    await hastaLaPregunta(tester);
    expect(clave('sigues-trabajando'), findsOneWidget);
    await pulsar(tester, 'si-pague');
    expect(pago.conIds.single['p_respuesta'], 'si');
    expect(pago.conIds.single['p_tarjeta'], 'tarjeta-1');
    expect(find.textContaining('Sigue trabajando'), findsOneWidget);
    expect(clave('sms-obligatorio'), findsOneWidget);
    expect(clave('pegar-sms'), findsOneWidget);
    expect(clave('buscar-pago'), findsOneWidget);
    expect(clave('abrir-transfermovil'), findsNothing);
    await pulsar(tester, 'ver-solicitudes');
    expect(clave('estado-pago'), findsNothing);
  });

  testWidgets('a quien ya le rechazaron uno no se le promete trabajar', (
    tester,
  ) async {
    portapapeles(tester, hay: numero);
    final pago = Pago()
      ..respuesta = {'estado': 'rechazado', 'motivo': 'Motivo inventado'};
    await abrir(tester, pago);
    await yaEstaPagado(tester);
    await pulsar(tester, 'pegar-sms');
    await pulsar(tester, 'sms-es-mio');
    expect(find.text('No pudimos confirmarlo'), findsOneWidget);
    await pulsar(tester, 'pagar-tras-rechazo');
    await hastaLaPregunta(tester);
    expect(find.text('¿Ya pagaste?'), findsOneWidget);
    expect(clave('sigues-trabajando'), findsNothing);
  });

  testWidgets('«Todavía no»: no cierra nada, y sigue lo copiado y la espera', (
    tester,
  ) async {
    portapapeles(tester);
    final pago = Pago();
    final lector = LectorSmsFalso();
    await abrir(tester, pago, lector: lector);
    await hastaLaPregunta(tester);
    expect(find.textContaining('Todavía no'), findsOneWidget);
    expect(clave('pegar-sms'), findsOneWidget);
    await pulsar(tester, 'todavia-no');
    expect(pago.conIds, isEmpty);
    expect(lector.viva, isTrue);
    expect(lector.pedido, isNot(contains('dejar')));
    // En su paso, con todo lo de antes hecho.
    expect(clave('asi-se-rellena'), findsOneWidget);
    expect(find.text('Mira bien y acepta'), findsWidgets);
    expect(find.textContaining('Esperando tu SMS'), findsOneWidget);
    expect(clave('pegar-sms'), findsOneWidget);
    // Sale otra vez, y ahora sí.
    await pulsar(tester, 'abrir-transfermovil');
    await irYVolver(tester);
    await pulsar(tester, 'si-pague');
    expect(pago.conIds.single['p_id'], 'p1');
  });

  testWidgets('«Todavía no» sin internet ni tarjeta: sale de la pregunta', (
    tester,
  ) async {
    portapapeles(tester);
    final pago = Pago();
    await abrir(tester, pago);
    await hastaLaPregunta(tester);
    final memoria = await apagar(tester);
    memoria.removeWhere((k, _) => k.contains('tarjeta'));
    pago.sinRed = true;
    await abrir(tester, pago, memoria: memoria);
    await pulsar(tester, 'todavia-no');
    expect(clave('reintentar-pago'), findsOneWidget);
    expect(pago.conIds, isEmpty);
    pago.sinRed = false;
    await pulsar(tester, 'reintentar-pago');
    expect(clave('asi-se-rellena'), findsOneWidget);
  });

  testWidgets('de otro día, «No pagué» lo cierra y no le enseña dónde pagar', (
    tester,
  ) async {
    portapapeles(tester);
    final pago = Pago()..respuesta = {'estado': 'cerrado'};
    await abrir(tester, pago);
    await hastaLaPregunta(tester);
    await tester.pump(const Duration(hours: 13));
    await tester.pumpAndSettle();
    await irYVolver(tester);
    await pulsar(tester, 'no-pague');
    await pulsar(tester, 'confirmar-si');
    expect(pago.conIds.single['p_respuesta'], 'no');
    expect(find.text('Pago cerrado'), findsOneWidget);
    expect(clave('asi-se-rellena'), findsNothing);
    expect(clave('abrir-transfermovil'), findsNothing);
  });

  testWidgets('«No sé»: el servidor lo busca y nadie le dice que pague', (
    tester,
  ) async {
    portapapeles(tester);
    final pago = Pago();
    await abrir(tester, pago);
    await hastaLaPregunta(tester);
    pago.datos = buscando([
      {'id': 'p1', 'estado': 'esperando'},
    ]);
    await pulsar(tester, 'no-se');
    expect(pago.conIds.single['p_respuesta'], 'no_se');
    expect(find.textContaining('No pagues otra vez todavía'), findsOneWidget);
    expect(find.textContaining('seguir trabajando'), findsOneWidget);
    expect(clave('sin-mandar'), findsNothing);
    expect(clave('pasos-buscar'), findsOneWidget);
  });

  testWidgets('se apaga con Transfermóvil abierta: al volver, la pregunta, y '
      'sin internet también', (tester) async {
    portapapeles(tester);
    final pago = Pago();
    await abrir(tester, pago);
    await elegirPago(tester);
    await pulsar(tester, 'abrir-transfermovil');
    // Le faltan pasos: vuelve al suyo y no se le pregunta.
    await irYVolver(tester);
    expect(clave('asi-se-rellena'), findsOneWidget);
    final memoria = await apagar(tester);
    pago.sinRed = true;
    await abrir(tester, pago, memoria: memoria);
    expect(find.text('¿Ya pagaste?'), findsOneWidget);
    await pulsar(tester, 'no-se');
    // PA5 también sin internet: lo primero es que no pague otra vez.
    expect(find.textContaining('No pagues otra vez todavía'), findsOneWidget);
    expect(clave('sin-mandar'), findsOneWidget);
    pago
      ..sinRed = false
      ..datos = buscando([
        {'id': 'p1', 'estado': 'esperando'},
      ]);
    await pulsar(tester, 'mandar-ahora');
    expect(pago.conIds.single['p_respuesta'], 'no_se');
    expect(find.textContaining('No pagues otra vez todavía'), findsOneWidget);
    expect(clave('sin-mandar'), findsNothing);
  });

  testWidgets('se apaga copiando: vuelve a los datos con lo copiado marcado', (
    tester,
  ) async {
    portapapeles(tester);
    await abrir(tester, Pago());
    await verDatos(tester);
    await pulsar(tester, 'copiar-tarjeta');
    final memoria = await apagar(tester);
    await abrir(tester, Pago(), memoria: memoria);
    // No eligió banco: vuelve a los datos sueltos.
    expect(clave('datos-para-copiar'), findsOneWidget);
    expect(find.text('500'), findsOneWidget);
  });

  testWidgets('por código: banco, entrar, transferir y la misma pregunta', (
    tester,
  ) async {
    portapapeles(tester);
    final telefono = TelefonoPagoFalso();
    final lector = LectorSmsFalso();
    final pago = Pago();
    await abrir(tester, pago, telefono: telefono, lector: lector);
    await elegirPago(tester, banco: 'BANDEC', porCodigo: true);
    expect(find.textContaining('Transfermóvil'), findsNothing);
    await pulsar(tester, 'empezar-a-pagar');
    await pulsar(tester, 'marcar');
    expect(telefono.marcados, ['*444*40*02#']);
    // Se espera el SMS desde antes de marcar.
    expect(lector.clave, 'u1/p1');
    await irYVolver(tester);
    expect(find.text('¿Entraste en tu banco?'), findsOneWidget);

    // Se apaga: vuelve al mismo sitio.
    final memoria = await apagar(tester);
    await abrir(tester, pago, telefono: telefono, memoria: memoria);
    expect(find.text('¿Entraste en tu banco?'), findsOneWidget);
    await pulsar(tester, 'no-entro');
    await pulsar(tester, 'marcar');
    expect(telefono.marcados, ['*444*40*02#', '*444*40*02#']);
    await pulsar(tester, 'si-entro');
    expect(clave('no-lo-repitas'), findsNothing);
    await pulsar(tester, 'marcar');
    expect(telefono.marcados.last, '*444*45#');
    await irYVolver(tester);
    expect(find.text('¿Ya pagaste?'), findsOneWidget);
    await pulsar(tester, 'si-pague');
    await pulsar(tester, 'marcar-salir');
    expect(telefono.marcados.last, '*444*70#');
    expect(clave('marcar-salir'), findsNothing);
    expect(clave('estado-pago'), findsOneWidget);
  });

  testWidgets('si no se abre el teléfono, el código se ve para marcarlo', (
    tester,
  ) async {
    final telefono = TelefonoPagoFalso()..marcador = false;
    await abrir(tester, Pago(), telefono: telefono);
    await elegirPago(tester, porCodigo: true);
    await pulsar(tester, 'empezar-a-pagar');
    await pulsar(tester, 'marcar');
    expect(find.textContaining('Marca tú *444*40*01#'), findsOneWidget);
  });

  testWidgets('sin códigos no se ofrece pagar por código', (tester) async {
    await abrir(tester, Pago({...porPagar}..remove('codigos')));
    await elegirPago(tester);
    expect(clave('abrir-transfermovil'), findsOneWidget);
    expect(clave('pagar-por-codigo'), findsNothing);
  });

  testWidgets('un código raro no llega al marcador', (tester) async {
    await abrir(
      tester,
      Pago({
        ...porPagar,
        'codigos': {'entrar': '*444*40*XX#', 'transferir': 'tel:50000000'},
      }),
    );
    await pulsar(tester, 'banco-BPA');
    expect(clave('pagar-por-codigo'), findsNothing);
  });

  testWidgets('pagar a otro banco: cambia la tarjeta y se avisa de esa', (
    tester,
  ) async {
    final copiado = portapapeles(tester);
    final pago = Pago();
    await abrir(tester, pago);
    await elegirPago(tester);
    await pulsar(tester, 'abrir-transfermovil');
    await irYVolver(tester);
    await pulsar(tester, 'ver-pasos');
    await pulsar(tester, 'otras-formas');
    await pulsar(tester, 'otro-banco');
    await pulsar(tester, 'tarjeta-4444');
    expect(find.text('0000 1111 2222 4444'), findsOneWidget);
    await hastaLaPregunta(tester);
    expect(copiado, [
      '0000111122223333',
      '0000111122224444',
      '500',
      '50000001',
    ]);
    await pulsar(tester, 'si-pague');
    expect(pago.conIds.single['p_tarjeta'], 'tarjeta-2');
  });

  testWidgets('la tarjeta cambió mientras pagaba: se le dice', (tester) async {
    portapapeles(tester);
    final pago = Pago();
    await abrir(tester, pago);
    await verDatos(tester);
    await pulsar(tester, 'copiar-tarjeta');
    final memoria = await apagar(tester);
    pago.datos = {
      ...porPagar,
      'cobro': {'id': 'tarjeta-9', 'tarjeta': '0000111122225555'},
      'tarjetas': <Object>[],
    };
    await abrir(tester, pago, memoria: memoria);
    expect(clave('tarjeta-cambio'), findsOneWidget);
    // La nueva está sin copiar.
    expect(find.text('0000 1111 2222 5555'), findsOneWidget);
    await pulsar(tester, 'pague-a-la-de-antes');
    expect(find.text('¿Ya pagaste?'), findsOneWidget);
  });

  testWidgets('avisado y sin SMS: se busca en sus últimas operaciones', (
    tester,
  ) async {
    portapapeles(tester);
    final telefono = TelefonoPagoFalso();
    final lector = LectorSmsFalso();
    final pago = Pago();
    await abrir(tester, pago, telefono: telefono, lector: lector);
    await hastaLaPregunta(tester);
    await pulsar(tester, 'si-pague');
    // El servidor ya no manda los códigos, y siguen haciendo falta.
    pago.datos = buscando([
      {'id': 'p1', 'estado': 'esperando'},
    ]);
    await pulsar(tester, 'comprobar-pago');
    await pulsar(tester, 'buscar-pago');
    // Pagó por Transfermóvil: se busca allí, y por código si quiere.
    expect(clave('abrir-transfermovil'), findsOneWidget);
    await pulsar(tester, 'buscar-otra-forma');
    await pulsar(tester, 'entrar-a-buscar');
    await pulsar(tester, 'marcar');
    expect(telefono.marcados, ['*444*40*01#', '*444*48#']);
    expect(clave('lista-pedida'), findsOneWidget);
    expect(lector.clave, 'u1/p1');
    lector.llegaTexto(smsLista);
    await tester.pumpAndSettle();
    await pulsar(tester, 'sms-es-mio');
    expect(pago.conIds.last['p_numero'], numero);
    expect(pago.conIds.last['p_origen'], 'lista');
    expect(pago.conIds.last['p_id'], pago.conIds.first['p_id']);
    expect(find.text('Tu pago quedó registrado'), findsOneWidget);
    expect(await guardado(), isNot(contains('FALSO00000005')));
  });

  testWidgets('pegado que no sirve: dice por qué y no se manda', (
    tester,
  ) async {
    portapapeles(tester);
    final pago = Pago();
    await abrir(tester, pago);
    await yaEstaPagado(tester);
    await pulsar(tester, 'pegar-sms');
    expect(find.textContaining('No hay nada copiado'), findsOneWidget);
    Future<void> poner(String texto) async {
      await tester.ensureVisible(clave('numero-transaccion'));
      await tester.enterText(clave('numero-transaccion'), texto);
      await tester.pumpAndSettle();
    }

    await poner(smsFallo);
    expect(find.textContaining('no se cobró'), findsOneWidget);
    await poner('0000111122223333');
    expect(clave('numero-transaccion'), findsOneWidget);
    expect(find.textContaining('Eso es la tarjeta'), findsOneWidget);
    // Tecla a tecla también, y no se queda apuntado.
    for (var i = 1; i <= 8; i++) {
      await poner('50000000'.substring(0, i));
    }
    await pulsar(tester, 'revisar-numero');
    expect(find.textContaining('Eso es la tarjeta'), findsOneWidget);
    expect(await guardado(), isNot(contains('"numero":"50000000"')));
    await poner('FALSO');
    await pulsar(tester, 'revisar-numero');
    expect(find.textContaining('no está completo'), findsOneWidget);
    expect(pago.conIds, isEmpty);
  });

  testWidgets('el servidor no lo acepta: se explica y se manda otra vez', (
    tester,
  ) async {
    portapapeles(tester, hay: numero);
    final pago = Pago()
      ..no = const PostgrestException(
        message: 'inventado',
        code: 'PT409',
        details: 'avisos_abiertos',
      );
    await abrir(tester, pago);
    await yaEstaPagado(tester);
    await pulsar(tester, 'pegar-sms');
    await pulsar(tester, 'sms-es-mio');
    expect(find.text('Tu aviso no salió todavía'), findsOneWidget);
    expect(find.textContaining('varios pagos tuyos'), findsOneWidget);
    expect(find.text(numero), findsOneWidget);
    pago.no = null;
    await pulsar(tester, 'mandar-otra-vez');
    expect(pago.conIds.single['p_numero'], numero);
    expect(find.text('Tu pago quedó registrado'), findsOneWidget);
  });

  for (final (paso, titulo) in [
    ('encontrado', 'Tu pago llegó'),
    ('a_mano', 'Sigue trabajando'),
  ]) {
    testWidgets('en el servidor, $paso', (tester) async {
      await abrir(
        tester,
        Pago(
          buscando([
            {'id': 'x1', 'estado': paso, 'numero': numero},
          ]),
        ),
      );
      expect(find.text(titulo), findsOneWidget);
      expect(find.text(numero), findsOneWidget);
      expect(clave('elegir-banco'), findsNothing);
    });
  }

  for (final (noCuadra, dice, importe) in [
    (
      {'importe': 300},
      'Faltan 200 CUP',
      '300 CUP',
    ),
    (
      {'importe': 650.5},
      'Pagaste 150.5 CUP de más',
      '650.5 CUP',
    ),
    (
      {'importe': 500, 'moneda': 'USD'},
      'Pagaste en otra moneda',
      '500 USD',
    ),
    (
      {'tarjeta': '9999'},
      'Ese pago fue a otra tarjeta',
      '500 CUP',
    ),
  ]) {
    testWidgets('sin haber leído su SMS, el servidor dice: $dice', (
      tester,
    ) async {
      await abrir(
        tester,
        Pago(
          buscando([
            {
              'id': 'x1',
              'estado': 'a_mano',
              'numero': numero,
              'importe': 500,
              'moneda': 'CUP',
              'no_cuadra': noCuadra,
            },
          ]),
        ),
      );
      expect(find.text(dice), findsOneWidget);
      expect(find.text(importe), findsOneWidget);
      expect(find.text(numero), findsOneWidget);
      expect(
        find.textContaining(
          noCuadra['importe'] == 300 ? 'No mandes' : 'No pagues otra vez',
        ),
        findsOneWidget,
      );
      expect(clave('empezar-a-pagar'), findsNothing);
    });
  }

  testWidgets('fue a otra tarjeta: lo primero es pedir ayuda', (tester) async {
    await abrir(
      tester,
      Pago({
        ...buscando([
          {
            'id': 'x1',
            'estado': 'a_mano',
            'numero': numero,
            'no_cuadra': {'tarjeta': '9999'},
          },
        ]),
        'contactos': [
          {'canal': 'sms', 'dato': '5350000009'},
        ],
      }),
    );
    expect(find.text('No nos llegó a nosotros.'), findsOneWidget);
    expect(find.text('termina en 9999'), findsOneWidget);
    await pulsar(tester, 'pedir-ayuda');
    expect(find.byType(AyudaPagoPantalla), findsOneWidget);
  });

  testWidgets('mientras es gratis no hay nada que pagar', (tester) async {
    await abrir(tester, Pago({'gratis': true}));
    expect(find.text('Ahora es gratis'), findsOneWidget);
    expect(clave('paso-pago'), findsNothing);
    expect(clave('elegir-banco'), findsNothing);
  });

  testWidgets('escribe por WhatsApp sin mandar la tarjeta', (tester) async {
    portapapeles(tester);
    final telefono = TelefonoPagoFalso();
    await abrir(tester, Pago(), telefono: telefono);
    await hastaLaPregunta(tester);
    await pulsar(tester, 'si-pague');
    await pulsar(tester, 'pedir-ayuda');
    expect(telefono.mensajes.single, startsWith('5350000001 Hola.'));
    expect(telefono.mensajes.single, isNot(contains('3333')));
    expect(clave('dicho-whatsapp'), findsOneWidget);
  });

  testWidgets('entra otra cuenta: no ve nada del pago de la anterior', (
    tester,
  ) async {
    portapapeles(tester);
    movil(tester);
    final auth = AuthFalso(conSesion: AuthFalso.yunior);
    await arrancar(
      tester,
      auth,
      perfil: inicio.conductor(),
      licencia: LicenciaFalsa(pausa('sin_pagar')),
      pago: Pago(),
    );
    await pulsar(tester, 'pagar-mi-plan');
    await elegirPago(tester);
    await auth.salir();
    await tester.pumpAndSettle();
    expect(find.textContaining('0000 1111 2222'), findsNothing);
    expect(await guardado(), isNot(contains('0000111122223333')));
  });

  test('avisar solo promete trabajar si es verdad', () {
    const nada = PagoGuardado(cargado: true);
    expect(nada.trabajaSiAvisa(null), isFalse);
    expect(nada.trabajaSiAvisa(activa), isTrue);
    expect(nada.trabajaSiAvisa(pausa('sin_pagar')), isTrue);
    expect(nada.trabajaSiAvisa(pausa('bloqueado')), isFalse);
    const rechazada = PagoGuardado(
      cargado: true,
      fichas: [FichaPago(id: 'p1', orden: 1, tuvoRechazo: true)],
    );
    expect(rechazada.trabajaSiAvisa(pausa('sin_pagar')), isFalse);
    // Y con el pago ya en el servidor, igual.
    const conEspera = PagoGuardado(
      cargado: true,
      fichas: [
        FichaPago(
          id: 'p1',
          orden: 1,
          servidor: ServidorPago.loTiene,
          espera: EnEspera(PasoEspera.esperando),
        ),
      ],
    );
    expect(conEspera.sigueTrabajando(pausa('sin_pagar')), isTrue);
  });

  final sitios = <String, Future<void> Function(WidgetTester tester, Pago p)>{
    'banco': (t, p) async {},
    'forma': (t, p) => pulsar(t, 'banco-BPA'),
    for (final banco in ['BPA', 'BANDEC', 'METROPOLITANO', 'OTRO'])
      'esto vas a hacer, $banco': (t, p) => elegirPago(t, banco: banco),
    'un paso': (t, p) async {
      await elegirPago(t);
      await pulsar(t, 'abrir-transfermovil');
      await irYVolver(t);
    },
    'otras formas': (t, p) => pulsar(t, 'otras-formas'),
    'copiar los datos': (t, p) => verDatos(t),
    'otra tarjeta nuestra': (t, p) async {
      await pulsar(t, 'otras-formas');
      await pulsar(t, 'otro-banco');
    },
    'por código, esto vas a hacer': (t, p) => elegirPago(t, porCodigo: true),
    'por código, entrar': (t, p) async {
      await elegirPago(t, porCodigo: true);
      await pulsar(t, 'empezar-a-pagar');
    },
    'por código, ¿entraste?': (t, p) async {
      await elegirPago(t, porCodigo: true);
      await pulsar(t, 'empezar-a-pagar');
      await pulsar(t, 'marcar');
    },
    'por código, transferir': (t, p) => dentroDelBanco(t),
    'por código, transferir otra vez': (t, p) async {
      await dentroDelBanco(t);
      await pulsar(t, 'marcar');
    },
    'por código, registrado': (t, p) async {
      await dentroDelBanco(t);
      await pulsar(t, 'marcar');
      await irYVolver(t);
      await pulsar(t, 'si-pague');
      expect(clave('marcar-salir'), findsOneWidget);
    },
    'pregunta': (t, p) => hastaLaPregunta(t),
    'avisado': (t, p) async {
      await hastaLaPregunta(t);
      await pulsar(t, 'si-pague');
    },
    'buscar': (t, p) async {
      await hastaLaPregunta(t);
      await pulsar(t, 'si-pague');
      await pulsar(t, 'buscar-pago');
      await pulsar(t, 'buscar-otra-forma');
      await pulsar(t, 'entrar-a-buscar');
      await pulsar(t, 'marcar');
    },
    'pegar': (t, p) => yaEstaPagado(t),
    'escrito y mal': (t, p) async {
      await yaEstaPagado(t);
      await pulsar(t, 'escribir-numero');
      await t.enterText(clave('numero-transaccion'), 'FALSO');
      await t.pumpAndSettle();
      await pulsar(t, 'revisar-numero');
    },
    'guardado': (t, p) async {
      await hastaLaPregunta(t);
      p.sinRed = true;
      await pulsar(t, 'si-pague');
    },
    'no sé': (t, p) async {
      await hastaLaPregunta(t);
      await pulsar(t, 'no-se');
    },
    'no puedo ahora, sin internet': (t, p) async {
      await hastaLaPregunta(t);
      p.sinRed = true;
      await pulsar(t, 'no-se');
      await pulsar(t, 'ahora-no');
    },
    'mis pagos': (t, p) async {
      await hastaLaPregunta(t);
      p
        ..datos = buscando([
          {'id': 'x1', 'estado': 'esperando'},
        ])
        ..paginas[null] = {
          'filas': [
            {
              'id': 'x1',
              'aviso': 1021,
              'estado': 'rechazado',
              'motivo': 'Motivo inventado',
              'importe': 500,
              'moneda': 'CUP',
              'en': '2027-06-01T16:00:00+00:00',
            },
            {'id': 'x2', 'aviso': 1020, 'estado': 'confirmado', 'importe': 500},
          ],
        };
      await pulsar(t, 'si-pague');
      await pulsar(t, 'comprobar-pago');
      await pulsar(t, 'ver-mis-pagos');
      expect(find.text('No pudimos confirmarlo'), findsOneWidget);
    },
    'salir con un pago sin mandar': (t, p) async {
      await hastaLaPregunta(t);
      p.sinRed = true;
      await pulsar(t, 'si-pague');
      await pulsar(t, 'boton-volver');
      await pulsar(t, 'salir-pausa');
      await pulsar(t, 'mandar-y-salir');
      expect(clave('salir-no-salio'), findsOneWidget);
    },
    'negado': (t, p) async {
      p.no = const PostgrestException(message: 'Inventado', code: '22023');
      await hastaLaPregunta(t);
      await pulsar(t, 'si-pague');
    },
    'llegó una parte': (t, p) async {
      await pulsar(t, 'boton-volver');
      p.datos = conUnaParte;
      await pulsar(t, 'pagar-mi-plan');
      expect(clave('partes-pago'), findsOneWidget);
    },
    for (final pausa in ['ya', 'al_vencer'])
      'a otra tarjeta, pausa $pausa': (t, p) async {
        await pulsar(t, 'boton-volver');
        p.datos = aOtraTarjeta(pausa);
        await pulsar(t, 'pagar-mi-plan');
        expect(clave('no-cuadra-otraTarjeta'), findsOneWidget);
      },
    'avisado y en pausa': (t, p) async {
      p.respuesta = {
        'estado': 'en_revision',
        'espera': 'esperando',
        'pausa': 'ya',
      };
      await hastaLaPregunta(t);
      await pulsar(t, 'si-pague');
      expect(find.text('Tu cuenta está en pausa'), findsOneWidget);
    },
    'rechazado': (t, p) async {
      p.respuesta = {'estado': 'rechazado', 'motivo': 'Motivo inventado'};
      await hastaLaPregunta(t);
      await pulsar(t, 'si-pague');
    },
    'confirmado': (t, p) async {
      p.respuesta = {
        'estado': 'confirmado',
        'hasta': '2027-08-01T16:00:00+00:00',
      };
      await hastaLaPregunta(t);
      await pulsar(t, 'si-pague');
    },
    'sin internet': (t, p) async {
      await pulsar(t, 'boton-volver');
      p.sinRed = true;
      await pulsar(t, 'pagar-mi-plan');
      expect(clave('tarjeta-vista'), findsOneWidget);
    },
    'sin internet, por código': (t, p) async {
      await pulsar(t, 'boton-volver');
      p.sinRed = true;
      await pulsar(t, 'pagar-mi-plan');
      await dentroDelBanco(t);
      expect(clave('tarjeta-vista'), findsOneWidget);
    },
    'desde otro teléfono': (t, p) async {
      await pulsar(t, 'otras-formas');
      await pulsar(t, 'pagar-desde-otro');
      expect(clave('qr-pago'), findsOneWidget);
    },
    'pagó otra persona': (t, p) async {
      await pulsar(t, 'otras-formas');
      await pulsar(t, 'pagar-desde-otro');
      await pulsar(t, 'ya-esta-pagado');
      await pulsar(t, 'no-lo-tengo');
      await pulsar(t, 'si-pague');
    },
    'pago cerrado': (t, p) async {
      await hastaLaPregunta(t);
      await pulsar(t, 'no-pague');
      await pulsar(t, 'confirmar-si');
      expect(find.text('Pago cerrado'), findsOneWidget);
    },
    '¿sigues dentro?': (t, p) async {
      await dentroDelBanco(t);
      await pulsar(t, 'boton-volver');
      await pulsar(t, 'empezar-a-pagar');
      expect(find.text('¿Sigues dentro de tu banco?'), findsOneWidget);
    },
  };
  for (final MapEntry(key: nombre, value: ir) in sitios.entries) {
    for (final brillo in Brightness.values) {
      for (final escala in [1.4, 2.0]) {
        testWidgets(
          '$nombre en 360 dp, letra al ${(escala * 100).round()} %, ${brillo.name}',
          (tester) async {
            portapapeles(tester);
            tester.platformDispatcher.platformBrightnessTestValue = brillo;
            addTearDown(
              tester.platformDispatcher.clearPlatformBrightnessTestValue,
            );
            final semantica = tester.ensureSemantics();
            final pago = Pago();
            await abrir(tester, pago, escala: escala, alto: 640);
            await ir(tester, pago);
            expect(tester.takeException(), isNull);
            await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
            await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
            for (final t in tester.widgetList<Text>(find.byType(Text))) {
              expect(
                (t.data ?? '').toLowerCase(),
                isNot(anyOf(contains('no pagaste'), contains('paga otra vez'))),
              );
            }
            semantica.dispose();
          },
        );
      }
    }
  }

  const rebajado = <String, dynamic>{
    'nombre': 'Normal',
    'importe': 450,
    'moneda': 'CUP',
    'dias': 30,
    'descuento': {'por': 'invitados', 'porciento': 10, 'antes': 500},
  };
  const frase = 'Antes 500 CUP, con 10 % de descuento por invitar: son 450 CUP.';

  test('la rebaja: se paga «importe», un «por» nuevo es un descuento sin más y lo guardado la conserva', () {
    final plan = MiPago.desde(MiPago.sinTarjeta({'plan': rebajado})).plan!;
    expect((plan.importe, plan.rebaja), (450, frase));
    expect(
      Plan.desde({
        ...rebajado,
        'descuento': {'por': 'otro', 'porciento': 5, 'antes': 500},
      })!.rebaja,
      'Antes 500 CUP, con 5 % de descuento: son 450 CUP.',
    );
    expect(
      Plan.desde({
        ...rebajado,
        'descuento': {'por': 'nivel', 'porciento': 5, 'antes': 500},
      })!.rebaja,
      'Antes 500 CUP, con 5 % de descuento por tu nivel: son 450 CUP.',
    );
    expect(MiPago.desde(porPagar).plan!.rebaja, isNull);
  });

  for (final escala in [1.4, 2.0]) {
    testWidgets('con descuento se ve qué transferir, con red y sin ella, al ${(escala * 100).round()} %', (
      tester,
    ) async {
      portapapeles(tester);
      final pago = Pago({...porPagar, 'plan': rebajado});
      await abrir(tester, pago, escala: escala, alto: 2400);
      expect(find.text(frase), findsOneWidget);
      await pulsar(tester, 'otras-formas');
      await pulsar(tester, 'pagar-desde-otro');
      expect(find.text('450 CUP'), findsOneWidget);
      await pulsar(tester, 'boton-volver');
      await pulsar(tester, 'boton-volver');
      await elegirPago(tester);
      expect(find.text('450 CUP'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('la tarjeta guardada conserva el descuento, al ${(escala * 100).round()} %', (
      tester,
    ) async {
      final pago = Pago({...porPagar, 'plan': rebajado});
      await abrir(tester, pago, escala: escala, alto: 2400);
      await pulsar(tester, 'boton-volver');
      pago.sinRed = true;
      await pulsar(tester, 'pagar-mi-plan');
      expect(clave('tarjeta-vista'), findsOneWidget);
      expect(find.text(frase), findsOneWidget);
      await dentroDelBanco(tester);
      expect(find.text('450'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
