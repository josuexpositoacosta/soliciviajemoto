import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/features/lugares/lugar.dart';
import 'package:soliciviajemoto/features/lugares/tipo_lugar.dart';
import 'package:soliciviajemoto/features/pedidos/borrador.dart';
import 'package:soliciviajemoto/features/ubicacion/ubicacion.dart';

import 'domicilio_pedir_test.dart' show elegirDomicilio, encendida;
import 'falsos.dart';
import 'pedir_test.dart' show escribir, tocar;

const _hospital = LugarMapa(
  nombre: 'Hospital Oncológico Conrado Benítez',
  punto: LatLng(22.41, -79.95),
  tipo: TipoLugar.hospital,
);

/// Lo que puede haber encima del destino en «Tu pedido».
enum _Caso {
  puntoReciente,
  puntoViejo,
  sinPunto,
  corregidoAMano,
  bajoTecho,
  domicilio,
}

Finder _k(String clave) => find.byKey(Key(clave));

/// Su punto, dicho hace [horas].
String _punto(int horas) {
  final en = ahoraPrueba.subtract(Duration(hours: horas));
  return '{"usuario":"u1","datos":{"punto":[22.4063,-79.9649],"en":${en.millisecondsSinceEpoch},"nombre":"Gimnasio de Boxeo, Mariana de la Torre","ciudad":"Santa Clara"}}';
}

/// El destino se ve entero: nada lo tapa, y menos el botón.
void _seVe(WidgetTester tester, String boton) {
  expect(tester.takeException(), isNull);
  final fila = _k('buscar-destino');
  expect(
    find.descendant(of: fila, matching: find.text(_hospital.nombre)),
    findsOneWidget,
  );
  final destino = tester.getRect(fila);
  final amarillo = tester.getRect(_k(boton));
  expect(
    destino.overlaps(amarillo) || destino.bottom > amarillo.top,
    isFalse,
    reason: 'destino $destino, botón $amarillo',
  );
  expect(amarillo.bottom, lessThanOrEqualTo(tester.view.physicalSize.height));
  final objeto = tester.renderObject(fila);
  for (final punto in [
    destino.topCenter + const Offset(0, 1),
    destino.center,
    destino.bottomCenter - const Offset(0, 1),
  ]) {
    expect(
      tester.hitTestOnBinding(punto).path.any((e) => e.target == objeto),
      isTrue,
      reason: 'algo tapa el destino $destino en $punto',
    );
  }
}

void main() {
  setUpAll(letraReal);

  Future<void> hastaElDestino(
    WidgetTester tester,
    _Caso caso, {
    required double alto,
    required double escala,
    ValueNotifier<double>? teclado,
  }) async {
    movil(tester, alto: alto);
    tester.view
      ..padding = const FakeViewPadding(top: 28, bottom: 24)
      ..viewPadding = const FakeViewPadding(top: 28, bottom: 24);
    sinAnimaciones(tester);
    final gps = caso == _Caso.bajoTecho
        ? (GpsFalso(fallo: sinPosicion)..precisionApagada = true)
        : GpsFalso(fallo: gpsApagado);
    await arrancar(
      tester,
      AuthFalso(conSesion: AuthFalso.yunior),
      gps: gps,
      lugares: LugaresFalso([_hospital]),
      escalaTexto: escala,
      teclado: teclado,
      memoria: {
        ...encendida(),
        if (caso != _Caso.sinPunto)
          'copia.punto': _punto(
            caso == _Caso.puntoReciente || caso == _Caso.bajoTecho ? 0 : 4,
          ),
      },
    );
    if (caso == _Caso.corregidoAMano) {
      ProviderScope.containerOf(tester.element(find.byType(Navigator).first))
          .read(borradorProvider)
        ..recogerEn(
          const LatLng(22.40, -79.96),
          direccion: 'Calle Colón, entre Maceo y Martí',
        )
        ..recogidaDe = ahoraPrueba.subtract(const Duration(hours: 4));
    }
    await irAPedir(tester);
    if (caso == _Caso.domicilio) {
      await elegirDomicilio(tester);
      await tocar(tester, 'que-Paquete');
    }
    await tocar(tester, 'buscar-destino');
    teclado?.value = 280;
    await escribir(tester, 'campo-buscar-lugar', 'hosp');
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    if (caso == _Caso.domicilio) {
      await tester.tap(find.text(_hospital.nombre));
      await tester.pumpAndSettle();
    } else {
      // «Pedir precios» lo mandaría sin pasar por aquí.
      await tocar(
        tester,
        find.text('Seguir').evaluate().isEmpty ? 'mas-del-pedido' : 'pedir-ya',
      );
    }
    if (caso == _Caso.bajoTecho) {
      gps.senales.add(SenalGps.sinSatelites);
      await tester.pump();
      await tester.pump(const Duration(seconds: 61));
      await tester.pumpAndSettle();
    }
  }

  for (final caso in _Caso.values) {
    for (final alto in [640.0, 800.0]) {
      for (final escala in [1.0, 1.4, 2.0]) {
        testWidgets(
          'el destino se ve entero: ${caso.name}, alto ${alto.round()}, letra ${(escala * 100).round()} %',
          (tester) async {
            await hastaElDestino(tester, caso, alto: alto, escala: escala);
            _seVe(
              tester,
              caso == _Caso.domicilio
                  ? 'seguir-domicilio'
                  : 'boton-pedir-ofertas',
            );
            // El aviso de cada caso sigue ahí.
            final aviso = switch (caso) {
              _Caso.puntoReciente => null,
              _Caso.puntoViejo ||
              _Caso.corregidoAMano ||
              _Caso.domicilio => _k('recogida-vieja'),
              _Caso.sinPunto => find.text(gpsApagado.mensaje),
              _Caso.bajoTecho => _k('bajo-techo'),
            };
            if (aviso != null) expect(aviso, findsOneWidget);
            // Y el destino no echa de la pantalla lo que va sobre el mapa.
            expect(
              _k(caso == _Caso.domicilio ? 'ayuda-domicilio' : 'ayuda-pedido')
                  .hitTestable(),
              findsOneWidget,
            );
          },
        );
      }
    }
  }

  testWidgets(
    'el destino se ve entero mientras se cierra y se abre el teclado',
    (tester) async {
      final teclado = ValueNotifier<double>(0);
      addTearDown(teclado.dispose);
      await hastaElDestino(
        tester,
        _Caso.puntoViejo,
        alto: 800,
        escala: 1,
        teclado: teclado,
      );
      for (final tapa in [280.0, 140.0, 0.0, 140.0, 280.0, 0.0]) {
        teclado.value = tapa;
        await tester.pump(const Duration(milliseconds: 16));
        _seVe(tester, 'boton-pedir-ofertas');
      }
      await tester.pumpAndSettle();
      _seVe(tester, 'boton-pedir-ofertas');
    },
  );
}
