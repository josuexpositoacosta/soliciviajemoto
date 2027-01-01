/// 8B4 · El pago con el servidor que entiende el id de cada pago, y con el de hoy, que no. Todos los números y tarjetas son
/// inventados.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
// La memoria que sigue ahí al cerrar la app solo hace falta aquí.
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';
import 'package:soliciviajemoto/core/red/aviso_red.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/features/auth/auth_repositorio.dart';
import 'package:soliciviajemoto/features/licencia/licencia.dart';
import 'package:soliciviajemoto/features/licencia/licencia_copia.dart';
import 'package:soliciviajemoto/features/licencia/mi_licencia_pantalla.dart';
import 'package:soliciviajemoto/features/pago/en_espera.dart';
import 'package:soliciviajemoto/features/pago/envio_pago.dart';
import 'package:soliciviajemoto/features/pago/ficha_pago.dart';
import 'package:soliciviajemoto/features/pago/mi_pago.dart';
import 'package:soliciviajemoto/features/pago/pago_guardado.dart';
import 'package:soliciviajemoto/features/pago/pago_repositorio.dart';
import 'package:soliciviajemoto/features/pago/recordatorios.dart';
import 'package:soliciviajemoto/features/pago/tarjeta_guardada.dart';
import 'package:soliciviajemoto/features/pedidos/pedidos_repositorio.dart'
    show nuevoIdProvider;
import 'package:soliciviajemoto/features/perfil/perfil.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    show AuthClientOptions, PostgrestException, SupabaseClient;

import 'diario_pago_test.dart'
    show AuthDe, Cuenta, LicenciaFija, Memoria, cuentaProvider;
import 'falsos.dart' hide guardado;
import 'inicio_test.dart' as inicio;
import 'pago_test.dart'
    show
        abrirPago,
        clave,
        elegirPago,
        guardado,
        pegarYMandar,
        portapapeles;
import 'pausa_test.dart' show pausa;

const numero = 'FALSO00000001';
const otroNumero = 'FALSO00000002';
const sinRed = SocketException('sin red');

const porPagar = <String, dynamic>{
  'debe': true,
  'deuda': 'deuda-1',
  'vence': '2027-07-02T16:00:00+00:00',
  'para': '2027-07-07T16:00:00+00:00',
  'plan': {'nombre': 'Normal', 'importe': 500, 'moneda': 'CUP', 'dias': 30},
  'cobro': {
    'id': 'tarjeta-1',
    'banco': 'BPA',
    'tarjeta': '0000111122223333',
    'titular': 'Titular Inventado',
    'telefono': '50000000',
  },
  'tarjetas': [
    {
      'id': 'tarjeta-2',
      'nombre': 'Segunda',
      'banco': 'BANDEC',
      'tarjeta': '0000111122224444',
      'telefono': '50000001',
    },
  ],
  'confirmacion': 'obligatoria',
  'buscar_h': 6,
  'codigos': {
    'entrar': '*444*40*XX#',
    'transferir': '*444*45#',
    'salir': '*444*70#',
    'operaciones': '*444*48#',
  },
  'bancos': [
    {'nombre': 'BPA', 'codigo': '01'},
    {'nombre': 'BANDEC', 'codigo': '02'},
  ],
};

/// `mi_pago` con su pago en la lista: sin a dónde pagar.
Map<String, dynamic> buscando(List<Map<String, dynamic>> avisos) => {
  for (final e in porPagar.entries)
    if (!const {'cobro', 'tarjetas', 'codigos', 'bancos'}.contains(e.key))
      e.key: e.value,
  'estado': 'en_revision',
  'avisos': avisos,
};

/// El servidor de 8B2 o, con [conId] en false, el de hoy.
class Servidor implements PagoRepositorio {
  bool conId = true;
  Map<String, dynamic> datos = porPagar;
  Map<String, dynamic> respuesta = {
    'estado': 'en_revision',
    'espera': 'esperando',
    'antes': '2027-07-08T10:00:00+00:00',
    'aviso': 7,
  };
  Exception? fallo;

  /// Recibe el aviso, y la respuesta se corta.
  bool cortada = false;
  Completer<void>? espera;

  /// Los ids con que se pidió `mi_pago`. null: como las apps de antes.
  final vistos = <String?>[];
  final avisos = <Map<String, dynamic>>[];

  /// Los de la llamada de antes.
  final deAntes = <String?>[];

  /// Antes de contestar `mi_pago`.
  Future<void> Function()? alMirar;

  @override
  Future<Map<String, dynamic>> misAvisos({int? desde}) async =>
      throw noConoceElId;

  @override
  Future<Map<String, dynamic>> miPago({
    required bool adelantado,
    String? id,
    String? pasos,
  }) async {
    if (fallo != null) throw fallo!;
    if (id != null && !conId) throw noConoceElId;
    vistos.add(id);
    await alMirar?.call();
    return datos;
  }

  @override
  Future<Map<String, dynamic>> avisarConId(Map<String, dynamic> datos) async {
    if (fallo is SocketException) throw fallo!;
    if (!conId) throw noConoceElId;
    if (fallo != null) throw fallo!;
    avisos.add(datos);
    final r = respuesta;
    await espera?.future;
    if (cortada) throw TimeoutException('cortada');
    return r;
  }

