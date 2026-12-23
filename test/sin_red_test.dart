import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soliciviajemoto/features/auth/auth_repositorio.dart';
import 'package:soliciviajemoto/features/licencia/licencia.dart';
import 'package:soliciviajemoto/features/licencia/licencia_copia.dart';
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
      matching: find.text(ciudad),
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

    test('atrasar la hora no alarga la gracia', () {
      final t0 = DateTime(2026, 12, 22, 10);
      final copia = CopiaLicencia.nueva(activa, t0);
      expect(copia.a(t0.add(const Duration(hours: 71))).agotada, isFalse);
      expect(copia.a(t0.add(const Duration(hours: 72))).agotada, isTrue);

      final atrasada = copia
          .a(t0.add(const Duration(hours: 71)))
          .a(t0.add(const Duration(hours: 1)));
      expect(atrasada.agotada, isTrue);
      expect(atrasada.licencia?.estado, EstadoLicencia.sinComprobar);
      // Volver a poner bien la hora tampoco la recupera; una comprobación buena, sí.
      final guardada = CopiaLicencia.desde(atrasada.aMapa());
      expect(guardada.a(t0.add(const Duration(hours: 71))).agotada, isTrue);

      // Un ajuste normal de un par de minutos no molesta.
      expect(copia.a(t0.subtract(const Duration(minutes: 2))).agotada, isFalse);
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
