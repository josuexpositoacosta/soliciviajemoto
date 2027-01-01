import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:soliciviajemoto/core/copia_local.dart';
import 'package:soliciviajemoto/core/ui/barra.dart';
import 'package:soliciviajemoto/features/auth/auth_repositorio.dart';
import 'package:soliciviajemoto/features/avisos/avisos_firebase.dart';
import 'package:soliciviajemoto/features/funciones/funciones.dart';
import 'package:soliciviajemoto/features/inicio/inicio_pantalla.dart';
import 'package:soliciviajemoto/features/inicio/servicio_turno.dart';
import 'package:soliciviajemoto/features/licencia/licencia.dart';
import 'package:soliciviajemoto/features/licencia/licencia_pantalla.dart';
import 'package:soliciviajemoto/features/pago/mis_pagos_pantalla.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';

import 'conductor_test.dart' show cercana, conductor;
import 'falsos.dart';
import 'inicio_test.dart' as inicio;
import 'licencia_test.dart' show activa, caducada;
import 'pedidos_falso.dart';
import 'pedido_sin_red_test.dart' show conAbierta;
import 'pedir_test.dart' show tocar;
import 'te_eligio_test.dart' show paraMi;
import 'viaje_test.dart' show enViaje;

/// Riverpod avisa del cambio con un reloj de cero segundos: sin que pase algo de tiempo no salta.
const _paso = Duration(milliseconds: 10);

/// Lo que se enciende y se apaga, sin servidor.
class _Interruptor extends FuncionesControl {
  new({required this.encendida});

  final bool encendida;

  @override
  Funciones build() => Funciones(avisos: encendida);

  void poner({required bool si}) => state = Funciones(avisos: si);
}

class _SinCopia extends CopiaLocal {
  Map<String, dynamic>? guardado;

  @override
  Future<Map<String, dynamic>?> leer(String usuario, ParteCopia parte) async =>
      parte == ParteCopia.avisos ? guardado : null;

  @override
  Future<bool> guardar(
    String usuario,
    ParteCopia parte,
    Map<String, dynamic> datos,
  ) async {
    if (parte == ParteCopia.avisos) guardado = datos;
    return true;
  }

  @override
  Future<void> quitar(ParteCopia parte) async {
    if (parte == ParteCopia.avisos) guardado = null;
  }
}