  @override
  Future<Map<String, dynamic>> avisarPago(String? numero) async {
    if (fallo != null) throw fallo!;
    deAntes.add(numero);
    if (cortada) throw TimeoutException('cortada');
    return {'estado': 'en_revision'};
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  group('lo que se manda, por la red', () {
    /// La función y sus datos.
    late List<List<Object>> enviado;
    late SupabaseClient supabase;
    late DateTime ahora;
    late AvisosConId servidor;

    /// El servidor de hoy, que solo conoce `p_pagar` y `p_numero`.
    var deHoy = false;

    /// Entiende el id, y no lo que no cuadra.
    var sinDescuadre = false;

    setUp(() {
      enviado = [];
      deHoy = sinDescuadre = false;
      ahora = DateTime(2027, 7);
      supabase = SupabaseClient(
        'http://prueba.test',
        'clave',
        authOptions: const AuthClientOptions(autoRefreshToken: false),
        httpClient: MockClient((r) async {
          final datos = r.body.isEmpty
              ? <String, dynamic>{}
              : (jsonDecode(r.body) as Map<String, dynamic>?) ?? {};
          final funcion = r.url.pathSegments.last;
          enviado.add([funcion, datos]);
          final no =
              deHoy && datos.containsKey('p_id') ||
              sinDescuadre && datos.containsKey('p_tarjeta_fin');
          return http.Response(
            jsonEncode(
              no
                  ? {
                      'code': 'PGRST202',
                      'message': 'Could not find the function',
                    }
                  : funcion == 'mi_pago'
                  ? {'debe': true}
                  : {'estado': 'en_revision'},
            ),
            no ? 404 : 200,
            request: r,
            headers: {'content-type': 'application/json'},
          );
        }),
      );
      servidor = AvisosConId(SupabasePagoRepositorio(supabase), () => ahora);
    });
    tearDown(() => supabase.dispose());

    const completo = AvisoPago(
      id: 'id-1',
      respuesta: RespuestaPago.si,
      numero: numero,
      origen: 'sms',
      deuda: 'deuda-1',
      importe: 500,
      tarjetaId: 'tarjeta-1',
      hace: Duration(minutes: 2, milliseconds: 300),
    );

    test('todos los datos, con los nombres del servidor', () async {
      expect(servidor.aceptaId, isTrue);
      await servidor.avisar(completo);
      await servidor.avisar(
        const AvisoPago(id: 'id-2', respuesta: RespuestaPago.noSe),
      );
      await servidor.avisar(
        const AvisoPago(id: 'id-2', respuesta: RespuestaPago.no),
        solo: true,
      );
      await servidor.miPago(adelantado: true, id: 'id-3');
      expect(enviado.map((e) => e.last), [
        {
          'p_numero': numero,
          'p_id': 'id-1',
          'p_respuesta': 'si',
          'p_origen': 'sms',
          'p_deuda': 'deuda-1',
          'p_importe': 500,
          'p_tarjeta': 'tarjeta-1',
          'p_hace_s': 120,
        },
        {'p_id': 'id-2', 'p_respuesta': 'no_se'},
        {'p_id': 'id-2', 'p_respuesta': 'no'},
        {'p_pagar': true, 'p_id': 'id-3'},
      ]);
    });

    test('lo que no cuadra va con el aviso y sobrevive a un apagado', () async {
      final f = const FichaPago(id: 'id-1', orden: 1).conNumero(
        numero,
        const DatosVistos(importe: 500, moneda: 'CUP', tarjetaFin: '3333'),
        origen: 'sms',
        descuadre: (importe: 300, moneda: 'USD', tarjetaFin: '9999'),
      );
      final leida = FichaPago.leer(f.id, f.aTexto());
      expect(leida.descuadre, f.descuadre);
      expect(
        AvisoPago.de(leida).aParametros(),
        allOf(
          containsPair('p_importe', 300),
          containsPair('p_moneda', 'USD'),
          containsPair('p_tarjeta_fin', '9999'),
        ),
      );
      // Contestar con el mismo número lo conserva; otro número lo quita.
      expect(f.conNumero(numero, const DatosVistos()).descuadre, isNotNull);
      final otra = f.conNumero('FALSO00000099', const DatosVistos());
      expect(otra.descuadre, isNull);
      expect(AvisoPago.de(otra).aParametros()['p_importe'], 500);

      // Un servidor que no lo entiende recibe el aviso igual, y se le sigue hablando con id.
      sinDescuadre = true;
      expect((await servidor.avisar(AvisoPago.de(leida))).estado, 'en_revision');
      expect(enviado, hasLength(2));
      expect(enviado.last.last, isNot(contains('p_tarjeta_fin')));
      expect(enviado.last.last, containsPair('p_id', 'id-1'));
      expect(servidor.aceptaId, isTrue);
    });

    test('lo que dice el servidor que no cuadra', () {
      AvisoServidor aviso(Object? f) => AvisoServidor.desde({
        'id': 'x',
        'estado': 'a_mano',
        'no_cuadra': f,
      })!;
      expect(
        aviso({'importe': 300}).descuadre,
        (importe: 300, moneda: null, tarjetaFin: null),
      );
      expect(aviso({'raro': 1}).descuadre, isNull);
      expect(aviso('raro').descuadre, isNull);
    });

    test('un origen desconocido no estropea el aviso', () {
      final p = const AvisoPago(
        id: 'x',
        respuesta: RespuestaPago.si,
        numero: numero,
        origen: 'otro',
      ).aParametros();
      expect(p.containsKey('p_origen'), isFalse);
    });

    test('el de hoy: la llamada de antes, y no se prueba cada vez', () async {
      deHoy = true;
      expect((await servidor.miPago(adelantado: false, id: 'x'))['debe'], true);
      expect(servidor.aceptaId, isFalse);
      expect((await servidor.avisar(completo)).estado, 'en_revision');
      expect(enviado, [
        [
          'mi_pago',
          {'p_id': 'x'},
        ],
        ['mi_pago', <String, dynamic>{}],
        [
          'avisar_pago',
          {'p_numero': numero},
        ],
      ]);
      // Se actualizó con la app abierta.
      deHoy = false;
      ahora = ahora.add(AvisosConId.otraVez);
      enviado.clear();
      await servidor.avisar(completo);
      expect(enviado.single.last, containsPair('p_id', 'id-1'));
      expect(servidor.aceptaId, isTrue);
    });

    test('el de hoy: sin número solo si lo pide la persona, y nunca un «no»', () async {
      deHoy = true;
      const sinNumero = AvisoPago(id: 'x', respuesta: RespuestaPago.si);
      const no = AvisoPago(
        id: 'x',
        respuesta: RespuestaPago.no,
        numero: numero,
      );
      await expectLater(
        servidor.avisar(sinNumero, solo: true),
        throwsA(isA<AvisoSinId>()),
      );
      await expectLater(servidor.avisar(no), throwsA(isA<AvisoSinId>()));
      expect(enviado, hasLength(1));
      await servidor.avisar(sinNumero);
      expect(enviado.last, ['avisar_pago', <String, dynamic>{}]);
    });

    test('un fallo cualquiera no cuenta como que no lo entiende', () async {
      final roto = AvisosConId(
        Servidor()..fallo = const PostgrestException(message: 'x', code: '500'),
        () => ahora,
      );
      await expectLater(
        roto.avisar(completo),
        throwsA(isA<PostgrestException>()),
      );
      expect(roto.aceptaId, isTrue);
    });
  });

  group('lo que contesta', () {
    test('mi_pago entero', () {
      final p = MiPago.desde({
        ...porPagar,
        'avisos': [
          {
            'id': 'id-1',
            'aviso': 7,
            'estado': 'a_mano',
            'numero': numero,
            'importe': 500,
            'moneda': 'CUP',
            'tarjeta': '3333',
            'en': '2027-07-07T10:00:00+00:00',
          },
        ],
      });
      expect(p.deuda, 'deuda-1');
      expect((p.cobro?.id, p.cobro?.banco), ('tarjeta-1', 'BPA'));
      expect(p.tarjetas.single.nombre, 'Segunda');
      expect(p.confirmacion, 'obligatoria');
      expect(p.buscar, const Duration(hours: 6));
      expect(p.codigos?.operaciones, '*444*48#');
      expect(p.bancos.last.codigo, '02');
      final a = p.avisos.single;
      expect((a.id, a.corto, a.paso), ('id-1', 7, PasoEspera.aMano));
      expect((a.numero, a.tarjetaFin), (numero, '3333'));
    });

    test('lo que falta o viene de otra forma se salta', () {
      final p = MiPago.desde({
        'debe': 'quizas',
        'plan': {'importe': 500},
        'vence': 7,
        'cobro': 'x',
        'tarjetas': [
          1,
          {'id': 'sin tarjeta'},
        ],
        'codigos': [1],
        'buscar_h': 'seis',
        'bancos': {'a': 1},
        'avisos': [
          {'estado': 'esperando'},
          {'id': 'y'},
          {'id': 'z', 'estado': 'uno_nuevo', 'importe': '5'},
        ],
        'historial': [
          {'en': 'ayer'},
        ],
        'algo_nuevo': {'a': 1},
      });
      expect(p.debe, isFalse);
      expect((p.plan, p.vence, p.cobro, p.buscar), (null, null, null, null));
      expect(p.tarjetas, isEmpty);
      expect(p.bancos, isEmpty);
      expect(p.historial, isEmpty);
      expect(p.avisos.single.paso, PasoEspera.otro);
      expect(MiPago.desde(const {}).avisos, isEmpty);
    });

    test('un estado desconocido cuenta como que lo tiene', () {
      expect(MiPago.desde(const {'estado': 'nuevo'}).enRevision, isTrue);
      final r = ResultadoAviso.desde(const {
        'estado': 'nuevo',
        'espera': 'otra_cosa',
      });
      expect(r.estado, 'en_revision');
      expect(r.espera?.paso, PasoEspera.otro);
      final f = const FichaPago(id: 'x', orden: 1)
          .contestada(RespuestaPago.si, null);
      final despues = FichaPago.leer('x', f.conRespuesta(r, f)!.aTexto());
      expect(despues.servidor, ServidorPago.loTiene);
      expect(despues.espera?.loTiene, isTrue);
      expect(despues.respuesta, RespuestaPago.si);
      expect(
        () => ResultadoAviso.desde(const {'espera': 'esperando'}),
        throwsFormatException,
      );
    });

    test('los rechazos: en llano, con salida, y sin decir que no pagó', () {
      for (final detalle in ['avisos_abiertos', 'muchos_numeros']) {
        final e = PostgrestException(
          message: 'Del servidor',
          code: 'PT409',
          details: detalle,
        );
        expect(motivoNegado(e), detalle);
        final texto = textoRechazo(e);
        expect(textoNegado(detalle), texto);
        expect(texto, contains('escríbenos'));
        expect(texto, contains('guardado'));
        expect(texto.toLowerCase(), isNot(contains('no pagaste')));
      }
      const nuevo = PostgrestException(
        message: 'Uno nuevo',
        code: 'PT409',
        details: 'algo',
      );
      expect(textoRechazo(nuevo), 'Uno nuevo');
      expect(motivoNegado(nuevo), 'PT409');
      expect(
        textoRechazo(const PostgrestException(message: 'boom', code: '500')),
        isNot(contains('boom')),
      );
    });
  });

  group('el diario', () {
    late Memoria memoria;
    late Servidor servidor;
    late AvisoRedFalso red;
    var ids = 0;
    ProviderContainer? abierta;

    setUp(() {
      memoria = Memoria();
      SharedPreferencesStorePlatform.instance = memoria;
      SharedPreferences.resetStatic();
      servidor = Servidor();
      red = AvisoRedFalso();
      ids = 0;
      abierta = null;
    });
    tearDown(() => abierta?.dispose());

    /// Abre la app desde cero: solo queda lo escrito en [memoria].
    Future<ProviderContainer> abrir() async {
      abierta?.dispose();
      SharedPreferences.resetStatic();
      late final ProviderContainer app;
      app = ProviderContainer(
        overrides: [
          cuentaProvider.overrideWith(() => Cuenta('a')),
          usuarioConPerfilProvider.overrideWith(
            (ref) => ref.watch(cuentaProvider),
          ),
          authRepositorioProvider.overrideWithValue(
            AuthDe(() => app.read(cuentaProvider)),
          ),
          licenciaProvider.overrideWith(LicenciaFija.new),
          pagoRepositorioProvider.overrideWithValue(servidor),
          avisoRedProvider.overrideWithValue(red),
          relojProvider.overrideWithValue(() => DateTime(2027, 7)),
          arranqueProvider.overrideWithValue(() async => null),
          nuevoIdProvider.overrideWithValue(() => 'f${++ids}'),
        ],
      );
      abierta = app;
      app.listen(pagoGuardadoProvider, (_, _) {});
      await pumpEventQueue();
      return app;
    }

    PagoGuardado ver(ProviderContainer app) => app.read(pagoGuardadoProvider);
    PagoGuardadoControl diario(ProviderContainer app) =>
        app.read(pagoGuardadoProvider.notifier);
    final vistos = DatosVistos.de(MiPago.desde(porPagar), adelantado: false);
    Future<String> escrito() async => jsonEncode(await memoria.getAll());

    test('el id se escribe antes de pedir a dónde pagar', () async {
      final app = await abrir();
      var antes = '';
      servidor.alMirar = () async => antes = await escrito();
      await diario(app).mirar(adelantado: false);
      expect(servidor.vistos, ['f1']);
      expect(antes, contains('diario_pago.a.f1'));
      final f = ver(app).fichas.single;
      expect((f.soloVista, f.datos.deuda), (true, 'deuda-1'));
      expect(f.datos.tarjetaId, 'tarjeta-1');
      // Mirar no es haber empezado: la app se ve igual.
      expect(ver(app).aMedias, isFalse);
      // Borrar una casilla vacía tampoco.
      await diario(app).anotarNumero('', vistos);
      expect(ver(app).aMedias, isFalse);

      // Se apagó: es el mismo pago, también al tocar algo.
      final otra = await abrir();
      await diario(otra).mirar(adelantado: false);
      await diario(otra).paso(PasoPago.tarjeta, vistos);
      expect(servidor.vistos, ['f1', 'f1']);
      expect(ver(otra).fichas.single.id, 'f1');
      expect(ver(otra).aMedias, isTrue);
    });

    test('si no le toca pagar no queda nada empezado', () async {
      servidor.datos = {...porPagar}
        ..remove('debe')
        ..remove('cobro');
      final app = await abrir();
      await diario(app).mirar(adelantado: false);
      expect(ver(app).fichas, isEmpty);
      expect(await escrito(), isNot(contains('diario_pago')));
    });

    test('la tarjeta se guarda aparte y con su fecha; lo que no se conoce, no', () async {
      servidor.datos = {...porPagar, 'cobro_nuevo': '0000111122225555'};
      final app = await abrir();
      await diario(app).mirar(adelantado: false);
      final todo = await escrito();
      expect(todo, isNot(contains('0000111122225555')));
      final datos = jsonEncode(ver(app).datos);
      for (final t in ['0000111122223333', '0000111122224444', 'Titular']) {
        expect(datos, isNot(contains(t)));
      }
      // Al abrir otra vez sin internet, sigue ahí.
      final otra = await abrir();
      final tarjeta = ver(otra).tarjeta!;
      expect(tarjeta.vista.toLocal(), DateTime(2027, 7));
      final p = ver(otra).vistoConTarjeta!;
      expect(p.cobro?.tarjeta, '0000111122223333');
      expect(p.cobro?.id, 'tarjeta-1');
      expect(p.tarjetas.single.tarjeta, '0000111122224444');
      expect(ver(otra).datos?['codigos'], isNotNull);
    });

    test('la tarjeta se quita si el servidor deja de enseñarla', () async {
      for (final datos in <Map<String, dynamic>>[
        {'gratis': true},
        buscando([
          {'id': 'f1', 'estado': 'esperando'},
        ]),
        {...porPagar}..remove('cobro'),
      ]) {
        servidor.datos = porPagar;
        final app = await abrir();
        await diario(app).mirar(adelantado: false);
        expect(ver(app).tarjeta, isNotNull);
        servidor.datos = datos;
        await diario(app).mirar(adelantado: false);
        expect(ver(app).tarjeta, isNull);
        expect(await escrito(), isNot(contains('0000111122223333')));
      }
    });

    test('se guarda con los días que manda el servidor, o 7', () async {
      for (final (dias, gracia) in [(3, 3), (null, 7)]) {
        servidor.datos = {...porPagar, 'tarjeta_gracia_dias': ?dias};
        final app = await abrir();
        await diario(app).mirar(adelantado: false);
        expect(ver(app).tarjeta?.gracia, Duration(days: gracia));
        final otra = await abrir();
        expect(ver(otra).tarjeta?.gracia, Duration(days: gracia));
      }
    });

    test('caducada no se lee, y se borra del teléfono', () async {
      final vieja = TarjetaGuardada(
        datos: MiPago.soloTarjetas(porPagar),
        vista: DateTime(2027, 7).subtract(const Duration(days: 7)),
      );
      await memoria.setValue(
        'String',
        'flutter.copia.tarjetaPago',
        jsonEncode({'usuario': 'a', 'datos': vieja.aMapa()}),
      );
      final app = await abrir();
      expect(ver(app).tarjeta, isNull);
      expect(await escrito(), isNot(contains('0000111122223333')));
    });

    test('«espera» y «antes» se guardan y se leen', () async {
      final app = await abrir();
      await diario(app).mirar(adelantado: false);
      await diario(app).avisar(vistos, numero: numero, origen: 'sms');
      expect(servidor.avisos.single['p_id'], 'f1');
      expect(servidor.avisos.single['p_deuda'], 'deuda-1');
      final otra = await abrir();
      expect(ver(otra).espera?.paso, PasoEspera.esperando);
      expect(ver(otra).espera?.antes, DateTime.utc(2027, 7, 8, 10));
      expect(ver(otra).enRevision, isTrue);

      servidor.datos = buscando([
        {'id': 'f1', 'estado': 'encontrado', 'numero': numero},
      ]);
      await diario(otra).mirar(adelantado: false);
      expect(ver(otra).espera?.paso, PasoEspera.encontrado);
      expect(ver(otra).espera?.antes, isNull);
      expect(ver(otra).fichas, hasLength(1));
    });

    test('el servidor ya lo tenía con otro id: se queda con ese', () async {
      final app = await abrir();
      await diario(app).paso(PasoPago.esperarSms, vistos);
      servidor.respuesta = {...servidor.respuesta, 'id': 'el-de-antes'};
      await diario(app).avisar(vistos);
      var f = ver(app).fichas.single;
      // La de aquí no cambia de clave: el SMS que se espera sigue siendo suyo.
      expect((f.id, f.idAviso), ('f1', 'el-de-antes'));
      expect(f.pasos, {PasoPago.esperarSms});

      final otra = await abrir();
      await diario(otra).avisar(vistos, numero: numero);
      expect(servidor.avisos.last['p_id'], 'el-de-antes');
      f = ver(otra).fichas.single;
      expect((f.numero, f.idAviso), (numero, 'el-de-antes'));
    });

    test('dos fichas que son el mismo pago quedan en una', () async {
      final app = await abrir();
      await diario(app).avisar(vistos, numero: numero);
      await diario(app).paso(PasoPago.tarjeta, vistos);
      expect(ver(app).fichas, hasLength(2));
      servidor.respuesta = {...servidor.respuesta, 'id': 'f1'};
      await diario(app).avisar(vistos, numero: numero);
      final f = ver(app).fichas.single;
      expect((f.idAviso, f.numero), ('f1', numero));
      expect(f.pasos, {PasoPago.tarjeta});
      expect(ver(await abrir()).fichas, hasLength(1));
    });

    test('app instalada otra vez, sin contestar: es el que ya empezó', () async {
      servidor.datos = {
        ...porPagar,
        'avisos': [
          {'id': 'viejo', 'estado': 'empezado'},
        ],
      };
      final app = await abrir();
      await diario(app).mirar(adelantado: false);
      expect(ver(app).fichas.single.idAviso, 'viejo');
      await diario(app).responder(RespuestaPago.noSe, vistos);
      await pumpEventQueue();
      expect(servidor.avisos.single, containsPair('p_id', 'viejo'));
      expect(servidor.avisos.single, containsPair('p_respuesta', 'no_se'));
    });

    test('app instalada otra vez, ya avisado: el número completa ese', () async {
      servidor.datos = buscando([
        {
          'id': 'viejo',
          'estado': 'esperando',
          'antes': '2027-07-08T10:00:00+00:00',
        },
      ]);
      final app = await abrir();
      await diario(app).mirar(adelantado: false);
      final f = ver(app).fichas.single;
      expect((f.idAviso, f.servidor), ('viejo', ServidorPago.loTiene));
      expect(ver(app).espera?.paso, PasoEspera.esperando);
      expect(ver(app).aMedias, isFalse);
      await diario(app).avisar(vistos, numero: numero);
      expect(servidor.avisos.single['p_id'], 'viejo');

      servidor.datos = {...porPagar}
        ..remove('debe')
        ..remove('cobro');
      final r = await diario(app).mirar(adelantado: false);
      expect(r.confirmado, isTrue);
      expect(ver(app).fichas, isEmpty);
    });

    test('dos pagos: se cierra el confirmado y el otro sigue', () async {
      final app = await abrir();
      await diario(app).avisar(vistos, numero: numero);
      await diario(app).paso(PasoPago.tarjeta, vistos);
      await diario(app).avisar(vistos, numero: otroNumero);
      servidor.datos = {
        ...buscando([
          {'id': 'f2', 'estado': 'esperando', 'numero': otroNumero},
        ]),
        'historial': [
          {'en': '2027-07-07T12:00:00+00:00', 'importe': 500, 'moneda': 'CUP'},
        ],
      };
      final r = await diario(app).mirar(adelantado: false);
      expect(r.confirmado, isTrue);
      expect(ver(app).fichas.single.numero, otroNumero);
    });

    test('rechazado por un administrador: se sabe cuál', () async {
      final app = await abrir();
      await diario(app).avisar(vistos, numero: numero);
      servidor.datos = {
        ...porPagar,
        'estado': 'rechazado',
        'motivo': 'No está',
        'avisos': [
          {'id': 'f1', 'estado': 'rechazado', 'numero': numero},
        ],
      };
      await diario(app).mirar(adelantado: false);
      expect(ver(app).fichas.single.servidor, ServidorPago.rechazado);
      expect(ver(app).espera, isNull);
      // Corrige el número: se busca, pero no se le promete que trabaja.
      await diario(app).avisar(vistos, numero: otroNumero);
      expect(servidor.avisos.last['p_id'], 'f1');
      expect(ver(app).espera?.loTiene, isTrue);
      expect(ver(app).sigueTrabajando(pausa('sin_pagar')), isFalse);
    });

    group('de más: lo que debía ya se pagó con otro', () {
      const suyo = {
        'id': 'f1',
        'estado': 'esperando',
        'numero': numero,
        'de_mas': true,
      };
      final loSiguiente = {
        ...porPagar,
        'deuda': 'deuda-2',
        'avisos': [suyo],
      };

      void libre(ProviderContainer app) {
        final g = ver(app);
        expect(g.fichas.first.deMas, isTrue);
        expect(g.fichas.first.servidor, ServidorPago.loTiene);
        expect((g.enRevision, g.espera, g.aMedias), (false, null, false));
        expect(g.sigueTrabajando(pausa('sin_pagar')), isFalse);
      }

      test('lo dice mi_pago: puede pagar lo siguiente, que es otro', () async {
        final app = await abrir();
        await diario(app).avisar(vistos, numero: numero);
        expect(ver(app).enRevision, isTrue);
        servidor.datos = loSiguiente;
        final r = await diario(app).mirar(adelantado: false);
        expect((r.confirmado, r.pago.avisos.single.deMas), (false, true));
        libre(app);
        // Ya se sabía: lo siguiente se pide y se avisa con su propio id.
        await diario(app).mirar(adelantado: false);
        expect(servidor.vistos, ['f1', 'f2']);
        await diario(app).avisar(vistos, numero: otroNumero);
        expect(servidor.avisos.last['p_id'], 'f2');
        expect(ver(app).espera?.paso, PasoEspera.esperando);
        expect(ver(app).fichas, hasLength(2));
      });

      test('lo dice avisar_pago, y se recuerda al abrir otra vez', () async {
        final app = await abrir();
        await diario(app).mirar(adelantado: false);
        servidor.respuesta = {...servidor.respuesta, 'de_mas': true};
        await diario(app).avisar(vistos, numero: numero);
        expect(ver(app).datos?['estado'], isNull);
        libre(app);
        libre(await abrir());
      });

      test('se rechaza: no se da por confirmado', () async {
        final app = await abrir();
        servidor.respuesta = {...servidor.respuesta, 'de_mas': true};
        await diario(app).avisar(vistos, numero: numero);
        servidor.datos = {
          ...porPagar,
          'historial': [
            {
              'en': '2027-07-07T12:00:00+00:00',
              'importe': 500,
              'moneda': 'CUP',
            },
          ],
        };
        final r = await diario(app).mirar(adelantado: false);
        expect(r.confirmado, isFalse);
      });

      test('se deshace el otro pago: vuelve a contar', () async {
        final app = await abrir();
        servidor.respuesta = {...servidor.respuesta, 'de_mas': true};
        await diario(app).avisar(vistos, numero: numero);
        servidor.datos = buscando([{...suyo}..remove('de_mas')]);
        await diario(app).mirar(adelantado: false);
        expect(ver(app).espera?.paso, PasoEspera.esperando);
        expect(ver(app).fichas.single.deMas, isFalse);
      });
    });

    group('«no»', () {
      const cerrado = {'estado': 'cerrado'};

      test('cierra lo empezado también en el servidor', () async {
        servidor.respuesta = cerrado;
        final app = await abrir();
        await diario(app).paso(PasoPago.abrir, vistos);
        await diario(app).responder(RespuestaPago.no, vistos);
        await pumpEventQueue();
        expect(servidor.avisos.single, containsPair('p_respuesta', 'no'));
        expect(ver(app).fichas, isEmpty);
        expect(ver(app).enRevision, isFalse);
        // No hay nada nuevo que enseñar.
        expect(ver(app).respuestasSolas, 0);
      });

      test('sin red espera, y sale antes de volver a mirar', () async {
        servidor
          ..respuesta = cerrado
          ..fallo = sinRed;
        final app = await abrir();
        await diario(app).responder(RespuestaPago.no, vistos);
        await pumpEventQueue();
        expect(ver(app).aMedias, isFalse);
        expect(ver(app).fichas.single.porMandar, isTrue);
        servidor.fallo = null;
        await diario(app).mirar(adelantado: false);
        expect(servidor.avisos.single, containsPair('p_id', 'f1'));
        expect(servidor.vistos, ['f2']);
        expect(ver(app).fichas.single.soloVista, isTrue);
      });

      test('vuelve a los datos antes de que salga: ya no vale', () async {
        servidor.fallo = sinRed;
        final app = await abrir();
        await diario(app).responder(RespuestaPago.no, vistos);
        await pumpEventQueue();
        await diario(app).paso(PasoPago.abrir, vistos);
        servidor.fallo = null;
        await diario(app).enviarPendientes();
        expect(servidor.avisos, isEmpty);
        expect(ver(app).fichas.single.porPreguntar, isTrue);
      });

      test('cambia a «sí» con el «no» viajando: el «sí» sale después', () async {
        final viaje = servidor.espera = Completer();
        servidor.respuesta = cerrado;
        final app = await abrir();
        await diario(app).responder(RespuestaPago.no, vistos);
        await pumpEventQueue();
        final si = diario(app).avisar(vistos);
        await pumpEventQueue();
        servidor
          ..espera = null
          ..respuesta = {'estado': 'en_revision', 'espera': 'esperando'};
        viaje.complete();
        expect((await si).estado, 'en_revision');
        expect(
          [for (final a in servidor.avisos) a['p_respuesta']],
          ['no', 'si'],
        );
        expect(ver(app).fichas.single.servidor, ServidorPago.loTiene);
      });
    });

    test('respuesta cortada: sin número también se repite, igual', () async {
      servidor.cortada = true;
      final app = await abrir();
      await expectLater(
        diario(app).avisar(vistos),
        throwsA(isA<TimeoutException>()),
      );
      expect(ver(app).fichas.single.porMandar, isTrue);
      servidor.cortada = false;
      final otra = await abrir();
      expect(servidor.avisos, hasLength(2));
      expect(servidor.avisos.first, servidor.avisos.last);
      expect(ver(otra).fichas.single.porMandar, isFalse);
      await diario(otra).enviarPendientes();
      expect(servidor.avisos, hasLength(2));
    });

    test('otra cuenta no manda lo de la primera ni ve su espera', () async {
      servidor.fallo = sinRed;
      final app = await abrir();
      await diario(app).responder(RespuestaPago.noSe, vistos);
      await pumpEventQueue();
      servidor.fallo = null;
      app.read(cuentaProvider.notifier).abrir('b');
      app.read(pagoGuardadoProvider);
      await pumpEventQueue();
      await diario(app).mirar(adelantado: false);
      expect(servidor.avisos, isEmpty);
      expect(servidor.vistos, ['f2']);
      expect(ver(app).espera, isNull);
      app.read(cuentaProvider.notifier).abrir('a');
      app.read(pagoGuardadoProvider);
      await pumpEventQueue();
      expect(servidor.avisos.single['p_id'], 'f1');
      expect(ver(app).espera?.paso, PasoEspera.esperando);
    });

    test('demasiados avisos: se queda guardado y se sabe por qué', () async {
      servidor.fallo = const PostgrestException(
        message: 'x',
        code: 'PT409',
        details: 'avisos_abiertos',
      );
      final app = await abrir();
      await expectLater(
        diario(app).avisar(vistos, numero: numero),
        throwsA(isA<PostgrestException>()),
      );
      final f = ver(await abrir()).fichas.single;
      expect((f.numero, f.porMandar), (numero, false));
      expect(textoNegado(f.negado), isNotNull);
    });

    group('el servidor de hoy', () {
      setUp(() => servidor.conId = false);

      test('todo sigue como antes', () async {
        final app = await abrir();
        await diario(app).mirar(adelantado: false);
        expect(servidor.vistos, [null]);
        expect(await escrito(), isNot(contains('0000111122223333')));
        await diario(app).avisar(vistos, numero: numero);
        expect(servidor.deAntes, [numero]);
        expect(ver(app).enRevision, isTrue);
        expect(ver(app).espera, isNull);
      });

      test('sin número: una vez, y cortada no se repite sola', () async {
        servidor.cortada = true;
        final app = await abrir();
        await expectLater(
          diario(app).avisar(vistos),
          throwsA(isA<TimeoutException>()),
        );
        servidor.cortada = false;
        final otra = await abrir();
        await diario(otra).enviarPendientes();
        expect(servidor.deAntes, [null]);
        expect(ver(otra).fichas.single.porMandar, isTrue);
        // Se actualiza el servidor: ya se puede repetir.
        servidor.conId = true;
        await abrir();
        expect(servidor.avisos.single['p_id'], 'f1');
      });

      test('un «no» con número no se manda como que pagó', () async {
        final app = await abrir();
        await diario(app).anotarNumero(numero, vistos);
        await diario(app).responder(RespuestaPago.no, vistos);
        await pumpEventQueue();
        await abrir();
        expect(servidor.deAntes, isEmpty);
      });

      test('avisado antes de actualizarse: después es ese mismo aviso', () async {
        final app = await abrir();
        await diario(app).avisar(vistos, numero: numero);
        // Al pasar a la lista, el servidor le puso otro id y no trae el número.
        servidor
          ..conId = true
          ..datos = buscando([
            {'id': 'puesto', 'estado': 'esperando'},
          ]);
        final otra = await abrir();
        await diario(otra).mirar(adelantado: false);
        await pumpEventQueue();
        expect(servidor.avisos.single['p_id'], 'puesto');
        expect(servidor.avisos.single['p_numero'], numero);
        expect(ver(otra).fichas.single.idAviso, 'puesto');
        // Y una sola vez, aunque siga sin decirlo.
        await diario(otra).mirar(adelantado: false);
        await pumpEventQueue();
        expect(servidor.avisos, hasLength(1));
      });
    });

    test('lo que guardó la versión anterior sigue vivo', () async {
      Future<void> ficha(String id, Map<String, dynamic> f) => memoria.setValue(
        'String',
        'flutter.diario_pago.a.$id',
        jsonEncode({'v': 1, 'adelantado': false, 'debia': true, ...f}),
      );
      await ficha('uno', {
        'orden': 1,
        'pasos': ['tarjeta', 'abrir'],
        'numero': '',
        'respuesta': 'noSe',
        'servidor': 'nada',
        'por_mandar': true,
      });
      await ficha('dos', {
        'orden': 2,
        'pasos': ['tarjeta'],
        'numero': numero,
        'origen': 'sms',
        'servidor': 'nada',
        'por_mandar': false,
      });
      final app = await abrir();
      // Lo que no podía repetir sin id ya sale; lo que no contestó, no.
      expect(servidor.avisos.single['p_id'], 'uno');
      expect(servidor.avisos.single['p_respuesta'], 'no_se');
      expect(ver(app).numero, numero);
      expect(ver(app).hechos, {'tarjeta'});
      await diario(app).mirar(adelantado: false);
      expect(servidor.vistos, ['dos']);
      expect(ver(app).fichas, hasLength(2));
    });
  });

  group('la licencia', () {
    final t0 = DateTime(2027, 7, 7, 10);
    Licencia licencia(Map<String, dynamic> f) => Licencia.desde({
      'estado': 'activa',
      'tipo': 'suscripcion',
      'dias_restantes': 0,
      'este_telefono': true,
      ...f,
    });
    const enLista = EnEspera(PasoEspera.esperando);
    CopiaLicencia releer(CopiaLicencia c) => CopiaLicencia.desde(
      jsonDecode(jsonEncode(c.aMapa())) as Map<String, dynamic>,
    );

    test('la espera llega, se guarda y no rompe si es rara', () {
      final l = licencia({
        'espera': {'estado': 'esperando', 'antes': '2027-07-08T10:00:00+00:00'},
      });
      final copia = releer(CopiaLicencia.nueva(l, t0)).a(t0).licencia!;
      expect(copia.espera?.antes, DateTime.utc(2027, 7, 8, 10));
      expect(copia.esperando, isTrue);
      expect(licencia({'espera': 7}).espera, isNull);
      expect(licencia({}).espera, isNull);
      expect(
        licencia({
          'espera': {'estado': 'nuevo'},
        }).esperando,
        isTrue,
      );
      expect(
        licencia({
          'espera': {'estado': 'empezado'},
        }).esperando,
        isFalse,
      );
    });

    test('sin red, quien espera no se para al llegar la fecha', () {
      final margen = CopiaLicencia.nueva(
        licencia({'pagar_antes': t0.add(const Duration(hours: 5)).toString()}),
        t0,
      );
      final despues = t0.add(const Duration(hours: 20));
      expect(margen.a(despues).licencia?.valida, isFalse);
      final esperando = releer(margen.conEspera(enLista)).a(despues);
      expect(esperando.licencia?.esperando, isTrue);
      // La gracia es la misma: avisar no la alarga.
      expect(
        esperando.a(t0.add(CopiaLicencia.gracia)).licencia?.estado,
        EstadoLicencia.sinComprobar,
      );
    });

    test('a quien está bloqueado o en pausa, la espera no le deja trabajar', () {
      for (final causa in ['bloqueado', 'sin_pagar', 'pago_en_revision']) {
        final copia = CopiaLicencia.nueva(pausa(causa), t0).conEspera(enLista);
        expect(copia.licencia?.valida, isFalse, reason: causa);
      }
      final bloqueado = licencia({
        'estado': 'desactivada',
        'causa': 'bloqueado',
        'espera': {'estado': 'encontrado'},
      });
      expect(bloqueado.esperando, isFalse);
      const guardado = PagoGuardado(
        fichas: [
          FichaPago(
            id: 'x',
            orden: 1,
            servidor: ServidorPago.loTiene,
            espera: enLista,
          ),
        ],
      );
      expect(guardado.sigueTrabajando(bloqueado), isFalse);
      expect(guardado.sigueTrabajando(pausa('pago_en_revision')), isFalse);
      expect(guardado.sigueTrabajando(pausa('sin_pagar')), isTrue);
    });

    test('a quien espera no se le recuerda que pague', () {
      final l = licencia({
        'dias_restantes': 7,
        'pagar_antes': '2027-07-14T10:00:00',
      });
      expect(recordatorios(l, t0, enRevision: false), isNotEmpty);
      final espera = CopiaLicencia.nueva(l, t0).conEspera(enLista).licencia!;
      expect(espera.pagarAntes, isNotNull);
      expect(recordatorios(espera, t0, enRevision: false), isEmpty);
      expect(
        MiLicenciaPantalla.textos(espera, t0).$2,
        contains('Sigue trabajando'),
      );
    });
  });

  group('la pantalla', () {
    testWidgets('quien espera lee que sigue trabajando', (tester) async {
      movil(tester);
      portapapeles(tester, hay: numero);
      final pago = PagoFalso()
        ..conId = true
        ..respuesta = {'estado': 'en_revision', 'espera': 'esperando'};
      await abrirPago(tester, pago);
      expect(find.text('500 CUP'), findsOneWidget);
      await pegarYMandar(tester);
      expect(pago.conIds.single['p_numero'], numero);
      expect(pago.avisados, isEmpty);
      expect(find.text('Tu pago quedó registrado'), findsOneWidget);
      expect(find.textContaining('Sigue trabajando'), findsOneWidget);
      expect(await guardado(), isNot(contains('0000111122223333')));
    });

    testWidgets('de más: se dice, y puede pagar lo siguiente', (tester) async {
      movil(tester);
      portapapeles(tester, hay: numero);
      final pago = PagoFalso()
        ..conId = true
        ..respuesta = {
          'estado': 'en_revision',
          'espera': 'esperando',
          'de_mas': true,
        };
      await abrirPago(tester, pago);
      await pegarYMandar(tester);
      expect(clave('pago-de-mas'), findsOneWidget);
      expect(find.text('500 CUP'), findsOneWidget);
      await elegirPago(tester);
      expect(find.text('0000 1111 2222 3333'), findsOneWidget);
      expect(find.textContaining('Sigue trabajando'), findsNothing);
    });

    testWidgets('con el servidor de hoy no se le promete', (tester) async {
      movil(tester);
      portapapeles(tester, hay: numero);
      final pago = PagoFalso();
      await abrirPago(tester, pago);
      await pegarYMandar(tester);
      expect(pago.avisados, [numero]);
      expect(find.text('Tu pago quedó registrado'), findsOneWidget);
      expect(find.textContaining('Sigue trabajando'), findsNothing);
    });

    for (final escala in [1.4, 2.0]) {
      testWidgets(
        'en el inicio, en 360 dp con letra al ${(escala * 100).round()} %',
        (tester) async {
          movil(tester, alto: 640);
          await arrancar(
            tester,
            AuthFalso(conSesion: AuthFalso.yunior),
            perfil: inicio.conductor(),
            licencia: LicenciaFalsa(
              const Licencia(
                estado: EstadoLicencia.activa,
                tipo: TipoLicencia.suscripcion,
                dias: 0,
                espera: EnEspera(PasoEspera.encontrado),
              ),
            ),
            escalaTexto: escala,
          );
          expect(tester.takeException(), isNull);
          expect(clave('aviso-licencia'), findsOneWidget);
          expect(find.textContaining('Sigue trabajando'), findsOneWidget);
          expect(find.text('Ver mi pago'), findsOneWidget);
        },
      );
    }
  });
}
