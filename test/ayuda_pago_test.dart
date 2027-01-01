/// 8B10 · PA7, la tarjeta guardada con «vista hace…» y el QR. Todos los datos son inventados.
library;

import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qr/qr.dart';
import 'package:soliciviajemoto/features/pago/ayuda_pago.dart';
import 'package:soliciviajemoto/features/pago/ficha_pago.dart';
import 'package:soliciviajemoto/features/pago/mi_pago.dart';
import 'package:soliciviajemoto/features/pago/pago_guardado.dart';
import 'package:soliciviajemoto/features/pago/qr_pago.dart';
import 'package:soliciviajemoto/features/pago/tarjeta_guardada.dart';
import 'package:soliciviajemoto/features/pago/telefono_pago.dart';

import 'falsos.dart' hide guardado;
import 'falsos.dart' as falsos show guardado;
import 'inicio_test.dart' as inicio;
import 'pago_servidor_test.dart' show buscando, porPagar;
import 'pago_test.dart'
    show clave, elegirPago, guardado, portapapeles, pulsar, yaEstaPagado;
import 'pantallas_pago_test.dart' show Pago, numero;
import 'pausa_test.dart' show pausa;
import 'pedidos_falso.dart';

const contactos = [
  {
    'canal': 'whatsapp',
    'dato': '5350000001',
    'nombre': 'Oficina',
    'horario': 'Lunes a sábado, 8 a. m. a 8 p. m.',
  },
  {'canal': 'telegram', 'dato': 'ayuda_inventada'},
  {'canal': 'sms', 'dato': '+5350000002'},
  {'canal': 'llamada', 'dato': '+5350000003', 'horario': 'Todos los días'},
];

const conContactos = <String, dynamic>{
  ...porPagar,
  'whatsapp': '5350000001',
  'contactos': contactos,
};

