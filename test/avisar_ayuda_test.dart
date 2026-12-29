/// Avisar de una ayuda: la posición que lo pregunta, la notificación con la app escondida, AU2 y «Quiero ayudar a otros».
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soliciviajemoto/core/red/aviso_red.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/features/auth/auth_repositorio.dart';
import 'package:soliciviajemoto/features/auxilio/auxilio.dart';
import 'package:soliciviajemoto/features/auxilio/auxilio_control.dart';
import 'package:soliciviajemoto/features/auxilio/avisos_ayuda.dart';
import 'package:soliciviajemoto/features/auxilio/ayuda_pantalla.dart';
import 'package:soliciviajemoto/features/auxilio/ayudar_pantalla.dart';
import 'package:soliciviajemoto/features/funciones/funciones.dart';
import 'package:soliciviajemoto/features/inicio/compartir_posicion.dart';
import 'package:soliciviajemoto/features/inicio/ritmo_envio.dart';
import 'package:soliciviajemoto/features/inicio/servicio_turno.dart';
import 'package:soliciviajemoto/features/inicio/turno.dart';
import 'package:soliciviajemoto/features/licencia/licencia.dart';
import 'package:soliciviajemoto/features/pedidos/mirada.dart';
import 'package:soliciviajemoto/features/pedidos/pedidos_repositorio.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';
import 'package:soliciviajemoto/features/ubicacion/ubicacion.dart';
import 'package:soliciviajemoto/features/uso/uso.dart';

import 'auxilio_falso.dart';
import 'domicilio_ofertar_test.dart' show solicitud;
import 'falsos.dart';
import 'inicio_test.dart' as inicio;
import 'pedidos_falso.dart';
import 'pedir_test.dart' show tocar;
import 'segundo_plano_test.dart' show lectura;

Finder clave(String c) => find.byKey(Key(c));

const _apagada = PedidoFallido(MotivoFallo.apagada, yaNoEsta);
const _otro = PedidoFallido(
  MotivoFallo.yaNoSePuede,
  'Ya va otro.',
  campo: 'otro',
);

/// La de otro, como la da el servidor antes de decir «Voy».
Map<String, dynamic> deOtro(DateTime ahora) => ficha(
  ahora,
  soy: 'cerca',
  mas: {
    'm': 1200,
    'nota': 'Llámame al 50000009',
    'con': {'transporte': 'moto', 'marca': 'Jawa', 'color': 'Azul'},
  },
);

