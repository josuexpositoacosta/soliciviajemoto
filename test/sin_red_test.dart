import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/features/auth/auth_repositorio.dart';
import 'package:soliciviajemoto/features/licencia/licencia.dart';
import 'package:soliciviajemoto/features/licencia/licencia_copia.dart';
import 'package:soliciviajemoto/features/licencia/licencia_pantalla.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';

import 'falsos.dart';

const activa = Licencia(
  estado: EstadoLicencia.activa,
  tipo: TipoLicencia.suscripcion,
  dias: 20,
);
const desactivada = Licencia(
  estado: EstadoLicencia.desactivada,
  tipo: TipoLicencia.suscripcion,
  dias: 20,
  motivo: 'Pago pendiente',
);

Future<Map<String, Object>> guardado() async {
  final prefs = await SharedPreferences.getInstance();
  return {for (final k in prefs.getKeys()) k: prefs.get(k)!};
}

/// Cierra la app y la vuelve a abrir pasado [tiempo], con lo que quedó guardado en el teléfono.
Future<void> reabrir(
  WidgetTester tester, {
  PerfilFalso? perfil,
  LicenciaFalsa? licencia,
  GpsFalso? gps,
  Duration tiempo = Duration.zero,
  Map<String, Object>? memoria,
  Future<Arranque?> Function()? arranque,
}) async {
  final copia = memoria ?? await guardado();
  await tester.pumpWidget(const SizedBox());
  await tester.pump(tiempo);
  await arrancar(
    tester,
    AuthFalso(conSesion: AuthFalso.yunior),
    perfil: perfil ?? (PerfilFalso()..falloLeer = Exception('sin red')),
    licencia: licencia ?? (LicenciaFalsa()..sinRed = true),
    uso: UsoFalso()..sinRed = true,
    gps: gps,
    arranque: arranque,
    memoria: copia,
  );
}

/// La ciudad, en el perfil.
Future<void> enCiudad(WidgetTester tester, String ciudad) async {
  await tester.tap(find.byKey(const Key('destino-2')));
  await tester.pumpAndSettle();
  expect(
    find.descendant(
      of: find.byKey(const Key('boton-cambiar-ubicacion')),
      matching: find.text('Estoy en $ciudad'),
    ),
    findsOneWidget,
  );
}

Finder get inicio => find.text('¿A dónde vas?');

