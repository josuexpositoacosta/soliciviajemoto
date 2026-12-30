import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/features/inicio/cercania.dart';
import 'package:soliciviajemoto/features/lugares/mis_lugares.dart';
import 'package:soliciviajemoto/features/pedidos/borrador.dart';
import 'package:soliciviajemoto/features/perfil/transporte.dart';
import 'package:soliciviajemoto/features/ubicacion/ubicacion.dart';

import 'conductores_falso.dart' as guardados;
import 'conductores_mapa_test.dart' show clave, mapa, tres;
import 'falsos.dart';
import 'mapa_vivo_test.dart' show marcador;
import 'pedidos_falso.dart' show TelefonoFalso;
import 'pedir_test.dart' show tocar;

/// «Pantallas claras»: el selector de arriba y la hoja con la misma forma en todos los casos.
Map<String, Object> _con({bool domicilio = true, bool negocios = true}) => {
  'inicio_pista_mapa': true,
  'copia.funciones': _copia({
    'v': '1',
    if (domicilio) 'domicilio': {'dom_cobro_max': 5000},
    if (negocios) 'negocios': <String, dynamic>{},
  }),
};

String _copia(Object datos) => jsonEncode({'usuario': 'u1', 'datos': datos});

final _ultimo = {
  'copia.lugares': _copia(
    const MisLugares(
      recientes: [
        DestinoViaje(
          texto: 'Hospital Viejo, Centro',
          punto: LatLng(22.41, -79.96),
        ),
      ],
    ).aMapa(),
  ),
};

/// Lo último que se buscó: uno abierto siempre y otro que nunca abre.
final _negocios = {
  'copia.negocios': _copia({
    'en': ahoraPrueba.subtract(const Duration(hours: 2)).millisecondsSinceEpoch,
    'lat': 22.4067,
    'lon': -79.9647,
    'filas': [
      {
        'id': 'n1',
        'nombre': 'Taller de prueba',
        'lat': 22.4077,
        'lon': -79.9637,
        'horario': [
          {
            'dias': [1, 2, 3, 4, 5, 6, 7],
            'de': '00:00',
            'a': '23:59',
          },
        ],
      },
      {'id': 'n2', 'nombre': 'Otro cerrado', 'lat': 22.406, 'lon': -79.9655},
    ],
  }),
};

Future<void> _abrir(
  WidgetTester tester, {
  Map<String, Object>? memoria,
  CercaniaFalsa? cercania,
  guardados.ConductoresFalso? conductores,
  GpsFalso? gps,
  TelefonoFalso? telefono,
  double escala = 1,
}) => arrancar(
  tester,
  AuthFalso(conSesion: AuthFalso.yunior),
  cercania: cercania ?? tres(),
  conductores: conductores,
  gps: gps,
  telefono: telefono,
  memoria: memoria ?? _con(),
  escalaTexto: escala,
);

Borrador _borrador(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(MaterialApp)))
        .read(borradorProvider);

