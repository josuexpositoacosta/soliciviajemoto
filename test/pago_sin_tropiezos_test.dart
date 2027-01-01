/// L27 · Lo visto al tocar el pago en un teléfono: dos toques seguidos, avisar sin querer, decir que no pagó, empezar de cero y el
/// aviso que acompaña. Todo inventado.
@Timeout(Duration(seconds: 60))
library;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soliciviajemoto/features/pago/pagar_pantalla.dart';
import 'package:soliciviajemoto/features/pago/pasos_banco.dart';

import 'esperar_sms_test.dart' show sms;
import 'falsos.dart' hide guardado;
import 'falsos.dart' as falsos show guardado;
import 'inicio_test.dart' as inicio;
import 'pago_guiado_test.dart' show AvisoFalso, PagoAlDia, leido;
import 'pago_servidor_test.dart' show buscando, porPagar;
import 'pago_test.dart'
    show clave, elegirPago, irYVolver, portapapeles, pulsar;
import 'pantallas_pago_test.dart' show Pago;
import 'pausa_test.dart' show pausa;

/// El dedo toca dos veces el mismo sitio, sin esperar a ver qué sale.
Future<void> dosToques(WidgetTester tester, String c) async {
  await tester.ensureVisible(clave(c));
  await tester.pumpAndSettle();
  final donde = tester.getCenter(clave(c));
  await tester.tapAt(donde);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 150));
  await tester.tapAt(donde);
  await tester.pumpAndSettle();
}

Future<void> salirDelPago(WidgetTester tester) async {
  while (find.byType(PagarPantalla).evaluate().isNotEmpty) {
    await pulsar(tester, 'boton-volver');
  }
}

