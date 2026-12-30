import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/features/archivo/archivo_repositorio.dart';
import 'package:soliciviajemoto/features/archivo/archivo_viajes.dart';
import 'package:soliciviajemoto/features/pedidos/formato.dart';
import 'package:soliciviajemoto/features/pedidos/mi_dia.dart';
import 'package:soliciviajemoto/features/pedidos/pedido.dart';
import 'package:soliciviajemoto/features/pedidos/pedidos_repositorio.dart';
import 'package:soliciviajemoto/features/perfil/transporte.dart';

import 'archivo_falso.dart';
import 'conductor_test.dart' show conductor;
import 'falsos.dart';
import 'pedidos_falso.dart';
import 'pedir_test.dart' show tocar;

ViajePasado pasado(
  int n, {
  EstadoSolicitud estado = EstadoSolicitud.completada,
  bool soyConductor = false,
  String? nombre = 'Yunior Pérez',
  DateTime? cuando,
  ParteViaje? canceladaPor,
  bool aAcordar = false,
}) {
  final fecha = cuando ?? DateTime.now().subtract(Duration(days: n));
  return ViajePasado(
    id: 'v$n',
    archivado: fecha.toUtc().toIso8601String(),
    estado: estado,
    fecha: fecha,
    soyConductor: soyConductor,
    nombre: nombre,
    desde: 'Portal $n',
    destino: 'Destino $n',
    destinoPunto: soyConductor ? null : const LatLng(22.43, -79.96),
    tipo: soyConductor ? null : TipoTransporte.moto,
    precio: aAcordar ? null : 100.0 + n,
    moneda: aAcordar ? null : 'CUP',
    aAcordar: aAcordar,
    canceladaPor: canceladaPor,
  );
}

const contactoCompleto = Contacto(
  telefono: '+53 5 111 0011',
  tipo: TipoTransporte.moto,
  marca: 'Suzuki',
  color: 'Roja',
  chapa: 'P111001',
  guardable: true,
);

Future<void> _cliente(
  WidgetTester tester,
  ArchivoFalso archivo, {
  TelefonoFalso? telefono,
  double escala = 1,
}) async {
  movil(tester, alto: 640);
  await arrancar(
    tester,
    AuthFalso(conSesion: AuthFalso.yunior),
    archivo: archivo,
    telefono: telefono,
    escalaTexto: escala,
  );
  await tocar(tester, 'destino-1');
}

Future<void> _verViajes(WidgetTester tester) async {
  await tester.tap(find.text('Viajes'));
  await tester.pumpAndSettle();
}

/// Vuelve al principio: lo que queda lejos no está construido.
Future<void> _arriba(WidgetTester tester) async {
  await tester.scrollUntilVisible(
    find.byKey(const Key('actualizar-viajes')),
    -300,
    scrollable: find.byType(Scrollable).hitTestable().last,
  );
  await tester.pumpAndSettle();
}

