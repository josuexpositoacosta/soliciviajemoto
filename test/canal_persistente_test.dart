import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:soliciviajemoto/features/pedidos/canal_persistente.dart';
import 'package:soliciviajemoto/features/pedidos/pedidos_repositorio.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    show RealtimeSubscribeStatus;

class _Canal implements CanalAbierto {
  new(this.banco, this.avisar);

  final _Banco banco;
  final void Function(RealtimeSubscribeStatus, Object?) avisar;
  bool cerrado = false;

  @override
  bool get conexionAbierta => banco.conexion;

  @override
  Future<void> cerrar() async {
    cerrado = true;
    // Como la librería: al quitarlo avisa de que se cerró.
    avisar(RealtimeSubscribeStatus.closed, null);
    if (banco.cierreColgado) await Completer<void>().future;
  }

  @override
  Future<void> cortarConexion() async => banco.cortes++;
}

class _Banco {
  bool conexion = true;
  bool sesion = true;
  bool cierreColgado = false;
  int cortes = 0;
  final canales = <_Canal>[];
  final emitido = <TipoAviso>[];
  final motivos = <String>[];

  late final canal = CanalPersistente(
    abrir: (avisar) {
      if (!sesion) return null;
      final c = _Canal(this, avisar);
      canales.add(c);
      return c;
    },
    emitir: emitido.add,
    apuntar: motivos.add,
  );

  void estado(RealtimeSubscribeStatus e, [Object? error]) =>
      canales.last.avisar(e, error);
}

const rechazado = RealtimeSubscribeStatus.channelError;
const unido = RealtimeSubscribeStatus.subscribed;
const mudo = RealtimeSubscribeStatus.timedOut;

Future<void> segundos(WidgetTester tester, int n) =>
    tester.pump(Duration(seconds: n));

void main() {
  testWidgets('si el servidor rechaza la entrada, pide otro canal él solo', (
    tester,
  ) async {
    final b = _Banco()
      ..canal.empezar()
      ..estado(rechazado, Exception('Token has expired'));
    expect(b.emitido, [TipoAviso.caido]);
    expect(b.motivos.single, contains('Token has expired'));
    await segundos(tester, 5);
    expect(b.canales, hasLength(2));
    expect(b.canales.first.cerrado, isTrue);
    // La conexión valía: no se gasta en abrir otra.
    expect(b.cortes, 0);
    b.estado(unido);
    expect(b.emitido.last, TipoAviso.conectado);
    await tester.pump(const Duration(minutes: 5));
    expect(b.canales, hasLength(2));
    await b.canal.terminar();
  });

  testWidgets('con la conexión colgada, la tira y empieza otra', (
    tester,
  ) async {
    final b = _Banco()
      ..conexion = false
      ..canal.empezar()
      ..estado(mudo);
    await segundos(tester, 5);
    expect(b.cortes, 1);
    expect(b.canales, hasLength(2));
    await b.canal.terminar();
  });

  testWidgets('conexión abierta que no contesta: se tira a la segunda', (
    tester,
  ) async {
    final b = _Banco()
      ..canal.empezar()
      ..estado(mudo);
    await segundos(tester, 5);
    expect(b.cortes, 0);
    b.estado(mudo);
    await segundos(tester, 10);
    expect(b.cortes, 1);
    expect(b.canales, hasLength(3));
    await b.canal.terminar();
  });

  testWidgets('cada intento espera más, hasta un minuto', (tester) async {
    final b = _Banco()..canal.empezar();
    for (final espera in [5, 10, 20, 40, 60, 60]) {
      final antes = b.canales.length;
      // La librería repite el aviso: solo cuenta una vez.
      b
        ..estado(rechazado, 'no')
        ..estado(rechazado, 'no');
      await segundos(tester, espera - 1);
      expect(b.canales, hasLength(antes), reason: '$espera s');
      await segundos(tester, 1);
      expect(b.canales, hasLength(antes + 1), reason: '$espera s');
    }
    expect(b.motivos, hasLength(6));
    await b.canal.terminar();
  });

  testWidgets('si se recupera sola, no se toca; asentada, vuelve a empezar', (
    tester,
  ) async {
    final b = _Banco()
      ..canal.empezar()
      ..estado(rechazado)
      ..estado(unido);
    await tester.pump(CanalPersistente.estable);
    expect(b.canales, hasLength(1));
    b.estado(RealtimeSubscribeStatus.closed);
    await segundos(tester, 5);
    expect(b.canales, hasLength(2));
    await b.canal.terminar();
  });

  testWidgets('un cierre colgado no para los intentos', (tester) async {
    final b = _Banco()
      ..cierreColgado = true
      ..canal.empezar()
      ..estado(rechazado);
    await segundos(tester, 5);
    expect(b.canales, hasLength(1));
    await segundos(tester, 10);
    expect(b.canales, hasLength(2));
    b.cierreColgado = false;
    await b.canal.terminar();
  });

  testWidgets('sin sesión avisa y lo intenta más tarde', (tester) async {
    final b = _Banco()
      ..sesion = false
      ..canal.empezar();
    expect(b.emitido, [TipoAviso.caido]);
    b.sesion = true;
    await segundos(tester, 5);
    expect(b.canales, hasLength(1));
    await b.canal.terminar();
  });

  testWidgets('al dejar de escuchar no queda nada pendiente', (tester) async {
    final b = _Banco()
      ..canal.empezar()
      ..estado(rechazado);
    await b.canal.terminar();
    final avisos = b.emitido.length;
    await tester.pump(const Duration(minutes: 5));
    expect(b.canales, hasLength(1));
    expect(b.canales.single.cerrado, isTrue);
    expect(b.emitido, hasLength(avisos));
  });

  test('distingue no tener internet y no apunta datos de nadie', () {
    const sinDns =
        "SocketException: Failed host lookup: 'x.supabase.co' (errno = 7)";
    expect(esSinInternet(sinDns), isTrue);
    expect(esSinInternet('Token has expired'), isFalse);
    final motivo = motivoLimpio(
      'fallo wss://x.supabase.co/realtime?apikey=sb_publishable_abc '
      'cliente:0f8fad5b-d9cb-469f-a165-70867728950e '
      'eyJhbGciOi.eyJzdWIi.firma yunior@prueba.test',
    );
    expect(motivo, 'fallo <url> cliente:<id> <token> <correo>');
  });
}
