/// L21 · Un pago a medias no se pierde si se cierra la app o se apaga el teléfono: qué queda y qué se ve al volver. Lo que hace
/// Android sin abrir la app (`RecordatorioPago.kt`, `EsperaSms.kt`) solo se ve en un teléfono. Todo inventado.
@Timeout(Duration(seconds: 60))
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soliciviajemoto/features/pago/aviso_pasos.dart';
import 'package:soliciviajemoto/features/pago/lector_sms.dart';
import 'package:soliciviajemoto/features/pago/pagar_pantalla.dart';

import 'esperar_sms_test.dart' show PagoQueLoApunta, sms, tarde;
import 'falsos.dart' hide guardado;
import 'falsos.dart' as falsos show guardado;
import 'inicio_test.dart' as inicio;
import 'pago_test.dart' show clave, elegirPago, portapapeles, pulsar, seVe;
import 'pausa_test.dart' show pausa;

/// Lo que va tocando en los avisos.
class _Toques extends SinAvisoDePasos {
  final _salen = StreamController<String>.broadcast();

  @override
  Stream<String> get toques => _salen.stream;
}

/// Tocó el recordatorio del pago a medias.
class _TocoElRecordatorio extends SinAvisoDePasos {
  @override
  Stream<String> get toques => Stream.value('abrir_pago');
}

