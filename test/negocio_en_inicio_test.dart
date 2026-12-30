import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/features/negocios/negocio_pantalla.dart';
import 'package:soliciviajemoto/features/negocios/negocios_pantalla.dart';
import 'package:soliciviajemoto/features/pedidos/borrador.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

import 'conductores_mapa_test.dart' show clave, mapa;
import 'falsos.dart';
import 'negocios_test.dart' show ServidorFalso;
import 'pedidos_falso.dart' show TelefonoFalso;
import 'pedir_test.dart' show tocar;

String _copia(Object datos) => jsonEncode({'usuario': 'u1', 'datos': datos});

Map<String, dynamic> _otro(String id, double lat, {bool abierto = true}) => {
  'id': id,
  'nombre': 'Negocio $id',
  'lat': lat,
  'lon': -79.9647,
  'horario': [
    {
      'dias': [1, 2, 3, 4, 5, 6, 7],
      // En las pruebas son las 0:00.
      'de': abierto ? '00:00' : '12:00',
      'a': '24:00',
    },
  ],
};

/// Con una búsqueda hecha hace un rato y las categorías que ya se trajeron.
Map<String, Object> _memoria(
  List<Map<String, dynamic>> filas, {
  bool domicilio = true,
}) => {
  'inicio_pista_mapa': true,
  'copia.funciones': _copia({
    'v': '1',
    'negocios': <String, dynamic>{},
    if (domicilio) 'domicilio': {'dom_cobro_max': 5000},
  }),
  'copia.negocios': _copia({
    'en': ahoraPrueba.subtract(const Duration(hours: 2)).millisecondsSinceEpoch,
    'lat': 22.4067,
    'lon': -79.9647,
    'filas': filas,
  }),
  'copia.negociosListas': _copia({
    'v': '1',
    'categorias': [
      {'id': 1, 'nombre': 'Ponchera', 'icono': 'ponchera'},
      {'id': 2, 'nombre': 'Combustible', 'icono': 'combustible'},
      {'id': 3, 'nombre': 'Comida'},
    ],
  }),
};

Future<void> _abrir(
  WidgetTester tester,
  ServidorFalso servidor, {
  List<Map<String, dynamic>>? filas,
  bool domicilio = true,
  TelefonoFalso? telefono,
  double escala = 1,
}) async {
  await arrancar(
    tester,
    AuthFalso(conSesion: AuthFalso.yunior),
    negocios: servidor.call,
    // Sin conductores, al abrir el mapa se queda como está.
    cercania: CercaniaFalsa()..transportes = const [],
    telefono: telefono,
    escalaTexto: escala,
    memoria: _memoria(filas ?? servidor.filas, domicilio: domicilio),
  );
  // Al abrir no se pide nada; al elegir «Negocios», tampoco: está lo de la última búsqueda.
  expect(servidor.llamadas, isEmpty);
  await tocar(tester, 'servicio-negocios');
  expect(servidor.llamadas, isEmpty);
}

/// Está en la hoja del inicio: con el mapa y el selector, sin otra pantalla encima.
void _enLaHoja() {
  expect(clave('titulo-negocio').hitTestable(), findsOneWidget);
  expect(clave('selector-servicio').hitTestable(), findsOneWidget);
  expect(find.byType(NegocioPantalla), findsNothing);
  expect(clave('buscar-negocio'), findsNothing);
}

MapCamera _camara(WidgetTester tester) => MapCamera.of(
  tester.element(
    find.descendant(of: mapa, matching: find.byType(MarkerLayer)).first,
  ),
);

