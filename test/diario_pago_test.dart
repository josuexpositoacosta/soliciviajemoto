/// El diario del pago: nada se pierde al apagarse, al llenarse la memoria, al cambiar de cuenta ni al actualizar. Todos los
/// números y tarjetas son inventados.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show AppLifecycleState;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
// La memoria que falla solo hace falta aquí.
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';
import 'package:soliciviajemoto/core/copia_local.dart';
import 'package:soliciviajemoto/core/red/aviso_red.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/features/auth/auth_repositorio.dart';
import 'package:soliciviajemoto/features/licencia/licencia.dart';
import 'package:soliciviajemoto/features/pago/envio_pago.dart';
import 'package:soliciviajemoto/features/pago/ficha_pago.dart';
import 'package:soliciviajemoto/features/pago/mi_pago.dart';
import 'package:soliciviajemoto/features/pago/pago_guardado.dart';
import 'package:soliciviajemoto/features/pago/pago_repositorio.dart';
import 'package:soliciviajemoto/features/pedidos/pedidos_repositorio.dart'
    show nuevoIdProvider;
import 'package:soliciviajemoto/features/perfil/perfil.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

import 'falsos.dart';

const numero = 'FALSO00000001';
const otroNumero = 'FALSO00000002';

/// La memoria del teléfono: sigue ahí al cerrar la app.
class Memoria extends InMemorySharedPreferencesStore {
  new() : super.empty();

  /// Android contesta que no se escribió.
  bool llena = false;

  /// El canal falla.
  bool rota = false;

  @override
  Future<bool> setValue(String valueType, String key, Object value) async {
    if (rota) throw PlatformException(code: 'inventado');
    if (llena) return false;
    return await super.setValue(valueType, key, value);
  }
}

class Cuenta extends Notifier<String?> {
  new(this._primera);

  final String? _primera;

  @override
  String? build() => _primera;

  // Se lee mejor en las pruebas.
  // ignore: use_setters_to_change_properties
  void abrir(String? id) => state = id;
}

final cuentaProvider = NotifierProvider<Cuenta, String?>(() => Cuenta(null));

class AuthDe extends AuthFalso {
  new(this._quien);

  final String? Function() _quien;

  @override
  Usuario? get actual => switch (_quien()) {
    final id? => Usuario(id: id, nombre: 'Inventado', email: 'a@prueba.test'),
    null => null,
  };
}

class LicenciaFija extends LicenciaControl {
  int miradas = 0;

  @override
  Future<Licencia?> build() async => null;

  @override
  Future<Comprobacion> volverAComprobar() async {
    miradas++;
    return Comprobacion.bien;
  }

  void pagarAntes(DateTime fecha) => state = AsyncData(
    Licencia(
      estado: EstadoLicencia.activa,
      tipo: TipoLicencia.suscripcion,
      dias: 5,
      pagarAntes: fecha,
    ),
  );
}

/// `mi_pago` y `avisar_pago` de hoy: no entienden el id.
class Servidor implements PagoRepositorio {
  Map<String, dynamic> datos = {
    'debe': true,
    'vence': '2027-07-02T16:00:00+00:00',
    'para': '2027-07-07T16:00:00+00:00',
    'plan': {'importe': 500, 'moneda': 'CUP', 'dias': 30},
    'cobro': {'tarjeta': '0000111122223333', 'titular': 'Titular Inventado'},
  };
  Map<String, dynamic> respuesta = {'estado': 'en_revision'};
  Exception? fallo;

  /// Lo que tarda en contestar un aviso o `mi_pago`.
  Completer<void>? espera;
  Completer<void>? esperaMiPago;
  final avisados = <String?>[];
  int aLaVez = 0;
  int maximo = 0;

  @override
  Future<Map<String, dynamic>> miPago({
    required bool adelantado,
    String? id,
    String? pasos,
  }) async {
    if (id != null) throw fallo ?? noConoceElId;
    final ahora = datos;
    await esperaMiPago?.future;
    if (fallo != null) throw fallo!;
    return ahora;
  }