void main() {
  test('las fechas del archivo llevan mes, y año si es otro', () {
    final ahora = DateTime(2026, 12, 23, 10);
    expect(fechaPasadaTexto(ahora, ahora), 'Hoy');
    expect(fechaPasadaTexto(DateTime(2026, 12, 22), ahora), 'Ayer');
    expect(fechaPasadaTexto(DateTime(2026, 3, 18), ahora), '18 mar');
    expect(fechaPasadaTexto(DateTime(2025, 12, 30), ahora), '30 dic 2025');
  });

  testWidgets(
    'solo se pide al mirar «Viajes»; el detalle deja llamar y guardar',
    (tester) async {
      final archivo = ArchivoFalso()
        ..viajes = [pasado(1)]
        ..contactos['v1'] = contactoCompleto;
      final telefono = TelefonoFalso();
      await _cliente(tester, archivo, telefono: telefono);
      expect(archivo.llamadas, isEmpty);
      await _verViajes(tester);
      expect(archivo.llamadas, ['viajes']);
      expect(find.text('A Destino 1'), findsOneWidget);
      expect(find.text('Con Yunior Pérez'), findsOneWidget);
      expect(find.text('101\u00A0CUP'), findsOneWidget);

      await tocar(tester, 'viaje-pasado-v1');
      expect(archivo.llamadas.last, 'contacto v1');
      expect(find.text('P111001'), findsOneWidget);
      await tocar(tester, 'boton-llamar');
      await tocar(tester, 'boton-sms');
      expect(telefono.llamadas, [
        'tel +53 5 111 0011',
        'sms +53 5 111 0011 Hola, soy Yunior, te escribo por el viaje que hicimos con SoliciViajeMoto.',
      ]);
      expect(find.byKey(const Key('boton-guardar-conductor')), findsOneWidget);

      await tocar(tester, 'viaje-pedir-otra-vez');
      expect(find.text('Destino 1'), findsWidgets);
    },
  );

  testWidgets('de veinte en veinte, y al actualizar solo se baja lo nuevo', (
    tester,
  ) async {
    final archivo = ArchivoFalso()
      ..viajes = [for (var n = 1; n <= 45; n++) pasado(n)];
    await _cliente(tester, archivo);
    await _verViajes(tester);
    expect(find.byKey(const Key('viaje-pasado-v21')), findsNothing);
    // Sin tocar nada: al acercarse al final llegan los que siguen.
    await tester.scrollUntilVisible(
      find.byKey(const Key('viaje-pasado-v45')),
      300,
      scrollable: find.byType(Scrollable).hitTestable().last,
    );
    expect(archivo.llamadas, [
      'viajes',
      'viajes antes v20',
      'viajes antes v40',
    ]);

    final marca = archivo.viajes.first.archivado;
    archivo.viajes = [pasado(0), ...archivo.viajes];
    await _arriba(tester);
    await tocar(tester, 'actualizar-viajes');
    expect(archivo.llamadas.last, 'viajes desde $marca');
    expect(find.byKey(const Key('viaje-pasado-v0')), findsOneWidget);
    await tester.scrollUntilVisible(
      find.byKey(const Key('viaje-pasado-v45')),
      300,
      scrollable: find.byType(Scrollable).hitTestable().last,
    );
  });

  testWidgets('sin red se ve la copia y dice de cuándo es', (tester) async {
    final archivo = ArchivoFalso()..viajes = [pasado(1)];
    await _cliente(tester, archivo);
    await _verViajes(tester);
    archivo.fallo = sinRed;
    await tocar(tester, 'actualizar-viajes');
    expect(find.textContaining('lo guardado en tu teléfono, de hoy'), findsOne);
    expect(find.byKey(const Key('viaje-pasado-v1')), findsOneWidget);

    await tocar(tester, 'viaje-pasado-v1');
    expect(find.textContaining('solo se puede mirar con internet'), findsOne);
    archivo
      ..fallo = null
      ..contactos['v1'] = contactoCompleto;
    await tocar(tester, 'reintentar-contacto');
    expect(find.byKey(const Key('boton-llamar')), findsOneWidget);
  });

  testWidgets('lo oculto no se enseña y un cancelado no pide contacto', (
    tester,
  ) async {
    final archivo = ArchivoFalso()
      ..viajes = [
        pasado(1),
        pasado(
          2,
          estado: EstadoSolicitud.cancelada,
          canceladaPor: ParteViaje.conductor,
        ),
      ]
      ..contactos['v1'] = const Contacto(marca: 'MZ');
    await _cliente(tester, archivo);
    await _verViajes(tester);
    expect(find.text('Lo canceló el conductor'), findsOneWidget);
    await tocar(tester, 'viaje-pasado-v1');
    expect(
      find.text('El teléfono de Yunior ahora no está disponible.'),
      findsOneWidget,
    );
    expect(find.byKey(const Key('boton-llamar')), findsNothing);
    expect(find.byKey(const Key('boton-guardar-conductor')), findsNothing);
    await tocar(tester, 'boton-volver');
    await tocar(tester, 'viaje-pasado-v2');
    expect(find.textContaining('De un viaje cancelado'), findsOneWidget);
    expect(archivo.llamadas, isNot(contains('contacto v2')));
  });

  testWidgets('vacío y servidor sin la función', (tester) async {
    final archivo = ArchivoFalso();
    await _cliente(tester, archivo);
    await _verViajes(tester);
    expect(find.text('Aún no hay viajes'), findsOneWidget);
    archivo.fallo = const PedidoFallido(
      MotivoFallo.noExiste,
      'El archivo de viajes aún no está disponible. Inténtalo más adelante.',
    );
    await tocar(tester, 'actualizar-viajes');
    expect(find.textContaining('No se pudo consultar'), findsOneWidget);
  });

  testWidgets('conductor: en «Mi día», solo al abrirlo y sin pedir otra vez', (
    tester,
  ) async {
    final archivo = ArchivoFalso()
      ..viajes = [pasado(1, soyConductor: true, nombre: 'Clara')]
      ..contactos['v1'] = const Contacto();
    movil(tester, alto: 640);
    await conductor(tester, PedidosFalso(), archivo: archivo);
    expect(archivo.llamadas, isEmpty);
    await tocar(tester, 'destino-1');
    expect(archivo.llamadas, ['viajes']);
    await tocar(tester, 'viaje-pasado-v1');
    expect(find.textContaining('solo se ve mientras dura'), findsOneWidget);
    expect(find.byKey(const Key('viaje-pedir-otra-vez')), findsNothing);
  });

  testWidgets(
    '«Mi día» no lista lo que pidió como cliente, y lo suyo llega a la '
    'primera',
    (tester) async {
      final archivo = ArchivoFalso()
        ..viajes = [
          for (var n = 1; n <= 25; n++) pasado(n),
          pasado(26, soyConductor: true, nombre: 'Clara'),
        ];
      movil(tester);
      await conductor(tester, PedidosFalso(), archivo: archivo);
      await tocar(tester, 'destino-1');
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('viaje-pasado-v26')), findsOneWidget);
      expect(find.byKey(const Key('viaje-pasado-v1')), findsNothing);
      expect(archivo.llamadas, ['viajes']);
    },
  );

  testWidgets(
    '«Mi día»: lo que falta por apuntar, primero, y apuntar entre dos '
    'páginas ni repite ni salta',
    (tester) async {
      final ahora = DateTime.now();
      ViajePasado hecho(int n, {bool aAcordar = false}) => pasado(
        n,
        soyConductor: true,
        cuando: ahora.subtract(Duration(hours: n)),
        aAcordar: aAcordar,
      );
      final archivo = ArchivoFalso()
        ..viajes = [
          for (var n = 1; n <= 45; n++) hecho(n, aAcordar: n >= 30 && n < 33),
        ];
      movil(tester);
      await conductor(tester, PedidosFalso(), archivo: archivo);
      await tocar(tester, 'destino-1');
      expect(
        tester.getTopLeft(find.byKey(const Key('viaje-pasado-v30'))).dy,
        lessThan(
          tester.getTopLeft(find.byKey(const Key('viaje-pasado-v31'))).dy,
        ),
      );
      expect(find.byKey(const Key('viaje-pasado-v45')), findsNothing);

      final caja = ProviderScope.containerOf(
        tester.element(find.byType(MiDiaPantalla)),
      );
      final control = caja.read(archivoProvider.notifier);
      List<String> ids() => [
        for (final v in caja.read(archivoProvider).lista!) v.id,
      ];
      expect(ids(), [
        for (final n in [30, 31, 32]) 'v$n',
        for (var n = 1; n <= 17; n++) 'v$n',
      ]);
      await control.apuntarCobrado('v30', 250, 'CUP');
      archivo.viajes = [
        for (final v in archivo.viajes)
          v.id == 'v30' ? v.cobrado(250, 'CUP') : v,
      ];
      await tester.pumpAndSettle();
      // Ya no es el primero.
      expect(
        tester.getTopLeft(find.byKey(const Key('viaje-pasado-v31'))).dy,
        lessThan(
          tester.getTopLeft(find.byKey(const Key('viaje-pasado-v32'))).dy,
        ),
      );
      expect(find.byKey(const Key('viaje-pasado-v30')), findsNothing);
      await control.verMas();
      await control.verMas();
      await tester.pumpAndSettle();
      expect(caja.read(archivoProvider).mas, isFalse);
      expect(ids(), [
        for (final n in [31, 32]) 'v$n',
        for (var n = 1; n <= 45; n++)
          if (n != 31 && n != 32) 'v$n',
      ]);

      // Termina otro: entra delante de los que ya tienen precio.
      archivo.viajes = [hecho(0), ...archivo.viajes];
      await control.actualizar();
      expect(archivo.llamadas.last, startsWith('viajes desde'));
      expect(ids().take(4), ['v31', 'v32', 'v0', 'v1']);
      await tester.pumpAndSettle();
    },
  );

  for (final escala in [1.4, 2.0]) {
    testWidgets('cabe a 360 × 640 con la letra al $escala', (tester) async {
      final archivo = ArchivoFalso()
        ..viajes = [for (var n = 1; n <= 11; n++) pasado(n)]
        ..contactos['v1'] = contactoCompleto;
      await _cliente(tester, archivo, escala: escala);
      await _verViajes(tester);
      expect(tester.takeException(), isNull);
      await tocar(tester, 'viaje-pasado-v1');
      expect(tester.takeException(), isNull);
      await tester.scrollUntilVisible(
        find.byKey(const Key('viaje-pedir-otra-vez')),
        200,
        scrollable: find.byType(Scrollable).last,
      );
      expect(tester.takeException(), isNull);
    });
  }
}
