import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/features/inicio/ritmo_envio.dart';

void main() {
  late DateTime ahora;
  late RitmoEnvio ritmo;

  /// Un punto [metros] al norte del origen.
  LatLng a(double metros) => LatLng(22.4 + metros / 111195, -79.96);
  void pasan(Duration d) => ahora = ahora.add(d);
  void enviar() {
    expect(ritmo.faltan(), Duration.zero);
    ritmo
      ..empezar()
      ..enviado();
  }

  setUp(() {
    ahora = DateTime(2026, 12, 22, 10);
    ritmo = RitmoEnvio(ahora: () => ahora);
  });

  test('sin posición no hay nada que enviar; la primera sale ya', () {
    expect(ritmo.faltan(), isNull);
    ritmo.posicion(a(0));
    expect(ritmo.faltan(), Duration.zero);
  });

  test('parado: una vez cada 10 min', () {
    ritmo.posicion(a(0));
    enviar();
    expect(ritmo.faltan(), const Duration(minutes: 10));
    pasan(const Duration(minutes: 9, seconds: 59));
    expect(ritmo.faltan(), const Duration(seconds: 1));
    pasan(const Duration(seconds: 1));
    enviar();
    expect(ritmo.faltan(), const Duration(minutes: 10));
  });

  test('en marcha: a los 300 m del último envío, no antes', () {
    ritmo.posicion(a(0));
    enviar();
    pasan(const Duration(minutes: 2));
    ritmo.posicion(a(290));
    expect(ritmo.faltan(), const Duration(minutes: 8));
    ritmo.posicion(a(310));
    expect(ritmo.faltan(), Duration.zero);
  });

  test('dentro del minuto espera, y al cumplirse manda la última', () {
    ritmo.posicion(a(0));
    enviar();
    pasan(const Duration(seconds: 20));
    ritmo.posicion(a(400));
    expect(ritmo.faltan(), const Duration(seconds: 40));
    ritmo.posicion(a(700));
    pasan(const Duration(seconds: 40));
    expect(ritmo.faltan(), Duration.zero);
    expect(ritmo.empezar(), a(700));
  });

  test('recogida: 150 m y 30 s, sin perder la cuenta al cambiar', () {
    ritmo.posicion(a(0));
    enviar();
    ritmo
      ..cadencia = Cadencia.recogida
      ..posicion(a(160));
    expect(ritmo.faltan(), const Duration(seconds: 30));
    ritmo.posicion(a(140));
    expect(ritmo.faltan(), const Duration(minutes: 10));
  });

  test('sin red reintenta a 1, 2, 5, 10 y 10 min, y manda solo la última', () {
    ritmo.posicion(a(0));
    for (final (i, minutos) in [1, 2, 5, 10, 10].indexed) {
      ritmo
        ..empezar()
        ..fallo()
        // Moverse no adelanta el reintento.
        ..posicion(a(500.0 * (i + 1)));
      expect(ritmo.faltan(), Duration(minutes: minutos));
      pasan(Duration(minutes: minutos));
      expect(ritmo.faltan(), Duration.zero);
    }
    expect(ritmo.empezar(), a(2500));
    ritmo.enviado();
    // Ya no queda nada atrasado y la cuenta de fallos vuelve a empezar.
    expect(ritmo.faltan(), const Duration(minutes: 10));
    pasan(const Duration(minutes: 10));
    ritmo
      ..empezar()
      ..fallo();
    expect(ritmo.faltan(), const Duration(minutes: 1));
  });

  test('mientras envía no empieza otro', () {
    ritmo
      ..posicion(a(0))
      ..empezar()
      ..posicion(a(900));
    expect(ritmo.faltan(), isNull);
    ritmo.enviado();
    // Lo que se movió durante el envío cuenta desde el punto enviado.
    expect(ritmo.faltan(), const Duration(minutes: 1));
  });

  test('en pausa nada; al volver internet, un envío con la última', () {
    ritmo.posicion(a(0));
    enviar();
    pasan(const Duration(minutes: 3));
    ritmo
      ..pausar()
      ..posicion(a(50));
    expect(ritmo.faltan(), isNull);
    ritmo.reanudar();
    expect(ritmo.faltan(), Duration.zero);
    expect(ritmo.empezar(), a(50));
    ritmo.enviado();
    expect(ritmo.faltan(), const Duration(minutes: 10));
  });

  test('si atrasan la hora del teléfono no se queda callado', () {
    ritmo.posicion(a(0));
    enviar();
    ahora = ahora.subtract(const Duration(hours: 5));
    expect(ritmo.faltan(), Duration.zero);
  });
}