void main() {
  late PagoFalso pago;
  late LectorSmsFalso lector;
  late TelefonoPagoFalso telefono;

  setUp(() {
    pago = PagoQueLoApunta();
    lector = LectorSmsFalso();
    telefono = TelefonoPagoFalso();
  });

  /// Solo la app, sin entrar en el pago.
  Future<void> abrir(
    WidgetTester tester, {
    Map<String, Object> memoria = const {},
    AvisoDePasos? aviso,
    AuthFalso? auth,
  }) async {
    movil(tester);
    await arrancar(
      tester,
      auth ?? AuthFalso(conSesion: AuthFalso.yunior),
      perfil: inicio.conductor(),
      licencia: LicenciaFalsa(pausa('sin_pagar')),
      pago: pago,
      telefonoPago: telefono,
      lectorSms: lector,
      avisoPasos: aviso,
      memoria: memoria,
    );
  }

  /// Salió a pagar con Transfermóvil y ahí se apagó.
  Future<Map<String, Object>> apagadoPagando(WidgetTester tester) async {
    portapapeles(tester);
    await abrir(tester);
    await pulsar(tester, 'pagar-mi-plan');
    await elegirPago(tester);
    await pulsar(tester, 'abrir-transfermovil');
    return await _apagar(tester);
  }

  testWidgets('toca el recordatorio: se abre su pago, con la pregunta y sin '
      'mandar nada', (tester) async {
    final memoria = await apagadoPagando(tester);
    await abrir(tester, memoria: memoria, aviso: _TocoElRecordatorio());
    expect(find.text('¿Ya pagaste?'), findsOneWidget);
    expect(seVe('abrir-transfermovil'), isFalse);
    expect(pago.avisados, isEmpty);
  });

  testWidgets('sale de la cuenta mientras se abría: no se abre nada', (
    tester,
  ) async {
    final memoria = await apagadoPagando(tester);
    final auth = AuthFalso(conSesion: AuthFalso.yunior);
    final aviso = _Toques();
    await abrir(tester, memoria: memoria, aviso: aviso, auth: auth);
    aviso._salen.add('abrir_pago');
    await auth.salir();
    await tester.pumpAndSettle();
    expect(find.byType(PagarPantalla), findsNothing);
  });

  testWidgets('dos avisos a la vez: se abre una, y «Ya pagué» no se pierde', (
    tester,
  ) async {
    final memoria = await apagadoPagando(tester);
    final aviso = _Toques();
    await abrir(tester, memoria: memoria, aviso: aviso);
    aviso._salen
      ..add('abrir_pago')
      ..add('ya_pague');
    await tester.pump();
    await tester.pumpAndSettle();
    expect(find.byType(PagarPantalla), findsOneWidget);
    expect(find.text('¿Ya pagaste?'), findsOneWidget);
    expect(pago.avisados, isEmpty);
    await pulsar(tester, 'si-pague');
    expect(pago.avisados, hasLength(1));
  });

  testWidgets('pagó y el SMS no ha llegado: se sigue esperando sin entrar en '
      'el pago, y al llegar se manda una vez', (tester) async {
    final memoria = await apagadoPagando(tester);
    final recordado = telefono.recordado;
    expect(recordado?.titulo, '¿Llegaste a pagar?');
    lector.pedido.clear();
    telefono = TelefonoPagoFalso();
    await abrir(tester, memoria: memoria);
    expect(lector.pedido, ['esperar ${lector.clave}']);
    // El mismo, a la misma hora: no se cuenta otra vez desde cero.
    expect(telefono.recordado, recordado);
    lector.llegaTexto(sms());
    await tester.pumpAndSettle();
    expect(find.text('Tu pago quedó registrado'), findsOneWidget);
    expect(pago.avisados, hasLength(1));
    expect(telefono.recordado, isNull);
  });

  testWidgets('el SMS llegó y se apagó antes de contestar a Android: se dice '
      'dónde está y que no pague otra vez', (tester) async {
    final memoria = await apagadoPagando(tester);
    lector
      ..llego = true
      ..respuestas.add(tarde);
    await abrir(tester, memoria: memoria);
    expect(find.text('Ya no podemos leer ese SMS'), findsOneWidget);
    expect(find.textContaining('no pagues otra vez'), findsOneWidget);
    expect(clave('sms-pegar'), findsOneWidget);
    expect(seVe('abrir-transfermovil'), isFalse);
    expect(pago.avisados, isEmpty);
  });

  testWidgets('leído y sin mandar: al volver sale ese número, una vez', (
    tester,
  ) async {
    portapapeles(tester);
    await abrir(tester);
    await pulsar(tester, 'pagar-mi-plan');
    await elegirPago(tester);
    await pulsar(tester, 'abrir-transfermovil');
    pago.sinRed = true;
    lector.llegaTexto(sms());
    await tester.pumpAndSettle();
    expect(pago.avisados, isEmpty);
    expect(telefono.recordado?.titulo, 'Tu pago está sin mandar');
    final memoria = await _apagar(tester);
    pago.sinRed = false;
    await abrir(tester, memoria: memoria);
    expect(pago.avisados, ['FALSO00000001']);
  });

  testWidgets('leído, no cuadra y no contestó: se le pregunta si pagó', (
    tester,
  ) async {
    portapapeles(tester);
    await abrir(tester);
    await pulsar(tester, 'pagar-mi-plan');
    await elegirPago(tester);
    await pulsar(tester, 'abrir-transfermovil');
    lector.llega((como: RespuestaSms.permitido, texto: sms(monto: '400.00')));
    await tester.pumpAndSettle();
    final memoria = await _apagar(tester);
    await abrir(tester, memoria: memoria);
    await pulsar(tester, 'pagar-mi-plan');
    expect(find.text('¿Ya pagaste?'), findsOneWidget);
    expect(pago.avisados, isEmpty);
  });

  test('los avisos del pago vuelven al encender, al actualizar y al cambiar la '
      'hora', () {
    final receptor =
        RegExp(
          r'android:name="\.RecordatorioPago".*?</receiver>',
          dotAll: true,
        ).stringMatch(
          File('android/app/src/main/AndroidManifest.xml').readAsStringSync(),
        );
    for (final orden in ['BOOT_COMPLETED', 'MY_PACKAGE_REPLACED', 'TIME_SET']) {
      expect(receptor, contains('android.intent.action.$orden'));
    }
  });
}

/// La app de cero, con lo que quedó escrito en el teléfono.
Future<Map<String, Object>> _apagar(WidgetTester tester) async {
  final antes = await falsos.guardado();
  await tester.pumpWidget(const SizedBox());
  await tester.pumpAndSettle();
  return antes;
}
