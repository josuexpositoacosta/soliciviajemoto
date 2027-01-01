/// La hora que se lee y se elige es la de Cuba, sea cual sea la zona y el reloj del teléfono.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soliciviajemoto/core/hora_cuba.dart';
import 'package:soliciviajemoto/core/red/apertura.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/features/pago/hora_recordatorio.dart';
import 'package:soliciviajemoto/features/pago/telefono_pago.dart';
import 'package:soliciviajemoto/features/pedidos/formato.dart';
import 'package:soliciviajemoto/features/pedidos/mi_dia.dart';
import 'package:soliciviajemoto/features/pedidos/pedido.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart';

import 'conductor_test.dart' show conductor;
import 'falsos.dart';
import 'ofertas_test.dart' show oferta;
import 'pedidos_falso.dart';
import 'pedir_test.dart' show abrirPedir, escribirDestino, tocar;

/// Lo que contesta el servidor el 29-12-2026: con el horario de verano hasta el 7-11-2027.
const _servidor = [-300, 1772946000, -240, 1825563600, -300];

final Finder _nota = find.byKey(const Key('hora-de-cuba'), skipOffstage: false);

void main() {
  late List<int> deLaMaquina;

  setUp(() {
    deLaMaquina = cambiosDeHora;
    cambiosDeHora = _servidor;
  });
  tearDown(() => cambiosDeHora = deLaMaquina);

  group('enseñar', () {
    // Las 9 de la noche del 29 en Cuba; en UTC ya es 30, y con la hora de invierno serían las 8.
    final nueve = DateTime.utc(2026, 12, 30, 1);

    test('la hora, el día y «hoy» son los de Cuba', () {
      expect(horaTexto(nueve, de24: true), '21:00');
      expect(aLasTexto(nueve, de24: false), 'a las 9:00 p. m.');
      expect(diaTexto(nueve, DateTime.utc(2026, 12, 29, 12)), 'Hoy');
      // Cerca de medianoche: 23:30 y 0:30 de Cuba.
      final antes = DateTime.utc(2026, 12, 30, 3, 30);
      final despues = DateTime.utc(2026, 12, 30, 4, 30);
      expect(diaTexto(despues, antes), 'Mañana');
      expect(pasadoTexto(antes, despues), 'Ayer');
      expect(fechaLargaTexto(antes, antes), '29 de diciembre');
      expect(fechaPasadaTexto(antes, DateTime.utc(2027, 1, 20)), '29 dic 2026');
      final estado = MiDiaEstado(ganado: const [], hora: antes);
      expect(estado.hoy(antes), isNotNull);
      expect(estado.hoy(despues), isNull);
    });

    test('cada fecha con el horario que tenía o tendrá', () {
      expect(enCuba(DateTime.utc(2026, 2, 1, 12)).hora, 7);
      expect(enCuba(DateTime.utc(2026, 7, 1, 12)).hora, 8);
      expect(enCuba(DateTime.utc(2027, 11, 7, 4, 59)).hora, 0);
      expect(enCuba(DateTime.utc(2027, 11, 7, 5)).hora, 0);
      expect(enCuba(DateTime.utc(2027, 12, 1, 12)).hora, 7);
    });
  });

  test('elegir una hora da el mismo momento en todos los teléfonos', () {
    bool es(DateTime a, DateTime b) => a.isAtSameMomentAs(b);
    expect(
      es(momentoEnCuba(2026, 12, 29, 16), DateTime.utc(2026, 12, 29, 20)),
      isTrue,
    );
    expect(
      es(momentoEnCuba(2027, 12, 1, 16), DateTime.utc(2027, 12, 1, 21)),
      isTrue,
    );
    expect(es(diaDeCuba('2026-12-30'), DateTime.utc(2026, 12, 30, 4)), isTrue);
    // El recordatorio: a las 8 de la noche de Cuba.
    expect(
      es(
        horaDeLuego(DateTime.utc(2026, 12, 29, 15)),
        DateTime.utc(2026, 12, 30),
      ),
      isTrue,
    );
  });

  group('lo que dice el servidor', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('se guarda, y al volver a abrir sin internet vale', () async {
      await recibirHoraCuba([-300]);
      expect(enCuba(DateTime.utc(2026, 12, 29, 12)).hora, 7);
      cambiosDeHora = _servidor;
      await recuperarHoraCuba();
      expect(enCuba(DateTime.utc(2026, 12, 29, 12)).hora, 7);
    });

    test('lo que no se entiende no cambia nada', () async {
      for (final dato in [
        null,
        'x',
        <int>[],
        [-240, 5],
        [-240, 1.5, -300],
        [-24000],
        [-240, 200, -300, 100, -240],
      ]) {
        await recibirHoraCuba(dato);
        expect(cambiosDeHora, _servidor, reason: '$dato');
      }
    });
  });

  group('con el reloj del teléfono mal puesto', () {
    const canal = MethodChannel('soliciviajemoto/telefono');
    const canalPago = MethodChannel('soliciviajemoto/pago');
    const una = Duration(hours: 1);
    late TestDefaultBinaryMessenger mensajero;
    var arranque = {'numero': 7, 'ms': 1000};

    void casi(DateTime a, DateTime b) => expect(
      a.difference(b).abs(),
      lessThan(const Duration(seconds: 10)),
      reason: '$a y $b',
    );

    setUp(() {
      TestWidgetsFlutterBinding.ensureInitialized();
      SharedPreferences.setMockInitialValues({});
      arranque = {'numero': 7, 'ms': 1000};
      mensajero =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            ..setMockMethodCallHandler(canal, (_) async => arranque);
    });
    tearDown(() {
      ponerEnHora(DateTime.now());
      mensajero
        ..setMockMethodCallHandler(canal, null)
        ..setMockMethodCallHandler(canalPago, null);
    });

    test('manda la hora del servidor; unos segundos no la mueven', () {
      ponerEnHora(DateTime.now().subtract(una));
      final corregida = DateTime.now().subtract(una);
      casi(ahoraDeVerdad(), corregida);
      casi(delTelefono(ahoraDeVerdad()), DateTime.now());
      ponerEnHora(corregida.add(const Duration(seconds: 40)));
      casi(ahoraDeVerdad(), corregida);
      // Lo arregló.
      ponerEnHora(DateTime.now().add(const Duration(seconds: 40)));
      casi(ahoraDeVerdad(), DateTime.now());
    });

    test('sin internet se sabe por el contador, hasta que se reinicia', () async {
      final guardada = DateTime.now().subtract(una);
      SharedPreferences.setMockInitialValues({
        'hora_servidor': jsonEncode([
          guardada.millisecondsSinceEpoch,
          7,
          1000,
        ]),
      });
      arranque = {'numero': 8, 'ms': 5000};
      await recuperarHora();
      casi(ahoraDeVerdad(), DateTime.now());
      arranque = {'numero': 7, 'ms': 1000 + 600000};
      await recuperarHora();
      casi(ahoraDeVerdad(), guardada.add(const Duration(minutes: 10)));
    });

    test('lo que trae la respuesta que lo corrige sigue valiendo', () async {
      final a = Apertura(
        pedir: () async {
          ponerEnHora(DateTime.now().subtract(una));
          return {'perfil': <String, dynamic>{}};
        },
      );
      final parte = await a.tomar(ParteApertura.perfil, 'u1');
      expect(parte?.datos, isNotNull);
      casi(parte!.hora, ahoraDeVerdad());
    });

    test('la alarma salta cuando toca, según el reloj del teléfono', () async {
      Object? datos;
      mensajero.setMockMethodCallHandler(canalPago, (l) async {
        datos = l.arguments;
        return true;
      });
      ponerEnHora(DateTime.now().subtract(una));
      final cuando = ahoraDeVerdad().add(const Duration(hours: 3));
      await const TelefonoPagoAndroid().recordarPago((
        cuando: cuando,
        titulo: '',
        texto: '',
      ));
      casi(
        DateTime.fromMillisecondsSinceEpoch((datos! as Map)['ms'] as int),
        DateTime.now().add(const Duration(hours: 3)),
      );
      // Con el reloj una hora adelantado le sobra esa hora: así Android no avisa de noche.
      expect((datos! as Map)['cuba'], minutosDeCuba(cuando) - 60);
      expect(datos, isNot(contains('hasta')));
      await const TelefonoPagoAndroid().recordar([
        (cuando: cuando, titulo: '', texto: ''),
      ]);
      final plan = (datos! as List).single as Map;
      expect(
        (plan['hasta'] as int) - (plan['ms'] as int),
        const Duration(hours: 11).inMilliseconds,
      );
    });
  });

  group('el teléfono marca otra hora', () {
    test('se dice solo entonces', () {
      final ahora = DateTime.now();
      final zona = ahora.timeZoneOffset.inMinutes;
      cambiosDeHora = [zona];
      expect(notaHoraCuba(ahora), isNull);
      cambiosDeHora = [zona + 60];
      expect(notaHoraCuba(ahora)!.texto, endsWith('va 1 hora atrasado.'));
      cambiosDeHora = [zona - 60];
      expect(notaHoraCuba(ahora)!.texto, endsWith('va 1 hora adelantado.'));
      cambiosDeHora = [zona - 180];
      expect(notaHoraCuba(ahora)!.texto, endsWith('marca otra.'));
    });

    for (final escala in [1.4, 2.0]) {
      testWidgets(
        'al pedir se elige en la de Cuba y se avisa, letra $escala',
        (tester) async {
          movil(tester);
          // El reloj de la prueba empieza el 1-1-2015 a las 0:00 UTC: en Cuba, las 8 de la noche del 31.
          cambiosDeHora = [-240];
          final pedidos = PedidosFalso();
          await abrirPedir(tester, pedidos: pedidos, escala: escala);
          await escribirDestino(tester, 'Terminal');
          await tocar(tester, 'opcion-cuando');
          expect(_nota, findsNothing);
          await tester.ensureVisible(find.text('Más tarde'));
          await tester.tap(find.text('Más tarde'));
          await tester.pumpAndSettle();
          expect(_nota, findsOneWidget);
          await tocar(tester, 'dia-1');
          expect(find.textContaining('Mañana a las 8:'), findsOneWidget);
          expect(tester.takeException(), isNull);
          await tocar(tester, 'listo');
          await tocar(tester, 'boton-pedir-ofertas');
          final c = enCuba(pedidos.pedidos.values.single.hora!);
          expect((c.ano, c.mes, c.dia, c.hora), (2015, 1, 1, 20));
        },
      );

      for (final conduce in [false, true]) {
        testWidgets(
          'con una recogida acordada se avisa ${conduce ? 'al conductor' : 'al cliente'}, letra $escala',
          (tester) async {
            movil(tester);
            cambiosDeHora = [-240];
            final hora = tester.binding.clock.now().add(
              const Duration(minutes: 40),
            );
            final pedidos = PedidosFalso(reloj: tester.binding.clock.now);
            final s = Solicitud(
              id: 's1',
              estado: EstadoSolicitud.asignada,
              caducaEn: hora,
              hora: hora,
            );
            pedidos.solicitudes['s1'] = s;
            if (conduce) {
              pedidos.viajes['s1'] = Viaje(
                id: 's1',
                estado: EstadoSolicitud.asignada,
                soyConductor: true,
                nombre: 'Ana Ruiz',
                telefono: '+53 5 123 4567',
                precio: 150,
                moneda: 'CUP',
                recogidaEn: hora,
                recogida: GpsFalso().lectura.punto,
              );
            } else {
              pedidos.viajes['s1'] = pedidos.viajeCon(oferta('o1', 150), s);
            }
            if (conduce) {
              await conductor(tester, pedidos, escala: escala);
            } else {
              await arrancar(
                tester,
                AuthFalso(conSesion: AuthFalso.yunior),
                pedidos: pedidos,
                escalaTexto: escala,
              );
            }
            await tocar(tester, conduce ? 'viaje-s1' : 'pedido-en-curso');
            expect(_nota, findsOneWidget);
            expect(tester.takeException(), isNull);
          },
        );
      }
    }
  });

  test('nadie enseña ni elige una hora con la zona del teléfono', () {
    for (final f in Directory('lib').listSync(recursive: true)) {
      if (f is! File || !f.path.endsWith('.dart')) continue;
      final ruta = f.path.replaceAll(r'\', '/');
      if (ruta == 'lib/core/hora_cuba.dart') continue;
      expect(_malas(f.readAsStringSync()), isEmpty, reason: '$ruta. $_ayuda');
    }
  });

  test('el vigilante ve lo que no debe', () {
    for (final mala in [
      'final d = dia.toLocal();',
      'DateTime.parse(x).toLocal().hour',
      r"'${hora.hour}:00'",
      'DateTime(d.year, 1)',
      'TimeOfDay.fromDateTime(d)',
      'DateUtils.isSameDay(a, b)',
    ]) {
      expect(_malas(mala), isNotEmpty, reason: mala);
    }
    for (final buena in [
      '/// Con toLocal() no.',
      'DateTime.parse(f[campo] as String).toLocal()',
      'enCuba(d).hora',
      'DateTime.now().add(espera)',
    ]) {
      expect(_malas(buena), isEmpty, reason: buena);
    }
  });
}

const _ayuda =
    'Una hora se enseña con «enCuba» y se elige con «momentoEnCuba» (lib/core/hora_cuba.dart): muchos teléfonos no tienen '
    'bien la hora de Cuba.';

List<String> _malas(String codigo) {
  final limpio = codigo
      .replaceAll(RegExp(r'^\s*//.*$', multiLine: true), '')
      // Un momento recién leído: pasarlo a la zona del teléfono no lo cambia, y sus partes no se pueden leer.
      .replaceAll(
        RegExp(r'DateTime\.(?:tryParse|parse)\([^;\n]*?\)\??\.toLocal\(\)'),
        '',
      )
      // Lo que contesta el selector de horas de Android.
      .replaceAll(RegExp(r'\belegida\.(?:hour|minute)\b'), '');
  return [
    for (final m in RegExp(
      r'\btoLocal\(|\.(?:year|month|day|hour|minute|weekday)\b|(?<![\w.])DateTime\((?!0\))|\bTimeOfDay\.|\bDateUtils\.|\bDateFormat\b',
    ).allMatches(limpio))
      m[0]!,
  ];
}