void main() {
  late Pago pago;
  late TelefonoPagoFalso telefono;
  late AvisoFalso aviso;
  late LectorSmsFalso lector;

  setUp(() {
    pago = Pago();
    telefono = TelefonoPagoFalso();
    aviso = AvisoFalso();
    lector = LectorSmsFalso();
  });

  /// Solo la app, sin entrar en el pago.
  Future<void> encender(
    WidgetTester tester, [
    Map<String, Object> memoria = const {},
  ]) async {
    movil(tester);
    await arrancar(
      tester,
      AuthFalso(conSesion: AuthFalso.yunior),
      perfil: inicio.conductor(),
      licencia: LicenciaFalsa(pausa('sin_pagar')),
      pago: pago,
      telefonoPago: telefono,
      avisoPasos: aviso,
      lectorSms: lector,
      memoria: memoria,
    );
    await tester.pump();
    await tester.pumpAndSettle();
  }

  Future<void> abrir(
    WidgetTester tester, [
    Map<String, Object> memoria = const {},
  ]) async {
    await encender(tester, memoria);
    await pulsar(tester, 'pagar-mi-plan');
  }

  Future<Map<String, Object>> apagar(WidgetTester tester) async {
    final antes = await falsos.guardado();
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    return antes;
  }

  /// Por código, con «Ya entré» dicho.
  Future<void> dentro(WidgetTester tester) async {
    portapapeles(tester);
    await abrir(tester);
    await elegirPago(tester, porCodigo: true);
    await pulsar(tester, 'empezar-a-pagar');
    await pulsar(tester, 'ya-entre');
    expect(find.text('Ahora, transfiere'), findsOneWidget);
  }

  /// En el último paso de Transfermóvil, con el aviso en la barra.
  Future<void> enElUltimo(WidgetTester tester) async {
    portapapeles(tester);
    await abrir(tester);
    await elegirPago(tester);
    await pulsar(tester, 'abrir-transfermovil');
    for (var i = 1; i < 8; i++) {
      await aviso.tocar(tester, 'siguiente', soloAndroid: true);
    }
    expect(aviso.paso, 8);
  }

  group('dos toques seguidos', () {
    testWidgets('«Empezar»: no pasa de paso ni abre el marcador', (
      tester,
    ) async {
      await dentro(tester);
      await pulsar(tester, 'boton-volver');
      await dosToques(tester, 'empezar-a-pagar');
      expect(telefono.marcados, isEmpty);
      expect(find.text('¿Ya pagaste?'), findsNothing);
    });

    testWidgets('por código, todo el recorrido: uno cada vez', (tester) async {
      portapapeles(tester);
      await abrir(tester);
      await dosToques(tester, 'banco-BPA');
      expect(clave('pagar-por-codigo'), findsOneWidget);
      await dosToques(tester, 'pagar-por-codigo');
      expect(clave('empezar-a-pagar'), findsOneWidget);
      await dosToques(tester, 'empezar-a-pagar');
      expect(find.text('Entra en BPA'), findsOneWidget);
      await dosToques(tester, 'marcar');
      expect(telefono.marcados, ['*444*40*01#']);
      expect(find.text('¿Entraste en tu banco?'), findsOneWidget);
      await dosToques(tester, 'si-entro');
      expect(find.text('Ahora, transfiere'), findsOneWidget);
      await dosToques(tester, 'marcar');
      expect(telefono.marcados, ['*444*40*01#', '*444*45#']);
      await irYVolver(tester);
      expect(pago.conIds, isEmpty);
      await dosToques(tester, 'si-pague');
      expect(pago.conIds, hasLength(1));
      expect(telefono.marcados, hasLength(2));
    });

    testWidgets('por Transfermóvil: uno cada vez', (tester) async {
      portapapeles(tester);
      await abrir(tester);
      await dosToques(tester, 'banco-BPA');
      await dosToques(tester, 'pagar-con-app');
      expect(clave('pasos-pago'), findsOneWidget);
      expect(telefono.aperturas, 0);
      await dosToques(tester, 'abrir-transfermovil');
      expect(telefono.aperturas, 1);
    });

    testWidgets('al entrar en el pago, el segundo no elige nada', (
      tester,
    ) async {
      await encender(tester);
      await dosToques(tester, 'pagar-mi-plan');
      expect(find.byType(PagarPantalla), findsOneWidget);
      expect(clave('elegir-banco'), findsOneWidget);
    });

    testWidgets('al volver de pagar, un toque a destiempo no contesta', (
      tester,
    ) async {
      await dentro(tester);
      await pulsar(tester, 'marcar');
      final donde = tester.getCenter(clave('marcar'));
      salirYVolver(tester);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tapAt(donde);
      await tester.pumpAndSettle();
      expect(find.text('¿Ya pagaste?'), findsOneWidget);
      expect(pago.conIds, isEmpty);
    });

    testWidgets('con una pausa corta ya se puede tocar', (tester) async {
      await abrir(tester);
      await elegirPago(tester, porCodigo: true);
      await tester.tap(clave('empezar-a-pagar'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 750));
      await tester.pump();
      await tester.tap(clave('ya-entre'));
      await tester.pumpAndSettle();
      expect(find.text('Ahora, transfiere'), findsOneWidget);
    });

    testWidgets('las flechas de los pasos no esperan', (tester) async {
      portapapeles(tester);
      await abrir(tester);
      await elegirPago(tester);
      await pulsar(tester, 'abrir-transfermovil');
      for (var i = 0; i < 3; i++) {
        await tester.tap(clave('paso-siguiente'));
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.pumpAndSettle();
      expect(leido(tester), contains('4 de 8'));
    });
  });

  group('«Ya entré» no se da por hecho', () {
    testWidgets('al empezar otra vez, se pregunta', (tester) async {
      await dentro(tester);
      await pulsar(tester, 'boton-volver');
      await pulsar(tester, 'empezar-a-pagar');
      expect(find.text('¿Sigues dentro de tu banco?'), findsOneWidget);
      expect(clave('marcar'), findsNothing);
      await pulsar(tester, 'no-entro');
      expect(find.text('Entra en BPA'), findsOneWidget);
    });

    testWidgets('con la app abierta de nuevo, también', (tester) async {
      await dentro(tester);
      final memoria = await apagar(tester);
      await abrir(tester, memoria);
      expect(find.text('¿Sigues dentro de tu banco?'), findsOneWidget);
      await pulsar(tester, 'si-entro');
      expect(find.text('Ahora, transfiere'), findsOneWidget);
    });

    testWidgets('si cambia de banco, entra en el nuevo', (tester) async {
      await dentro(tester);
      await pulsar(tester, 'boton-volver');
      await pulsar(tester, 'cambiar-pago');
      await pulsar(tester, 'boton-volver');
      await pulsar(tester, 'banco-BANDEC');
      await pulsar(tester, 'pagar-por-codigo');
      await pulsar(tester, 'empezar-a-pagar');
      expect(find.text('Entra en BANDEC'), findsOneWidget);
    });

    testWidgets('«Todavía no» vuelve a transferir, y al rato pregunta', (
      tester,
    ) async {
      await dentro(tester);
      await pulsar(tester, 'marcar');
      await irYVolver(tester);
      await pulsar(tester, 'todavia-no');
      expect(find.text('Transfiere otra vez'), findsOneWidget);
      await pulsar(tester, 'marcar');
      await tester.pump(const Duration(minutes: 6));
      await irYVolver(tester);
      await pulsar(tester, 'todavia-no');
      expect(find.text('¿Sigues dentro de tu banco?'), findsOneWidget);
    });

    testWidgets('al buscar su pago otro día, primero entra', (tester) async {
      await dentro(tester);
      await pulsar(tester, 'marcar');
      final memoria = await apagar(tester);
      await abrir(tester, memoria);
      pago.datos = buscando([
        {'id': 'p1', 'estado': 'esperando'},
      ]);
      await pulsar(tester, 'no-se');
      expect(clave('entrar-a-buscar'), findsOneWidget);
    });
  });

  group('nada avisa de un pago sin preguntar', () {
    testWidgets('«Ya pagué» del aviso: pregunta y no manda nada', (
      tester,
    ) async {
      await enElUltimo(tester);
      await aviso.tocar(tester, 'ya_pague');
      expect(pago.conIds, isEmpty);
      expect(find.text('¿Ya pagaste?'), findsOneWidget);
      await pulsar(tester, 'si-pague');
      expect(pago.conIds.single['p_respuesta'], 'si');
      expect(aviso.seVe, isFalse);
    });

    testWidgets('con la app cerrada, lo mismo; y sin contestar no se pierde', (
      tester,
    ) async {
      await enElUltimo(tester);
      var memoria = await apagar(tester);
      await aviso.tocar(tester, 'ya_pague', soloAndroid: true);
      await encender(tester, memoria);
      expect(find.text('¿Ya pagaste?'), findsOneWidget);
      expect(pago.conIds, isEmpty);
      // Se va sin contestar: sigue pendiente, con su recordatorio.
      memoria = await apagar(tester);
      telefono = TelefonoPagoFalso();
      await encender(tester, memoria);
      expect(telefono.recordado?.titulo, '¿Llegaste a pagar?');
      expect(find.text('Seguir pagando'), findsOneWidget);
    });

    testWidgets('en la app, «Ya pagué» también pregunta', (tester) async {
      portapapeles(tester);
      await abrir(tester);
      await elegirPago(tester);
      await pulsar(tester, 'abrir-transfermovil');
      await pulsar(tester, 'ya-termine');
      expect(pago.conIds, isEmpty);
      expect(find.text('¿Ya pagaste?'), findsOneWidget);
    });

    testWidgets('al copiar los datos, tampoco avisa con dos toques', (
      tester,
    ) async {
      portapapeles(tester);
      await abrir(tester);
      await pulsar(tester, 'otras-formas');
      await pulsar(tester, 'copiar-datos');
      await pulsar(tester, 'copiar-tarjeta');
      await dosToques(tester, 'ya-termine');
      expect(pago.conIds, isEmpty);
      expect(find.text('¿Ya pagaste?'), findsOneWidget);
    });
  });

  group('«No pagué»', () {
    testWidgets('enseguida: lo cierra, sin recordatorio y sin mandarle a '
        'pagar', (tester) async {
      pago.respuesta = {'estado': 'cerrado'};
      await enElUltimo(tester);
      await irYVolver(tester);
      expect(telefono.recordado, isNotNull);
      await pulsar(tester, 'no-pague');
      // Antes, una confirmación que se lo recuerda.
      expect(pago.conIds, isEmpty);
      expect(find.textContaining('Si pagaste, no lo cierres'), findsOneWidget);
      await pulsar(tester, 'confirmar-si');
      expect(pago.conIds.single['p_respuesta'], 'no');
      expect(telefono.recordado, isNull);
      expect(lector.viva, isFalse);
      expect(aviso.seVe, isFalse);
      expect(find.text('Pago cerrado'), findsOneWidget);
      expect(clave('abrir-transfermovil'), findsNothing);
      await pulsar(tester, 'ver-solicitudes');
      expect(find.byType(PagarPantalla), findsNothing);
      expect(clave('aviso-pago'), findsNothing);
    });

    testWidgets('si se arrepiente, todo sigue igual', (tester) async {
      await enElUltimo(tester);
      await irYVolver(tester);
      await dosToques(tester, 'no-pague');
      await pulsar(tester, 'confirmar-no');
      expect(pago.conIds, isEmpty);
      expect(find.text('¿Ya pagaste?'), findsOneWidget);
      expect(telefono.recordado, isNotNull);
      expect(lector.viva, isTrue);
    });

    testWidgets('sin internet también, y el siguiente empieza de cero', (
      tester,
    ) async {
      await enElUltimo(tester);
      await irYVolver(tester);
      pago.sinRed = true;
      await pulsar(tester, 'no-pague');
      await pulsar(tester, 'confirmar-si');
      expect(find.text('Pago cerrado'), findsOneWidget);
      expect(telefono.recordado, isNull);
      await pulsar(tester, 'ver-solicitudes');
      await pulsar(tester, 'pagar-mi-plan');
      await pulsar(tester, 'abrir-transfermovil');
      expect(aviso.vistos.last, startsWith('1/8'));
      expect(leido(tester), contains('1 de 8'));
    });

    testWidgets('el SMS llega con la confirmación delante: manda el SMS', (
      tester,
    ) async {
      await enElUltimo(tester);
      await irYVolver(tester);
      await pulsar(tester, 'no-pague');
      lector.llegaTexto(sms());
      await tester.pumpAndSettle();
      await pulsar(tester, 'confirmar-si');
      expect(pago.conIds.single['p_respuesta'], 'si');
      expect(pago.conIds.single['p_numero'], 'FALSO00000001');
      expect(find.text('Pago cerrado'), findsNothing);
    });

    testWidgets('por código y dentro del banco: queda cómo salir', (
      tester,
    ) async {
      pago.respuesta = {'estado': 'cerrado'};
      await dentro(tester);
      await pulsar(tester, 'marcar');
      await irYVolver(tester);
      await pulsar(tester, 'no-pague');
      await pulsar(tester, 'confirmar-si');
      await pulsar(tester, 'marcar-salir');
      expect(telefono.marcados.last, '*444*70#');
    });
  });

  group('cada pago empieza de cero', () {
    testWidgets('tras uno que no se pudo confirmar', (tester) async {
      pago.respuesta = {'estado': 'rechazado', 'motivo': 'Inventado'};
      await enElUltimo(tester);
      await irYVolver(tester);
      await pulsar(tester, 'si-pague');
      await pulsar(tester, 'pagar-tras-rechazo');
      await pulsar(tester, 'abrir-transfermovil');
      expect(aviso.vistos.last, startsWith('1/8'));
    });

    testWidgets('el aviso de uno ya cerrado no mueve al nuevo', (tester) async {
      await enElUltimo(tester);
      var memoria = await apagar(tester);
      // Lo cerró el servidor, y en la barra quedó el de antes.
      memoria = {
        for (final MapEntry(:key, :value) in memoria.entries)
          if (!key.contains('diario_pago')) key: value,
      };
      aviso
        ..pasos = pasosDelAviso(pasosDeBancos(null).first.pasos, (
          tarjeta: '0000111122223333',
          monto: '500',
          moneda: 'CUP',
          movil: '50000000',
        ))
        ..paso = 8
        ..seVe = true;
      await abrir(tester, memoria);
      expect(aviso.seVe, isFalse);
      await pulsar(tester, 'abrir-transfermovil');
      expect(aviso.vistos.last, startsWith('1/8'));
    });

    testWidgets('desde «Esto vas a hacer», tras llegar al último', (
      tester,
    ) async {
      await enElUltimo(tester);
      await irYVolver(tester);
      await pulsar(tester, 'todavia-no');
      expect(leido(tester), contains('8 de 8'));
      await pulsar(tester, 'boton-volver');
      await pulsar(tester, 'abrir-transfermovil');
      expect(aviso.vistos.last, startsWith('1/8'));
    });
  });

  group('el aviso sigue mientras el pago siga a medias', () {
    testWidgets('abre nuestra app y vuelve por las recientes', (tester) async {
      await enElUltimo(tester);
      await irYVolver(tester);
      expect(aviso.seVe, isTrue);
      await pulsar(tester, 'todavia-no');
      expect(aviso.seVe, isTrue);
      // Por las recientes, sin ningún botón nuestro: al volver se le pregunta.
      await irYVolver(tester);
      expect(find.text('¿Ya pagaste?'), findsOneWidget);
    });

    testWidgets('sale de la pantalla del pago: sigue', (tester) async {
      portapapeles(tester);
      await abrir(tester);
      await elegirPago(tester);
      await pulsar(tester, 'abrir-transfermovil');
      await irYVolver(tester);
      await salirDelPago(tester);
      expect(aviso.seVe, isTrue);
    });

    testWidgets('cambia de paso en la app: el aviso va con él', (tester) async {
      portapapeles(tester);
      await abrir(tester);
      await elegirPago(tester);
      await pulsar(tester, 'abrir-transfermovil');
      await irYVolver(tester);
      await pulsar(tester, 'paso-siguiente');
      expect(aviso.vistos.last, startsWith('2/8'));
      await irYVolver(tester);
      expect(leido(tester), contains('2 de 8'));
    });

    testWidgets('cambió la tarjeta: se quita el que lleva la de antes', (
      tester,
    ) async {
      portapapeles(tester);
      await abrir(tester);
      await elegirPago(tester);
      await pulsar(tester, 'abrir-transfermovil');
      await irYVolver(tester);
      await salirDelPago(tester);
      pago.datos = {
        ...porPagar,
        'cobro': {
          ...porPagar['cobro'] as Map,
          'id': 'otra',
          'tarjeta': '0000111122225555',
        },
        'tarjetas': <Object>[],
      };
      await pulsar(tester, 'pagar-mi-plan');
      expect(aviso.seVe, isFalse);
    });

    testWidgets('elige pagar por código: se quita', (tester) async {
      portapapeles(tester);
      await abrir(tester);
      await elegirPago(tester);
      await pulsar(tester, 'abrir-transfermovil');
      await irYVolver(tester);
      await pulsar(tester, 'boton-volver');
      await pulsar(tester, 'cambiar-pago');
      await pulsar(tester, 'pagar-por-codigo');
      expect(aviso.seVe, isFalse);
    });

    testWidgets('llega el SMS y se registra: se quita', (tester) async {
      pago = PagoAlDia();
      await enElUltimo(tester);
      lector.llegaTexto(sms());
      await tester.pumpAndSettle();
      expect(pago.conIds, hasLength(1));
      expect(aviso.seVe, isFalse);
    });
  });
}