void main() {
  /// Lo que se le pidió al teléfono y al servidor, en orden.
  late List<String> hecho;
  late String? codigo;
  late String? tocado;
  late Exception? fallo;
  late ServicioTurnoFalso servicio;
  late _SinCopia copia;

  setUp(() {
    hecho = [];
    codigo = 'codigo-1';
    tocado = null;
    fallo = null;
    servicio = ServicioTurnoFalso();
    copia = _SinCopia();
  });

  /// El teléfono.
  void contestar(WidgetTester tester) {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      canalAvisos,
      (llamada) async {
        if (llamada.method == 'tocado') {
          final t = tocado;
          tocado = null;
          return t;
        }
        hecho.add(llamada.method);
        return llamada.method == 'empezar' ? codigo : null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        canalAvisos,
        null,
      ),
    );
  }

  Future<ProviderContainer> abrir(
    WidgetTester tester, {
    required bool encendida,
    String? cuenta = 'u1',
  }) async {
    contestar(tester);
    final caja = ProviderContainer(
      overrides: [
        usuarioConPerfilProvider.overrideWithValue(cuenta),
        authRepositorioProvider.overrideWithValue(
          AuthFalso(conSesion: AuthFalso.yunior),
        ),
        perfilRepositorioProvider.overrideWithValue(PerfilFalso()),
        funcionesProvider.overrideWith(
          () => _Interruptor(encendida: encendida),
        ),
        servicioTurnoProvider.overrideWithValue(servicio),
        copiaLocalProvider.overrideWithValue(copia),
        servidorAvisosProvider.overrideWithValue((funcion, datos) async {
          hecho.add('$funcion ${datos['p_codigo'] ?? ''}'.trim());
          if (fallo case final f?) throw f;
          return null;
        }),
      ],
    );
    addTearDown(caja.dispose);
    caja.listen(avisosFirebaseProvider, (_, _) {});
    await tester.pump(_paso);
    return caja;
  }

  _Interruptor interruptor(ProviderContainer caja) =>
      caja.read(funcionesProvider.notifier) as _Interruptor;

  testWidgets('apagada no toca ni el teléfono ni la red', (tester) async {
    await abrir(tester, encendida: false);
    salirYVolver(tester);
    await tester.pump(_paso);
    expect(hecho, isEmpty);
  });

  testWidgets('al encenderse manda el código una vez, y al apagarse lo quita', (
    tester,
  ) async {
    final caja = await abrir(tester, encendida: false);
    interruptor(caja).poner(si: true);
    await tester.pump(_paso);
    expect(hecho, ['empezar', 'apuntar_codigo_aviso codigo-1']);

    // Al volver a la app solo se mira el teléfono: si es el mismo, no viaja.
    hecho.clear();
    salirYVolver(tester);
    await tester.pump(_paso);
    expect(hecho, ['empezar']);

    hecho.clear();
    codigo = 'codigo-2';
    salirYVolver(tester);
    await tester.pump(_paso);
    expect(hecho, ['empezar', 'apuntar_codigo_aviso codigo-2']);

    hecho.clear();
    interruptor(caja).poner(si: false);
    await tester.pump(_paso);
    expect(hecho, ['parar', 'quitar_codigo_aviso']);
    expect(copia.guardado, isNull);
  });

  testWidgets('sin red, se repite al volver a la app', (tester) async {
    fallo = http.ClientException('sin red');
    final caja = await abrir(tester, encendida: false);
    interruptor(caja).poner(si: true);
    await tester.pump(_paso);
    expect(copia.guardado, isNull);

    fallo = null;
    hecho.clear();
    salirYVolver(tester);
    await tester.pump(_paso);
    expect(hecho, ['empezar', 'apuntar_codigo_aviso codigo-1']);
  });

  testWidgets(
    'sin permiso de notificaciones, o sin los valores de Firebase, el servidor no se entera',
    (tester) async {
      servicio.conNotificaciones = false;
      final caja = await abrir(tester, encendida: false);
      interruptor(caja).poner(si: true);
      await tester.pump(_paso);
      expect(hecho, isEmpty);

      servicio.conNotificaciones = true;
      codigo = null;
      salirYVolver(tester);
      await tester.pump(_paso);
      expect(hecho, ['empezar']);
    },
  );

  /// La app entera, con la función encendida después de abrir.
  Future<void> encender(WidgetTester tester) async {
    contestar(tester);
    // La primera pantalla, que en pausa no es el inicio.
    await ProviderScope.containerOf(
          tester.element(find.byType(Navigator).first),
        )
        .read(almacenFuncionesProvider)
        .recibir('u1', funciones: {'v': '1', 'avisos': <String, dynamic>{}});
    await tester.pumpAndSettle();
  }

  /// Tocan un aviso con la app viva.
  Future<void> avisar(WidgetTester tester) async {
    // Sin esperarla: el del pago no contesta hasta pintar otra vez la pantalla.
    unawaited(
      tester.binding.defaultBinaryMessenger.handlePlatformMessage(
        canalAvisos.name,
        const StandardMethodCodec().encodeMethodCall(
          const MethodCall('tocado'),
        ),
        (_) {},
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('al tocar un aviso se abre su pantalla, y no otra encima', (
    tester,
  ) async {
    movil(tester);
    await enViaje(tester);
    await tocar(tester, 'boton-volver');
    expect(find.byKey(const Key('viaje-nombre')), findsNothing);

    tocado = 'llego';
    await encender(tester);
    expect(find.byKey(const Key('viaje-nombre')), findsOneWidget);

    tocado = 'llego';
    await avisar(tester);
    expect(tocado, isNull);
    await tocar(tester, 'boton-volver');
    expect(find.byKey(const Key('viaje-nombre')), findsNothing);

    // Lo del conductor está en la primera pestaña, aunque dejara otra abierta.
    int pestana() =>
        tester.widget<BarraInferior>(find.byType(BarraInferior)).elegido;
    await tester.tap(find.text('Perfil'));
    await tester.pumpAndSettle();
    expect(pestana(), 2);
    tocado = 'pedido';
    await avisar(tester);
    expect(pestana(), 0);

    await tester.tap(find.text('Perfil'));
    await tester.pumpAndSettle();
    tocado = 'cancelado';
    await avisar(tester);
    expect(pestana(), 0);
  });

  /// Con «Mis pagos» vacío: aquí solo importa que se abra.
  Future<(LicenciaFalsa, PagoFalso)> conPlan(
    WidgetTester tester,
    Licencia plan,
  ) async {
    movil(tester);
    final licencia = LicenciaFalsa(plan);
    final pago = PagoFalso()..paginas[null] = {'filas': <Object>[]};
    await arrancar(
      tester,
      AuthFalso(conSesion: AuthFalso.yunior),
      perfil: inicio.conductor(),
      licencia: licencia,
      pago: pago,
    );
    await encender(tester);
    return (licencia, pago);
  }

  testWidgets('«Pago confirmado» abre sus pagos, una vez y con lo de ahora', (
    tester,
  ) async {
    final (licencia, pago) = await conPlan(tester, activa);
    final antes = licencia.consultas;
    tocado = 'pago';
    await avisar(tester);
    expect(find.byType(MisPagosPantalla), findsOneWidget);
    expect(licencia.consultas, antes + 1);
    expect(pago.desdes, [null]);

    tocado = 'pago';
    await avisar(tester);
    expect(pago.desdes, [null, null]);
    await tocar(tester, 'boton-volver');
    expect(find.byType(MisPagosPantalla), findsNothing);
    expect(find.byType(InicioPantalla), findsOneWidget);
  });

  testWidgets('«Pago confirmado» con la app cerrada: la abre y quedan encima', (
    tester,
  ) async {
    await conPlan(tester, activa);
    final memoria = await guardado();
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    tocado = 'pago';
    await arrancar(
      tester,
      AuthFalso(conSesion: AuthFalso.yunior),
      perfil: inicio.conductor(),
      licencia: LicenciaFalsa(activa),
      pago: PagoFalso()..paginas[null] = {'filas': <Object>[]},
      memoria: memoria,
    );
    expect(tocado, isNull);
    expect(find.byType(MisPagosPantalla), findsOneWidget);
  });

  testWidgets('«Pago confirmado» en pausa: sale de ella y sus pagos siguen '
      'encima', (tester) async {
    final (licencia, _) = await conPlan(tester, caducada);
    expect(find.byType(LicenciaPantalla), findsOneWidget);
    licencia.licencia = activa;
    tocado = 'pago';
    await avisar(tester);
    expect(find.byType(MisPagosPantalla), findsOneWidget);
    await tocar(tester, 'boton-volver');
    expect(find.byType(InicioPantalla), findsOneWidget);
  });

  testWidgets('«Hay un problema con tu pago»: entra en pausa y sus pagos '
      'siguen encima. Sin red, también se abren', (tester) async {
    final (licencia, _) = await conPlan(tester, activa);
    licencia.licencia = caducada;
    tocado = 'pago_mal';
    await avisar(tester);
    expect(find.byType(MisPagosPantalla), findsOneWidget);
    await tocar(tester, 'boton-volver');
    expect(find.byType(LicenciaPantalla), findsOneWidget);

    licencia.sinRed = true;
    tocado = 'pago_mal';
    await avisar(tester);
    expect(find.byType(MisPagosPantalla), findsOneWidget);
  });

  testWidgets('«Recibimos una parte de tu pago»: sin días entra en pausa y sus '
      'pagos siguen encima', (tester) async {
    final (licencia, _) = await conPlan(tester, activa);
    licencia.licencia = caducada;
    tocado = 'pago_parte';
    await avisar(tester);
    expect(find.byType(MisPagosPantalla), findsOneWidget);
    await tocar(tester, 'boton-volver');
    expect(find.byType(LicenciaPantalla), findsOneWidget);
  });

  testWidgets(
    'el aviso de un pago, con la cuenta de un cliente, no abre nada',
    (tester) async {
      movil(tester);
      await arrancar(tester, AuthFalso(conSesion: AuthFalso.yunior));
      await encender(tester);
      tocado = 'pago_mal';
      await avisar(tester);
      expect(tocado, isNull);
      expect(find.byType(MisPagosPantalla), findsNothing);
      expect(find.byType(InicioPantalla), findsOneWidget);
    },
  );

  final titulo = find.descendant(
    of: find.byKey(const Key('sin-solicitudes')),
    matching: find.text('Buscando tu solicitud…'),
  );

  /// Disponible y con otra pestaña y una pantalla encima, esconde la app; le eligen y toca el aviso.
  Future<void> tocarPedido(WidgetTester tester) async {
    await tocar(tester, 'destino-2');
    Navigator.of(tester.element(find.byType(BarraInferior)))
        .push(MaterialPageRoute<void>(builder: (_) => const SizedBox()))
        .ignore();
    await tester.pumpAndSettle();
    esconder(tester);
    await tester.pump(const Duration(minutes: 5));
    tocado = 'pedido';
    volver(tester);
    await tester.pumpAndSettle();
  }

  testWidgets('«Te eligió un cliente»: consulta ya y enseña la suya, aunque '
      'mirase otra', (tester) async {
    movil(tester);
    final pedidos = PedidosFalso()..cercanas = [cercana('s1')];
    await conductor(tester, pedidos);
    await encender(tester);
    expect(find.byKey(const Key('ficha-s1')), findsOneWidget);
    pedidos.cercanas = [paraMi(), cercana('s1')];
    final antes = pedidos.veces('cercanas');
    await tocarPedido(tester);
    expect(pedidos.veces('cercanas'), antes + 1);
    expect(find.byKey(const Key('ficha-mia')), findsOneWidget);
    // Ya está: no se insiste.
    await tester.pump(const Duration(seconds: 30));
    expect(pedidos.veces('cercanas'), antes + 1);
  });

  testWidgets('«Te eligió un cliente»: si falla la red o viene vacía, dice que '
      'la busca y repite dos veces, no más', (tester) async {
    movil(tester);
    final pedidos = PedidosFalso();
    await conductor(tester, pedidos);
    await encender(tester);
    pedidos.fallos['cercanas'] = [sinRed];
    final antes = pedidos.veces('cercanas');
    await tocarPedido(tester);
    expect(pedidos.veces('cercanas'), antes + 1);
    expect(titulo, findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(pedidos.veces('cercanas'), antes + 2);
    expect(titulo, findsOneWidget);
    await tester.pump(const Duration(seconds: 8));
    await tester.pumpAndSettle();
    expect(pedidos.veces('cercanas'), antes + 3);
    expect(find.text('Esperando viajes'), findsOneWidget);
    await tester.pump(const Duration(seconds: 30));
    expect(pedidos.veces('cercanas'), antes + 3);

    // Otra vez, y ahora llega a la segunda.
    await tocarPedido(tester);
    expect(titulo, findsOneWidget);
    pedidos.cercanas = [paraMi()];
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ficha-mia')), findsOneWidget);
  });

  testWidgets('al volver sin tocar el aviso, las solicitudes se piden al '
      'abrir su pestaña', (tester) async {
    movil(tester);
    final pedidos = PedidosFalso();
    await conductor(tester, pedidos);
    await tocar(tester, 'destino-2');
    esconder(tester);
    await tester.pump(const Duration(minutes: 5));
    pedidos.cercanas = [paraMi()];
    volver(tester);
    await tester.pumpAndSettle();
    await tocar(tester, 'destino-0');
    expect(find.byKey(const Key('ficha-mia')), findsOneWidget);
  });

  testWidgets(
    'al cliente se le pide el permiso cuando tiene un pedido abierto',
    (tester) async {
      movil(tester);
      servicio
        ..conNotificaciones = false
        ..aceptaNotificaciones = true;
      await arrancar(
        tester,
        AuthFalso(conSesion: AuthFalso.yunior),
        pedidos: conAbierta(tester),
        servicio: servicio,
      );
      expect(servicio.permisosPedidos, 0);
      await encender(tester);
      expect(servicio.permisosPedidos, 1);
      expect(hecho, contains('empezar'));
    },
  );
}
