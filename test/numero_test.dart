/// P7 · «Comprueba tu número». Todos los teléfonos y códigos son inventados.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soliciviajemoto/features/licencia/licencia.dart';
import 'package:soliciviajemoto/features/numero/numero.dart';
import 'package:soliciviajemoto/features/numero/numero_pantalla.dart';
import 'package:soliciviajemoto/features/pedidos/telefono.dart';

import 'falsos.dart';
import 'inicio_test.dart' as inicio;
import 'pausa_test.dart' show pausa;
import 'pedidos_falso.dart';

Finder clave(String c) => find.byKey(Key(c));

Future<void> pulsar(WidgetTester tester, String c) async {
  await tester.ensureVisible(clave(c));
  await tester.pumpAndSettle();
  await tester.tap(clave(c));
  await tester.pumpAndSettle();
}

Future<void> abrir(
  WidgetTester tester,
  NumeroFalso numero, {
  TelefonoFalso? telefono,
  LicenciaFalsa? licencia,
  double escala = 1,
}) => arrancar(
  tester,
  AuthFalso(conSesion: AuthFalso.yunior),
  perfil: inicio.conductor(),
  numero: numero,
  telefono: telefono,
  licencia: licencia,
  escalaTexto: escala,
);

const pendiente = {'estado': 'sin_comprobar'};

void main() {
  test('cada estado tiene su texto y uno nuevo no rompe', () {
    expect({
      for (final e in EstadoNumero.values) NumeroPantalla.textos(e).$1,
    }, hasLength(EstadoNumero.values.length));
    expect(
      Numero.desde({'estado': 'algo_nuevo'})?.estado,
      EstadoNumero.desconocido,
    );
    expect(Numero.desde(null), isNull);
    expect(Numero.desde({'antes': 'mal'}), isNull);
  });

  test('el mensaje va ya escrito', () {
    expect(
      uriSms('50000000', 'SVM 00000000').toString(),
      'sms:50000000?body=SVM%2000000000',
    );
  });

  testWidgets('apagado: ni aviso, ni fila, ni consultas', (tester) async {
    movil(tester);
    final numero = NumeroFalso();
    await abrir(tester, numero);
    expect(clave('aviso-numero'), findsNothing);
    await pulsar(tester, 'destino-2');
    expect(clave('boton-numero'), findsNothing);
    expect(numero.consultas + numero.codigos, 0);
  });

  testWidgets('al cliente no se le enseña nada', (tester) async {
    movil(tester);
    await arrancar(
      tester,
      AuthFalso(conSesion: AuthFalso.yunior),
      numero: NumeroFalso(pendiente),
    );
    await pulsar(tester, 'destino-2');
    expect(clave('boton-numero'), findsNothing);
  });

  testWidgets('del aviso al SMS, «Ya lo mandé» y comprobado', (tester) async {
    movil(tester);
    final numero = NumeroFalso(pendiente);
    final telefono = TelefonoFalso();
    await abrir(tester, numero, telefono: telefono);
    // El inicio no pregunta nada.
    expect(numero.consultas, 0);

    await pulsar(tester, 'aviso-numero');
    expect(numero.consultas, 1);
    expect(numero.codigos, 0);
    expect(clave('ya-lo-mande'), findsNothing);

    await pulsar(tester, 'abrir-mensajes');
    expect(numero.codigos, 1);
    expect(telefono.llamadas, ['sms 50000000 SVM 00000000']);
    expect(clave('copiar-sms'), findsNothing);

    await pulsar(tester, 'ya-lo-mande');
    expect(clave('puede-tardar'), findsOneWidget);
    expect(numero.consultas, 1);

    numero.estado = {'estado': 'comprobado'};
    await pulsar(tester, 'comprobar-otra-vez');
    expect(find.text('Número comprobado'), findsOneWidget);
    await pulsar(tester, 'cerrar-numero');
    expect(clave('aviso-numero'), findsNothing);
  });

  testWidgets('si no se abren los mensajes, se puede copiar', (tester) async {
    movil(tester);
    await abrir(
      tester,
      NumeroFalso(pendiente),
      telefono: TelefonoFalso()..funciona = false,
    );
    await pulsar(tester, 'aviso-numero');
    await pulsar(tester, 'abrir-mensajes');
    expect(clave('copiar-sms'), findsOneWidget);
    expect(clave('copiar-numero'), findsOneWidget);
    expect(clave('copiar-texto'), findsOneWidget);
  });

  testWidgets(
    'en pausa por el número: su botón, y al quedar comprobado vuelve',
    (tester) async {
      movil(tester);
      final numero = NumeroFalso(pendiente)..estado = {'estado': 'comprobado'};
      final licencia = LicenciaFalsa(pausa('numero_sin_comprobar'));
      await abrir(tester, numero, licencia: licencia);
      expect(find.text('Falta comprobar tu número'), findsOneWidget);
      await pulsar(tester, 'comprobar-mi-numero');
      licencia.licencia = const Licencia(
        estado: EstadoLicencia.activa,
        tipo: TipoLicencia.prueba,
        dias: 20,
      );
      await pulsar(tester, 'cerrar-numero');
      expect(clave('titulo-licencia'), findsNothing);
    },
  );

  for (final escala in [1.4, 2.0]) {
    testWidgets('360 dp con letra al ${(escala * 100).round()} %', (
      tester,
    ) async {
      movil(tester);
      await abrir(
        tester,
        NumeroFalso(pendiente)
          ..estado = {
            'estado': 'otro_numero',
            'texto': 'SVM 00000000',
            'enviar_a': '50000000',
            'sin_leer': true,
          },
        telefono: TelefonoFalso()..funciona = false,
        escala: escala,
      );
      await pulsar(tester, 'destino-2');
      await pulsar(tester, 'boton-numero');
      await pulsar(tester, 'abrir-mensajes');
      await pulsar(tester, 'ya-lo-mande');
      expect(tester.takeException(), isNull);
    });
  }
}