void main() {
  late AuxilioFalso servidor;
  late PerfilFalso perfil;
  late ServicioTurnoFalso servicio;

  setUpAll(letraReal);

  setUp(() {
    servidor = AuxilioFalso();
    servicio = ServicioTurnoFalso();
    perfil = inicio.conductor()
      ..disponible = true
      ..quiereAyudar = true;
  });

  DateTime ahora(WidgetTester tester) => tester.binding.clock.now();

  group('lo que dice la notificación', () {
    final t = DateTime(2027, 6, 1, 12);
    final llegada = {'llegada_en': t.toUtc().toIso8601String()};
    Auxilio de(Map<String, dynamic> f) => Auxilio.desde(f, ahora: t);
    AvisoAyuda? aviso(Map<String, dynamic> f, {String? seFue}) =>
        avisoAyuda(AuxilioEstado(actual: de(f), seFue: seFue), cerca: null);

    test('la de cerca: qué, a cuánto y si paga; ni la nota ni el sitio', () {
      final a = avisoAyuda(const AuxilioEstado(), cerca: de(deOtro(t)))!;
      expect(a.titulo, 'Ponche a 1,2 km');
      expect(a.texto, contains('paga, a acordar'));
      expect('${a.titulo} ${a.texto}', isNot(contains('5000')));
    });

    test('a quien pidió: va, llegó, ya no puede, y nadie', () {
      final va = aviso(ficha(t, estado: 'en_camino'))!;
      final llego = aviso(ficha(t, estado: 'en_camino', mas: llegada))!;
      expect(va.titulo, 'Yunior va a ayudarte');
      expect(llego.titulo, 'Yunior ya llegó');
      expect(llego.clave, isNot(va.clave));
      expect(va.texto + llego.texto, isNot(contains('5000')));
      expect(
        aviso(ficha(t), seFue: 'Yunior Pérez')!.titulo,
        'Yunior ya no puede ir',
      );
      expect(
        aviso(ficha(t, estado: 'en_camino', mas: {'con': null}))!.titulo,
        'Nadie va ya a ayudarte',
      );
      expect(aviso(ficha(t)), isNull);
      expect(aviso(ficha(t, estado: 'terminado')), isNull);
    });

    test('a quien va: solo si ya no hace falta y no había llegado', () {
      expect(aviso(ficha(t, soy: 'ayuda', estado: 'en_camino')), isNull);
      expect(
        aviso(ficha(t, soy: 'ayuda', estado: 'cancelado'))!.titulo,
        'Osmany ya no necesita ayuda',
      );
      expect(
        aviso(ficha(t, soy: 'ayuda', estado: 'terminado', mas: llegada)),
        isNull,
      );
    });
  });

  group('en segundo plano', () {
    late StreamController<LecturaGps> flujo;
    late GpsFalso gps;
    late ProviderContainer caja;

    AuxilioEstado estado() => caja.read(auxilioProvider);
    AuxilioControl control() => caja.read(auxilioProvider.notifier);

    Future<void> asentar(WidgetTester tester) async {
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 10));
      }
    }

    /// Un conductor que ya estaba disponible abre la app.
    Future<void> abrir(
      WidgetTester tester, {
      Map<String, Object>? memoria,
    }) async {
      SharedPreferences.setMockInitialValues(memoria ?? ayudaEncendida());
      servidor.reloj = tester.binding.clock.now;
      flujo = StreamController<LecturaGps>.broadcast();
      gps = GpsFalso()..flujo = flujo;
      caja = ProviderContainer(
        overrides: [
          authRepositorioProvider.overrideWithValue(
            AuthFalso(conSesion: AuthFalso.yunior),
          ),
          perfilRepositorioProvider.overrideWithValue(perfil),
          licenciaRepositorioProvider.overrideWithValue(LicenciaFalsa()),
          usoProvider.overrideWithValue(UsoFalso()),
          gpsProvider.overrideWithValue(gps),
          servicioTurnoProvider.overrideWithValue(servicio),
          auxilioRepositorioProvider.overrideWithValue(servidor),
          avisoRedProvider.overrideWithValue(AvisoRedFalso()),
          nuevoIdProvider.overrideWithValue(() => 'p1'),
          relojProvider.overrideWithValue(tester.binding.clock.now),
          arranqueProvider.overrideWithValue(() async => null),
        ],
      );
      caja
        ..listen(compartirPosicionProvider, (_, _) {})
        ..listen(avisosAyudaProvider, (_, _) {})
        ..listen(funcionesProvider, (_, _) {});
      await asentar(tester);
    }

    /// Dos minutos después está a [metros] de donde empezó: siempre toca mandarlo.
    Future<void> mover(WidgetTester tester, double metros) async {
      await tester.pump(const Duration(minutes: 2));
      flujo.add(lectura(metros));
      await asentar(tester);
    }

    Future<void> cerrar(WidgetTester tester, {bool escondida = true}) async {
      if (escondida) volver(tester);
      await asentar(tester);
      caja.dispose();
    }

    for (final (como, encendida, quiere) in [
      ('apagada', false, true),
      ('encendida, sin querer ayudar', true, false),
    ]) {
      testWidgets('$como: la posición va como siempre, y nada más', (
        tester,
      ) async {
        perfil.quiereAyudar = quiere;
        servidor.fichas['p1'] = deOtro(ahora(tester));
        await abrir(tester, memoria: encendida ? null : const {});
        await mover(tester, 0);
        expect(perfil.posiciones, hasLength(1));
        expect(servidor.posiciones, isEmpty);
        expect(servidor.llamadas, isEmpty);
        await cerrar(tester, escondida: false);
      });
    }

    testWidgets('una ayuda cerca: suena una vez, no se repite y se quita', (
      tester,
    ) async {
      await abrir(tester);
      await mover(tester, 0);
      expect(servidor.posiciones, hasLength(1));
      expect(perfil.posiciones, isEmpty);
      expect(servidor.llamadas, isEmpty);

      esconder(tester);
      final f = servidor.fichas['p1'] = deOtro(ahora(tester));
      await mover(tester, 1000);
      expect(servicio.sonaron, ['Ponche a 1,2 km']);
      expect(servidor.llamadas, ['actual p1']);
      await mover(tester, 2000);
      expect(servicio.sonaron, hasLength(1));
      expect(servidor.llamadas, hasLength(1));

      servidor.fichas.clear();
      await mover(tester, 3000);
      expect(servicio.avisoAyuda, isNull);
      // Vuelve a valer: ya se le ofreció.
      servidor.fichas['p1'] = f;
      await mover(tester, 4000);
      expect(estado().cerca, isNotNull);
      expect(servicio.sonaron, hasLength(1));
      await cerrar(tester);
    });

    testWidgets('le eligen para un viaje: la ayuda se quita', (tester) async {
      await abrir(tester);
      esconder(tester);
      servidor.fichas['p1'] = deOtro(ahora(tester));
      await mover(tester, 0);
      expect(servicio.avisoAyuda, isNotNull);
      caja.read(recogidasProvider.notifier).poner([ahora(tester)]);
      await asentar(tester);
      expect(servicio.avisoAyuda, isNull);
      await cerrar(tester);
    });

    testWidgets('con la app delante no hay notificación, y al volver se quita', (
      tester,
    ) async {
      await abrir(tester);
      servidor.fichas['p1'] = deOtro(ahora(tester));
      await mover(tester, 0);
      expect(estado().cerca, isNotNull);
      expect(servicio.sonaron, isEmpty);
      // Ya la vio: al esconderla no suena.
      esconder(tester);
      await mover(tester, 1000);
      expect(servicio.sonaron, isEmpty);
      servidor.fichas
        ..clear()
        ..['p2'] = {...deOtro(ahora(tester)), 'id': 'p2'};
      await mover(tester, 2000);
      expect(servicio.sonaron, hasLength(1));
      volver(tester);
      await asentar(tester);
      expect(servicio.avisoAyuda, isNull);
      await cerrar(tester, escondida: false);
    });

    testWidgets('a quien pidió: va, llegó y ya no puede, cada una una vez', (
      tester,
    ) async {
      perfil.quiereAyudar = false;
      await abrir(tester);
      unawaited(
        control().pedir(
          tipo: 'Ponche',
          icono: 'ponche',
          pago: true,
          nota: null,
          punto: const LatLng(22.4, -79.96),
        ),
      );
      await asentar(tester);
      esconder(tester);
      final t = ahora(tester);
      servidor.fichas['p1'] = ficha(t, estado: 'en_camino');
      await mover(tester, 0);
      servidor.fichas['p1'] = ficha(
        t,
        estado: 'en_camino',
        mas: {'llegada_en': t.toUtc().toIso8601String()},
      );
      await mover(tester, 1000);
      final antes = servidor.llamadas.length;
      await mover(tester, 2000);
      expect(servidor.llamadas, hasLength(antes));
      servidor.fichas['p1'] = ficha(t);
      await mover(tester, 3000);
      expect(servicio.sonaron, [
        'Yunior va a ayudarte',
        'Yunior ya llegó',
        'Yunior ya no puede ir',
      ]);
      await cerrar(tester);
    });

    testWidgets('yendo a ayudar deja de estar disponible: le siguen viendo '
        'venir hasta que llega', (tester) async {
      await abrir(tester);
      servidor.fichas['p1'] = deOtro(ahora(tester));
      await mover(tester, 0);
      unawaited(control().voy('p1'));
      await asentar(tester);
      expect(gps.cada, Cadencia.recogida.espera);
      expect(servicio.aviso, AvisoTurno.disponible);

      unawaited(caja.read(compartirPosicionProvider.notifier).dejar());
      await asentar(tester);
      expect(perfil.disponible, isFalse);
      expect(servicio.enMarcha, isTrue);
      expect(servicio.aviso, AvisoTurno.ayuda);
      esconder(tester);
      final antes = servidor.posiciones.length;
      await mover(tester, 1000);
      expect(servidor.posiciones, hasLength(antes + 1));

      unawaited(control().llegue());
      await asentar(tester);
      expect(servicio.enMarcha, isFalse);
      expect(flujo.hasListener, isFalse);
      await cerrar(tester);
    });

    testWidgets('a su hora se para aunque nadie la cierre', (tester) async {
      await abrir(tester);
      servidor.fichas['p1'] = deOtro(ahora(tester));
      await mover(tester, 0);
      unawaited(control().voy('p1'));
      await asentar(tester);
      unawaited(caja.read(compartirPosicionProvider.notifier).dejar());
      await asentar(tester);
      expect(servicio.enMarcha, isTrue);
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(minutes: 10));
      }
      expect(servicio.enMarcha, isFalse);
      await cerrar(tester, escondida: false);
    });

    testWidgets('«Ahora no» no vuelve a salir aunque el servidor no lo sepa', (
      tester,
    ) async {
      await abrir(tester);
      final f = servidor.fichas['p1'] = deOtro(ahora(tester));
      await mover(tester, 0);
      servidor.caido = true;
      unawaited(control().ahoraNo());
      await asentar(tester);
      expect(estado().cerca, isNull);
      servidor
        ..caido = false
        ..fichas['p1'] = f;
      esconder(tester);
      await mover(tester, 1000);
      expect(servidor.veces('dejar p1'), 2);
      expect(estado().cerca, isNull);
      expect(servicio.sonaron, isEmpty);
      await cerrar(tester);
    });

    testWidgets('«Quiero ayudar» sin internet: vale ya y sale al volver', (
      tester,
    ) async {
      perfil.quiereAyudar = false;
      await abrir(tester);
      bool quiere() => quiereAyudar(estado(), caja.read(perfilProvider).value);
      servidor.caido = true;
      unawaited(control().quieroAyudar(si: true));
      await asentar(tester);
      expect(quiere(), isTrue);
      expect('${(await guardado())['copia.auxilio']}', contains('quiere'));
      servidor.caido = false;
      unawaited(control().alDia());
      await asentar(tester);
      expect(servidor.veces('quiero si'), greaterThan(1));
      expect(estado().quiere, isNull);
      expect(caja.read(perfilProvider).value!.quiereAyudar, isTrue);
      expect((await guardado())['copia.auxilio'], isNull);

      servidor.fallo = _apagada;
      unawaited(control().quieroAyudar(si: false));
      await asentar(tester);
      expect(quiere(), isTrue);
      await cerrar(tester, escondida: false);
    });
  });

  group('en la app', () {
    Future<void> abrir(
      WidgetTester tester, {
      PedidosFalso? pedidos,
      bool lista = true,
      double escala = 1,
      Map<String, Object>? memoria,
    }) => arrancar(
      tester,
      AuthFalso(conSesion: AuthFalso.yunior),
      perfil: perfil,
      auxilio: servidor,
      servicio: servicio,
      pedidos: pedidos,
      red: AvisoRedFalso(),
      escalaTexto: escala,
      memoria: {
        if (lista) MemoriaVista.clave: true,
        ...memoria ?? ayudaEncendida(),
      },
    );

    Future<void> abrirAyudar(WidgetTester tester) async {
      movil(tester);
      servidor.fichas['p1'] = deOtro(ahora(tester));
      await abrir(tester);
      await tocar(tester, 'fila-ayudar');
      expect(find.byType(AyudarPantalla), findsOneWidget);
    }

    for (final (como, lista, suya) in [
      ('la lista', true, 'solicitud-s1'),
      ('el mapa', false, 'ficha-s1'),
    ]) {
      testWidgets('en $como no quita la solicitud ni se abre sola', (
        tester,
      ) async {
        movil(tester);
        servidor.fichas['p1'] = deOtro(ahora(tester));
        await abrir(
          tester,
          lista: lista,
          pedidos: PedidosFalso()..cercanas = [solicitud('s1')],
        );
        expect(clave(suya), findsOneWidget);
        expect(
          find.byKey(const Key('fila-ayudar'), skipOffstage: false),
          findsOneWidget,
        );
        expect(find.byType(AyudarPantalla), findsNothing);
      });
    }

    testWidgets('«Voy»: antes ni nombre ni teléfono; después, el camino', (
      tester,
    ) async {
      await abrirAyudar(tester);
      expect(find.text('Ponche a 1,2 km'), findsOneWidget);
      expect(find.text('Paga, a acordar'), findsOneWidget);
      expect(find.text('Moto · Jawa azul'), findsOneWidget);
      expect(find.textContaining('Un conductor'), findsNothing);
      await tocar(tester, 'voy-a-ayudar');
      expect(servidor.veces('voy p1'), 1);
      expect(find.byType(AyudarPantalla), findsNothing);
      expect(find.byType(AyudaPantalla), findsOneWidget);
      expect(clave('llegue-ayuda'), findsOneWidget);
      await tocar(tester, 'boton-volver');
      expect(clave('fila-ayudar'), findsNothing);
    });

    testWidgets('otro llegó antes', (tester) async {
      await abrirAyudar(tester);
      servidor.fallo = _otro;
      await tocar(tester, 'voy-a-ayudar');
      expect(find.text('Ya va otra persona'), findsOneWidget);
      await tocar(tester, 'boton-al-inicio');
      expect(find.byType(AyudarPantalla), findsNothing);
    });

    testWidgets('sin internet lo dice, y se puede repetir', (tester) async {
      await abrirAyudar(tester);
      servidor.caido = true;
      await tocar(tester, 'voy-a-ayudar');
      expect(clave('error-viaje'), findsOneWidget);
      servidor.caido = false;
      await tocar(tester, 'voy-a-ayudar');
      expect(clave('llegue-ayuda'), findsOneWidget);
    });

    testWidgets('«Ahora no» vuelve, y ya no está', (tester) async {
      await abrirAyudar(tester);
      await tocar(tester, 'ahora-no');
      expect(find.byType(AyudarPantalla), findsNothing);
      expect(clave('fila-ayudar'), findsNothing);
      expect(servidor.veces('dejar p1'), 1);
    });

    testWidgets('le sale un viaje: se quita sola', (tester) async {
      await abrirAyudar(tester);
      ProviderScope.containerOf(tester.element(find.byType(AyudarPantalla)))
          .read(recogidasProvider.notifier)
          .poner([ahora(tester)]);
      await tester.pumpAndSettle();
      expect(find.byType(AyudarPantalla), findsNothing);
    });

    testWidgets('tocar la notificación abre lo que toca, una vez', (
      tester,
    ) async {
      movil(tester);
      servidor.fichas['p1'] = deOtro(ahora(tester));
      await abrir(tester);
      servicio.suceder(SucesoTurno.ayuda);
      await tester.pumpAndSettle();
      servicio.suceder(SucesoTurno.ayuda);
      await tester.pumpAndSettle();
      expect(
        find.byType(AyudarPantalla, skipOffstage: false),
        findsOneWidget,
      );
      await tocar(tester, 'voy-a-ayudar');
      await tocar(tester, 'boton-volver');
      servicio.suceder(SucesoTurno.ayuda);
      await tester.pumpAndSettle();
      expect(find.byType(AyudaPantalla), findsOneWidget);
    });

    testWidgets('en Perfil: apagada no se ve', (tester) async {
      movil(tester);
      await abrir(tester, memoria: const {});
      await tocar(tester, 'destino-2');
      expect(clave('boton-salir'), findsOneWidget);
      expect(clave('interruptor-ayudar'), findsNothing);
    });

    testWidgets('en Perfil: se enciende, y sin internet queda pendiente', (
      tester,
    ) async {
      movil(tester);
      perfil.quiereAyudar = false;
      await abrir(tester);
      await tocar(tester, 'destino-2');
      bool encendido() => tester
          .widget<FilaInterruptor>(clave('interruptor-ayudar'))
          .valor;
      expect(encendido(), isFalse);
      expect(find.textContaining('a menos de 5 km'), findsOneWidget);
      await tocar(tester, 'interruptor-ayudar');
      expect(encendido(), isTrue);
      expect(servidor.veces('quiero si'), 1);
      servidor.caido = true;
      await tocar(tester, 'interruptor-ayudar');
      expect(encendido(), isFalse);
      expect(find.textContaining('Se guarda en cuanto'), findsOneWidget);
    });

    for (final escala in [1.4, 2.0]) {
      testWidgets('a 360 dp con la letra al ${(escala * 100).round()} %', (
        tester,
      ) async {
        movil(tester);
        void bien(String donde) =>
            expect(tester.takeException(), isNull, reason: donde);
        servidor.fichas['p1'] = deOtro(ahora(tester));
        await abrir(tester, escala: escala);
        bien('inicio');
        await tocar(tester, 'destino-2');
        await traer(tester, 'interruptor-ayudar');
        bien('perfil');
        await tocar(tester, 'destino-0');
        await tocar(tester, 'fila-ayudar');
        bien('cerca');
        expect(clave('voy-a-ayudar').hitTestable(), findsOneWidget);
        servidor.fallo = _otro;
        await tocar(tester, 'voy-a-ayudar');
        bien('otro');
        expect(clave('boton-al-inicio').hitTestable(), findsOneWidget);
      });
    }
  });
}
