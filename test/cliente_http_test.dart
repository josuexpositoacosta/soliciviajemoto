import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:soliciviajemoto/core/red/cliente_http.dart';

// Sin testWidgets: se usa la red de verdad, contra un servidor en esta misma máquina.
void main() {
  late HttpServer servidor;
  late Uri uri;
  final conexiones = <int>{};

  setUp(() async {
    conexiones.clear();
    servidor = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    uri = Uri.parse('http://127.0.0.1:${servidor.port}/');
  });
  tearDown(() => servidor.close(force: true));

  test('al arrancar, varias llamadas rápidas usan una sola conexión', () async {
    servidor.listen((r) async {
      conexiones.add(r.connectionInfo!.remotePort);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      r.response.write('hola');
      await r.response.close();
    });
    final cliente = ClientePocosDatos();
    final r = await Future.wait([for (var i = 0; i < 6; i++) cliente.get(uri)]);
    expect([for (final x in r) x.body], everyElement('hola'));
    expect(conexiones, hasLength(1));
    cliente.close();
  });

  test('si una tarda, las demás abren otra; nunca más de dos', () async {
    servidor.listen((r) async {
      conexiones.add(r.connectionInfo!.remotePort);
      await Future<void>.delayed(const Duration(milliseconds: 200));
      await r.response.close();
    });
    final cliente = ClientePocosDatos(
      paciencia: const Duration(milliseconds: 20),
    );
    await Future.wait([for (var i = 0; i < 6; i++) cliente.get(uri)]);
    await cliente.get(uri);
    expect(conexiones.length, ClientePocosDatos.conexiones);
    cliente.close();
  });

  test('una llamada colgada falla y no deja ocupada la conexión', () async {
    var colgar = true;
    servidor.listen((r) async {
      if (colgar) return;
      await r.response.close();
    });
    final cliente = ClientePocosDatos(plazo: const Duration(milliseconds: 300));
    final colgadas = [cliente.get(uri), cliente.get(uri)];
    for (final c in colgadas) {
      await expectLater(c, throwsA(isA<http.ClientException>()));
    }
    colgar = false;
    expect((await cliente.get(uri)).statusCode, 200);
    cliente.close();
  });

  test('al renovar, lo que está en marcha acaba y lo siguiente abre otra '
      'conexión', () async {
    servidor.listen((r) async {
      conexiones.add(r.connectionInfo!.remotePort);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      r.response.write('hola');
      await r.response.close();
    });
    final cliente = ClientePocosDatos();
    await cliente.get(uri);
    final enMarcha = cliente.get(uri);
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(conexiones, hasLength(1));
    cliente.renovar();
    expect((await enMarcha).body, 'hola');
    expect((await cliente.get(uri)).body, 'hola');
    expect(conexiones, hasLength(2));
    cliente.close();
  });
}
