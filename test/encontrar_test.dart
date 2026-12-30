import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/features/lugares/mis_lugares.dart';
import 'package:soliciviajemoto/features/pedidos/borrador.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';
import 'package:soliciviajemoto/features/ubicacion/ubicacion.dart';

import 'falsos.dart';
import 'pedidos_falso.dart';
import 'pedir_test.dart' show escribir, escribirDestino, tocar;

// «Pedir domicilio» en el inicio del cliente, y lo nuevo arriba en el perfil del conductor.

Finder _k(String clave) => find.byKey(Key(clave));

String _copia(Object datos) => jsonEncode({'usuario': 'u1', 'datos': datos});

Map<String, Object> _memoria({
  bool domicilio = true,
  bool auxilio = false,
  bool referidos = false,
}) => {
  'copia.funciones': _copia({
    'v': '1',
    if (domicilio) 'domicilio': {'dom_cobro_max': 5000},
    if (auxilio) 'auxilio': <String, dynamic>{},
    if (referidos) 'referidos': <String, dynamic>{},
  }),
};

/// «Otra vez».
final _conUltimo = {
  'copia.lugares': _copia(
    const MisLugares(
      recientes: [
        DestinoViaje(
          texto: 'Hospital Arnaldo Milián',
          punto: LatLng(22.41, -79.96),
        ),
      ],
    ).aMapa(),
  ),
};

/// Un punto confirmado hace horas: pregunta si sigue ahí.
final _puntoViejo = {
  'copia.punto': _copia({
    'punto': [22.4063, -79.9649],
    'en': ahoraPrueba.subtract(const Duration(hours: 5)).millisecondsSinceEpoch,
    'nombre': 'Parque Vidal',
    'ciudad': 'Santa Clara',
  }),
};

Future<void> _inicio(
  WidgetTester tester, {
  Map<String, Object>? memoria,
  PedidosFalso? pedidos,
  CercaniaFalsa? cercania,
  GpsFalso? gps,
  double escala = 1,
}) => arrancar(
  tester,
  AuthFalso(conSesion: AuthFalso.yunior),
  memoria: memoria ?? _memoria(),
  pedidos: pedidos,
  cercania: cercania,
  gps: gps,
  escalaTexto: escala,
);

/// Escribe a mano en el buscador ya abierto.
Future<void> _escrito(WidgetTester tester, String texto) async {
  await escribir(tester, 'campo-buscar-lugar', texto);
  await tester.pump(const Duration(milliseconds: 200));
  await tester.pumpAndSettle();
  await tocar(tester, 'boton-usar-escrito');
}

