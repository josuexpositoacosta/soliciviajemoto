import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/features/funciones/funciones.dart';
import 'package:soliciviajemoto/features/lugares/lugar.dart';
import 'package:soliciviajemoto/features/pedidos/domicilio.dart';
import 'package:soliciviajemoto/features/pedidos/domicilio_codigo.dart';
import 'package:soliciviajemoto/features/pedidos/domicilio_escrito.dart';
import 'package:soliciviajemoto/features/pedidos/domicilio_listas.dart';
import 'package:soliciviajemoto/features/pedidos/pedido.dart';
import 'package:soliciviajemoto/features/pedidos/pedidos_repositorio.dart';
import 'package:soliciviajemoto/features/pedidos/pedidos_supabase.dart';
import 'package:soliciviajemoto/features/pedidos/pedir_domicilio.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'borrador_test.dart' show reabrir, sinEnviar;
import 'falsos.dart';
import 'ofertas_test.dart' show conPedido, oferta;
import 'pedidos_falso.dart';
import 'pedir_test.dart' show escribir, escribirDestino, tocar;

/// Los domicilios encendidos, como los guarda la app para la cuenta «u1».
Map<String, Object> encendida({int cobroMax = 5000}) => {
  'copia.funciones': jsonEncode({
    'usuario': 'u1',
    'datos': {
      'v': '1',
      'domicilio': {'dom_cobro_max': cobroMax},
    },
  }),
};

const _apagada = PedidoFallido(MotivoFallo.apagada, yaNoEsta);

Future<void> abrir(
  WidgetTester tester,
  PedidosFalso pedidos, {
  Map<String, Object>? memoria,
  double escala = 1,
  PedirListas? listas,
}) async {
  await arrancar(
    tester,
    AuthFalso(conSesion: AuthFalso.yunior),
    pedidos: pedidos,
    memoria: memoria ?? encendida(),
    escalaTexto: escala,
    listas: listas,
  );
  await irAPedir(tester);
}

Future<void> elegirDomicilio(WidgetTester tester) async {
  await tester.tap(find.text('Domicilio'));
  await tester.pumpAndSettle();
}

/// Paso 1, hasta tocar «Seguir».
Future<void> decirQue(WidgetTester tester) async {
  await escribirDestino(tester, 'Casa de Marta, número 118');
  // Escrito a mano no tiene punto: se señala.
  await tocar(tester, 'boton-usar-punto');
  await tocar(tester, 'que-Paquete');
  await tocar(tester, 'ocupa-Cabe en mochila');
  await escribir(tester, 'campo-que-es', 'Un par de botas');
  await tocar(tester, 'seguir-domicilio');
}

Future<void> decirQuien(WidgetTester tester) async {
  await escribir(tester, 'campo-recibe', 'Marta Gil');
  await escribir(tester, 'campo-telefono-recibe', '5 000 0000');
}

Future<void> hastaRevisar(WidgetTester tester) async {
  await elegirDomicilio(tester);
  await decirQue(tester);
  await decirQuien(tester);
  await tocar(tester, 'seguir-domicilio');
  expect(find.byKey(const Key('lo-que-ven')), findsOneWidget);
}

Iterable<String> pedidas(PedidosFalso p) =>
    p.llamadas.where((l) => l.startsWith('pedir'));

