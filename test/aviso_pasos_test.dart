import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soliciviajemoto/features/pago/aviso_pasos_android.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final mensajero =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  group('aviso de pasos', () {
    const canal = MethodChannel('soliciviajemoto/pasos');
    final llamadas = <MethodCall>[];
    Object? Function(MethodCall) contestar = (_) => null;

    Future<void> desdeAndroid(String? toque) async {
      await mensajero.handlePlatformMessage(
        canal.name,
        canal.codec.encodeMethodCall(MethodCall('toque', toque)),
        (_) {},
      );
      await pumpEventQueue();
    }

    setUp(() {
      llamadas.clear();
      contestar = (_) => null;
      mensajero.setMockMethodCallHandler(canal, (l) async {
        llamadas.add(l);
        return contestar(l);
      });
    });
    tearDown(() => mensajero.setMockMethodCallHandler(canal, null));

    test('carga los pasos con sus dos textos', () async {
      await AvisoDePasosAndroid().cargar([
        const PasoDelAviso('Autentícate', 'Con la línea de tu banco'),
        PasoDelAviso.dato('tarjeta', '9200 0000 0000 1234'),
        PasoDelAviso.dato('movil', '5 000 0000', marcar: 'Recibe mi número'),
      ]);
      final datos = llamadas.single.arguments as Map;
      expect(datos['dura'], 2 * 60 * 60 * 1000);
      final [entrar, tarjeta, movil] = datos['pasos'] as List;
      expect(entrar, containsPair('valor', null));
      expect(tarjeta, {
        'titulo': 'Pega la tarjeta',
        'detalle': 'Ya va copiada. Termina en 1234',
        'copiar': 'tarjeta',
        'valor': '9200000000001234',
        'tituloSinCopiar': 'Escribe la tarjeta: 9200 0000 0000 1234',
        'detalleSinCopiar': 'O toca aquí para copiarla en la app',
      });
      expect(movil, containsPair('valor', '50000000'));
      // Sin copiar, la casilla se sigue diciendo.
      expect(
        movil,
        containsPair(
          'detalleSinCopiar',
          'O toca aquí para copiarlo en la app. Marca «Recibe mi número»',
        ),
      );
    });

    test('manda el paso y dice si se pudo enseñar', () async {
      final aviso = AvisoDePasosAndroid();
      Future<bool> mostrar() => aviso.mostrar(
        paso: 3,
        total: 8,
        titulo: 'Toca «Transferir Efectivo»',
        ultimo: false,
      );
      contestar = (_) => true;
      expect(await mostrar(), isTrue);
      expect(llamadas.single.arguments, {
        'paso': 3,
        'total': 8,
        'titulo': 'Toca «Transferir Efectivo»',
        'detalle': null,
        'copiar': null,
        'ultimo': false,
      });
      contestar = (_) => false;
      expect(await mostrar(), isFalse);
    });

    test('si Android falla o no está, nada se da por hecho', () async {
      final aviso = AvisoDePasosAndroid();
      contestar = (_) => throw PlatformException(code: 'x');
      expect(await aviso.copiar('500'), isFalse);
      expect(await aviso.pasoActual(), isNull);
      mensajero.setMockMethodCallHandler(canal, null);
      expect(await aviso.copiar('500'), isFalse);
      await aviso.quitar();
    });

    test('los toques llegan, también el que abrió la app', () async {
      String? pendiente = 'ya_pague';
      contestar = (l) {
        if (l.method != 'pendiente') return null;
        final p = pendiente;
        pendiente = null;
        return p;
      };
      final aviso = AvisoDePasosAndroid();
      // Nadie escucha aún: se queda guardado.
      await desdeAndroid(null);
      expect(pendiente, 'ya_pague');
      final toques = <String>[];
      final oyente = aviso.toques.listen(toques.add);
      await pumpEventQueue();
      await desdeAndroid('siguiente');
      await desdeAndroid(null);
      pendiente = 'atras';
      await desdeAndroid(null);
      expect(toques, ['ya_pague', 'siguiente', 'atras']);
      await oyente.cancel();
    });
  });

  group('salir del banco', () {
    const canal = MethodChannel('soliciviajemoto/salir');
    final llamadas = <(String, Object?)>[];
    var explicado = 0;

    SalirDelBancoAndroid salida(
      Map<String, Object?> respuestas, {
      bool quiere = true,
    }) {
      llamadas.clear();
      explicado = 0;
      mensajero.setMockMethodCallHandler(canal, (l) async {
        llamadas.add((l.method, l.arguments));
        return respuestas[l.method];
      });
      return SalirDelBancoAndroid(
        explicar: () async {
          explicado++;
          return quiere;
        },
      );
    }

    tearDown(() => mensajero.setMockMethodCallHandler(canal, null));

    test('con permiso sale sin preguntar y no manda ningún código', () async {
      final s = salida({'estado': 'listo', 'salir': 'hecho'});
      expect(await Future.wait([s.salir(), s.salir()]), ['hecho', 'hecho']);
      expect(llamadas, [('estado', null), ('salir', null)]);
      expect(explicado, 0);
    });

    test('la primera vez explica antes de pedir el permiso', () async {
      final s = salida({
        'estado': 'preguntar',
        'permiso': true,
        'salir': 'no_se_pudo',
      });
      expect(await s.salir(), 'no_se_pudo');
      expect(explicado, 1);
      expect(llamadas[1], ('permiso', true));
    });

    test('si dice que no, no marca', () async {
      final s = salida({
        'estado': 'preguntar',
        'permiso': false,
      }, quiere: false);
      expect(await s.salir(), 'sin_permiso');
      expect(llamadas, [('estado', null), ('permiso', false)]);
    });

    test('sin permiso, con dos líneas o sin Android no pregunta', () async {
      for (final estado in ['sin_permiso', 'no_se_pudo', null]) {
        expect(
          await salida({'estado': estado}).salir(),
          estado ?? 'no_se_pudo',
        );
        expect(explicado, 0);
        expect(llamadas, hasLength(1));
      }
    });
  });
}