void main() {
  setUpAll(letraReal);

  group('el selector', () {
    testWidgets('cambia la hoja sin pedir nada y recuerda el último', (
      tester,
    ) async {
      movil(tester);
      final cercania = tres();
      await _abrir(tester, cercania: cercania);
      expect(find.text('3 cerca de ti'), findsOneWidget);
      await tocar(tester, 'servicio-domicilio');
      expect(find.text('¿Qué mandas?'), findsOneWidget);
      expect(clave('boton-pedir'), findsNothing);
      expect(mapa, findsOneWidget);
      expect(cercania.consultas, 1);

      final memoria = await guardado();
      await tester.pumpWidget(const SizedBox());
      await _abrir(tester, memoria: memoria);
      expect(find.text('¿Qué mandas?'), findsOneWidget);
      await tocar(tester, 'servicio-viaje');
      expect(clave('boton-pedir').hitTestable(), findsOneWidget);
    });

    testWidgets('con uno solo no sale, y uno apagado no se recuerda', (
      tester,
    ) async {
      movil(tester);
      await _abrir(
        tester,
        memoria: {
          ..._con(domicilio: false, negocios: false),
          'inicio_servicio': 'domicilio',
        },
      );
      expect(clave('selector-servicio'), findsNothing);
      expect(clave('boton-pedir').hitTestable(), findsOneWidget);
    });

    testWidgets('solo los encendidos', (tester) async {
      movil(tester);
      await _abrir(tester, memoria: _con(negocios: false));
      expect(clave('servicio-domicilio'), findsOneWidget);
      expect(clave('servicio-negocios'), findsNothing);
    });
  });

  group('la bandeja', () {
    testWidgets('los tres primeros, sin pedir fichas ni nada más', (
      tester,
    ) async {
      movil(tester);
      final cercania = tres();
      await _abrir(tester, cercania: cercania);
      for (var i = 0; i < 3; i++) {
        expect(clave('bandeja-$i').hitTestable(), findsOneWidget);
      }
      expect(cercania.consultas, 1);
      expect(cercania.fichasPedidas, isEmpty);
    });

    testWidgets('tocar a uno cambia la hoja a él; la X y «Atrás» vuelven', (
      tester,
    ) async {
      movil(tester);
      await _abrir(tester, memoria: {..._con(), ..._ultimo});
      for (final cerrar in [
        () => tocar(tester, 'cerrar-tarjeta'),
        () async {
          await tester.binding.handlePopRoute();
          await tester.pumpAndSettle();
        },
      ]) {
        await tocar(tester, 'bandeja-0');
        expect(clave('tarjeta-transporte'), findsOneWidget);
        expect(find.text('Yunior Pérez'), findsOneWidget);
        expect(clave('bandeja-0'), findsNothing);
        await cerrar();
        expect(clave('tarjeta-transporte'), findsNothing);
        expect(clave('bandeja-0').hitTestable(), findsOneWidget);
      }
      // El último destino, con él primero.
      await tocar(tester, 'bandeja-0');
      await tocar(tester, 'pedir-otra-vez');
      final b = _borrador(tester);
      expect(b.destino, 'Hospital Viejo, Centro');
      expect(b.preferido?.id, 'f1');
      expect(b.enviando, isFalse);
    });

    testWidgets('el último destino, sin nadie elegido, es para todos', (
      tester,
    ) async {
      movil(tester);
      await _abrir(tester, memoria: {..._con(), ..._ultimo});
      expect(find.text('Hospital Viejo'), findsOneWidget);
      await tocar(tester, 'pedir-otra-vez');
      expect(_borrador(tester).preferido, isNull);
    });
  });

  group('los demás casos, con la misma forma', () {
    void boton(WidgetTester tester) {
      expect(clave('boton-pedir').hitTestable(), findsOneWidget);
      expect(tester.widget<Boton>(clave('boton-pedir')).texto, '¿A dónde vas?');
      expect(tester.takeException(), isNull);
    }

    testWidgets('buscándote', (tester) async {
      movil(tester);
      sinAnimaciones(tester);
      final gps = GpsFalso()..espera = Completer<void>();
      await _abrir(tester, gps: gps);
      expect(find.text('Mirando quién hay…'), findsOneWidget);
      expect(clave('ver-lista'), findsNothing);
      boton(tester);
      gps.espera!.complete();
      await tester.pumpAndSettle();
      expect(find.text('3 cerca de ti'), findsOneWidget);
    });

    testWidgets('un punto de hace rato: se pregunta en el mapa', (
      tester,
    ) async {
      movil(tester);
      await _abrir(
        tester,
        gps: GpsFalso(
          fallo: const GpsNoDisponible(
            'La ubicación del teléfono está apagada.',
            ajustes: AjustesGps.ubicacion,
          ),
        ),
        memoria: {
          ..._con(),
          'copia.punto': _copia({
            'punto': [22.4063, -79.9649],
            'en': ahoraPrueba
                .subtract(const Duration(hours: 5))
                .millisecondsSinceEpoch,
            'ciudad': 'Santa Clara',
          }),
        },
      );
      expect(clave('sigues-aqui').hitTestable(), findsOneWidget);
      expect(find.text('3 cerca de ahí'), findsOneWidget);
      expect(clave('bandeja-0').hitTestable(), findsOneWidget);
      boton(tester);
    });

    testWidgets('nadie cerca y sin internet: los suyos, para llamar', (
      tester,
    ) async {
      movil(tester);
      final conductores = guardados.ConductoresFalso()
        ..lista = const [guardados.yunior, guardados.dayana];
      await _abrir(tester, conductores: conductores);
      await tocar(tester, 'destino-1');
      final memoria = await guardado();
      for (final (cercania, titulo) in [
        (CercaniaFalsa()..transportes = const [], 'Nadie cerca ahora'),
        (CercaniaFalsa()..sinRed = true, 'Llama a los tuyos'),
      ]) {
        await tester.pumpWidget(const SizedBox());
        final telefono = TelefonoFalso();
        await _abrir(
          tester,
          cercania: cercania,
          telefono: telefono,
          memoria: memoria,
        );
        expect(find.text(titulo), findsOneWidget);
        await tocar(tester, 'llamar-g1');
        expect(telefono.llamadas, ['tel +53 5 123 4567']);
        boton(tester);
      }
      // «Probar» consulta otra vez.
      expect(find.text('Probar'), findsOneWidget);
    });

    testWidgets('sin permiso: pedirlo, o decir dónde está', (tester) async {
      movil(tester);
      await _abrir(
        tester,
        gps: GpsFalso(
          fallo: const GpsNoDisponible(
            'Falta el permiso.',
            ajustes: AjustesGps.app,
          ),
        ),
      );
      expect(clave('activar-gps'), findsOneWidget);
      expect(find.text('Decir dónde estoy'), findsOneWidget);
      expect(clave('bandeja-0'), findsNothing);
      boton(tester);
    });
  });

  group('domicilio', () {
    final conUno = [
      const TransporteEnMapa(
        LatLng(22.4075, -79.964),
        100,
        tipo: TipoTransporte.bicitaxi,
        lleva: true,
      ),
      const TransporteEnMapa(LatLng(22.406, -79.9655), 900),
    ];

    testWidgets('si el servidor lo dice, cuántos lo llevan y solo ellos', (
      tester,
    ) async {
      movil(tester);
      await _abrir(tester, cercania: CercaniaFalsa()..transportes = conUno);
      expect(marcador(TipoTransporte.moto), findsOneWidget);
      await tocar(tester, 'servicio-domicilio');
      expect(find.text('1 lo lleva'), findsOneWidget);
      expect(marcador(TipoTransporte.bicitaxi), findsOneWidget);
      expect(marcador(TipoTransporte.moto), findsNothing);
    });

    testWidgets('si no lo dice, solo la pregunta, y salen todos', (
      tester,
    ) async {
      movil(tester);
      await _abrir(tester);
      await tocar(tester, 'servicio-domicilio');
      expect(clave('lo-llevan'), findsNothing);
      expect(marcador(TipoTransporte.moto), findsOneWidget);
    });

    test('«dom» va y vuelve del teléfono, y no se inventa', () {
      final t = TransporteEnMapa.desde({
        'lat': 22.4,
        'lon': -79.9,
        'distancia_m': 100,
        'tipo': 'moto',
        'dom': true,
      });
      expect(t.lleva, isTrue);
      expect(t.a(200).lleva, isTrue);
      expect(t.sinFicha().lleva, isTrue);
      expect(TransporteEnMapa.desde(t.aMapa()).lleva, isTrue);
      expect(conUno.last.aMapa(), isNot(contains('dom')));
    });
  });

  testWidgets('negocios: lo guardado, con sus puntos y sin conductores', (
    tester,
  ) async {
    movil(tester);
    final cercania = tres();
    await _abrir(
      tester,
      cercania: cercania,
      memoria: {..._con(), ..._negocios},
    );
    await tocar(tester, 'servicio-negocios');
    expect(find.text('1 abierto cerca'), findsOneWidget);
    expect(clave('cerca-n1').hitTestable(), findsOneWidget);
    expect(clave('cerca-n2'), findsNothing);
    for (final m in ['marca-n1', 'marca-n2']) {
      expect(clave(m), findsOneWidget);
    }
    expect(marcador(TipoTransporte.moto), findsNothing);
    expect(clave('inicio-mi-negocio').hitTestable(), findsOneWidget);
    expect(cercania.consultas, 1);
  });

  for (final (escala, oscuro) in [
    (1.0, true),
    (1.4, false),
    (1.4, true),
    (2.0, false),
  ]) {
    testWidgets('360 × 760, letra ${(escala * 100).round()} %, '
        '${oscuro ? 'oscuro' : 'claro'}: cabe, se toca y no se corta', (
      tester,
    ) async {
      movil(tester, alto: 760);
      tester.platformDispatcher.platformBrightnessTestValue = oscuro
          ? Brightness.dark
          : Brightness.light;
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
      await _abrir(
        tester,
        escala: escala,
        // La primera vez, con el aviso del mapa.
        memoria: {..._con(), ..._ultimo, ..._negocios}
          ..remove('inicio_pista_mapa'),
      );
      final barra = tester.getTopLeft(clave('destino-0')).dy;
      // Al 140 % todo está sin mover la hoja; al 200 %, hasta el botón.
      void caben(List<String> claves) {
        expect(tester.takeException(), isNull);
        for (final c in claves) {
          final caja = tester.getRect(clave(c));
          expect(caja.height, greaterThanOrEqualTo(48), reason: c);
          expect(caja.width, greaterThanOrEqualTo(48), reason: c);
          expect(caja.bottom, lessThanOrEqualTo(barra), reason: c);
          expect(clave(c).hitTestable(), findsOneWidget, reason: c);
        }
      }

      caben([
        'servicio-viaje',
        'servicio-domicilio',
        'ver-lista',
        'bandeja-0',
        'bandeja-1',
        if (escala < 2) 'bandeja-2',
        'boton-pedir',
        if (escala < 2) ...[
          'acceso-anadir-casa',
          'acceso-anadir-trabajo',
          'pedir-otra-vez',
        ],
      ]);
      await tocar(tester, 'bandeja-0');
      caben(['pedir-a', 'cerrar-tarjeta']);
      await tocar(tester, 'cerrar-tarjeta');
      await tocar(tester, 'servicio-domicilio');
      caben(['manda-Comida', if (escala < 2) 'manda-Otro']);
      await tocar(tester, 'servicio-negocios');
      caben([if (escala < 2) 'cerca-n1', 'todos-negocios', 'buscar-negocio']);
      await tocar(tester, 'servicio-viaje');
      await tocar(tester, 'ver-lista');
      caben(['cerrar-lista', if (escala < 2) 'filtro-todos']);
      if (escala < 2) {
        expect(clave('cerca-0').hitTestable(), findsOneWidget);
      }
    });

    testWidgets('las pestañas se leen enteras, letra '
        '${(escala * 100).round()} %, ${oscuro ? 'oscuro' : 'claro'}', (
      tester,
    ) async {
      movil(tester);
      await _abrir(tester, escala: escala);
      final texto = tester.widget<Text>(
        find.descendant(
          of: clave('destino-1'),
          matching: find.text('Conductores'),
        ),
      );
      expect(texto.overflow, isNull);
      final caja = tester.getRect(clave('destino-1'));
      final letra = tester.getRect(find.text('Conductores'));
      expect(letra.left, greaterThanOrEqualTo(caja.left));
      expect(letra.right, lessThanOrEqualTo(caja.right));
    });
  }
}