  @override
  Future<Map<String, dynamic>> misAvisos({int? desde}) async =>
      throw noConoceElId;

  /// Sin red no llega; con ella, no lo conoce.
  @override
  Future<Map<String, dynamic>> avisarConId(Map<String, dynamic> datos) async =>
      throw fallo is SocketException ? fallo! : noConoceElId;

  @override
  Future<Map<String, dynamic>> avisarPago(String? numero) async {
    avisados.add(numero);
    aLaVez++;
    if (aLaVez > maximo) maximo = aLaVez;
    try {
      await espera?.future;
      if (fallo != null) throw fallo!;
      return respuesta;
    } finally {
      aLaVez--;
    }
  }
}

/// El que entiende el id de cada aviso, sin nada más.
class ServidorConId implements ServidorAvisos {
  final avisos = <AvisoPago>[];
  bool sinRed = false;

  @override
  bool get aceptaId => true;

  @override
  Future<Map<String, dynamic>> miPago({
    required bool adelantado,
    String? id,
    String? pasos,
  }) async => {};

  @override
  Future<ResultadoAviso> avisar(AvisoPago aviso, {bool solo = false}) async {
    avisos.add(aviso);
    if (sinRed) throw const SocketException('sin red');
    return const ResultadoAviso('en_revision');
  }
}

