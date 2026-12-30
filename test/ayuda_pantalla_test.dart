/// «Necesito ayuda» y la ayuda en camino, en un teléfono de 360 dp.
library;

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/features/auxilio/auxilio_control.dart';
import 'package:soliciviajemoto/features/licencia/licencia.dart';
import 'package:soliciviajemoto/features/pedidos/pedidos_repositorio.dart';
import 'package:soliciviajemoto/features/ubicacion/ubicacion.dart';

import 'auxilio_falso.dart';
import 'conductor_test.dart' show cercana;
import 'conductores_falso.dart' show yunior;
import 'falsos.dart';
import 'inicio_test.dart' as inicio;
import 'licencia_test.dart' show caducada;
import 'pedidos_falso.dart';
import 'pedir_test.dart' show escribir, tocar;

Finder clave(String c) => find.byKey(Key(c));
const _cambio = Aviso(TipoAviso.auxilio, 'p1');

void main() {
  late AuxilioFalso servidor;
  late AvisosFalsos avisos;
  late TelefonoFalso telefono;

  setUpAll(letraReal);

  setUp(() {
    servidor = AuxilioFalso();
    avisos = AvisosFalsos();
    telefono = TelefonoFalso();
  });

  Future<void> abrir(
    WidgetTester tester, {
    GpsFalso? gps,
    AvisoRedFalso? red,
    LicenciaFalsa? licencia,
    PedidosFalso? pedidos,
    double escala = 1,
    Map<String, Object>? memoria,
  }) => arrancar(
    tester,
    AuthFalso(conSesion: AuthFalso.yunior),
    perfil: inicio.conductor()..disponible = true,
    pedidos: pedidos,
    auxilio: servidor,
    avisos: avisos,
    telefono: telefono,
    gps: gps,
    red: red,
    licencia: licencia,
    escalaTexto: escala,
    memoria: {...memoria ?? ayudaEncendida()},
  );

  DateTime ahora(WidgetTester tester) => tester.binding.clock.now();

  /// El servidor pone [f] y avisa por el canal.
  Future<void> cambia(WidgetTester tester, Map<String, dynamic> f) async {
    servidor.fichas['p1'] = f;
    avisos.emitir(_cambio);
    await tester.pumpAndSettle();
  }

  Map<String, Object> conGuardado() => {
    ...ayudaEncendida(),
    'copia.conductores': jsonEncode({
      'usuario': AuthFalso.yunior.id,
      'datos': {
        'hora': null,
        'lista': [yunior.aMapa()],
      },
    }),
  };

  group('la entrada', () {
    testWidgets('apagada no hay nada nuevo', (tester) async {
      movil(tester);
      await abrir(tester, memoria: const {});
      expect(clave('necesito-ayuda'), findsNothing);
      expect(servidor.llamadas, isEmpty);
    });

    for (final lista in [false, true]) {
      testWidgets(lista ? 'en la lista' : 'en el mapa', (tester) async {
        movil(tester);
        await abrir(
          tester,
          pedidos: PedidosFalso()..cercanas = [cercana('s1')],
        );
        if (lista) await tocar(tester, 'ver-lista');
        expect(clave('necesito-ayuda').hitTestable(), findsOneWidget);
        await tocar(tester, 'necesito-ayuda');
        expect(clave('boton-pedir-ayuda'), findsOneWidget);
      });
    }

    testWidgets('en pausa por no pagar también se puede pedir', (tester) async {
      movil(tester);
      await abrir(tester, licencia: LicenciaFalsa(caducada));
      expect(clave('titulo-licencia'), findsOneWidget);
      await tocar(tester, 'necesito-ayuda');
      await tocar(tester, 'tipo-Avería');
      await tocar(tester, 'boton-pedir-ayuda');
      expect(find.text('Buscando quien te ayude'), findsOneWidget);
      await tocar(tester, 'boton-volver');
      expect(clave('titulo-licencia'), findsOneWidget);
      expect(clave('franja-ayuda'), findsOneWidget);
    });

    testWidgets('bloqueado, no', (tester) async {
      movil(tester);
      await abrir(
        tester,
        licencia: LicenciaFalsa(
          const Licencia(
            estado: EstadoLicencia.desactivada,
            tipo: TipoLicencia.prueba,
            dias: 0,
          ),
        ),
      );
      expect(clave('titulo-licencia'), findsOneWidget);
      expect(clave('necesito-ayuda'), findsNothing);
    });
  });

  group('pedir', () {
    testWidgets('dos toques, y al volver se ve en el inicio', (tester) async {
      movil(tester);
      await abrir(tester);
      await tocar(tester, 'necesito-ayuda');
      await tocar(tester, 'tipo-Ponche');
      await tocar(tester, 'boton-pedir-ayuda');
      expect(servidor.llamadas.last, 'pedir p1 Ponche paga');
      expect(find.text('Avisamos a 6 conductores'), findsOneWidget);
      expect(find.textContaining('60 min más'), findsOneWidget);

      await tocar(tester, 'boton-volver');
      expect(find.text('Tu aviso sigue abierto'), findsOneWidget);
      expect(find.text('Buscando · quedan 60 min'), findsOneWidget);
      expect(clave('necesito-ayuda'), findsNothing);
      await tocar(tester, 'franja-ayuda');
      await tocar(tester, 'cancelar-ayuda');
      expect(servidor.llamadas.last, 'cerrar p1 cancelar');
      expect(find.text('Aviso cancelado.'), findsOneWidget);
      expect(clave('necesito-ayuda'), findsOneWidget);
    });

    testWidgets('sin decir qué pasó no se manda, y dice qué falta', (
      tester,
    ) async {
      movil(tester);
      await abrir(tester);
      await tocar(tester, 'necesito-ayuda');
      await tocar(tester, 'boton-pedir-ayuda');
      expect(find.text('Toca qué te pasó.'), findsOneWidget);
      expect(servidor.veces('pedir'), 0);
      await tocar(tester, 'tipo-Remolque');
      await tocar(tester, 'pago-no');
      await tocar(tester, 'anadir-detalle');
      await escribir(tester, 'campo-detalle', 'Rueda de atrás');
      await tocar(tester, 'boton-pedir-ayuda');
      expect(servidor.llamadas.last, 'pedir p1 Remolque gratis');
    });

    testWidgets('los números de emergencia, sin red y sin haberlos bajado', (
      tester,
    ) async {
      movil(tester);
      servidor.caido = true;
      await abrir(tester);
      await tocar(tester, 'necesito-ayuda');
      await tocar(tester, 'hay-heridos');
      expect(find.text('105 · Bomberos'), findsOneWidget);
      expect(find.text('106 · Policía'), findsOneWidget);
      await tocar(tester, 'emergencia-104');
      expect(telefono.llamadas, ['tel 104']);
    });

    testWidgets('sin internet se dice que no salió; al volver sale solo', (
      tester,
    ) async {
      movil(tester);
      servidor.caido = true;
      final red = AvisoRedFalso();
      await abrir(tester, red: red, memoria: conGuardado());
      await tocar(tester, 'necesito-ayuda');
      await tocar(tester, 'tipo-Ponche');
      await tocar(tester, 'boton-pedir-ayuda');
      expect(find.text('Tu aviso no salió'), findsOneWidget);
      expect(find.textContaining('Avisamos a'), findsNothing);
      await tocar(tester, 'sms-${yunior.id}');
      expect(telefono.llamadas.single, contains('Necesito ayuda: ponche.'));
      expect(telefono.llamadas.single, contains('q=22.40670,-79.96470'));
      await tocar(tester, 'mandar-otra-vez');
      expect(find.text('Tu aviso no salió'), findsOneWidget);

      servidor.caido = false;
      red.avisar();
      await tester.pumpAndSettle();
      expect(find.text('Buscando quien te ayude'), findsOneWidget);
      expect(servidor.fichas.keys, ['p1']);
    });

    testWidgets('el que no salió se ve en el inicio', (tester) async {
      movil(tester);
      servidor.caido = true;
      await abrir(tester);
      await tocar(tester, 'necesito-ayuda');
      await tocar(tester, 'tipo-Ponche');
      await tocar(tester, 'boton-pedir-ayuda');
      await tocar(tester, 'boton-volver');
      expect(find.text('Tu aviso no salió'), findsOneWidget);
      await tocar(tester, 'franja-ayuda');
      await tocar(tester, 'dejar-aviso');
      expect(clave('franja-ayuda'), findsNothing);
    });

    testWidgets('lo que dice el servidor se ve, y se puede corregir', (
      tester,
    ) async {
      movil(tester);
      await abrir(tester);
      await tocar(tester, 'necesito-ayuda');
      await tocar(tester, 'tipo-Ponche');
      servidor.fallo = const PedidoFallido(
        MotivoFallo.yaNoSePuede,
        'Ya pediste ayuda 3 veces hoy.',
        campo: 'al_dia',
      );
      await tocar(tester, 'boton-pedir-ayuda');
      expect(find.text('Ya pediste ayuda 3 veces hoy.'), findsOneWidget);
      expect(clave('boton-pedir-ayuda'), findsOneWidget);
    });
  });

  group('dónde está', () {
    testWidgets('ubicación apagada: se dice, se enciende y sigue', (
      tester,
    ) async {
      movil(tester);
      final gps = GpsFalso(fallo: gpsApagado);
      await abrir(tester, gps: gps);
      await tocar(tester, 'necesito-ayuda');
      expect(clave('sin-gps'), findsOneWidget);
      await tocar(tester, 'tipo-Ponche');
      await tocar(tester, 'boton-pedir-ayuda');
      expect(find.text('Falta saber dónde estás.'), findsOneWidget);
      await tocar(tester, 'arreglar-gps');
      expect(gps.ajustesAbiertos, contains(AjustesGps.ubicacion));
      gps
        ..fallo = null
        ..encendidos.add(null);
      await tester.pumpAndSettle();
      expect(clave('sin-gps'), findsNothing);
      await tocar(tester, 'boton-pedir-ayuda');
      expect(servidor.veces('pedir'), 1);
    });

    testWidgets('una posición vieja no se manda sin preguntar', (tester) async {
      movil(tester);
      final gps = GpsFalso()
        ..lectura = const LecturaGps(
          LatLng(22.4067, -79.9647),
          12,
          hace: Duration(minutes: 12),
        );
      await abrir(tester, gps: gps);
      await tocar(tester, 'necesito-ayuda');
      expect(find.textContaining('es de hace 12 min'), findsOneWidget);
      await tocar(tester, 'tipo-Ponche');
      await tocar(tester, 'boton-pedir-ayuda');
      expect(servidor.veces('pedir'), 0);
      await tocar(tester, 'sigo-aqui');
      await tocar(tester, 'boton-pedir-ayuda');
      expect(servidor.veces('pedir'), 1);
    });
  });

  group('quien la pide', () {
    testWidgets('ve quién viene, y al terminar da las gracias', (tester) async {
      movil(tester);
      servidor.fichas['p1'] = ficha(ahora(tester));
      await abrir(tester);
      await tocar(tester, 'franja-ayuda');
      final t = ahora(tester);
      await cambia(tester, ficha(t, estado: 'en_camino'));
      expect(find.text('Yunior va a ayudarte'), findsOneWidget);
      expect(find.text('Aún no sabemos por dónde viene'), findsOneWidget);
      expect(find.text('P123456'), findsOneWidget);

      avisos.emitir(
        const Aviso(TipoAviso.auxilioPosicion, 'p1', LatLng(22.41, -79.97)),
      );
      await tester.pumpAndSettle();
      expect(clave('conductor-viene'), findsOneWidget);
      expect(find.text('Visto ahora mismo'), findsOneWidget);
      await tester.pump(const Duration(minutes: 3));
      await tester.pumpAndSettle();
      expect(find.text('Visto hace 3 min'), findsOneWidget);

      await cambia(
        tester,
        ficha(
          t,
          estado: 'en_camino',
          mas: {'llegada_en': ahora(tester).toUtc().toIso8601String()},
        ),
      );
      expect(find.text('Yunior está contigo'), findsOneWidget);
      expect(find.textContaining('La app no cobra'), findsOneWidget);
      await tocar(tester, 'terminar-ayuda');
      expect(find.text('¡Qué bueno que ya está!'), findsOneWidget);
      await tocar(tester, 'gracias-Muy rápido');
      await tocar(tester, 'mandar-gracias');
      expect(servidor.llamadas.last, 'cerrar p1 Muy rápido');
      expect(clave('necesito-ayuda'), findsOneWidget);
    });

    testWidgets('dice que no venga', (tester) async {
      movil(tester);
      servidor.fichas['p1'] = ficha(ahora(tester), estado: 'en_camino');
      await abrir(tester);
      expect(find.text('Yunior va a ayudarte'), findsOneWidget);
      await tocar(tester, 'franja-ayuda');
      await tocar(tester, 'cancelar-ayuda');
      await tocar(tester, 'confirmar-no');
      expect(servidor.veces('cerrar'), 0);
      await tocar(tester, 'cancelar-ayuda');
      await tocar(tester, 'confirmar-si');
      expect(servidor.llamadas.last, 'cerrar p1 cancelar');
    });

    testWidgets('nadie pudo ir: se dice y se pide otra vez', (tester) async {
      movil(tester);
      servidor.fichas['p1'] = ficha(ahora(tester));
      await abrir(tester);
      await cambia(tester, ficha(ahora(tester), estado: 'caducado'));
      expect(find.text('Nadie pudo ir todavía'), findsOneWidget);
      await tocar(tester, 'franja-ayuda');
      expect(find.text('Avisamos a 6 conductores.'), findsOneWidget);
      await tocar(tester, 'pedir-otra-vez');
      expect(clave('boton-pedir-ayuda'), findsOneWidget);
    });

    testWidgets('salir de lo que acabó lo quita del inicio', (tester) async {
      movil(tester);
      servidor.fichas['p1'] = ficha(ahora(tester));
      await abrir(tester);
      await cambia(tester, ficha(ahora(tester), estado: 'caducado'));
      await tocar(tester, 'franja-ayuda');
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(clave('franja-ayuda'), findsNothing);
      expect(clave('necesito-ayuda'), findsOneWidget);
    });
  });

  group('quien ayuda', () {
    testWidgets('va, llega, termina y le dan las gracias', (tester) async {
      movil(tester);
      servidor.fichas['p1'] = ficha(
        ahora(tester),
        soy: 'ayuda',
        estado: 'en_camino',
      );
      final gps = GpsFalso();
      await abrir(tester, gps: gps);
      await tocar(tester, 'franja-ayuda');
      expect(find.text('Vas a ayudar a Osmany'), findsOneWidget);
      gps.pasos.add(const LecturaGps(LatLng(22.43, -79.9647), 10));
      await tester.pumpAndSettle();
      await tocar(tester, 'boton-llamar');
      expect(telefono.llamadas, ['tel 50000001']);

      // Lejos, pregunta.
      await tocar(tester, 'llegue-ayuda');
      await tocar(tester, 'confirmar-si');
      expect(servidor.llamadas.last, 'llegue p1');
      expect(find.text('Ya estás con Osmany'), findsOneWidget);
      await tocar(tester, 'terminar-ayuda');
      expect(find.text('¡Gracias por parar!'), findsOneWidget);
      await cambia(tester, {
        ...servidor.fichas['p1']!,
        'gracias': 'Sabe lo que hace',
      });
      expect(find.text('Osmany te da las gracias'), findsOneWidget);
      expect(find.text('«Sabe lo que hace»'), findsOneWidget);
      await tocar(tester, 'boton-al-inicio');
      expect(clave('franja-ayuda'), findsNothing);
    });

    testWidgets('«No puedo ir», y si el otro cancela se le dice', (
      tester,
    ) async {
      movil(tester);
      final f = ficha(ahora(tester), soy: 'ayuda', estado: 'en_camino');
      servidor.fichas['p1'] = f;
      await abrir(tester);
      await cambia(tester, {...f, 'estado': 'cancelado'});
      expect(find.text('Osmany ya no necesita ayuda'), findsOneWidget);
      await tocar(tester, 'franja-ayuda');
      await tocar(tester, 'boton-al-inicio');
      await cambia(tester, f);
      await tocar(tester, 'franja-ayuda');
      await tocar(tester, 'cancelar-ayuda');
      await tocar(tester, 'confirmar-si');
      expect(servidor.llamadas.last, 'dejar p1');
    });
  });

  group('cabe a 360 dp', () {
    for (final escala in [1.4, 2.0]) {
      testWidgets('con la letra al ${(escala * 100).round()} %', (
        tester,
      ) async {
        movil(tester);
        servidor.caido = true;
        final red = AvisoRedFalso();
        await abrir(tester, escala: escala, red: red, memoria: conGuardado());
        await tocar(tester, 'necesito-ayuda');
        void bien(String donde) =>
            expect(tester.takeException(), isNull, reason: donde);
        bien('formulario');
        await tocar(tester, 'hay-heridos');
        bien('emergencias');
        await tocar(tester, 'cerrar-emergencias');
        await tocar(tester, 'tipo-Sin gasolina');
        await tocar(tester, 'boton-pedir-ayuda');
        bien('sin internet');
        await tocar(tester, 'llamar-${yunior.id}');
        servidor.caido = false;
        await tocar(tester, 'mandar-otra-vez');
        bien('esperando');
        expect(clave('hay-heridos').hitTestable(), findsOneWidget);
        await tocar(tester, 'boton-volver');
        bien('franja');
        await tocar(tester, 'franja-ayuda');
        final t = ahora(tester);
        await cambia(
          tester,
          ficha(
            t,
            estado: 'en_camino',
            mas: {
              'con': {
                ...yuniorAyuda,
                'lat': 22.41,
                'lon': -79.97,
                'hace_s': 60,
              },
            },
          ),
        );
        bien('viene');
        expect(clave('terminar-ayuda').hitTestable(), findsOneWidget);
        await tocar(tester, 'terminar-ayuda');
        bien('gracias');
        await tocar(tester, 'mandar-gracias');
        await cambia(tester, ficha(t, soy: 'ayuda', estado: 'en_camino'));
        await tocar(tester, 'franja-ayuda');
        bien('ayuda');
        expect(clave('llegue-ayuda').hitTestable(), findsOneWidget);
        await tocar(tester, 'llegue-ayuda');
        bien('llegó');
        await tocar(tester, 'terminar-ayuda');
        bien('final');
      });
    }

    testWidgets('la lista del inicio y sin GPS, al 200 %', (tester) async {
      movil(tester);
      await abrir(
        tester,
        escala: 2,
        pedidos: PedidosFalso()..cercanas = [cercana('s1')],
        gps: GpsFalso(fallo: gpsApagado),
      );
      await tocar(tester, 'ver-lista');
      await tocar(tester, 'necesito-ayuda');
      await traer(tester, 'arreglar-gps');
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('la función se apaga con un aviso abierto: se sigue viendo', (
    tester,
  ) async {
    movil(tester);
    servidor.fichas['p1'] = ficha(ahora(tester));
    await abrir(tester);
    final memoria = await guardado()
      ..remove('copia.funciones');
    await tester.pumpWidget(const SizedBox());
    await abrir(tester, memoria: memoria);
    expect(clave('franja-ayuda'), findsOneWidget);
    await tocar(tester, 'franja-ayuda');
    await tocar(tester, 'cancelar-ayuda');
    expect(clave('necesito-ayuda'), findsNothing);
    expect(
      ProviderScope.containerOf(tester.element(find.byType(MaterialApp)))
          .read(auxilioProvider)
          .hay,
      isFalse,
    );
  });
}