void main() {
  Future<void> abrir(
    WidgetTester tester,
    PagoFalso pago, {
    TelefonoPagoFalso? telefonoPago,
    TelefonoFalso? telefono,
    AvisoRedFalso? red,
    AuthFalso? auth,
    double escala = 1,
    double alto = 780,
    Map<String, Object> memoria = const {},
  }) async {
    movil(tester, alto: alto);
    await arrancar(
      tester,
      auth ?? AuthFalso(conSesion: AuthFalso.yunior),
      perfil: inicio.conductor(),
      licencia: LicenciaFalsa(pausa('sin_pagar')),
      pago: pago,
      telefonoPago: telefonoPago,
      telefono: telefono,
      red: red,
      escalaTexto: escala,
      memoria: memoria,
    );
    await pulsar(tester, 'pagar-mi-plan');
  }

  Future<Map<String, Object>> apagar(WidgetTester tester) async {
    final antes = await falsos.guardado();
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    return antes;
  }

  /// [memoria] como si la tarjeta se hubiera visto hace [dias].
  Map<String, Object> haceDias(Map<String, Object> memoria, int dias) {
    final entrada = memoria.entries.singleWhere(
      (e) => e.key.endsWith('copia.tarjetaPago'),
    );
    final copia = jsonDecode(entrada.value as String) as Map<String, dynamic>;
    final datos = copia['datos'] as Map<String, dynamic>;
    datos['vista'] = DateTime.parse(
      datos['vista'] as String,
    ).subtract(Duration(days: dias)).toIso8601String();
    return {...memoria, entrada.key: jsonEncode(copia)};
  }

  group('la tarjeta guardada', () {
    final vista = DateTime(2027, 7, 1, 10);
    TarjetaGuardada con({({int numero, int ms})? arranque}) =>
        TarjetaGuardada(datos: const {}, vista: vista, arranque: arranque);
    const dia = Duration(days: 1);

    test('vale 7 días', () {
      expect(con().hace(vista.add(dia * 2), null), dia * 2);
      expect(
        con().hace(vista.add(dia * 7 - const Duration(minutes: 1)), null),
        isNotNull,
      );
      expect(con().hace(vista.add(dia * 7), null), isNull);
    });

    test('vale los días que diga el servidor, también al leerla', () {
      final t = TarjetaGuardada(
        datos: const {},
        vista: vista,
        gracia: TarjetaGuardada.graciaDe(12),
      );
      for (final una in [t, TarjetaGuardada.desde(t.aMapa())!]) {
        expect(una.hace(vista.add(dia * 11), null), dia * 11);
        expect(una.hace(vista.add(dia * 12), null), isNull);
      }
      // Sin el dato, la de un servidor de antes o una guardada antes: 7.
      expect(
        TarjetaGuardada.desde(t.aMapa()..remove('gracia_dias'))!.gracia,
        dia * 7,
      );
      for (final raro in [null, 0, -3, '12', 2.5]) {
        expect(TarjetaGuardada.graciaDe(raro), dia * 7, reason: '$raro');
      }
    });

    test('cambiar la hora del teléfono no la alarga', () {
      final t = con(arranque: (numero: 3, ms: 1000));
      // Sin reiniciar manda el contador, diga lo que diga la hora.
      expect(
        t.hace(vista, (numero: 3, ms: 1000 + dia.inMilliseconds * 8)),
        isNull,
      );
      expect(
        t.hace(vista.add(dia * 30), (
          numero: 3,
          ms: 1000 + dia.inMilliseconds,
        )),
        dia,
      );
      // Reiniciado: al menos lo que lleva encendido.
      expect(
        t.hace(vista, (numero: 4, ms: dia.inMilliseconds * 3)),
        dia * 3,
      );
      // Con la hora atrasada no se sabe: no se enseña.
      expect(t.hace(vista.subtract(dia), (numero: 4, ms: 5)), isNull);
    });

    test('se guarda y se lee, y lo raro no rompe nada', () {
      final t = TarjetaGuardada(
        datos: MiPago.soloTarjetas({...porPagar, 'otra': 'x'}),
        vista: vista,
        arranque: (numero: 3, ms: 1000),
      );
      final leida = TarjetaGuardada.desde(
        jsonDecode(jsonEncode(t.aMapa())) as Map<String, dynamic>,
      )!;
      expect(leida.vista.toLocal(), vista);
      expect(leida.arranque, t.arranque);
      expect(leida.datos.keys, {'cobro', 'tarjetas'});
      expect(TarjetaGuardada.desde(null), isNull);
      expect(TarjetaGuardada.desde({'vista': 7, 'datos': 'x'}), isNull);
    });

    test('cómo se dice', () {
      expect(haceTexto(Duration.zero), 'hace menos de 1 hora');
      expect(haceTexto(const Duration(minutes: 90)), 'hace 1 hora');
      expect(haceTexto(const Duration(hours: 23)), 'hace 23 horas');
      expect(haceTexto(const Duration(hours: 30)), 'hace 1 día');
      expect(haceTexto(const Duration(days: 2)), 'hace 2 días');
    });

    testWidgets('sin internet se paga con ella, diciendo desde cuándo es', (
      tester,
    ) async {
      final copiado = portapapeles(tester);
      final pago = Pago();
      await abrir(tester, pago);
      final memoria = haceDias(await apagar(tester), 2);
      pago.sinRed = true;
      final telefono = TelefonoPagoFalso();
      await abrir(tester, pago, memoria: memoria, telefonoPago: telefono);
      expect(find.textContaining('vista hace 2 días'), findsOneWidget);
      await elegirPago(tester, porCodigo: true);
      expect(find.textContaining('vista hace 2 días'), findsOneWidget);
      await pulsar(tester, 'empezar-a-pagar');
      await pulsar(tester, 'marcar');
      await pulsar(tester, 'si-entro');
      expect(find.textContaining('vista hace 2 días'), findsOneWidget);
      await pulsar(tester, 'marcar');
      // La tarjeta va copiada al marcar.
      expect(copiado, ['0000111122223333']);
      expect(telefono.marcados, ['*444*40*01#', '*444*45#']);
      // Avisa sin internet: queda guardado con la tarjeta que se le enseñó.
      salirYVolver(tester);
      await tester.pumpAndSettle();
      await pulsar(tester, 'si-pague');
      expect(clave('se-manda-solo'), findsOneWidget);
      pago
        ..sinRed = false
        ..datos = buscando([
          {'id': 'p1', 'estado': 'esperando'},
        ]);
      await pulsar(tester, 'mandar-ahora');
      expect(pago.conIds.single['p_tarjeta'], 'tarjeta-1');
      // Ya no hace falta en el teléfono.
      expect(await guardado(), isNot(contains('0000111122223333')));
    });

    testWidgets('pasados los días ya no se enseña', (tester) async {
      final pago = Pago();
      await abrir(tester, pago);
      final memoria = haceDias(await apagar(tester), 8);
      pago.sinRed = true;
      await abrir(tester, pago, memoria: memoria);
      expect(find.text('Conéctate una vez'), findsOneWidget);
      expect(clave('tarjeta-vista'), findsNothing);
      expect(await guardado(), isNot(contains('0000111122223333')));
    });

    testWidgets('«Ver la tarjeta de hoy»: si cambió, sale la nueva', (
      tester,
    ) async {
      final pago = Pago();
      await abrir(tester, pago);
      final memoria = await apagar(tester);
      pago.sinRed = true;
      await abrir(tester, pago, memoria: memoria);
      await pulsar(tester, 'ver-tarjeta-hoy');
      expect(clave('tarjeta-vista'), findsOneWidget);
      pago
        ..sinRed = false
        ..datos = {
          ...porPagar,
          'cobro': {'id': 'tarjeta-9', 'tarjeta': '0000111122225555'},
          'tarjetas': <Object>[],
        };
      await pulsar(tester, 'ver-tarjeta-hoy');
      expect(clave('tarjeta-vista'), findsNothing);
      await elegirPago(tester);
      expect(find.text('0000 1111 2222 5555'), findsOneWidget);
      expect(await guardado(), isNot(contains('0000111122223333')));
    });

    testWidgets('con el servidor de antes no se guarda', (tester) async {
      final pago = PagoFalso();
      await abrir(tester, pago);
      await pulsar(tester, 'otras-formas');
      expect(clave('pagar-desde-otro'), findsNothing);
      expect(await guardado(), isNot(contains('0000111122223333')));
      final memoria = await apagar(tester);
      pago.sinRed = true;
      await abrir(tester, pago, memoria: memoria);
      expect(find.text('Conéctate una vez'), findsOneWidget);
    });

    testWidgets('al salir no queda ni la tarjeta ni los contactos', (
      tester,
    ) async {
      final auth = AuthFalso(conSesion: AuthFalso.yunior);
      await abrir(tester, Pago(conContactos), auth: auth);
      expect(await guardado(), contains('0000111122223333'));
      expect(await guardado(), contains('ayuda_inventada'));
      await auth.salir();
      await tester.pumpAndSettle();
      expect(await guardado(), isNot(contains('0000111122223333')));
      expect(await guardado(), isNot(contains('ayuda_inventada')));
    });
  });

  group('PA7', () {
    test('los contactos: por su orden, y los que no se entienden se saltan', () {
      final p = MiPago.desde({
        ...porPagar,
        'contactos': [
          ...contactos,
          {'canal': 'paloma', 'dato': '5350000009'},
          {'canal': 'sms', 'dato': 'no es un número'},
          {'canal': 'whatsapp'},
          'raro',
        ],
      });
      expect([for (final c in p.contactos) c.canal], CanalAyuda.values);
      expect(p.contactos.first.nombre, 'Oficina');
      expect(
        [for (final c in p.contactos) c.aLaVista],
        ['+5350000001', '@ayuda_inventada', '+5350000002', '+5350000003'],
      );
      expect(MiPago.desde({...porPagar, 'contactos': 7}).contactos, isEmpty);
    });

    test('el mensaje: el aviso y la transacción, nunca una tarjeta', () {
      final pago = MiPago.desde(
        buscando([
          {'id': 'p1', 'aviso': 1043, 'estado': 'esperando', 'numero': numero},
        ]),
      );
      String texto(PagoGuardado g, MiPago? p) =>
          textoAyudaPago(perfil: null, guardado: g, pago: p);
      expect(
        texto(const PagoGuardado(), pago),
        allOf(contains('Aviso 1043.'), contains('Transacción $numero.')),
      );
      // Puso su tarjeta donde iba el número.
      expect(
        texto(
          const PagoGuardado(
            fichas: [FichaPago(id: 'p1', orden: 1, numero: '0000111122226666')],
          ),
          MiPago.desde(porPagar),
        ),
        isNot(contains('0000')),
      );
      expect(textoParaSms('Teléfono, Transacción, ñ'), 'Telefono, Transaccion, n');
    });

    test('Telegram abre la app, por usuario o por número', () {
      expect(
        '${uriTelegram('ayuda_inventada', 'Hola. Aviso 7')}',
        'tg://resolve?domain=ayuda_inventada&text=Hola.%20Aviso%207',
      );
      expect(
        '${uriTelegram('+5350000001', 'Hola')}',
        'tg://resolve?phone=5350000001&text=Hola',
      );
    });

    Future<void> hastaAyuda(WidgetTester tester) async {
      await yaEstaPagado(tester);
      await pulsar(tester, 'pedir-ayuda');
    }

    testWidgets('cada uno abre lo suyo con el mensaje escrito', (tester) async {
      final pago = TelefonoPagoFalso();
      final telefono = TelefonoFalso();
      await abrir(
        tester,
        Pago(conContactos),
        telefonoPago: pago,
        telefono: telefono,
      );
      await hastaAyuda(tester);
      expect(find.text('Ayuda con mi pago'), findsOneWidget);
      expect(
        find.text('Oficina · Lunes a sábado, 8 a. m. a 8 p. m.'),
        findsOneWidget,
      );
      // Entrar no abre ni manda nada.
      expect(pago.mensajes, isEmpty);
      expect(telefono.llamadas, isEmpty);
      await pulsar(tester, 'ayuda-whatsapp-5350000001');
      await pulsar(tester, 'ayuda-telegram-ayuda_inventada');
      await pulsar(tester, 'ayuda-sms-+5350000002');
      await pulsar(tester, 'ayuda-llamada-+5350000003');
      expect(pago.mensajes[0], startsWith('5350000001 Hola.'));
      expect(pago.mensajes[1], startsWith('telegram ayuda_inventada Hola.'));
      expect(telefono.llamadas[0], startsWith('sms +5350000002 Hola.'));
      expect(telefono.llamadas[1], 'tel +5350000003');
      for (final m in [...pago.mensajes, ...telefono.llamadas]) {
        expect(m, isNot(anyOf(contains('3333'), contains('PIN'))));
      }
    });

    testWidgets('si no se abre, se dice a dónde escribir', (tester) async {
      await abrir(
        tester,
        Pago(conContactos),
        telefonoPago: TelefonoPagoFalso()..hayWhatsapp = false,
      );
      await hastaAyuda(tester);
      await pulsar(tester, 'ayuda-whatsapp-5350000001');
      expect(clave('ayuda-no-abrio'), findsOneWidget);
      expect(find.textContaining('+5350000001'), findsOneWidget);
    });

    testWidgets('sin internet: lo guardado, con el SMS y la llamada primero', (
      tester,
    ) async {
      final pago = Pago(conContactos);
      await abrir(tester, pago);
      final memoria = await apagar(tester);
      pago.sinRed = true;
      final telefono = TelefonoPagoFalso()..internet = false;
      final red = AvisoRedFalso();
      await abrir(
        tester,
        pago,
        telefonoPago: telefono,
        red: red,
        memoria: memoria,
      );
      await pulsar(tester, 'pedir-ayuda');
      expect(clave('ayuda-sin-red'), findsOneWidget);
      expect(
        tester.getTopLeft(clave('ayuda-llamada-+5350000003')).dy,
        lessThan(tester.getTopLeft(clave('ayuda-whatsapp-5350000001')).dy),
      );
      await pulsar(tester, 'ayuda-whatsapp-5350000001');
      expect(telefono.mensajes, isEmpty);
      // Vuelve: se puede tocar sin salir de la pantalla.
      telefono.internet = true;
      red.avisar();
      await tester.pumpAndSettle();
      expect(clave('ayuda-sin-red'), findsNothing);
      await pulsar(tester, 'ayuda-whatsapp-5350000001');
      expect(telefono.mensajes, hasLength(1));
    });

    testWidgets('sin contactos ni WhatsApp no se ofrece', (tester) async {
      await abrir(tester, Pago({...porPagar}));
      await yaEstaPagado(tester);
      expect(clave('pedir-ayuda'), findsNothing);
    });

    for (final brillo in Brightness.values) {
      for (final escala in [1.4, 2.0]) {
        for (final conRed in [true, false]) {
          testWidgets(
            'en 360 dp, letra al ${(escala * 100).round()} %, ${brillo.name}, '
            '${conRed ? 'con' : 'sin'} internet',
            (tester) async {
              tester.platformDispatcher.platformBrightnessTestValue = brillo;
              addTearDown(
                tester.platformDispatcher.clearPlatformBrightnessTestValue,
              );
              final semantica = tester.ensureSemantics();
              await abrir(
                tester,
                Pago(conContactos),
                telefonoPago: TelefonoPagoFalso()..internet = conRed,
                escala: escala,
                alto: 640,
              );
              await hastaAyuda(tester);
              expect(tester.takeException(), isNull);
              await expectLater(
                tester,
                meetsGuideline(androidTapTargetGuideline),
              );
              await expectLater(
                tester,
                meetsGuideline(labeledTapTargetGuideline),
              );
              semantica.dispose();
            },
          );
        }
      }
    }
  });

  group('el QR', () {
    test('lleva la tarjeta y el móvil, sin el importe', () {
      final cobro = MiPago.desde(porPagar).cobro!;
      expect(
        textoQr(cobro),
        'TRANSFERMOVIL_ETECSA,TRANSFERENCIA,0000111122223333,50000000,',
      );
      expect(
        textoQr(
          const DatosCobro(
            tarjeta: '0000 1111 2222 3333',
            telefono: '+53 50000000',
          ),
        ),
        'TRANSFERMOVIL_ETECSA,TRANSFERENCIA,0000111122223333,50000000,',
      );
      expect(textoQr(const DatosCobro()), isNull);
    });

    testWidgets('se dibuja cuadro a cuadro, con su borde blanco', (
      tester,
    ) async {
      final imagen = QrImage(
        QrCode(payload: QrPayload.fromString('INVENTADO,0000,50000000,')),
      );
      final n = imagen.moduleCount;
      const cuadro = 4;
      final lado = (n + 2 * PintorQr.borde) * cuadro;
      final grabadora = ui.PictureRecorder();
      final lienzo = Canvas(grabadora)
        ..drawColor(Colors.white, BlendMode.src);
      PintorQr(imagen).paint(lienzo, Size.square(lado.toDouble()));
      final puntos = await tester.runAsync(() async {
        final foto = await grabadora.endRecording().toImage(lado, lado);
        return await foto.toByteData();
      });
      bool negro(int fila, int columna) {
        final y = (fila + PintorQr.borde) * cuadro + cuadro ~/ 2;
        final x = (columna + PintorQr.borde) * cuadro + cuadro ~/ 2;
        return puntos!.getUint8((y * lado + x) * 4) < 128;
      }

      for (var fila = -PintorQr.borde; fila < n + PintorQr.borde; fila++) {
        for (var col = -PintorQr.borde; col < n + PintorQr.borde; col++) {
          final dentro = fila >= 0 && fila < n && col >= 0 && col < n;
          expect(
            negro(fila, col),
            dentro && imagen.isDark(fila, col),
            reason: '$fila, $col',
          );
        }
      }
    });

    testWidgets('se cierra la app mientras el otro paga: vuelve al QR, y pide '
        'el SMS de quien pagó', (tester) async {
      final pago = Pago();
      await abrir(tester, pago);
      await pulsar(tester, 'otras-formas');
      await pulsar(tester, 'pagar-desde-otro');
      expect(clave('qr-pago'), findsOneWidget);
      expect(find.text('500 CUP'), findsOneWidget);
      expect(find.text('0000 1111 2222 3333'), findsOneWidget);
      final memoria = await apagar(tester);
      await abrir(tester, pago, memoria: memoria);
      expect(clave('qr-pago'), findsOneWidget);
      await pulsar(tester, 'ya-esta-pagado');
      expect(find.text('¿Tienes el SMS de quien pagó?'), findsOneWidget);
      pago.datos = buscando([
        {'id': 'p1', 'estado': 'esperando'},
      ]);
      await pulsar(tester, 'no-lo-tengo');
      await pulsar(tester, 'si-pague');
      expect(pago.conIds.single['p_respuesta'], 'si');
      // Sus últimas operaciones no están en este teléfono.
      expect(find.text('¿Ya tienes el SMS de quien pagó?'), findsOneWidget);
      expect(clave('buscar-pago'), findsNothing);
    });
  });
}