const sinRed = SocketException('sin red');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Memoria memoria;
  late Servidor servidor;
  late AvisoRedFalso red;
  late DateTime ahora;
  Arranque? arranque;
  var ids = 0;
  ProviderContainer? abierta;

  setUp(() {
    memoria = Memoria();
    SharedPreferencesStorePlatform.instance = memoria;
    SharedPreferences.resetStatic();
    servidor = Servidor();
    red = AvisoRedFalso();
    ahora = DateTime(2027, 7);
    arranque = null;
    ids = 0;
    abierta = null;
  });

  tearDown(() => abierta?.dispose());

  /// Abre la app desde cero, como tras apagarse: solo queda lo escrito en [memoria].
  Future<ProviderContainer> abrir({
    String? cuenta = 'a',
    ServidorAvisos? conId,
  }) async {
    abierta?.dispose();
    SharedPreferences.resetStatic();
    late final ProviderContainer app;
    app = ProviderContainer(
      overrides: [
        cuentaProvider.overrideWith(() => Cuenta(cuenta)),
        usuarioConPerfilProvider.overrideWith(
          (ref) => ref.watch(cuentaProvider),
        ),
        authRepositorioProvider.overrideWithValue(
          AuthDe(() => app.read(cuentaProvider)),
        ),
        licenciaProvider.overrideWith(LicenciaFija.new),
        pagoRepositorioProvider.overrideWithValue(servidor),
        if (conId != null) servidorAvisosProvider.overrideWithValue(conId),
        avisoRedProvider.overrideWithValue(red),
        relojProvider.overrideWithValue(() => ahora),
        arranqueProvider.overrideWithValue(() async => arranque),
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
  DatosVistos vistos({bool adelantado = false}) =>
      DatosVistos.de(MiPago.desde(servidor.datos), adelantado: adelantado);
  Future<void> entrar(ProviderContainer app, String? cuenta) async {
    app.read(cuentaProvider.notifier).abrir(cuenta);
    app.read(pagoGuardadoProvider);
    await pumpEventQueue();
  }

  /// La app se va a segundo plano y vuelve, sin cerrarse.
  void volver() => [
    AppLifecycleState.inactive,
    AppLifecycleState.hidden,
    AppLifecycleState.paused,
    AppLifecycleState.hidden,
    AppLifecycleState.inactive,
    AppLifecycleState.resumed,
  ].forEach(
    TestWidgetsFlutterBinding.instance.handleAppLifecycleStateChanged,
  );

  /// Todo lo escrito, junto.
  Future<String> escrito() async => jsonEncode(await memoria.getAll());

  group('apagarse en cada paso', () {
    final pasos =
        <(String, Future<void> Function(PagoGuardadoControl d), Object?)>[
          ('copiar la tarjeta', (d) => d.paso(PasoPago.tarjeta, vistos()), null),
          ('copiar el importe', (d) => d.paso(PasoPago.importe, vistos()), null),
          ('abrir Transfermóvil', (d) => d.paso(PasoPago.abrir, vistos()), null),
          ('escribir el número', (d) => d.anotarNumero(numero, vistos()), null),
          (
            'contestar que no sabe',
            (d) => d.responder(RespuestaPago.noSe, vistos()),
            RespuestaPago.noSe,
          ),
          (
            'contestar que no',
            (d) => d.responder(RespuestaPago.no, vistos()),
            RespuestaPago.no,
          ),
        ];
    for (final (nombre, dar, respuesta) in pasos) {
      test(nombre, () async {
        final app = await abrir();
        await dar(diario(app));
        final antes = ver(app).fichas.single;

        final otra = await abrir();
        final f = ver(otra).fichas.single;
        expect(f.id, antes.id);
        expect(f.aTexto(), antes.aTexto());
        expect(f.respuesta, respuesta);
        expect(f.datos.importe, 500);
        expect(f.datos.tarjetaFin, '3333');
        expect(ver(otra).aMedias, respuesta != RespuestaPago.no);
      });
    }

    test('con el aviso saliendo: al abrir se repite el mismo', () async {
      final app = await abrir();
      servidor.espera = Completer();
      final envio = diario(app).avisar(vistos(), numero: numero);
      envio.ignore();
      await pumpEventQueue();
      expect(servidor.avisados, [numero]);

      servidor.espera = null;
      final otra = await abrir();
      expect(servidor.avisados, [numero, numero]);
      expect(ver(otra).fichas.single.servidor, ServidorPago.loTiene);
      expect(ver(otra).fichas.single.porMandar, isFalse);
    });

    test('se escribe antes de mandar', () async {
      final app = await abrir();
      servidor.espera = Completer();
      diario(app).avisar(vistos(), numero: numero).ignore();
      await pumpEventQueue();
      expect(await escrito(), contains(numero));
      expect(await escrito(), contains(r'\"por_mandar\":true'));
    });
  });

  test('nunca se escribe la tarjeta entera, su titular ni el SMS', () async {
    final app = await abrir();
    final d = diario(app);
    await d.mirar(adelantado: false);
    await d.paso(PasoPago.tarjeta, vistos());
    await d.anotarNumero(
      'Nro. Transaccion FALSO00000001. Saldo restante: 77.00',
      vistos(),
    );
    expect(ver(app).numero, isEmpty);
    await d.anotarNumero(numero, vistos());
    final todo = await escrito();
    expect(todo, contains(numero));
    expect(todo, contains('3333'));
    expect(todo, isNot(contains('0000111122223333')));
    expect(todo, isNot(contains('Titular Inventado')));
    expect(todo, isNot(contains('Saldo')));
  });

  group('la escritura falla', () {
    test('memoria llena: se dice, se sigue y se guarda después', () async {
      final app = await abrir();
      memoria.llena = true;
      expect(await diario(app).paso(PasoPago.abrir, vistos()), isFalse);
      expect(ver(app).aMedias, isTrue);
      expect(ver(app).sinEscribir, hasLength(1));

      memoria.llena = false;
      await diario(app).enviarPendientes();
      expect(ver(app).sinEscribir, isEmpty);
      expect(ver(await abrir()).hechos, {PasoPago.abrir});
    });

    test('el canal falla: no lanza', () async {
      final app = await abrir();
      memoria.rota = true;
      expect(await diario(app).anotarNumero(numero, vistos()), isFalse);
      expect(ver(app).numero, numero);
    });

    test('se intenta mandar en ese momento', () async {
      final app = await abrir();
      memoria.llena = true;
      await diario(app).anotarNumero(numero, vistos());
      expect(
        await diario(app).responder(RespuestaPago.si, vistos()),
        isFalse,
      );
      await pumpEventQueue();
      expect(servidor.avisados, [numero]);
    });

    test('`CopiaLocal.guardar` lo dice y no lanza', () async {
      const copia = CopiaLocal();
      expect(await copia.guardar('a', ParteCopia.dia, {'x': 1}), isTrue);
      memoria.llena = true;
      expect(await copia.guardar('a', ParteCopia.dia, {'x': 2}), isFalse);
      memoria
        ..llena = false
        ..rota = true;
      expect(await copia.guardar('a', ParteCopia.dia, {'x': 3}), isFalse);
    });
  });

  group('las cuentas', () {
    test('salir no lo borra; con otra ni se ve ni se manda', () async {
      final app = await abrir();
      servidor.fallo = sinRed;
      await expectLater(
        diario(app).avisar(vistos(), numero: numero),
        throwsA(isA<SocketException>()),
      );
      servidor
        ..fallo = null
        ..avisados.clear();

      await entrar(app, null);
      await const CopiaLocal().borrar();
      await entrar(app, 'b');
      expect(ver(app).fichas, isEmpty);
      expect(ver(app).enRevision, isFalse);
      red.avisar();
      await diario(app).enviarPendientes();
      expect(servidor.avisados, isEmpty);
      await diario(app).paso(PasoPago.tarjeta, vistos());

      await entrar(app, 'a');
      expect(servidor.avisados, [numero]);
      expect(ver(app).fichas.single.numero, numero);
      expect(ver(app).enRevision, isTrue);
    });

    test('la respuesta que llega con otra cuenta se apunta en la suya', () async {
      final app = await abrir();
      servidor.espera = Completer();
      diario(app).avisar(vistos(), numero: numero).ignore();
      await pumpEventQueue();
      await entrar(app, 'b');
      servidor.espera!.complete();
      await pumpEventQueue();
      expect(ver(app).fichas, isEmpty);
      expect(ver(app).enRevision, isFalse);

      servidor.avisados.clear();
      await entrar(app, 'a');
      expect(ver(app).fichas.single.servidor, ServidorPago.loTiene);
      expect(servidor.avisados, isEmpty);
    });

    test('borrar la cuenta borra lo suyo y nada más', () async {
      final app = await abrir();
      await diario(app).anotarNumero(numero, vistos());
      await entrar(app, 'b');
      await diario(app).anotarNumero(otroNumero, vistos());
      expect(await diario(app).borrarCuenta(), isTrue);
      expect(ver(app).fichas, isEmpty);
      final todo = await escrito();
      expect(todo, contains(numero));
      expect(todo, isNot(contains(otroNumero)));
    });
  });

  group('lo que guardaba la versión anterior', () {
    Future<void> guardarViejo(
      Map<String, dynamic> datos, {
      String usuario = 'a',
    }) => memoria.setValue(
      'String',
      'flutter.copia.pago',
      jsonEncode({'usuario': usuario, 'datos': datos}),
    );
    // De hace un año y de dentro de uno: la hora no cuenta.
    for (final en in [DateTime(2026, 7), DateTime(2028, 7)]) {
      test('a medias desde ${en.year}: sigue donde iba', () async {
        await guardarViejo({
          'datos': MiPago.sinTarjeta(servidor.datos),
          'pagando': en.millisecondsSinceEpoch,
          'adelantado': true,
          'hechos': ['tarjeta', 'importe'],
          'numero': numero,
        });
        final app = await abrir();
        expect(ver(app).aMedias, isTrue);
        expect(ver(app).adelantado, isTrue);
        expect(ver(app).hechos, {'tarjeta', 'importe'});
        expect(ver(app).numero, numero);
        expect(ver(app).datos?['debe'], isTrue);
        expect(ver(app).fichas.single.porPreguntar, isTrue);
        // No consta que tocara «Ya pagué»: no se manda sin él.
        expect(servidor.avisados, isEmpty);
        expect(await escrito(), isNot(contains('flutter.copia.pago"')));
        final id = ver(app).fichas.single.id;
        expect(ver(await abrir()).fichas.single.id, id);
      });

      test('en revisión desde ${en.year}: sigue en revisión', () async {
        await guardarViejo({
          'revision': en.millisecondsSinceEpoch,
          'adelantado': false,
          'hechos': <String>[],
          'numero': '',
        });
        final app = await abrir();
        expect(ver(app).enRevision, isTrue);
        expect(ver(app).fichas.single.respuesta, RespuestaPago.si);
      });
    }

    test('sin pago empezado no queda ninguna ficha', () async {
      await guardarViejo({
        'datos': MiPago.sinTarjeta(servidor.datos),
        'adelantado': false,
        'hechos': <String>[],
        'numero': '',
      });
      final app = await abrir();
      expect(ver(app).fichas, isEmpty);
      expect(ver(app).datos?['debe'], isTrue);
    });

    test('memoria llena al convertirlo: lo viejo se queda', () async {
      await guardarViejo({'pagando': 1, 'numero': numero});
      memoria.llena = true;
      var app = await abrir();
      expect(ver(app).numero, numero);
      final id = ver(app).fichas.single.id;
      await const CopiaLocal().borrar();

      memoria.llena = false;
      app = await abrir();
      expect(ver(app).fichas.single.id, id);
      expect(ver(await abrir()).numero, numero);
    });

    test('se apagó antes de quitar lo viejo: lo hecho después no se pisa', () async {
      await guardarViejo({'pagando': 1, 'numero': numero});
      final viejo = (await memoria.getAll())['flutter.copia.pago']!;
      final app = await abrir();
      await diario(app).anotarNumero(otroNumero, vistos());
      await memoria.setValue('String', 'flutter.copia.pago', viejo);
      expect(ver(await abrir()).fichas.single.numero, otroNumero);
    });

    test('es de otra cuenta: espera a su dueño, también si se sale', () async {
      await guardarViejo({'pagando': 1, 'numero': numero}, usuario: 'b');
      final app = await abrir();
      expect(ver(app).fichas, isEmpty);
      await const CopiaLocal().borrar();
      await entrar(app, 'b');
      expect(ver(app).numero, numero);
    });

    for (final (nombre, texto) in [
      ('cortado', '{"usuario":"a","datos":{"pagando":12'),
      ('de otra forma', '{"usuario":"a","datos":{"pagando":"ayer"}}'),
      ('sin datos', '{"usuario":"a"}'),
    ]) {
      test('$nombre: no se sabe si pagó', () async {
        await memoria.setValue('String', 'flutter.copia.pago', texto);
        final app = await abrir();
        expect(ver(app).fichas.single.respuesta, RespuestaPago.noSe);
        expect(ver(app).fichas.single.porPreguntar, isTrue);
        expect(ver(await abrir()).fichas, hasLength(1));
      });
    }
  });

  group('una ficha que no se entiende', () {
    for (final (nombre, texto) in <(String, Object)>[
      ('cortada', '{"v":1,"numero":"FAL'),
      ('que no es texto', 7),
      ('una lista', '[]'),
      ('sin versión ni nada', '{}'),
      ('con una respuesta desconocida', '{"v":9,"respuesta":"quizas"}'),
    ]) {
      test('$nombre queda como «no sé» y no se toca', () async {
        await memoria.setValue(
          texto is int ? 'Int' : 'String',
          'flutter.diario_pago.a.rota',
          texto,
        );
        final app = await abrir();
        final f = ver(app).fichas.single;
        expect((f.id, f.respuesta), ('rota', RespuestaPago.noSe));
        expect(f.porPreguntar, isTrue);
        expect(ver(app).aMedias, isTrue);
        expect(
          (await memoria.getAll())['flutter.diario_pago.a.rota'],
          texto,
        );
        expect(servidor.avisados, isEmpty);
      });
    }

    test('no estropea a las demás', () async {
      final app = await abrir();
      await diario(app).anotarNumero(numero, vistos());
      await memoria.setValue('String', 'flutter.diario_pago.a.rota', '{');
      final otra = await abrir();
      expect(ver(otra).fichas, hasLength(2));
      expect(ver(otra).numero, numero);
    });

    test('lo que añada una versión más nueva se conserva', () {
      final f = FichaPago.leer(
        'x',
        '{"v":2,"orden":3,"numero":"$numero","nuevo":{"a":1},"pasos":["otro"]}',
      );
      expect(f.respuesta, isNull);
      expect(f.pasos, {'otro'});
      expect(
        jsonDecode(f.aTexto()),
        containsPair('nuevo', {'a': 1}),
      );
    });
  });

  test('la hora salta un año adelante y atrás: nada cambia', () async {
    final app = await abrir();
    await diario(app).paso(PasoPago.abrir, vistos());
    for (final salto in [400, -800]) {
      ahora = ahora.add(Duration(days: salto));
      expect(ver(await abrir()).aMedias, isTrue);
    }
    await diario(abierta!).avisar(vistos(), numero: numero);
    for (final salto in [400, -800]) {
      ahora = ahora.add(Duration(days: salto));
      expect(ver(await abrir()).enRevision, isTrue);
    }
  });

  test('cuánto hace: con el contador del teléfono, no con la hora', () {
    final f = const FichaPago(id: 'x', orden: 1).contestada(
      RespuestaPago.si,
      (numero: 4, ms: 1000),
    );
    expect(f.hace((numero: 4, ms: 31000)), const Duration(seconds: 30));
    expect(f.hace((numero: 5, ms: 31000)), isNull);
    expect(f.hace((numero: 4, ms: 10)), isNull);
    expect(f.hace(null), isNull);
  });

  group('el envío', () {
    test('sin red se queda, y sale solo una vez al volver', () async {
      final app = await abrir();
      servidor.fallo = sinRed;
      await expectLater(
        diario(app).avisar(vistos(), numero: numero),
        throwsA(isA<SocketException>()),
      );
      expect(ver(app).fichas.single.porMandar, isTrue);
      expect(red.escuchando, isTrue);

      servidor
        ..fallo = null
        ..avisados.clear();
      red.avisar();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(servidor.avisados, [numero]);
      expect(ver(app).respuestasSolas, 1);
      expect(red.escuchando, isFalse);
      expect(
        (app.read(licenciaProvider.notifier) as LicenciaFija).miradas,
        1,
      );
    });

    test('con la pantalla abierta la licencia se deja para el final', () async {
      final app = await abrir();
      diario(app).pantallaAbierta = true;
      await diario(app).anotarNumero(numero, vistos());
      await diario(app).responder(RespuestaPago.si, vistos());
      await pumpEventQueue();
      expect(ver(app).respuestasSolas, 1);
      expect(
        (app.read(licenciaProvider.notifier) as LicenciaFija).miradas,
        0,
      );
    });

    test('respuesta cortada: no se da por hecho y se repite', () async {
      final app = await abrir();
      servidor.respuesta = {};
      await expectLater(
        diario(app).avisar(vistos(), numero: numero),
        throwsA(isA<FormatException>()),
      );
      expect(ver(app).fichas.single.recibida, isFalse);
      servidor.respuesta = {'estado': 'en_revision'};
      expect(ver(await abrir()).enRevision, isTrue);
      expect(servidor.avisados, [numero, numero]);
    });

    test('el mismo aviso a la vez es un solo envío', () async {
      final app = await abrir();
      servidor.espera = Completer();
      final uno = diario(app).avisar(vistos(), numero: numero);
      final dos = diario(app).avisar(vistos(), numero: numero);
      final solo = diario(app).enviarPendientes();
      await pumpEventQueue();
      servidor.espera!.complete();
      expect((await uno).estado, 'en_revision');
      expect((await dos).estado, 'en_revision');
      await solo;
      expect(servidor.avisados, [numero]);
      expect(ver(app).fichas, hasLength(1));
    });

    test('corregir el número mientras sale: uno detrás de otro', () async {
      final app = await abrir();
      final primero = servidor.espera = Completer();
      servidor.respuesta = {'estado': 'confirmado'};
      final uno = diario(app).avisar(vistos(), numero: numero);
      await pumpEventQueue();
      final dos = diario(app).avisar(vistos(), numero: otroNumero);
      await pumpEventQueue();
      expect(servidor.avisados, [numero]);
      servidor.espera = null;
      primero.complete();
      await uno;
      // Lo confirmado fue el primero: el segundo no se da por hecho.
      await dos;
      expect(servidor.avisados, [numero, otroNumero]);
      expect(servidor.maximo, 1);
      expect(ver(app).fichas, isEmpty);
    });

    test('un «no» del servidor no se repite solo ni pierde el número', () async {
      final app = await abrir();
      servidor.fallo = const PostgrestException(
        message: 'Espera a mañana',
        code: 'PT409',
      );
      await expectLater(
        diario(app).avisar(vistos(), numero: numero),
        throwsA(isA<PostgrestException>()),
      );
      final otra = await abrir();
      await diario(otra).enviarPendientes();
      expect(servidor.avisados, [numero]);
      expect(ver(otra).numero, numero);
      expect(ver(otra).fichas.single.negado, 'PT409');

      servidor.fallo = null;
      await diario(otra).avisar(vistos(), numero: numero);
      expect(ver(otra).enRevision, isTrue);
    });

    test('un fallo del servidor sí se repite', () async {
      final app = await abrir();
      servidor.fallo = const PostgrestException(message: 'x', code: '57014');
      await expectLater(
        diario(app).avisar(vistos(), numero: numero),
        throwsA(isA<PostgrestException>()),
      );
      servidor.fallo = null;
      expect(ver(await abrir()).enRevision, isTrue);
    });

    test('al volver a la app se repite, sin avisar la red y una sola vez', () async {
      final app = await abrir();
      servidor.fallo = const PostgrestException(message: 'x', code: '57014');
      await expectLater(
        diario(app).avisar(vistos(), numero: numero),
        throwsA(isA<PostgrestException>()),
      );
      servidor
        ..fallo = null
        ..avisados.clear()
        ..espera = Completer();
      // La red no falló: nadie la está mirando.
      expect(red.escuchando, isFalse);
      volver();
      await pumpEventQueue();
      volver();
      diario(app).enviarPendientes().ignore();
      servidor.espera!.complete();
      await pumpEventQueue();
      expect(servidor.avisados, [numero]);
      expect(ver(app).enRevision, isTrue);
      // Ya no queda nada: volver otra vez no gasta datos.
      volver();
      await pumpEventQueue();
      expect(servidor.avisados, [numero]);
    });

    test('hoy, sin número no se repite solo: abriría otra deuda', () async {
      final app = await abrir();
      servidor.fallo = sinRed;
      await expectLater(
        diario(app).avisar(vistos()),
        throwsA(isA<SocketException>()),
      );
      servidor
        ..fallo = null
        ..avisados.clear();
      final otra = await abrir();
      expect(servidor.avisados, isEmpty);
      expect(ver(otra).fichas.single.porMandar, isTrue);
    });

    test('con id sale siempre el mismo, también sin número y «no sé»', () async {
      final conId = ServidorConId()..sinRed = true;
      final app = await abrir(conId: conId);
      await diario(app).paso(PasoPago.abrir, vistos());
      await diario(app).responder(RespuestaPago.noSe, vistos());
      await pumpEventQueue();
      conId.sinRed = false;
      final otra = await abrir(conId: conId);
      expect(conId.avisos, hasLength(2));
      expect({for (final a in conId.avisos) a.id}, {'f1'});
      expect(conId.avisos.last.respuesta, RespuestaPago.noSe);
      expect(conId.avisos.last.numero, isNull);
      expect(ver(otra).enRevision, isTrue);
    });
  });

  group('lo que dice el servidor', () {
    test('confirmado al avisar: se borra', () async {
      final app = await abrir();
      servidor.respuesta = {'estado': 'confirmado'};
      await diario(app).avisar(vistos(), numero: numero);
      expect(ver(app).fichas, isEmpty);
      expect(await escrito(), isNot(contains(numero)));
    });

    test('rechazado: se queda, y pagar de nuevo es otra ficha', () async {
      final app = await abrir();
      servidor.respuesta = {'estado': 'rechazado', 'motivo': 'Inventado'};
      await diario(app).avisar(vistos(), numero: numero);
      expect(ver(app).aMedias, isFalse);
      expect(ver(app).fichas.single.numero, numero);
      await diario(app).paso(PasoPago.tarjeta, vistos());
      expect(ver(app).fichas, hasLength(2));
      expect(ver(app).numero, isEmpty);
      expect(ver(app).hechos, {PasoPago.tarjeta});
    });

    test('estaba en revisión y ya no debe: confirmado', () async {
      final app = await abrir();
      await diario(app).avisar(vistos(), numero: numero);
      servidor.datos = {...servidor.datos}..remove('debe');
      final r = await diario(app).mirar(adelantado: false);
      expect(r.confirmado, isTrue);
      expect(ver(app).fichas, isEmpty);
      expect(ver(app).enRevision, isFalse);
    });

    test('por adelantado, no deber no prueba nada: hace falta el pago', () async {
      final app = await abrir();
      servidor.datos = {...servidor.datos}
        ..remove('debe')
        ..remove('cobro');
      await diario(app).avisar(vistos(adelantado: true), numero: numero);
      var r = await diario(app).mirar(adelantado: false);
      expect(r.confirmado, isFalse);
      expect(ver(app).fichas.single.servidor, ServidorPago.olvidado);

      servidor.datos = {
        ...servidor.datos,
        'historial': [
          {'en': '2027-07-03T16:00:00+00:00', 'importe': 500, 'moneda': 'CUP'},
        ],
      };
      r = await diario(app).mirar(adelantado: false);
      expect(ver(app).fichas, isEmpty);
    });

    test('la deuda ya se pagó: un «sí» sin número y sin mandar se cierra', () async {
      final app = await abrir();
      servidor.fallo = sinRed;
      await expectLater(
        diario(app).avisar(vistos()),
        throwsA(isA<SocketException>()),
      );
      servidor
        ..fallo = null
        ..avisados.clear()
        ..datos = ({...servidor.datos}..remove('debe'));
      await diario(app).mirar(adelantado: false);
      expect(ver(app).fichas, isEmpty);
      expect(servidor.avisados, isEmpty);
    });

    test('un número que el servidor no ha visto se manda igual', () {
      final f = const FichaPago(id: 'x', orden: 1)
          .conNumero(numero, vistos())
          .contestada(RespuestaPago.si, null);
      final pagado = MiPago.desde({...servidor.datos}..remove('debe'));
      expect(f.conMiPago(pagado, aceptaId: false), same(f));
    });

    test('lo que se preguntó antes de avisar no vale', () async {
      final app = await abrir();
      final antes = servidor.esperaMiPago = Completer();
      final mirada = diario(app).mirar(adelantado: false);
      await pumpEventQueue();
      await diario(app).avisar(vistos(), numero: numero);
      servidor
        ..esperaMiPago = null
        ..datos = {...servidor.datos, 'estado': 'en_revision'};
      antes.complete();
      expect((await mirada).pago.enRevision, isTrue);
      expect(ver(app).fichas.single.servidor, ServidorPago.loTiene);
    });

    test('toca pagar otro mes: ya no está en revisión', () async {
      final app = await abrir();
      await diario(app).mirar(adelantado: false);
      await diario(app).avisar(vistos(), numero: numero);
      final licencia = app.read(licenciaProvider.notifier) as LicenciaFija;
      // La misma fecha, con otros segundos.
      licencia.pagarAntes(DateTime.utc(2027, 7, 7, 16, 0, 30));
      await pumpEventQueue();
      expect(ver(app).enRevision, isTrue);
      licencia.pagarAntes(DateTime.utc(2027, 8, 6, 16));
      await pumpEventQueue();
      expect(ver(app).enRevision, isFalse);
      expect(ver(app).fichas, hasLength(1));
    });

    test('dijo que no y vuelve a los datos: sigue la misma ficha', () async {
      final app = await abrir();
      await diario(app).responder(RespuestaPago.no, vistos());
      expect(ver(app).aMedias, isFalse);
      expect(servidor.avisados, isEmpty);
      await diario(app).paso(PasoPago.abrir, vistos());
      expect(ver(app).fichas.single.porPreguntar, isTrue);
    });
  });
}