void main() {
  setUpAll(letraReal);

  testWidgets('tocarlo cambia la hoja a él; la X y «Atrás» vuelven', (
    tester,
  ) async {
    movil(tester);
    final servidor = ServidorFalso();
    await _abrir(tester, servidor);
    for (final (desde, cerrar) in [
      ('cerca-n1', () => tocar(tester, 'cerrar-negocio')),
      (
        'marca-n1',
        () async {
          await tester.binding.handlePopRoute();
          await tester.pumpAndSettle();
        },
      ),
    ]) {
      servidor.llamadas.clear();
      await tocar(tester, desde);
      _enLaHoja();
      expect(find.text('Taller Los Pinos'), findsOneWidget);
      expect(find.text('Abierto'), findsOneWidget);
      expect(find.text('Coger un ponche'), findsOneWidget);
      expect(find.text('200 CUP'), findsOneWidget);
      expect(find.text('Ver los 6'), findsOneWidget);
      expect(servidor.funciones.where((f) => f == 'negocio'), hasLength(1));
      await cerrar();
      expect(clave('titulo-negocio'), findsNothing);
      expect(clave('cerca-n1').hitTestable(), findsOneWidget);
    }
    // «Negocios» otra vez, o cambiar de servicio, también lo cierran.
    await tocar(tester, 'cerca-n1');
    await tocar(tester, 'servicio-viaje');
    expect(clave('titulo-negocio'), findsNothing);
    expect(clave('boton-pedir'), findsOneWidget);
  });

  testWidgets('llamar, WhatsApp, cómo llegar y pedir a domicilio', (
    tester,
  ) async {
    movil(tester);
    final telefono = TelefonoFalso();
    await _abrir(tester, ServidorFalso(), telefono: telefono);
    await tocar(tester, 'cerca-n1');
    await tocar(tester, 'llamar-negocio');
    await tocar(tester, 'whatsapp-negocio');
    await tocar(tester, 'como-llegar-negocio');
    expect(telefono.llamadas, [
      'tel 50000000',
      'whatsapp 5350000000 Hola, vi tu negocio «Taller Los Pinos» en SoliciViajeMoto. ¿Me puedes dar información?',
      'mapa 22.4075,-79.9647 Taller Los Pinos',
    ]);
    await tocar(tester, 'pedir-domicilio-negocio');
    final b = ProviderScope.containerOf(
      tester.element(find.byType(MaterialApp)),
    ).read(borradorProvider);
    expect(b.esDomicilio, isTrue);
    expect(b.recogida, const LatLng(22.4075, -79.9647));
    expect(b.referencia, 'Taller Los Pinos');
  });

  testWidgets('sin domicilios encendidos, el botón es llamar', (tester) async {
    movil(tester);
    await _abrir(tester, ServidorFalso(), domicilio: false);
    await tocar(tester, 'cerca-n1');
    expect(clave('pedir-domicilio-negocio'), findsNothing);
    expect(clave('llamar-negocio').hitTestable(), findsOneWidget);
  });

  testWidgets('su ficha entera, a un toque y sin pedirla otra vez', (
    tester,
  ) async {
    movil(tester);
    final servidor = ServidorFalso();
    await _abrir(tester, servidor);
    await tocar(tester, 'cerca-n1');
    await tocar(tester, 'ver-ficha-negocio');
    expect(find.byType(NegocioPantalla), findsOneWidget);
    expect(clave('direccion-negocio'), findsOneWidget);
    expect(servidor.funciones.where((f) => f == 'negocio'), hasLength(1));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    _enLaHoja();
  });

  testWidgets('cerrado, sin internet y ya no está', (tester) async {
    movil(tester);
    final servidor = ServidorFalso()..sinRed = true;
    await _abrir(
      tester,
      servidor,
      filas: [_otro('n2', 22.4075, abierto: false)],
    );
    expect(find.text('Ninguno abierto ahora'), findsOneWidget);
    await tocar(tester, 'marca-n2');
    expect(find.text('Cerrado'), findsOneWidget);
    expect(find.textContaining('Abre '), findsOneWidget);
    expect(clave('fallo-ficha'), findsOneWidget);
    expect(clave('como-llegar-negocio'), findsOneWidget);
    servidor
      ..sinRed = false
      ..rechaza = const PostgrestException(message: 'no', code: 'PT404');
    await tocar(tester, 'reintentar-ficha');
    expect(clave('negocio-no-esta'), findsOneWidget);
    expect(clave('como-llegar-negocio'), findsNothing);
    await tocar(tester, 'cerrar-negocio');
    // Tampoco sale ya en el mapa.
    expect(clave('marca-n2'), findsNothing);
  });

  testWidgets('sin internet, la ficha guardada y de cuándo es', (tester) async {
    movil(tester);
    final servidor = ServidorFalso();
    await _abrir(tester, servidor);
    await tocar(tester, 'cerca-n1');
    await tocar(tester, 'cerrar-negocio');
    servidor.sinRed = true;
    await tocar(tester, 'cerca-n1');
    expect(clave('ficha-guardada'), findsOneWidget);
    expect(find.text('¿Abierto?'), findsOneWidget);
    expect(clave('llamar-negocio'), findsOneWidget);
  });

  testWidgets('una categoría, a un toque: se abre buscando esa', (
    tester,
  ) async {
    movil(tester);
    final servidor = ServidorFalso();
    await _abrir(tester, servidor);
    expect(clave('categoria-3'), findsNothing);
    await tocar(tester, 'categoria-2');
    expect(find.byType(NegociosPantalla), findsOneWidget);
    expect(
      tester.widget<ChipOpcion>(clave('categoria-2')).seleccionado,
      isTrue,
    );
    final busquedas = [
      for (final (f, datos) in servidor.llamadas)
        if (f == 'negocios_cerca') datos['p_categoria'],
    ];
    expect(busquedas, [2]);
  });

  group('el mapa, al pasar a «Negocios»', () {
    testWidgets('se aleja una vez si no se ven, con «Tú» en el centro', (
      tester,
    ) async {
      movil(tester);
      await _abrir(
        tester,
        ServidorFalso(),
        filas: [_otro('n1', 22.4098), _otro('n2', 22.4047)],
      );
      final tu = GpsFalso().lectura.punto;
      final c = _camara(tester);
      expect(c.zoom, inInclusiveRange(13, 15.9));
      expect(c.center.latitude, closeTo(tu.latitude, 1e-4));
      for (final m in ['marca-n1', 'marca-n2']) {
        expect(clave(m).hitTestable(), findsOneWidget, reason: m);
      }
      // Desde ahí manda la persona.
      await tester.drag(mapa, const Offset(0, 120));
      await tester.pumpAndSettle();
      final movido = _camara(tester).center;
      expect(movido.latitude, isNot(closeTo(c.center.latitude, 1e-4)));
      await tester.pump(const Duration(minutes: 1));
      await tester.pumpAndSettle();
      expect(_camara(tester).center, movido);
    });

    testWidgets('si ya se ven, no se mueve', (tester) async {
      movil(tester);
      await _abrir(tester, ServidorFalso(), filas: [_otro('n1', 22.407)]);
      expect(_camara(tester).zoom, 16);
    });

    testWidgets('si toca antes de que se encuadre, manda ella', (tester) async {
      movil(tester);
      final servidor = ServidorFalso();
      await arrancar(
        tester,
        AuthFalso(conSesion: AuthFalso.yunior),
        negocios: servidor.call,
        memoria: _memoria([_otro('n1', 22.418)]),
      );
      final antes = _camara(tester).zoom;
      await tester.tap(clave('servicio-negocios'));
      await tester.pump();
      final dedo = await tester.startGesture(tester.getCenter(mapa));
      await tester.pumpAndSettle();
      expect(_camara(tester).zoom, antes);
      await dedo.cancel();
    });
  });

  for (final (escala, oscuro) in [
    (1.0, true),
    (1.4, false),
    (1.4, true),
    (2.0, false),
  ]) {
    testWidgets('360 × 760, letra ${(escala * 100).round()} %, '
        '${oscuro ? 'oscuro' : 'claro'}: lo que hace falta, a la vista', (
      tester,
    ) async {
      movil(tester, alto: 760);
      tester.platformDispatcher.platformBrightnessTestValue = oscuro
          ? Brightness.dark
          : Brightness.light;
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
      await _abrir(tester, ServidorFalso(), escala: escala);
      final barra = tester.getTopLeft(clave('destino-0')).dy;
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
        'buscar-negocio',
        if (escala < 2) ...['categoria-1', 'categoria-2', 'inicio-mi-negocio'],
      ]);
      await tocar(tester, 'marca-n1');
      caben([
        'cerrar-negocio',
        'pedir-domicilio-negocio',
        if (escala < 2) ...[
          'ver-todo',
          'ver-ficha-negocio',
          'llamar-negocio',
          'whatsapp-negocio',
          'como-llegar-negocio',
        ],
      ]);
      // Con la letra al 200 % se llega deslizando la hoja.
      for (final c in ['ver-ficha-negocio', 'como-llegar-negocio']) {
        await tester.ensureVisible(clave(c));
        await tester.pumpAndSettle();
        expect(clave(c).hitTestable(), findsOneWidget, reason: c);
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('TalkBack, letra ${(escala * 100).round()} %, '
        '${oscuro ? 'oscuro' : 'claro'}: cada cosa con su nombre', (
      tester,
    ) async {
      movil(tester);
      final lector = tester.ensureSemantics();
      await _abrir(tester, ServidorFalso(), escala: escala);
      await tocar(tester, 'marca-n1');
      for (final nombre in [
        'Taller Los Pinos',
        'Cerrar',
        'Pedir a domicilio',
        'Llamar',
        'WhatsApp',
        'Cómo llegar',
      ]) {
        expect(find.bySemanticsLabel(nombre), findsWidgets, reason: nombre);
      }
      lector.dispose();
    });
  }
}
