import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soliciviajemoto/features/licencia/licencia.dart';
import 'package:soliciviajemoto/features/licencia/licencia_pantalla.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';
import 'package:soliciviajemoto/features/uso/mi_uso.dart';
import 'package:soliciviajemoto/features/uso/uso.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

import 'falsos.dart';
import 'inicio_test.dart' as inicio;

Future<LicenciaFalsa> conLicencia(
  WidgetTester tester,
  Licencia? l, {
  double escala = 1,
  PerfilFalso? perfil,
}) async {
  final falsa = LicenciaFalsa(l);
  await arrancar(
    tester,
    AuthFalso(conSesion: AuthFalso.yunior),
    licencia: falsa,
    perfil: perfil,
    escalaTexto: escala,
  );
  return falsa;
}

const caducada = Licencia(
  estado: EstadoLicencia.caducada,
  tipo: TipoLicencia.prueba,
  dias: 0,
);

const activa = Licencia(
  estado: EstadoLicencia.activa,
  tipo: TipoLicencia.suscripcion,
  dias: 30,
);

void main() {
  testWidgets('con licencia válida entra al inicio sin aviso', (tester) async {
    movil(tester);
    await conLicencia(
      tester,
      const Licencia(
        estado: EstadoLicencia.activa,
        tipo: TipoLicencia.prueba,
        dias: 23,
      ),
    );
    expect(find.text('¿A dónde vas?'), findsOneWidget);
    expect(find.byKey(const Key('aviso-licencia')), findsNothing);
  });

  testWidgets(
    'sin fecha para pagar no hay cuenta atrás, aunque queden pocos días',
    (tester) async {
      movil(tester);
      await arrancar(
        tester,
        AuthFalso(conSesion: AuthFalso.yunior),
        perfil: inicio.conductor(),
        licencia: LicenciaFalsa(
          const Licencia(
            estado: EstadoLicencia.activa,
            tipo: TipoLicencia.prueba,
            dias: 1,
          ),
        ),
      );
      expect(find.byKey(const Key('aviso-licencia')), findsNothing);
    },
  );

  testWidgets('prueba terminada: P12 y al renovarla vuelve al inicio', (
    tester,
  ) async {
    movil(tester);
    final falsa = await conLicencia(tester, caducada);
    expect(find.text('Tu cuenta está en pausa'), findsOneWidget);

    falsa.licencia = const Licencia(
      estado: EstadoLicencia.activa,
      tipo: TipoLicencia.suscripcion,
      dias: 30,
    );
    await tester.tap(find.byKey(const Key('boton-comprobar-licencia')));
    await tester.pumpAndSettle();
    expect(find.text('¿A dónde vas?'), findsOneWidget);
  });

  testWidgets('sin respuesta del servidor no bloquea', (tester) async {
    movil(tester);
    await conLicencia(tester, null);
    expect(find.text('¿A dónde vas?'), findsOneWidget);
  });

  testWidgets('sin red al verificar no bloquea', (tester) async {
    movil(tester);
    await arrancar(
      tester,
      AuthFalso(conSesion: AuthFalso.yunior),
      licencia: LicenciaFalsa()..sinRed = true,
    );
    expect(find.text('¿A dónde vas?'), findsOneWidget);
  });

  testWidgets('sin red en P12, «Volver a comprobar» se puede pulsar otra vez', (
    tester,
  ) async {
    movil(tester);
    final falsa = await conLicencia(tester, caducada);
    final boton = find.byKey(const Key('boton-comprobar-licencia'));
    falsa.sinRed = true;
    await tester.tap(boton);
    await tester.pumpAndSettle();
    expect(find.text('Tu cuenta está en pausa'), findsOneWidget);

    falsa
      ..sinRed = false
      ..licencia = activa;
    await tester.tap(boton);
    await tester.pumpAndSettle();
    expect(find.text('¿A dónde vas?'), findsOneWidget);
  });

  testWidgets('primera entrada: el teléfono espera a que exista el perfil', (
    tester,
  ) async {
    movil(tester);
    final perfil = PerfilFalso()..falloLeer = Exception('sin red');
    final uso = UsoFalso();
    final licencia = LicenciaFalsa();
    await arrancar(
      tester,
      AuthFalso(conSesion: AuthFalso.yunior),
      perfil: perfil,
      uso: uso,
      licencia: licencia,
    );
    expect(uso.inicios, 0);
    expect(licencia.consultas, 0);

    perfil.falloLeer = null;
    ProviderScope.containerOf(tester.element(find.byType(MaterialApp)))
        .invalidate(perfilProvider);
    await tester.pumpAndSettle();
    expect(uso.inicios, 1);
    expect(licencia.consultas, 1);
    expect(find.text('¿A dónde vas?'), findsOneWidget);
  });

  testWidgets('si el registro falla sin red se repite y llega la prueba', (
    tester,
  ) async {
    movil(tester);
    final licencia = LicenciaFalsa(null);
    final uso = UsoFalso()
      ..sinRed = true
      ..alRegistrar = () => licencia.licencia = const Licencia(
        estado: EstadoLicencia.activa,
        tipo: TipoLicencia.prueba,
        dias: 5,
      );
    await arrancar(
      tester,
      AuthFalso(conSesion: AuthFalso.yunior),
      uso: uso,
      licencia: licencia,
    );
    expect(uso.inicios, 1);
    expect(find.text('¿A dónde vas?'), findsOneWidget);

    uso.sinRed = false;
    await tester.pump(esperaReintentoInicio);
    await tester.pumpAndSettle();
    expect(uso.inicios, 2);
    expect(licencia.licencia?.dias, 5);

    // Ya registrado: no se repite más.
    await tester.pump(esperaReintentoInicio * 3);
    await tester.pumpAndSettle();
    expect(uso.inicios, 2);
  });

  testWidgets('con demasiados teléfonos hoy, entra igual y no insiste', (
    tester,
  ) async {
    movil(tester);
    final uso = UsoFalso()
      ..negado = const PostgrestException(
        message: 'Hoy entraste desde muchos teléfonos.',
        code: 'PT429',
        details: 'tope_telefonos',
      );
    await arrancar(tester, AuthFalso(conSesion: AuthFalso.yunior), uso: uso);
    expect(find.text('¿A dónde vas?'), findsOneWidget);
    await tester.pump(esperaReintentoInicio * 3);
    await tester.pumpAndSettle();
    expect(uso.inicios, 1);
  });

  testWidgets('licencia soltada por el admin: volver a comprobar la ata aquí', (
    tester,
  ) async {
    movil(tester);
    final licencia = LicenciaFalsa(
      const Licencia(
        estado: EstadoLicencia.activa,
        tipo: TipoLicencia.suscripcion,
        dias: 20,
        esteTelefono: false,
      ),
    );
    final uso = UsoFalso();
    await arrancar(
      tester,
      AuthFalso(conSesion: AuthFalso.yunior),
      uso: uso,
      licencia: licencia,
    );
    expect(find.text('Tu cuenta está en otro teléfono'), findsOneWidget);

    uso.alRegistrar = () => licencia.licencia = activa;
    await tester.tap(find.byKey(const Key('boton-comprobar-licencia')));
    await tester.pumpAndSettle();
    expect(uso.inicios, 2);
    expect(find.text('¿A dónde vas?'), findsOneWidget);
  });

  test('textos de P12 según el motivo', () {
    expect(
      LicenciaPantalla.textos(
        const Licencia(
          estado: EstadoLicencia.activa,
          tipo: TipoLicencia.prueba,
          dias: 10,
          esteTelefono: false,
        ),
      ).$1,
      'Tu cuenta está en otro teléfono',
    );
    expect(
      LicenciaPantalla.textos(
        const Licencia(
          estado: EstadoLicencia.desactivada,
          tipo: TipoLicencia.prueba,
          dias: 10,
          motivo: 'Este teléfono ya tiene la licencia de otra cuenta',
        ),
      ).$2,
      startsWith('Este teléfono ya tiene la licencia de otra cuenta.'),
    );
    expect(
      LicenciaPantalla.textos(
        const Licencia(
          estado: EstadoLicencia.caducada,
          tipo: TipoLicencia.suscripcion,
          dias: 0,
        ),
      ).$1,
      'Tu plan terminó',
    );
  });

  for (final (escala, alto) in [(1.4, 640.0), (2.0, 780.0)]) {
    testWidgets(
      'P12 con letra al ${(escala * 100).round()} % en 360 × ${alto.round()}',
      (tester) async {
        movil(tester, alto: alto);
        await conLicencia(tester, caducada, escala: escala);
        expect(tester.takeException(), isNull);
        expect(find.text('Tu cuenta está en pausa'), findsOneWidget);
      },
    );
  }

  testWidgets(
    '«Mi plan», desde el perfil: gratis, comprueba y enseña la cuenta',
    (tester) async {
      movil(tester);
      final licencia = LicenciaFalsa()
        ..uso = MiUso(
          desde: DateTime(2026, 12),
          hasta: DateTime(2026, 12, 31),
          cuenta: 3,
          dias: [(dia: DateTime(2026, 12, 2), viajes: 1, llamadas: 2)],
        );
      await arrancar(
        tester,
        AuthFalso(conSesion: AuthFalso.yunior),
        perfil: inicio.conductor(),
        licencia: licencia,
      );
      Future<void> tocar(String clave) async {
        final f = find.byKey(Key(clave));
        await tester.ensureVisible(f);
        await tester.pumpAndSettle();
        await tester.tap(f);
        await tester.pumpAndSettle();
      }

      await tocar('destino-2');
      final antes = licencia.consultas;
      // La cuenta no se pide hasta abrirla.
      expect(licencia.consultasUso, 0);
      await tocar('boton-mi-licencia');
      expect(licencia.consultas, antes);
      expect(licencia.consultasUso, 1);
      expect(find.text('Es gratis por ahora'), findsOneWidget);
      expect(find.textContaining('Te queda'), findsNothing);
      expect(find.text('Llevas 3'), findsOneWidget);
      expect(find.textContaining('1 viaje y 2 llamadas o SMS'), findsOneWidget);

      licencia.licencia = Licencia(
        estado: EstadoLicencia.activa,
        tipo: TipoLicencia.prueba,
        dias: 1,
        pagarAntes: tester.binding.clock.now().add(const Duration(days: 1)),
      );
      await tocar('boton-comprobar-licencia');
      expect(licencia.consultas, antes + 1);
      expect(find.text('Te queda 1 día'), findsOneWidget);
      expect(find.text('Comprobado ahora mismo.'), findsOneWidget);
    },
  );

  for (final escala in const [1.4, 2.0]) {
    testWidgets(
      '«Mi plan» dice la regla de las llamadas, con letra al ${(escala * 100).round()} %',
      (tester) async {
        movil(tester);
        await arrancar(
          tester,
          AuthFalso(conSesion: AuthFalso.yunior),
          perfil: inicio.conductor(),
          licencia: LicenciaFalsa(),
          escalaTexto: escala,
        );
        await tester.tap(find.byKey(const Key('destino-2')));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.byKey(const Key('boton-mi-licencia')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('boton-mi-licencia')));
        await tester.pumpAndSettle();

        final regla = find.textContaining('una cada 30 días');
        await tester.scrollUntilVisible(
          regla,
          200,
          scrollable: find.byType(Scrollable).last,
        );
        expect(regla, findsOneWidget);
        expect(find.textContaining('cliente y día'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final (licencia, estado) in [
    (activa, 'Al día'),
    (
      const Licencia(
        estado: EstadoLicencia.activa,
        tipo: TipoLicencia.prueba,
        dias: 23,
      ),
      'Prueba',
    ),
  ]) {
    testWidgets('el perfil dice arriba cómo está el plan: $estado', (
      tester,
    ) async {
      movil(tester);
      await conLicencia(tester, licencia, perfil: inicio.conductor());
      await tester.tap(find.byKey(const Key('destino-2')));
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byKey(const Key('boton-mi-licencia')),
          matching: find.text(estado),
        ),
        findsWidgets,
      );
    });
  }

  testWidgets('al cliente no se le enseña «Mi plan»', (tester) async {
    movil(tester);
    await conLicencia(tester, activa);
    await tester.tap(find.byKey(const Key('destino-2')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('boton-mi-licencia')), findsNothing);
  });
}