void main() {
  setUpAll(letraReal);

  testWidgets('dos toques y el paso 1 sale en Domicilio con el tipo puesto', (
    tester,
  ) async {
    movil(tester);
    await _inicio(tester);
    await tocar(tester, 'servicio-domicilio');
    expect(find.text('¿Qué mandas?'), findsOneWidget);
    for (final t in ['Comida', 'Medicina', 'Papeles', 'Paquete', 'Otro']) {
      expect(_k('manda-$t').hitTestable(), findsOneWidget, reason: t);
    }
    await tocar(tester, 'que-no-se-lleva');
    expect(find.text('Animales vivos'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tocar(tester, 'manda-Medicina');
    // Lo primero que falta con el tipo ya puesto.
    expect(find.text('¿Dónde se entrega?'), findsOneWidget);
    final b = ProviderScope.containerOf(tester.element(_k('buscar-destino')))
        .read(borradorProvider);
    expect(b.esDomicilio, isTrue);
    expect((b.domicilio.tipo, b.domicilio.icono), ('Medicina', 'medicina'));
    expect(b.destino, isEmpty);
  });

  testWidgets('después de un domicilio a medias, «Pedir otro viaje» '
      'abre un viaje', (tester) async {
    movil(tester);
    await _inicio(tester);
    await tocar(tester, 'servicio-domicilio');
    await tocar(tester, 'manda-Comida');
    await tocar(tester, 'boton-volver');
    for (final acceso in ['pedir-otro', 'pedir-otro']) {
      await tocar(tester, acceso);
      expect(find.text('¿A dónde vas?'), findsWidgets);
      expect(find.textContaining('Es a donde llega'), findsNothing);
      await _escrito(tester, 'Terminal');
      expect(_k('boton-pedir-ofertas'), findsOneWidget);
      expect(_k('seguir-domicilio'), findsNothing);
      await tocar(tester, 'boton-volver');
    }
  });

  testWidgets('con Domicilio apagado no se ofrece', (tester) async {
    movil(tester);
    await _inicio(tester, memoria: _memoria(domicilio: false));
    expect(_k('boton-pedir'), findsOneWidget);
    expect(_k('servicio-domicilio'), findsNothing);
  });

  testWidgets('con un pedido abierto no se ofrece', (tester) async {
    movil(tester);
    await _inicio(tester);
    await irAPedir(tester);
    await escribirDestino(tester, 'Hospital');
    await tocar(tester, 'boton-pedir-ofertas');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(_k('pedido-en-curso'), findsOneWidget);
    expect(_k('servicio-domicilio'), findsNothing);
  });

  // «senal»: lo que dice que se está de verdad en ese caso.
  for (final (caso, ultimo, punto, sinRed, aMedias, senal) in [
    ('«Otra vez»', true, false, false, false, _k('pedir-otra-vez')),
    ('«¿Sigues en…?»', false, true, false, false, _k('sigues-aqui')),
    ('sin internet', false, false, true, false, _k('pildora-red')),
    ('un pedido a medias', false, false, false, true, _k('pedido-sin-enviar')),
  ]) {
    for (final alto in [760.0, 640.0]) {
      for (final escala in [1.0, 1.4, 2.0]) {
        testWidgets('con $caso, a 360 × ${alto.round()} y letra al '
            '${(escala * 100).round()} %, el botón a la vista', (tester) async {
          movil(tester, alto: alto);
          await _inicio(
            tester,
            memoria: {
              ..._memoria(),
              if (ultimo) ..._conUltimo,
              if (punto) ..._puntoViejo,
            },
            gps: punto
                ? (GpsFalso()
                    ..fallo = const GpsNoDisponible(
                      'La ubicación del teléfono está apagada.',
                      ajustes: AjustesGps.ubicacion,
                    ))
                : null,
            cercania: sinRed ? (CercaniaFalsa()..sinRed = true) : null,
            escala: escala,
          );
          if (aMedias) {
            await irAPedir(tester);
            await escribirDestino(tester, 'Hospital');
            await tocar(tester, 'boton-volver');
          }
          expect(senal, findsOneWidget);
          expect(_k('boton-pedir').hitTestable(), findsOneWidget);
          expect(
            find.byKey(const Key('servicio-domicilio'), skipOffstage: false),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);
        });
      }
    }
  }

  group('perfil del conductor', () {
    Future<void> perfil(
      WidgetTester tester,
      Map<String, Object> memoria, {
      double escala = 1,
    }) async {
      await arrancar(
        tester,
        AuthFalso(conSesion: AuthFalso.yunior),
        perfil: PerfilFalso()
          ..rol = Rol.conductor
          ..vehiculo = const Vehiculo(
            tipo: TipoTransporte.moto,
            marca: 'Suzuki',
            chapa: 'P123456',
            color: 'Rojo',
          ),
        memoria: memoria,
        escalaTexto: escala,
      );
      await tocar(tester, 'destino-2');
    }

    double arriba(WidgetTester tester, String clave) =>
        tester.getTopLeft(_k(clave)).dy;

    testWidgets('lo que recibe, invitar, lo que ven y la cuenta', (
      tester,
    ) async {
      movil(tester);
      await perfil(tester, _memoria(auxilio: true, referidos: true));
      expect(find.text('Qué acepto'), findsOneWidget);
      expect(find.text('Mi ficha'), findsOneWidget);
      final orden = [
        for (final clave in [
          'boton-mi-licencia',
          'boton-datos-conductor',
          'boton-invitar',
          'interruptor-domicilios',
          'interruptor-ayudar',
          'visibilidad',
          'boton-salir',
        ])
          arriba(tester, clave),
      ];
      expect(orden, orderedEquals([...orden]..sort()));
      // Los tres se ven sin bajar.
      for (final clave in [
        'interruptor-domicilios',
        'interruptor-ayudar',
        'boton-invitar',
      ]) {
        expect(_k(clave).hitTestable(), findsOneWidget, reason: clave);
      }
    });

    testWidgets('solo ayuda encendida: el grupo lleva una fila', (
      tester,
    ) async {
      movil(tester);
      await perfil(tester, _memoria(domicilio: false, auxilio: true));
      expect(_k('que-recibes'), findsOneWidget);
      expect(_k('interruptor-domicilios'), findsNothing);
      expect(_k('interruptor-ayudar'), findsOneWidget);
      expect(_k('boton-invitar'), findsNothing);
    });

    testWidgets('domicilio y ayuda apagados: no queda grupo ni hueco', (
      tester,
    ) async {
      movil(tester);
      await perfil(tester, _memoria(domicilio: false, referidos: true));
      expect(_k('que-recibes'), findsNothing);
      expect(find.text('Qué acepto'), findsNothing);
      expect(arriba(tester, 'boton-invitar'), lessThan(260));
    });

    for (final escala in [1.4, 2.0]) {
      testWidgets('cabe a 360 × 640 con letra al ${(escala * 100).round()} %', (
        tester,
      ) async {
        movil(tester, alto: 640);
        await perfil(
          tester,
          _memoria(auxilio: true, referidos: true),
          escala: escala,
        );
        expect(tester.takeException(), isNull);
        await tocar(tester, 'boton-datos-conductor');
        expect(tester.takeException(), isNull);
      });
    }
  });
}
