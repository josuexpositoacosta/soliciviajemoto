import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/features/perfil/transporte.dart';
import 'package:soliciviajemoto/features/rutas/rutas.dart';
import 'package:soliciviajemoto/features/rutas/velocidades.dart';

const _parqueVidal = LatLng(22.4067, -79.9647);
const _universidadCentral = LatLng(22.4329, -79.9072);

/// R2 · El motor en otro hilo, como lo usa la app.
void main() {
  Future<ByteData> calles() async =>
      ByteData.sublistView(File(Rutas.archivo).readAsBytesSync());

  test('calcula, y varias a la vez', () async {
    var lecturas = 0;
    final rutas = Rutas(
      leer: () {
        lecturas++;
        return calles();
      },
    );
    addTearDown(rutas.cerrar);
    final [ida, vuelta] = await Future.wait([
      rutas.calcular(_parqueVidal, _universidadCentral, TipoTransporte.moto),
      rutas.calcular(_universidadCentral, _parqueVidal, TipoTransporte.moto),
    ]);
    expect(ida.hayCamino, isTrue);
    expect(vuelta.hayCamino, isTrue);
    expect(ida.linea, hasLength(ida.largo));
    expect(lecturas, 1);
  });

  test('tras un rato se cierra, y vuelve a abrirse sola', () async {
    var lecturas = 0;
    final rutas = Rutas(
      leer: () {
        lecturas++;
        return calles();
      },
      descanso: const Duration(milliseconds: 20),
    );
    addTearDown(rutas.cerrar);
    for (var i = 1; i <= 2; i++) {
      final r = await rutas.calcular(
        _parqueVidal,
        _universidadCentral,
        TipoTransporte.auto,
      );
      expect(r.hayCamino, isTrue);
      expect(lecturas, i);
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
  });

  test('sin las calles, o ya cerrado, da la línea recta', () async {
    final rota = Rutas(leer: () async => ByteData(10));
    addTearDown(rota.cerrar);
    final cerrado = Rutas(leer: calles)..cerrar();
    for (final rutas in [rota, cerrado]) {
      final r = await rutas.calcular(
        _parqueVidal,
        _universidadCentral,
        TipoTransporte.moto,
      );
      expect(r.hayCamino, isFalse);
      expect(r.linea, [_parqueVidal, _universidadCentral]);
    }
  });

  test('cada transporte tiene su marcha', () {
    expect(TipoTransporte.furgoneta.marcha, Marcha.carro);
    expect(TipoTransporte.otro.marcha, Marcha.triciclo);
    expect(TipoTransporte.moto.minutosEnRecta(1000), 4);
    expect(TipoTransporte.bicitaxi.minutosEnRecta(1000), 10);
  });
}