void main() {
  group('copia del perfil', () {
    testWidgets('sin red abre el inicio y al volver se pone al día', (
      tester,
    ) async {
      movil(tester);
      await arrancar(tester, AuthFalso(conSesion: AuthFalso.yunior));
      final perfil = PerfilFalso()..falloLeer = Exception('sin red');
      // Con GPS mandaría la ciudad en la que está.
      final sinGps = GpsFalso()..permiso = false;
      await reabrir(tester, perfil: perfil, gps: sinGps);
      expect(inicio, findsOneWidget);
      await enCiudad(tester, 'Santa Clara');

      perfil
        ..falloLeer = null
        ..ciudad = 'Placetas';
      await tester.pump(PerfilControl.reintentos.first);
      await tester.pumpAndSettle();
      await enCiudad(tester, 'Placetas');

      // La copia nueva sirve para la próxima vez.
      await reabrir(tester, gps: sinGps);
      await enCiudad(tester, 'Placetas');
    });

    testWidgets('sin red y sin copia se queda en «Reintentar»', (tester) async {
      movil(tester);
      await reabrir(tester, memoria: {});
      expect(inicio, findsNothing);
      expect(find.text('Reintentar'), findsOneWidget);
    });

    testWidgets('la copia de otra cuenta no se usa', (tester) async {
      movil(tester);
      await reabrir(
        tester,
        memoria: {
          'copia.perfil':
              '{"usuario":"otro","datos":{"id":"otro","rol":"cliente",'
              '"registro_completo":true,"ciudad":"Placetas"}}',
        },
      );
      expect(inicio, findsNothing);
    });

    testWidgets('al salir se borra; no lleva tokens ni contraseñas', (
      tester,
    ) async {
      movil(tester);
      final auth = AuthFalso(conSesion: AuthFalso.yunior);
      await arrancar(tester, auth);
      var copia = await guardado();
      expect(copia.keys, containsAll(['copia.perfil', 'copia.licencia']));
      expect(
        copia.values.join().toLowerCase(),
        isNot(matches('token|contrase|password|jwt')),
      );
      await auth.salir();
      await tester.pumpAndSettle();
      copia = await guardado();
      expect(copia.keys.where((k) => k.startsWith('copia.')), isEmpty);
    });

    testWidgets('renovar la sesión no vuelve a pedir el perfil', (
      tester,
    ) async {
      movil(tester);
      final auth = AuthFalso(conSesion: AuthFalso.yunior);
      final perfil = PerfilFalso();
      await arrancar(tester, auth, perfil: perfil);
      auth.renovar();
      await tester.pumpAndSettle();
      expect(perfil.lecturas, 1);
    });

    test('perfil y vehículo se guardan y se leen iguales', () {
      const p = Perfil(
        id: 'u1',
        nombre: 'Yunior',
        rol: Rol.conductor,
        telefono: '+53 5 123 4567',
        telefonoVisible: true,
        registroCompleto: true,
        ciudad: 'Santa Clara',
        disponible: true,
      );
      expect(Perfil.desde(p.aMapa()).aMapa(), p.aMapa());
      const v = Vehiculo(
        tipo: TipoTransporte.auto,
        marca: 'Lada',
        color: 'Azul',
        chapa: 'P123456',
        plazas: 4,
      );
      expect(Vehiculo.desde(v.aMapa()).aMapa(), v.aMapa());
    });
  });

  group('licencia sin red', () {
    testWidgets('vale 72 h; después pide conectarse y se recupera', (
      tester,
    ) async {
      movil(tester);
      await arrancar(
        tester,
        AuthFalso(conSesion: AuthFalso.yunior),
        licencia: LicenciaFalsa(activa),
      );
      await reabrir(tester, tiempo: const Duration(hours: 70));
      expect(inicio, findsOneWidget);

      final licencia = LicenciaFalsa(activa)..sinRed = true;
      await reabrir(
        tester,
        tiempo: const Duration(hours: 3),
        licencia: licencia,
      );
      expect(find.text('Conéctate para seguir'), findsOneWidget);

      licencia.sinRed = false;
      await tester.tap(find.byKey(const Key('boton-comprobar-licencia')));
      await tester.pumpAndSettle();
      expect(inicio, findsOneWidget);
    });

    testWidgets('tras días sin abrirla, con red no llega a bloquear', (
      tester,
    ) async {
      movil(tester);
      await arrancar(tester, AuthFalso(conSesion: AuthFalso.yunior));
      await reabrir(
        tester,
        tiempo: const Duration(days: 6),
        licencia: LicenciaFalsa(activa),
      );
      expect(inicio, findsOneWidget);
    });

    testWidgets('desactivada ya conocida: sigue bloqueando sin red', (
      tester,
    ) async {
      movil(tester);
      await arrancar(
        tester,
        AuthFalso(conSesion: AuthFalso.yunior),
        licencia: LicenciaFalsa(desactivada),
      );
      await reabrir(tester);
      expect(find.text('Tu cuenta está desactivada'), findsOneWidget);
    });

    testWidgets('si el servidor la desactivó, la copia no la salva', (
      tester,
    ) async {
      movil(tester);
      await arrancar(
        tester,
        AuthFalso(conSesion: AuthFalso.yunior),
        licencia: LicenciaFalsa(activa),
      );
      await reabrir(tester, licencia: LicenciaFalsa(desactivada));
      expect(find.text('Tu cuenta está desactivada'), findsOneWidget);
    });

    testWidgets('con la app abierta también se agota la gracia', (
      tester,
    ) async {
      movil(tester);
      final licencia = LicenciaFalsa(activa);
      await arrancar(
        tester,
        AuthFalso(conSesion: AuthFalso.yunior),
        licencia: licencia,
      );
      licencia.sinRed = true;
      await tester.pump(const Duration(hours: 73));
      await tester.pumpAndSettle();
      expect(find.text('Conéctate para seguir'), findsOneWidget);
    });

    testWidgets(
      'sin batería pierde la hora y sigue; al volver la red se aclara',
      (tester) async {
        movil(tester);
        var contador = (numero: 3, ms: 1000);
        final licencia = LicenciaFalsa(activa);
        await arrancar(
          tester,
          AuthFalso(conSesion: AuthFalso.yunior),
          licencia: licencia,
          arranque: () async => contador,
        );
        // Guardado con la hora mal: ahora el teléfono está tres años atrás.
        final memoria = await guardado();
        final copia = jsonDecode(
          memoria['copia.licencia']! as String,
        ) as Map<String, dynamic>;
        final datos = copia['datos'] as Map<String, dynamic>;
        final adelante = const Duration(days: 1095).inMilliseconds;
        datos['comprobada'] = (datos['comprobada'] as int) + adelante;
        datos['vista'] = (datos['vista'] as int) + adelante;
        memoria['copia.licencia'] = jsonEncode(copia);
        contador = (numero: 4, ms: 60000);
        licencia.sinRed = true;
        await reabrir(
          tester,
          memoria: memoria,
          licencia: licencia,
          arranque: () async => contador,
        );
        expect(inicio, findsOneWidget);

        // Se acaban las 72 h contadas: pide conectarse sin acusar.
        contador = (numero: 4, ms: const Duration(hours: 73).inMilliseconds);
        await tester.pump(LicenciaControl.cadaCuanto);
        await tester.pumpAndSettle();
        expect(
          find.text('La hora de tu teléfono no está bien'),
          findsOneWidget,
        );

        licencia.sinRed = false;
        await tester.tap(find.byKey(const Key('boton-comprobar-licencia')));
        await tester.pumpAndSettle();
        expect(inicio, findsOneWidget);
      },
    );

    testWidgets('con la hora parada cuenta el contador del teléfono', (
      tester,
    ) async {
      movil(tester);
      var contador = (numero: 3, ms: 1000);
      final licencia = LicenciaFalsa(activa);
      await arrancar(
        tester,
        AuthFalso(conSesion: AuthFalso.yunior),
        licencia: licencia,
        arranque: () async => contador,
      );
      licencia.sinRed = true;
      contador = (numero: 3, ms: const Duration(hours: 73).inMilliseconds);
      await tester.pump(LicenciaControl.cadaCuanto);
      await tester.pumpAndSettle();
      expect(find.text('La hora de tu teléfono no está bien'), findsOneWidget);
    });

    test('sin red los días bajan y en el margen se llega a la pausa', () {
      final t0 = DateTime(2026, 12, 22, 10);
      CopiaLicencia copia(int dias, DateTime? pagarAntes) =>
          CopiaLicencia.nueva(
            Licencia(
              estado: EstadoLicencia.activa,
              tipo: TipoLicencia.prueba,
              dias: dias,
              pagarAntes: pagarAntes,
            ),
            t0,
          );
      final despues = t0.add(const Duration(hours: 49));
      expect(
        copia(2, null).a(t0.add(const Duration(hours: 30))).licencia?.dias,
        1,
      );
      // Sin fecha para pagar es gratis: no caduca solo.
      expect(copia(2, null).a(despues).licencia?.estado, EstadoLicencia.activa);
      // Antes de vencer queda el margen: decide el servidor.
      expect(
        copia(2, t0.add(const Duration(days: 2))).a(despues).licencia?.estado,
        EstadoLicencia.activa,
      );
      expect(
        copia(0, t0.add(const Duration(days: 2))).a(despues).licencia?.estado,
        EstadoLicencia.caducada,
      );
    });
  });

  group('el tiempo sin red', () {
    final t0 = DateTime(2026, 12, 22, 10);
    Duration h(int horas) => Duration(hours: horas);
    DateTime alas(int horas) => t0.add(h(horas));
    Arranque enc(int numero, int horas) =>
        (numero: numero, ms: h(horas).inMilliseconds);
    CopiaLicencia nueva([Arranque? c]) => CopiaLicencia.nueva(activa, t0, c);
    // Como al cerrar y abrir la app.
    CopiaLicencia guardar(CopiaLicencia c) => CopiaLicencia.desde(
      jsonDecode(jsonEncode(c.aMapa())) as Map<String, dynamic>,
    );

    test('se agota a las 72 h justas, con contador y sin él', () {
      for (final c in [null, enc(3, 10)]) {
        Arranque? pasadas(int horas) => c == null ? null : enc(3, 10 + horas);
        expect(nueva(c).a(alas(71), pasadas(71)).agotada, isFalse);
        final fin = nueva(c).a(alas(72), pasadas(72));
        expect(fin.agotada, isTrue);
        expect(fin.licencia?.estado, EstadoLicencia.sinComprobar);
        // La hora está bien: el mensaje no habla de ella.
        expect(fin.licencia?.horaMal, isFalse);
      }
    });

    test('sin reiniciar manda el contador, digan lo que digan las horas', () {
      for (final hora in [-9000, -5, 9000]) {
        final c = guardar(nueva(enc(3, 10)).a(alas(hora), enc(3, 12)));
        expect(c.sinComprobar, h(2), reason: '$hora');
        expect(c.agotada, isFalse);
        expect(c.horaCuadra, isFalse);
        final fin = c.a(alas(hora), enc(3, 82));
        expect(fin.agotada, isTrue);
        expect(fin.licencia?.horaMal, isTrue);
      }
    });

    test('hora mal puesta que luego se corrige: no se pierde nada', () {
      final c = nueva(enc(3, 10))
          .a(alas(9000), enc(3, 11))
          .a(alas(2), enc(3, 12));
      expect(c.sinComprobar, h(2));
      expect(c.horaCuadra, isTrue);
      // También si se corrige al reiniciar, o si sigue mal después.
      final mal = nueva(enc(3, 10)).a(alas(9000), enc(3, 11));
      expect(mal.a(alas(5), enc(4, 1)).sinComprobar, h(5));
      expect(mal.a(alas(9004), enc(4, 1)).sinComprobar, h(5));
    });

    test('reinicio normal: cuenta también lo que estuvo apagado', () {
      final c = nueva(enc(3, 10)).a(alas(5), enc(3, 15));
      expect(c.a(alas(20), enc(4, 1)).sinComprobar, h(20));
      expect(c.a(alas(80), enc(4, 1)).agotada, isTrue);
    });

    test('sin batería pierde la hora: sigue y no baja lo contado', () {
      final c = guardar(
        nueva(enc(3, 10)).a(alas(30), enc(3, 40)).a(alas(-9000), enc(4, 1)),
      );
      expect(c.sinComprobar, h(31));
      expect(c.licencia?.valida, isTrue);
      expect(c.horaCuadra, isFalse);
      // Sigue contando con la hora mal, y al agotarse lo dice.
      expect(c.a(alas(-8961), enc(4, 40)).agotada, isFalse);
      expect(c.a(alas(-8959), enc(4, 42)).licencia?.horaMal, isTrue);
      // Con la hora ya bien, tras otro reinicio, vuelve a cuadrar.
      final bien = c.a(alas(35), enc(5, 1));
      expect(bien.sinComprobar, h(35));
      expect(bien.horaCuadra, isTrue);
    });

    test('atrasar la hora no alarga el permiso', () {
      for (final c in [null, enc(3, 10)]) {
        final antes = nueva(c).a(alas(71), c == null ? null : enc(3, 81));
        final atras = guardar(antes.a(alas(1), c == null ? null : enc(3, 81)));
        expect(atras.sinComprobar, h(71));
        expect(atras.a(alas(2), c == null ? null : enc(3, 82)).agotada, isTrue);
      }
      // Agotada, ni la hora ni un reinicio la devuelven: hace falta comprobar.
      final fin = nueva(enc(3, 10)).a(alas(72), enc(3, 82));
      expect(fin.a(alas(1), enc(3, 82)).agotada, isTrue);
      expect(fin.a(alas(1), enc(4, 0)).agotada, isTrue);
    });

    test('un ajuste de unos minutos no molesta, ni justo tras reiniciar', () {
      const poco = Duration(minutes: 2);
      expect(nueva().a(t0.subtract(poco)).horaCuadra, isTrue);
      expect(nueva().a(t0.subtract(poco)).sinComprobar, Duration.zero);
      // Aunque al comprobar la hora fuera otra.
      final c = nueva(enc(3, 10)).a(alas(9000), enc(3, 11));
      expect(c.a(alas(9000).subtract(poco), enc(4, 0)).sinComprobar, h(1));
    });

    test('la zona horaria no cuenta: es el mismo momento', () {
      final c = nueva().a(alas(3).toUtc());
      expect(c.sinComprobar, h(3));
      expect(c.horaCuadra, isTrue);
    });

    test('el contador aparece o desaparece: se mide con la hora', () {
      final aparece = nueva().a(alas(3), enc(3, 500));
      expect(aparece.sinComprobar, h(3));
      expect(aparece.a(alas(4), enc(3, 501)).sinComprobar, h(4));
      expect(nueva(enc(3, 10)).a(alas(3)).sinComprobar, h(3));
      // Un contador que retrocede no se cree.
      expect(nueva(enc(3, 10)).a(alas(3), enc(3, 1)).sinComprobar, h(3));
      expect(nueva(enc(3, 10)).a(alas(3), enc(2, 500)).sinComprobar, h(3));
    });

    test('lo guardado por la versión anterior sigue valiendo', () {
      CopiaLicencia vieja({required bool atrasado}) => CopiaLicencia.desde({
        'licencia': activa.aMapa(),
        'comprobada': t0.millisecondsSinceEpoch,
        'vista': alas(20).millisecondsSinceEpoch,
        'reloj_atrasado': atrasado,
      });
      final c = vieja(atrasado: false).a(alas(24), enc(7, 300));
      expect(c.sinComprobar, h(24));
      expect(guardar(c).a(alas(0), enc(7, 301)).sinComprobar, h(25));
      // La que quedó parada por la hora vuelve a trabajar sin perder la cuenta.
      final parada = vieja(atrasado: true).a(alas(-9000), enc(7, 300));
      expect(parada.sinComprobar, h(20));
      expect(parada.licencia?.valida, isTrue);
    });

    test('la hora adelantada no adelanta la pausa por no pagar', () {
      CopiaLicencia margen(DateTime pagarAntes) => CopiaLicencia.nueva(
        Licencia(
          estado: EstadoLicencia.activa,
          tipo: TipoLicencia.suscripcion,
          dias: 0,
          pagarAntes: pagarAntes,
        ),
        t0,
        enc(3, 10),
      );
      EstadoLicencia? estado(DateTime pagarAntes, int hora, int pasadas) =>
          margen(pagarAntes)
              .a(alas(hora), enc(3, 10 + pasadas))
              .licencia
              ?.estado;
      expect(estado(alas(48), 9000, 2), EstadoLicencia.activa);
      expect(estado(alas(48), 1, 49), EstadoLicencia.caducada);
      // El servidor la dio por buena con esa fecha ya pasada en el teléfono: la hora ya estaba mal.
      expect(estado(alas(-48), 1, 1), EstadoLicencia.activa);
    });

    group('el canal', () {
      TestWidgetsFlutterBinding.ensureInitialized();
      const canal = MethodChannel('soliciviajemoto/telefono');
      final mensajero =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      tearDown(() => mensajero.setMockMethodCallHandler(canal, null));

      test('da el número de arranques y lo que lleva encendido', () async {
        final pedido = <String>[];
        mensajero.setMockMethodCallHandler(canal, (llamada) async {
          pedido.add(llamada.method);
          return {'numero': 7, 'ms': 5000000000};
        });
        expect(await arranqueDelTelefono(), (numero: 7, ms: 5000000000));
        expect(pedido, ['arranque']);
      });

      test('sin dato, a medias, con fallo o sin canal: null', () async {
        for (final r in [
          null,
          {'ms': 1},
          {'numero': 1},
        ]) {
          mensajero.setMockMethodCallHandler(canal, (_) async => r);
          expect(await arranqueDelTelefono(), isNull);
        }
        mensajero.setMockMethodCallHandler(
          canal,
          (_) async => throw PlatformException(code: 'x'),
        );
        expect(await arranqueDelTelefono(), isNull);
        mensajero.setMockMethodCallHandler(
          canal,
          (_) async => throw MissingPluginException(),
        );
        expect(await arranqueDelTelefono(), isNull);
      });
    });

    test(
      'el mensaje de la hora no acusa, y al cliente no le habla de planes',
      () {
        const l = Licencia(
          estado: EstadoLicencia.sinComprobar,
          tipo: TipoLicencia.prueba,
          dias: 0,
          horaMal: true,
        );
        final (titulo, texto) = LicenciaPantalla.textos(l);
        expect(titulo, 'La hora de tu teléfono no está bien');
        expect(
          texto,
          startsWith('Conéctate un momento para comprobar tu plan.'),
        );
        expect(texto, contains('sin batería'));
        expect(
          LicenciaPantalla.textos(l, conductor: false).$2,
          isNot(contains('plan')),
        );
      },
    );

    for (final (escala, alto) in [(1.4, 640.0), (2.0, 780.0)]) {
      testWidgets('el mensaje cabe con letra al ${(escala * 100).round()} %', (
        tester,
      ) async {
        movil(tester, alto: alto);
        var contador = (numero: 3, ms: 1000);
        final licencia = LicenciaFalsa(activa);
        await arrancar(
          tester,
          AuthFalso(conSesion: AuthFalso.yunior),
          licencia: licencia,
          arranque: () async => contador,
          escalaTexto: escala,
        );
        licencia.sinRed = true;
        contador = (numero: 3, ms: h(73).inMilliseconds);
        await tester.pump(LicenciaControl.cadaCuanto);
        await tester.pumpAndSettle();
        expect(
          find.text('La hora de tu teléfono no está bien'),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('«Volver a comprobar»', () {
    final boton = find.byKey(const Key('boton-comprobar-licencia'));

    testWidgets('sin red lo dice', (tester) async {
      movil(tester);
      final licencia = LicenciaFalsa(desactivada);
      await arrancar(
        tester,
        AuthFalso(conSesion: AuthFalso.yunior),
        licencia: licencia,
      );
      licencia.sinRed = true;
      await tester.tap(boton);
      await tester.pumpAndSettle();
      expect(find.textContaining('Sin conexión'), findsOneWidget);
      expect(find.text('Tu cuenta está desactivada'), findsOneWidget);

      licencia.sinRed = false;
      await tester.tap(boton);
      await tester.pumpAndSettle();
      expect(find.textContaining('todo sigue igual'), findsOneWidget);
    });

    testWidgets('si la red no contesta, termina en pocos segundos', (
      tester,
    ) async {
      movil(tester);
      final licencia = LicenciaFalsa(desactivada);
      await arrancar(
        tester,
        AuthFalso(conSesion: AuthFalso.yunior),
        licencia: licencia,
      );
      licencia.colgada = Completer<void>();
      await tester.tap(boton);
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      await tester.pump(LicenciaControl.espera);
      await tester.pumpAndSettle();
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.textContaining('Sin conexión'), findsOneWidget);
    });

    for (final (escala, alto) in [(1.4, 640.0), (2.0, 780.0)]) {
      testWidgets('el aviso cabe con letra al ${(escala * 100).round()} %', (
        tester,
      ) async {
        movil(tester, alto: alto);
        final licencia = LicenciaFalsa(desactivada);
        await arrancar(
          tester,
          AuthFalso(conSesion: AuthFalso.yunior),
          licencia: licencia,
          escalaTexto: escala,
        );
        licencia.sinRed = true;
        await tester.tap(boton);
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('resultado-comprobar')), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  });

  test('Google: sin red no es una cancelación del usuario', () {
    Exception fallo(GoogleSignInExceptionCode codigo, String? texto) =>
        falloDeGoogle(GoogleSignInException(code: codigo, description: texto));
    const cancelado = GoogleSignInExceptionCode.canceled;
    expect(
      fallo(cancelado, '[16] Account reauth failed.'),
      isA<EntradaFallida>().having(
        (e) => e.mensaje,
        'mensaje',
        contains('internet'),
      ),
    );
    expect(
      fallo(cancelado, '[16] Cancelled by user.'),
      isA<EntradaCancelada>(),
    );
    expect(
      fallo(cancelado, 'activity is cancelled by the user.'),
      isA<EntradaCancelada>(),
    );
    expect(fallo(cancelado, null), isA<EntradaCancelada>());
    expect(
      fallo(GoogleSignInExceptionCode.unknownError, '7: '),
      isA<EntradaFallida>(),
    );
  });
}
