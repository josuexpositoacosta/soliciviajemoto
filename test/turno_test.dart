import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/features/inicio/ritmo_envio.dart';
import 'package:soliciviajemoto/features/inicio/turno.dart';

void main() {
  late DateTime ahora;
  late Turno turno;

  /// Un punto [metros] al norte del origen.
  LatLng a(double metros) => LatLng(22.4 + metros / 111195, -79.96);
  void pasan(Duration d) => ahora = ahora.add(d);

  /// Llega una lectura que toca enviar, y se envía.
  void enviar(double metros) {
    turno.posicion(a(metros));
    expect(turno.paso().enviar, isTrue);
    turno
      ..empezarEnvio()
      ..enviado();
  }

  void fallar(double metros) {
    turno
      ..posicion(a(metros))
      ..empezarEnvio()
      ..fallo();
  }

  setUp(() {
    ahora = DateTime(2026, 12, 22, 8);
    turno = Turno(ahora: () => ahora);
  });

  test('al empezar enciende el GPS y espera una lectura', () {
    final p = turno.paso();
    expect(p.gps, isTrue);
    expect(p.ocupado, isTrue);
    expect(p.enviar, isFalse);
    expect(p.aviso, AvisoTurno.disponible);
  });

  test('tras enviar, vuelve a mirar en 10 min', () {
    enviar(0);
    final p = turno.paso();
    expect(p.gps, isTrue);
    expect(p.ocupado, isFalse);
    expect(p.enviar, isFalse);
    expect(p.revisarEn, const Duration(minutes: 10));
  });

  test('mientras envía no se duerme ni empieza otro', () {
    turno
      ..posicion(a(0))
      ..empezarEnvio()
      ..posicion(a(900));
    final p = turno.paso();
    expect(p.ocupado, isTrue);
    expect(p.enviar, isFalse);
  });

  group('sin red', () {
    test('GPS apagado y nada que hacer, pasen las horas que pasen', () {
      enviar(0);
      turno.red(hay: false);
      for (var i = 0; i < 11; i++) {
        final p = turno.paso();
        expect(p.gps, isFalse);
        expect(p.enviar, isFalse);
        expect(p.aviso, AvisoTurno.sinConexion);
        // Solo la pregunta de las 12 h.
        expect(p.revisarEn, Duration(hours: 12 - i));
        pasan(const Duration(hours: 1));
      }
    });

    test('a la vista o en un viaje el GPS sigue, sin enviar nada', () {
      enviar(0);
      turno
        ..gpsSinRed = true
        ..red(hay: false)
        ..posicion(a(2000));
      final p = turno.paso();
      expect(p.gps, isTrue);
      expect(p.enviar, isFalse);
      expect(p.ocupado, isFalse, reason: 'el teléfono puede dormirse');
      expect(p.aviso, AvisoTurno.sinConexion);
      // Se esconde: se apaga, y la que tenía ya no vale.
      turno.gpsSinRed = false;
      expect(turno.paso().gps, isFalse);
      turno.red(hay: true);
      pasan(const Duration(minutes: 2));
      expect(turno.paso().enviar, isFalse);
      turno.posicion(a(2100));
      expect(turno.paso().enviar, isTrue);
    });

    test('al volver: una lectura nueva y un solo envío, no la vieja', () {
      enviar(0);
      turno.posicion(a(100));
      pasan(const Duration(minutes: 3));
      turno.red(hay: false);
      pasan(const Duration(minutes: 5));
      turno.red(hay: true);
      final p = turno.paso();
      expect(p.gps, isTrue);
      expect(p.ocupado, isTrue);
      expect(p.enviar, isFalse, reason: 'la lectura de antes no vale');
      // Aunque no se haya movido.
      turno.posicion(a(10));
      expect(turno.paso().enviar, isTrue);
      expect(turno.empezarEnvio(), a(10));
      turno.enviado();
      expect(turno.paso().revisarEn, const Duration(minutes: 10));
    });

    test('cortes cortos: sigue siendo como mucho uno por minuto', () {
      enviar(0);
      pasan(const Duration(seconds: 10));
      turno
        ..red(hay: false)
        ..red(hay: true)
        ..posicion(a(0));
      final p = turno.paso();
      expect(p.enviar, isFalse);
      expect(p.revisarEn, const Duration(seconds: 50));
    });

    test('repetir que hay red no adelanta nada si todo iba bien', () {
      enviar(0);
      turno.red(hay: true);
      expect(turno.paso().revisarEn, const Duration(minutes: 10));
    });
  });

  group('datos activados pero sin internet', () {
    test('GPS apagado entre intentos: 1, 2, 5, 10 y 10 min', () {
      for (final minutos in [1, 2, 5, 10, 10]) {
        fallar(0);
        final espera = turno.paso();
        expect(espera.gps, isFalse);
        expect(espera.aviso, AvisoTurno.sinConexion);
        expect(espera.revisarEn, Duration(minutes: minutos));
        pasan(Duration(minutes: minutos));
        final intento = turno.paso();
        expect(intento.gps, isTrue);
        expect(intento.enviar, isFalse, reason: 'falta la lectura nueva');
        expect(intento.aviso, AvisoTurno.sinConexion);
      }
      enviar(0);
      expect(turno.paso().aviso, AvisoTurno.disponible);
    });

    test('si Android avisa de que hay internet, no espera', () {
      fallar(0);
      turno.red(hay: true);
      expect(turno.paso().gps, isTrue);
      enviar(0);
    });
  });

  group('12 horas', () {
    test('pregunta, y sin respuesta en 15 min se para', () {
      enviar(0);
      pasan(const Duration(hours: 12));
      expect(turno.paso().aviso, AvisoTurno.preguntando);
      expect(turno.paso().parar, isFalse);
      pasan(const Duration(minutes: 14));
      expect(turno.paso().parar, isFalse);
      expect(turno.paso().revisarEn, lessThan(const Duration(minutes: 2)));
      pasan(const Duration(minutes: 1));
      expect(turno.paso().parar, isTrue);
    });

    test('el plazo cuenta desde que se pregunta, aunque despierte tarde', () {
      pasan(const Duration(hours: 13));
      expect(turno.paso().parar, isFalse);
      pasan(const Duration(minutes: 15));
      expect(turno.paso().parar, isTrue);
    });

    test('«Sigo trabajando» da otras 12 h', () {
      enviar(0);
      pasan(const Duration(hours: 12));
      turno
        ..paso()
        ..seguir();
      expect(turno.paso().aviso, AvisoTurno.disponible);
      pasan(const Duration(hours: 11, minutes: 59));
      expect(turno.paso().aviso, AvisoTurno.disponible);
      pasan(const Duration(minutes: 1));
      expect(turno.paso().aviso, AvisoTurno.preguntando);
    });

    test('también sin red', () {
      turno.red(hay: false);
      pasan(const Duration(hours: 12));
      expect(turno.paso().aviso, AvisoTurno.preguntando);
      expect(turno.paso().gps, isFalse);
      pasan(const Duration(minutes: 15));
      expect(turno.paso().parar, isTrue);
    });

    test('si atrasan la hora del teléfono, no se alarga más de 12 h', () {
      turno.red(hay: false);
      ahora = ahora.subtract(const Duration(days: 2));
      expect(turno.paso().revisarEn, const Duration(hours: 12));
    });
  });

  group('el punto a mano', () {
    void aMano(double metros) => turno
      ..ponerAMano(a(metros))
      ..empezarEnvio()
      ..enviado();

    test('sin red se queda, y al volver se repite sin esperar al GPS', () {
      aMano(0);
      pasan(const Duration(minutes: 5));
      turno
        ..red(hay: false)
        ..red(hay: true);
      expect(turno.paso().enviar, isTrue);
      expect(turno.empezarEnvio(), a(0));
    });

    test('lo cambia una lectura buena, no una mala de cerca', () {
      aMano(0);
      expect(turno.posicion(a(250), error: 80), isFalse);
      expect(turno.aMano, a(0));
      expect(turno.posicion(a(20), error: 15), isTrue);
      expect(turno.aMano, isNull);
      aMano(0);
      // Mala, pero seguro que ya no está ahí.
      expect(turno.posicion(a(900), error: 200), isTrue);
      expect(turno.aMano, isNull);
    });

    test('a las 3 h pregunta y, sin respuesta en 10 min, se para', () {
      aMano(0);
      pasan(const Duration(hours: 2, minutes: 59));
      expect(turno.paso().aviso, AvisoTurno.disponible);
      pasan(const Duration(minutes: 1));
      expect(turno.paso().aviso, AvisoTurno.sigues);
      pasan(const Duration(minutes: 9));
      expect(turno.paso().parar, isFalse);
      pasan(const Duration(minutes: 1));
      expect(turno.paso().parar, isTrue);
    });

    test('«Sigo aquí» da otras 3 h, y el GPS quita la pregunta', () {
      aMano(0);
      pasan(const Duration(hours: 3));
      expect(turno.paso().aviso, AvisoTurno.sigues);
      turno.seguir();
      expect(turno.paso().aviso, AvisoTurno.disponible);
      pasan(const Duration(hours: 3));
      expect(turno.paso().aviso, AvisoTurno.sigues);
      turno.posicion(a(5), error: 10);
      expect(turno.paso().aviso, AvisoTurno.disponible);
    });

    test('las horas se cambian desde control, y en un viaje no pregunta', () {
      turno.ajustes = (horas: 1, sinGpsMin: 20, esperaMin: 5, avisoDias: 7);
      aMano(0);
      turno.enViaje = true;
      pasan(const Duration(hours: 1));
      expect(turno.paso().aviso, AvisoTurno.disponible);
      turno.enViaje = false;
      expect(turno.paso().aviso, AvisoTurno.sigues);
      pasan(const Duration(minutes: 5));
      expect(turno.paso().parar, isTrue);
    });
  });

  group('el GPS calla', () {
    test('a los 20 min pregunta; «Sigo aquí» vuelve a mandar su sitio', () {
      enviar(0);
      turno
        ..red(hay: false)
        ..red(hay: true)
        ..paso();
      pasan(const Duration(minutes: 19));
      expect(turno.paso().aviso, AvisoTurno.disponible);
      pasan(const Duration(minutes: 1));
      expect(turno.paso().aviso, AvisoTurno.sinGps);
      turno.seguir();
      expect(turno.aMano, a(0));
      expect(turno.paso().enviar, isTrue);
    });

    test('sin saber dónde estaba, no se le ofrece decir que sí', () {
      turno.paso();
      pasan(const Duration(minutes: 20));
      expect(turno.paso().aviso, AvisoTurno.sinSitio);
      expect(AvisoTurno.sinSitio.seguir, isNull);
      pasan(const Duration(minutes: 10));
      expect(turno.paso().parar, isTrue);
    });

    test('sin red no se cuenta', () {
      turno
        ..red(hay: false)
        ..paso();
      pasan(const Duration(hours: 2));
      expect(turno.paso().aviso, AvisoTurno.sinConexion);
      turno
        ..red(hay: true)
        ..paso();
      pasan(const Duration(minutes: 19));
      expect(turno.paso().aviso, AvisoTurno.disponible);
    });
  });

  test('cadencia: rápida solo alrededor de la hora de recogida', () {
    Cadencia con(Duration d) => Cadencia.segun([ahora.add(d)], ahora);
    expect(Cadencia.segun(const [], ahora), same(Cadencia.disponible));
    expect(con(Duration.zero), same(Cadencia.recogida));
    expect(con(const Duration(minutes: 44)), same(Cadencia.recogida));
    expect(con(const Duration(hours: 5)), same(Cadencia.disponible));
    // Nadie tocó «Terminar»: se acaba sola.
    expect(con(const Duration(minutes: -46)), same(Cadencia.disponible));
  });
}