void main() {
  testWidgets('apagada no deja rastro: ni botón ni consulta', (tester) async {
    movil(tester);
    final consultas = <String?>[];
    await abrir(
      tester,
      PedidosFalso(),
      memoria: const {},
      listas: (tiene) async {
        consultas.add(tiene);
        return null;
      },
    );
    expect(find.byKey(const Key('viaje-o-domicilio')), findsNothing);
    expect(find.text('Domicilio'), findsNothing);
    expect(find.text('Tu pedido'), findsOneWidget);
    expect(consultas, isEmpty);
  });

  testWidgets('encendida, un viaje se pide igual y sin consultar las listas', (
    tester,
  ) async {
    movil(tester);
    final consultas = <String?>[];
    final pedidos = PedidosFalso();
    await abrir(
      tester,
      pedidos,
      listas: (tiene) async {
        consultas.add(tiene);
        return null;
      },
    );
    await escribirDestino(tester, 'Terminal');
    await tocar(tester, 'boton-pedir-ofertas');
    expect(pedidos.pedidos.values.single.domicilio, isNull);
    expect(consultas, isEmpty);
  });

  for (final (escala, alto) in [(1.4, 640.0), (2.0, 780.0)]) {
    testWidgets(
      'los tres pasos caben a 360 × ${alto.round()} con letra al ${(escala * 100).round()} %, y lo pide',
      (tester) async {
        movil(tester, alto: alto);
        final pedidos = PedidosFalso();
        await abrir(tester, pedidos, escala: escala);
        await elegirDomicilio(tester);
        expect(tester.takeException(), isNull);
        await decirQue(tester);
        expect(find.text('Quién recibe'), findsWidgets);
        expect(tester.takeException(), isNull);
        await decirQuien(tester);
        await tocar(tester, 'cobrar-al-entregar');
        await escribir(tester, 'campo-cobro', '2 500');
        await tester.ensureVisible(find.byKey(const Key('quien-paga')));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await tocar(tester, 'seguir-domicilio');
        expect(tester.takeException(), isNull);
        expect(find.text('Un par de botas'), findsOneWidget);
        expect(find.text('Le cobra a Marta'), findsOneWidget);
        expect(
          tester
              .getRect(find.byKey(const Key('boton-pedir-ofertas')))
              .bottom,
          lessThanOrEqualTo(alto),
        );
        await tocar(tester, 'boton-pedir-ofertas');
        expect(tester.takeException(), isNull);

        final p = pedidos.pedidos.values.single;
        expect(p.nota, 'Un par de botas');
        expect(p.destinoPunto, isNotNull);
        expect(p.hora, isNull);
        expect(p.tipo, isNull);
        final d = p.domicilio!;
        expect((d.tipo, d.tamano), ('Paquete', 'Cabe en mochila'));
        expect((d.recibe, d.telefono), ('Marta Gil', '5 000 0000'));
        expect((d.cobro, d.paga), (2500, PagaEnvio.manda));
        // La calle, no lo que escribió la persona.
        expect(d.cerca, 'Calle Maceo');
        expect(find.text('Esperando precios'), findsOneWidget);
      },
    );
  }

  testWidgets('cada paso dice lo que falta y no deja seguir', (tester) async {
    movil(tester);
    await abrir(tester, PedidosFalso());
    await elegirDomicilio(tester);
    await tocar(tester, 'seguir-domicilio');
    expect(find.text('Falta dónde se entrega.'), findsOneWidget);
    await escribirDestino(tester, 'Terminal');
    // Sale del mapa sin señalarlo.
    Navigator.of(
      tester.element(find.byKey(const Key('boton-usar-punto'))),
    ).pop();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('falta-punto-entrega')), findsOneWidget);
    expect(find.text('Señala en el mapa dónde se entrega.'), findsOneWidget);
    await decirQue(tester);
    await tocar(tester, 'seguir-domicilio');
    expect(find.text('Falta el nombre de quien recibe.'), findsWidgets);
    // Volver es al paso de antes, sin perder nada.
    await tocar(tester, 'boton-volver');
    expect(find.text('Un par de botas'), findsOneWidget);
  });

  testWidgets('al volver al primer paso se ve lo elegido en «¿Qué se lleva?»', (
    tester,
  ) async {
    movil(tester);
    await abrir(tester, PedidosFalso(), escala: 2);
    await elegirDomicilio(tester);
    await escribirDestino(tester, 'Casa de Marta, número 118');
    await tocar(tester, 'boton-usar-punto');
    // La última de la fila, fuera de la vista al empezar.
    await tocar(tester, 'que-Otro');
    await tocar(tester, 'ocupa-Cabe en mochila');
    await escribir(tester, 'campo-que-es', 'Un par de botas');
    await tocar(tester, 'seguir-domicilio');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    final x = tester.getCenter(find.byKey(const Key('que-Otro'))).dx;
    final ancho =
        tester.view.physicalSize.width / tester.view.devicePixelRatio;
    expect(x, inExclusiveRange(0, ancho));
  });

  testWidgets('revisar enseña lo que verán los conductores', (tester) async {
    movil(tester);
    await abrir(tester, PedidosFalso());
    await hastaRevisar(tester);
    expect(find.textContaining('se entrega por «Calle Maceo»'), findsOneWidget);
    await tocar(tester, 'lo-que-no');
    expect(find.text('No se puede llevar'), findsOneWidget);
    expect(find.text('Animales vivos'), findsOneWidget);
    await tocar(tester, 'volver-al-pedido');
    expect(find.byKey(const Key('lo-que-ven')), findsOneWidget);
  });

  testWidgets('pasado el máximo lo dice al momento y deja seguir sin cobro', (
    tester,
  ) async {
    movil(tester);
    final pedidos = PedidosFalso();
    await abrir(tester, pedidos, memoria: encendida(cobroMax: 1000));
    await elegirDomicilio(tester);
    await decirQue(tester);
    await decirQuien(tester);
    await tocar(tester, 'cobrar-al-entregar');
    await escribir(tester, 'campo-cobro', '1001');
    expect(find.textContaining('Pasa del máximo'), findsOneWidget);
    expect(find.byKey(const Key('seguir-domicilio')), findsNothing);
    await tocar(tester, 'seguir-sin-cobro');
    await tocar(tester, 'boton-pedir-ofertas');
    expect(pedidos.pedidos.values.single.domicilio!.cobro, isNull);
  });

  testWidgets('sin red se guarda, y al reabrir se repite con el mismo id', (
    tester,
  ) async {
    movil(tester);
    final pedidos = PedidosFalso()..fallos['pedir'] = [sinRed];
    await abrir(tester, pedidos);
    await hastaRevisar(tester);
    await tocar(tester, 'boton-pedir-ofertas');
    expect(find.byKey(const Key('error-pedir')), findsOneWidget);
    expect(find.text('Mandar otra vez'), findsOneWidget);

    await reabrir(tester, pedidos);
    expect(sinEnviar(tester)?.dudoso, isTrue);
    await irAPedir(tester);
    // Ya estaba completo: queda a un toque.
    await tocar(tester, 'boton-pedir-ofertas');
    expect(pedidas(pedidos), ['pedir p1', 'pedir p1']);
    expect(pedidos.pedidos.values.single.domicilio!.recibe, 'Marta Gil');
  });

  testWidgets('si tras el corte cambia quién recibe, no quedan dos', (
    tester,
  ) async {
    movil(tester);
    final pedidos = PedidosFalso()
      ..fallos['pedir'] = [sinRed]
      ..guardarAntesDeFallar = true;
    await abrir(tester, pedidos);
    await hastaRevisar(tester);
    await tocar(tester, 'boton-pedir-ofertas');
    await tocar(tester, 'boton-volver');
    await escribir(tester, 'campo-recibe', 'Ana Ruiz');
    await tocar(tester, 'seguir-domicilio');
    await tocar(tester, 'boton-pedir-ofertas');
    expect(pedidos.solicitudes['p1']!.estado, EstadoSolicitud.cancelada);
    final abiertas = pedidos.solicitudes.values.where(
      (s) => s.estado == EstadoSolicitud.abierta,
    );
    expect(abiertas.single.domicilio!.recibe, 'Ana Ruiz');
  });

  testWidgets('lo escrito a medias sigue al cerrar la app', (tester) async {
    movil(tester);
    final pedidos = PedidosFalso();
    await abrir(tester, pedidos);
    await elegirDomicilio(tester);
    await decirQue(tester);
    await decirQuien(tester);
    await tester.pump(const Duration(seconds: 1));
    await reabrir(tester, pedidos);
    await irAPedir(tester);
    expect(find.text('Un par de botas'), findsOneWidget);
    await tocar(tester, 'seguir-domicilio');
    expect(find.text('Marta Gil'), findsOneWidget);
  });

  testWidgets('si se apaga a mitad lo explica, y el trayecto vale para un '
      'viaje', (tester) async {
    movil(tester);
    final pedidos = PedidosFalso()..fallos['pedir'] = [_apagada];
    await abrir(tester, pedidos);
    await hastaRevisar(tester);
    await tocar(tester, 'boton-pedir-ofertas');
    expect(find.byKey(const Key('domicilio-apagado')), findsOneWidget);
    await tocar(tester, 'pedir-un-viaje');
    expect(find.byKey(const Key('viaje-o-domicilio')), findsNothing);
    await tocar(tester, 'boton-pedir-ofertas');
    final p = pedidos.pedidos.values.single;
    expect(p.domicilio, isNull);
    expect(p.destino, 'Casa de Marta, número 118');
  });

  testWidgets('lo que rechaza el servidor lleva al paso donde se arregla', (
    tester,
  ) async {
    movil(tester);
    final pedidos = PedidosFalso()
      ..fallos['pedir'] = [
        const PedidoFallido(
          MotivoFallo.noValido,
          'El teléfono no vale',
          campo: 'telefono',
        ),
      ];
    await abrir(tester, pedidos);
    await hastaRevisar(tester);
    await tocar(tester, 'boton-pedir-ofertas');
    expect(find.text('El teléfono no vale'), findsOneWidget);
    expect(find.byKey(const Key('campo-telefono-recibe')), findsOneWidget);
  });

  testWidgets('se abre como la última vez', (tester) async {
    movil(tester);
    final pedidos = PedidosFalso();
    await abrir(tester, pedidos);
    await elegirDomicilio(tester);
    await tocar(tester, 'boton-volver');
    await reabrir(tester, pedidos);
    await irAPedir(tester);
    expect(find.text('Pedir domicilio'), findsOneWidget);
  });

  testWidgets('las listas de control sustituyen a las de fábrica', (
    tester,
  ) async {
    movil(tester);
    final consultas = <String?>[];
    await abrir(
      tester,
      PedidosFalso(),
      listas: (tiene) async {
        consultas.add(tiene);
        return {
          'v': 'a1',
          'tipos': [
            {'nombre': 'Flores', 'icono': 'inventado'},
          ],
          'tamanos': ['Un ramo'],
          'no_se_lleva': <dynamic>[],
        };
      },
    );
    await elegirDomicilio(tester);
    expect(find.byKey(const Key('que-Flores')), findsOneWidget);
    expect(find.byKey(const Key('ocupa-Un ramo')), findsOneWidget);
    expect(find.byKey(const Key('que-Comida')), findsNothing);
    expect(consultas, [null]);
    expect((await guardado()).keys, contains('copia.listasDomicilio'));
  });

  group('el código', () {
    Future<PedidosFalso> enCamino(
      WidgetTester tester,
      TelefonoFalso telefono, {
      String? codigo,
      double escala = 1,
    }) async {
      final pedidos = PedidosFalso()
        ..ofertas['s1'] = [oferta('o1', 150)]
        ..solicitudes['s1'] = Solicitud(
          id: 's1',
          estado: EstadoSolicitud.abierta,
          caducaEn: tester.binding.clock.now().add(const Duration(minutes: 28)),
          destino: 'Terminal',
          domicilio: Domicilio(
            tipo: 'Paquete',
            recibe: 'Marta Gil',
            telefono: '50000000',
            cobro: 2500,
            codigo: codigo,
          ),
        );
      await conPedido(tester, pedidos, telefono: telefono, escala: escala);
      expect(find.text('Elige quién lo lleva'), findsOneWidget);
      expect(find.byKey(const Key('solo-el-envio')), findsOneWidget);
      await tocar(tester, 'elegir-o1');
      return pedidos;
    }

    testWidgets('se abre el SMS escrito, a 360 dp con letra al 140 %', (
      tester,
    ) async {
      movil(tester, alto: 640);
      final telefono = TelefonoFalso();
      await enCamino(tester, telefono, codigo: '4827', escala: 1.4);
      expect(tester.takeException(), isNull);
      expect(find.text('Código para Marta'), findsOneWidget);
      expect(find.text('4 8 2 7'), findsOneWidget);
      await tocar(tester, 'mandar-codigo');
      expect(tester.takeException(), isNull);
      expect(telefono.llamadas, isEmpty);
      await tocar(tester, 'codigo-sms');
      expect(telefono.llamadas.single, startsWith('sms 50000000 '));
      expect(telefono.llamadas.single, contains('te manda un domicilio.'));
      expect(telefono.llamadas.single, contains('Codigo 4827'));
    });

    testWidgets('sin código no hay nada que mandar', (tester) async {
      movil(tester);
      await enCamino(tester, TelefonoFalso());
      expect(find.byKey(const Key('viaje-nombre')), findsOneWidget);
      expect(find.byKey(const Key('mandar-codigo')), findsNothing);
    });

    testWidgets('por WhatsApp va con el prefijo, y si no está lo dice', (
      tester,
    ) async {
      movil(tester);
      final telefono = TelefonoPagoFalso();
      await arrancar(
        tester,
        AuthFalso(conSesion: AuthFalso.yunior),
        telefonoPago: telefono,
      );
      showDialog<void>(
        context: tester.element(find.byType(Navigator).last),
        builder: (_) => const Dialog(
          child: CodigoDomicilio(
            domicilio: Domicilio(tipo: 'Paquete', telefono: '5000 0000'),
            codigo: '4827',
          ),
        ),
      ).ignore();
      await tester.pumpAndSettle();
      await tocar(tester, 'mandar-codigo');
      await tocar(tester, 'codigo-whatsapp');
      expect(telefono.mensajes.single, contains('5350000000'));
      expect(telefono.mensajes.single, contains('4827'));
    });

    test('dice quién manda y cuánto se paga, en un solo SMS', () {
      expect(
        textoCodigo('4827', nombre: 'Raúl Pérez', pagas: '1\u00A0500 CUP'),
        'Raul te manda un domicilio. Pagas 1 500 CUP al recibirlo. '
        'Codigo 4827: dilo solo cuando lo tengas.',
      );
      expect(
        textoCodigo('4827', pagas: 'el envío'),
        'Te mandan un domicilio. Pagas al recibirlo. '
        'Codigo 4827: dilo solo cuando lo tengas.',
      );
      final largo = textoCodigo(
        '4827',
        nombre: 'Maximiliano' * 3,
        pagas: '100\u00A0000 CUP y 1\u00A0000 USD',
      );
      // Alfabeto corto del SMS: 160 letras.
      expect(largo.length, lessThanOrEqualTo(160));
      expect(largo, matches(RegExp(r'^[A-Za-z0-9ñÑéü .,:]+$')));
      expect(numeroConPais('+53 5000 0000'), '5350000000');
    });
  });

  group('sin pantallas', () {
    test('cerca: la calle del punto, o el sitio más próximo, o nada', () async {
      const punto = LatLng(22.4, -79.9);
      final lugares = LugaresFalsos();
      expect(await cercaDe(lugares, punto), 'Calle Maceo');
      lugares.sitios[punto] = const Donde(calle: 'Calle Colón');
      expect(await cercaDe(lugares, punto), 'Calle Colón');
      lugares
        ..sitios.clear()
        ..cerca = LugarMapa(nombre: 'x' * 80, punto: punto);
      expect(await cercaDe(lugares, punto), hasLength(60));
      lugares.cerca = null;
      expect(await cercaDe(lugares, punto), isNull);
    });

    test('el cobro es un número entero, sin adivinar', () {
      final d = DomicilioEscrito()..cobrar = true;
      for (final (texto, importe) in [
        ('2 500', 2500),
        ('2500', 2500),
        ('25,50', null),
        ('2.500', null),
        ('-5', null),
        ('', null),
      ]) {
        expect((d..cobro = texto).importe, importe, reason: texto);
      }
      d.cobro = '5000';
      expect(d.errorCobro(5000), isNull);
      expect(d.errorCobro(4999), isNotNull);
      expect((d..cobrar = false).importe, isNull);
    });

    test('se guarda y se recupera entero', () {
      final d = DomicilioEscrito()
        ..tipo = 'Otro'
        ..recibe = 'Marta'
        ..cobrar = true
        ..cobro = '20'
        ..paga = PagaEnvio.recibe
        ..cerca = 'Calle Colón';
      final vuelta = DomicilioEscrito.desde(jsonDecode(jsonEncode(d.aCopia())));
      expect(vuelta.aCopia(), d.aCopia());
      expect(DomicilioEscrito.desde('raro').algo, isFalse);
    });

    test('unas listas sin qué elegir no valen', () {
      expect(ListasDomicilio.leer(null), isNull);
      expect(
        ListasDomicilio.leer({'tipos': <dynamic>[], 'tamanos': <dynamic>[]}),
        isNull,
      );
    });

    test('va a pedir_domicilio, y se entiende lo que contesta', () async {
      final peticiones = <(String, Map<String, dynamic>)>[];
      Map<String, dynamic>? fallo;
      final supabase = SupabaseClient(
        'http://prueba.test',
        'clave',
        authOptions: const AuthClientOptions(autoRefreshToken: false),
        httpClient: MockClient((r) async {
          peticiones.add((
            r.url.pathSegments.last,
            jsonDecode(r.body) as Map<String, dynamic>,
          ));
          return http.Response(
            jsonEncode(
              fallo ??
                  [
                    {
                      'id': 'p1',
                      'caduca_en': '2027-01-01T00:00:00Z',
                      'conductores_cerca': 2,
                    },
                  ],
            ),
            fallo == null ? 200 : 400,
            request: r,
            headers: {'content-type': 'application/json'},
          );
        }),
      );
      addTearDown(supabase.dispose);
      const pedido = NuevoPedido(
        id: 'p1',
        recogida: LatLng(22.4, -79.9),
        ciudad: 'Santa Clara',
        destinoPunto: LatLng(22.41, -79.91),
        domicilio: Domicilio(tipo: 'Paquete', tamano: 'Una caja', cobro: 20),
      );
      final repo = SupabasePedidos(supabase);
      await repo.pedirViaje(pedido);
      final (funcion, datos) = peticiones.single;
      expect(funcion, 'pedir_domicilio');
      expect(datos['p_domicilio'], containsPair('cobro', 20));
      expect(datos['p_domicilio'], containsPair('paga', 'manda'));

      fallo = {'code': 'PT410', 'message': 'x'};
      await expectLater(
        repo.pedirViaje(pedido),
        throwsA(
          isA<PedidoFallido>()
              .having((e) => e.motivo, 'motivo', MotivoFallo.apagada)
              .having((e) => e.mensaje, 'mensaje', yaNoEsta),
        ),
      );
      fallo = {'code': '23514', 'message': 'No', 'details': 'cobro'};
      await expectLater(
        repo.pedirViaje(pedido),
        throwsA(
          isA<PedidoFallido>().having((e) => e.campo, 'campo', 'cobro'),
        ),
      );
    });
  });
}
