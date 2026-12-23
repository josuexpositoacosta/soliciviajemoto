import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:soliciviajemoto/core/red/apertura.dart';

void main() {
  late int llamadas;
  late DateTime ahora;
  late Future<Map<String, dynamic>?> Function() contesta;
  late Apertura apertura;

  setUp(() {
    llamadas = 0;
    ahora = DateTime(2026, 12, 22, 10);
    contesta = () async => {
      'perfil': {'id': 'u1'},
      'licencia': {'estado': 'activa'},
      'viajes': <dynamic>[],
    };
    apertura = Apertura(
      pedir: () {
        llamadas++;
        return contesta();
      },
      ahora: () => ahora,
    );
  });

  test('todas las partes salen de una sola llamada', () async {
    final r = await Future.wait([
      for (final p in ParteApertura.values) apertura.tomar(p, 'u1'),
    ]);
    expect(llamadas, 1);
    expect(r[ParteApertura.perfil.index]!.datos, {'id': 'u1'});
    expect(r[ParteApertura.licencia.index]!.datos, {'estado': 'activa'});
    // Registrado, y sin pedido en curso: contestado, aunque vacío.
    expect(r[ParteApertura.registro.index], isNotNull);
    expect(r[ParteApertura.solicitud.index]!.datos, isNull);
    // Vacío no es lo mismo que no venir, y se sabe de cuándo es.
    expect(r[ParteApertura.viajes.index]!.datos, isEmpty);
    expect(r[ParteApertura.dia.index]!.datos, isNull);
    expect(r[ParteApertura.dia.index]!.hora, ahora);
  });

  test('cada parte se da una vez: después se pide aparte', () async {
    await apertura.tomar(ParteApertura.perfil, 'u1');
    expect(await apertura.tomar(ParteApertura.perfil, 'u1'), isNull);
    expect(llamadas, 1);
  });

  test('si el servidor no tiene la función, cada uno por su lado', () async {
    contesta = () async => null;
    for (final p in ParteApertura.values) {
      expect(await apertura.tomar(p, 'u1'), isNull);
    }
    expect(llamadas, 1, reason: 'no se insiste');
  });

  test('un fallo de red sale tal cual y se vuelve a intentar', () async {
    final bien = contesta;
    contesta = () async => throw TimeoutException('sin red');
    await Future.wait([
      for (final p in [ParteApertura.perfil, ParteApertura.registro])
        expectLater(apertura.tomar(p, 'u1'), throwsA(isA<TimeoutException>())),
    ]);
    expect(llamadas, 1);
    contesta = bien;
    expect(await apertura.tomar(ParteApertura.perfil, 'u1'), isNotNull);
    expect(llamadas, 2);
  });

  test('lo viejo no se da', () async {
    await apertura.tomar(ParteApertura.perfil, 'u1');
    ahora = ahora.add(const Duration(minutes: 2));
    expect(await apertura.tomar(ParteApertura.licencia, 'u1'), isNull);
  });

  test('lo que se cambió mientras llegaba, tampoco', () async {
    final freno = Completer<Map<String, dynamic>?>();
    contesta = () => freno.future;
    final perfil = apertura.tomar(ParteApertura.perfil, 'u1');
    apertura.olvidar(ParteApertura.perfil);
    freno.complete({'perfil': <String, dynamic>{}});
    expect(await perfil, isNull);
  });

  test('otra cuenta no recibe lo de la anterior', () async {
    final freno = Completer<Map<String, dynamic>?>();
    final bien = contesta;
    contesta = () => freno.future;
    final antes = apertura.tomar(ParteApertura.perfil, 'u1');
    contesta = bien;
    final ahora = apertura.tomar(ParteApertura.perfil, 'u2');
    freno.complete({'perfil': <String, dynamic>{}});
    expect(await antes, isNull);
    expect(await ahora, isNotNull);
    expect(llamadas, 2);
  });
}
