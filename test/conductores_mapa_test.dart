import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/barra_pasos.dart';
import 'package:soliciviajemoto/features/cerca/conductor_elegido.dart';
import 'package:soliciviajemoto/features/cerca/ficha.dart';
import 'package:soliciviajemoto/features/conductores/conductores_repositorio.dart';
import 'package:soliciviajemoto/features/conductores/datos_conductor.dart';
import 'package:soliciviajemoto/features/inicio/cercania.dart';
import 'package:soliciviajemoto/features/inicio/cliente_inicio.dart';
import 'package:soliciviajemoto/features/perfil/transporte.dart';

import 'conductores_falso.dart' hide yunior;
import 'falsos.dart';
import 'pedir_test.dart' show tocar;

Finder clave(String c) => find.byKey(Key(c));
final mapa = find.byType(FlutterMap);

const yunior = Ficha(
  id: 'f1',
  nombre: 'Yunior Pérez',
  tipo: TipoTransporte.moto,
  marca: 'Suzuki GN 125',
  color: 'Roja',
  disponible: true,
);

/// Yunior, con ficha, al lado; un bicitaxi a 900 m y un carro a 4 km, sin ella.
CercaniaFalsa tres() => CercaniaFalsa()
  ..transportes = const [
    TransporteEnMapa(LatLng(22.4075, -79.964), 100, ficha: 'f1'),
    TransporteEnMapa(
      LatLng(22.406, -79.9655),
      900,
      tipo: TipoTransporte.bicitaxi,
    ),
    TransporteEnMapa(LatLng(22.44, -79.9647), 4000, tipo: TipoTransporte.auto),
  ]
  ..activas = const [yunior];

Future<void> abrir(
  WidgetTester tester, {
  CercaniaFalsa? cercania,
  bool enMapa = false,
  AvisoRedFalso? red,
  GpsFalso? gps,
  Map<String, Object> memoria = const {},
  double escala = 1,
  ConductoresFalso? conductores,
}) => arrancar(
  tester,
  AuthFalso(conSesion: AuthFalso.yunior),
  cercania: cercania ?? tres(),
  mapaInicio: enMapa,
  red: red,
  gps: gps,
  memoria: memoria,
  escalaTexto: escala,
  conductores: conductores,
);

String titulo(WidgetTester tester) =>
    tester.widget<Text>(clave('titulo-cerca')).data!;

void main() {
  group('distancia y tipos', () {
    testWidgets('filtran lo que ya hay, sin pedir nada, y se recuerdan', (
      tester,
    ) async {
      movil(tester);
      final cercania = tres();
      await abrir(tester, cercania: cercania);
      expect(titulo(tester), '3 conductores libres cerca');
      final fichas = cercania.fichasPedidas.length;
      Future<void> filtrar(List<String> toques) async {
        await tocar(tester, 'filtro-distancia');
        for (final t in toques) {
          await tocar(tester, t);
        }
        await tocar(tester, 'ver-filtrados');
      }

      await filtrar(['barra-menos', 'barra-menos', 'barra-menos']);
      expect(find.text('Hasta 2 km'), findsOneWidget);
      expect(titulo(tester), '2 conductores libres cerca');
      await filtrar(['filtro-bicitaxi']);
      expect(titulo(tester), '1 conductor libre cerca');
      // Varios a la vez.
      await filtrar(['filtro-moto']);
      expect(titulo(tester), '2 conductores libres cerca');
      expect(cercania.consultas, 1);
      expect(cercania.fichasPedidas, hasLength(fichas));

      final memoria = await guardado();
      await tester.pumpWidget(const SizedBox());
      await abrir(tester, memoria: memoria);
      expect(find.text('Hasta 2 km'), findsOneWidget);
      expect(titulo(tester), '2 conductores libres cerca');
      // De 2 a 5 km: el carro está a 4.
      await filtrar(['filtro-todos', 'barra-mas', 'barra-mas']);
      expect(titulo(tester), '3 conductores libres cerca');
    });

    testWidgets('si no queda nadie, ofrece ampliar lo justo', (tester) async {
      movil(tester);
      final cercania = tres()
        ..transportes = [tres().transportes[1], tres().transportes[2]];
      await abrir(tester, cercania: cercania, memoria: {'cerca_metros': 500});
      expect(titulo(tester), 'Nadie a menos de 500 m');
      expect(find.textContaining('Hay 2 más lejos'), findsOneWidget);
      expect(clave('cerca-0'), findsNothing);
      expect(find.text('Ver hasta 1 km'), findsOneWidget);
      await tocar(tester, 'ampliar-filtro');
      expect(clave('cerca-0'), findsOneWidget);
      expect(clave('ampliar-filtro'), findsNothing);
      expect(cercania.consultas, 1);
    });

    testWidgets('cada uno lleva debajo cuándo se supo de él; '
        'tocarlo abre su ficha', (tester) async {
      movil(tester);
      final cercania = tres()
        ..transportes = const [
          TransporteEnMapa(
            LatLng(22.4075, -79.964),
            100,
            haceMin: 2,
            ficha: 'f1',
          ),
          TransporteEnMapa(
            LatLng(22.406, -79.9670),
            300,
            tipo: TipoTransporte.bicitaxi,
            haceMin: 7,
          ),
        ];
      await abrir(tester, cercania: cercania, enMapa: true);
      Finder letrero(String t) =>
          find.descendant(of: mapa, matching: find.text(t));
      expect(letrero('hace 2 min'), findsOneWidget);
      expect(letrero('hace 7 min'), findsOneWidget);
      await tester.tap(
        find.descendant(
          of: mapa,
          matching: find.byIcon(TipoTransporte.moto.icono),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Yunior Pérez'), findsOneWidget);
      expect(letrero('hace 2 min'), findsOneWidget);
    });

    testWidgets('en el mapa van en la hoja y quitan marcadores', (
      tester,
    ) async {
      movil(tester);
      await abrir(tester, enMapa: true);
      Finder marcador(TipoTransporte t) =>
          find.descendant(of: mapa, matching: find.byIcon(t.icono));
      expect(marcador(TipoTransporte.bicitaxi), findsOneWidget);
      expect(
        find.descendant(of: mapa, matching: clave('barra-distancia')),
        findsNothing,
      );
      await tocar(tester, 'cerrar-pista');
      await tocar(tester, 'abrir-filtros');
      await tocar(tester, 'filtro-moto');
      expect(marcador(TipoTransporte.bicitaxi), findsNothing);
      expect(marcador(TipoTransporte.moto), findsOneWidget);
    });
  });

  group('la barra', () {
    Future<List<int>> barra(WidgetTester tester) async {
      final pasos = <int>[];
      var paso = 1;
      await tester.pumpWidget(
        MaterialApp(
          theme: Tema.claro,
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, cambiar) => BarraPasos(
                etiqueta: 'Ver hasta',
                textos: const ['500 m', '1 km', '2 km'],
                paso: paso,
                alCambiar: (p) => cambiar(() => pasos.add(paso = p)),
              ),
            ),
          ),
        ),
      );
      return pasos;
    }

    testWidgets('se arrastra o se toca en los botones, sin salirse', (
      tester,
    ) async {
      movil(tester);
      final pasos = await barra(tester);
      await tester.drag(find.byType(Slider), const Offset(400, 0));
      await tester.pumpAndSettle();
      expect(pasos.last, 2);
      final antes = pasos.length;
      await tester.tap(clave('barra-mas'));
      await tester.pump();
      expect(pasos, hasLength(antes));
      await tester.tap(clave('barra-menos'));
      await tester.pump();
      expect(pasos.last, 1);
    });

    testWidgets('para dedo gordo y lector de pantalla', (tester) async {
      movil(tester);
      final semantica = tester.ensureSemantics();
      await barra(tester);
      expect(
        tester.getSize(find.byType(Slider)).height,
        greaterThanOrEqualTo(48),
      );
      for (final b in ['barra-menos', 'barra-mas']) {
        expect(tester.getSize(clave(b)).height, greaterThanOrEqualTo(48));
      }
      final datos = tester.getSemantics(find.byType(Slider)).getSemanticsData();
      expect(datos.label, contains('Ver hasta'));
      expect(datos.value, '1 km');
      semantica.dispose();
    });
  });

  group('la tarjeta y la lista', () {
    testWidgets('la fila lleva al mapa con la ficha, y cerrar devuelve', (
      tester,
    ) async {
      movil(tester);
      await abrir(tester);
      expect(
        find.descendant(
          of: clave('cerca-0'),
          matching: find.text('Yunior Pérez'),
        ),
        findsOneWidget,
      );
      await tocar(tester, 'cerca-0');
      expect(mapa, findsOneWidget);
      expect(clave('transporte-elegido'), findsOneWidget);
      // Los mismos datos que él ve en su vista previa.
      final d = tester.widget<DatosConductor>(find.byType(DatosConductor));
      expect(
        (d.nombre, d.tipo, d.marca, d.color),
        (yunior.nombre, yunior.tipo, yunior.marca, yunior.color),
      );
      expect(find.textContaining('Disponible ahora'), findsOneWidget);
      expect(find.text('1 min'), findsOneWidget);
      expect(find.text('a unos 200 m en línea recta'), findsOneWidget);

      await tocar(tester, 'cerrar-tarjeta');
      expect(
        find.descendant(
          of: clave('fila-marcada'),
          matching: find.text('Yunior Pérez'),
        ),
        findsOneWidget,
      );
      // Lo que prefiere ver al abrir no cambió por tocar una fila.
      expect((await guardado())['inicio_mapa_abierto'], isFalse);
    });

    testWidgets('al abrirla se piden sus números, y solo los suyos', (
      tester,
    ) async {
      movil(tester);
      final conductores = ConductoresFalso()
        ..numerosDe['f1'] = const NumerosFicha(
          telefono: '+53 5 123 4567',
          chapa: 'P123456',
        );
      await abrir(tester, conductores: conductores);
      expect(conductores.veces('numeros'), 0);
      await tocar(tester, 'cerca-0');
      expect(conductores.llamadas.where((l) => l.startsWith('numeros')), [
        'numeros f1',
      ]);
      expect(find.text('P123456'), findsOneWidget);
      expect(clave('boton-llamar'), findsOneWidget);
      // Volver a abrirla enseguida no gasta.
      await tocar(tester, 'cerrar-tarjeta');
      await tocar(tester, 'cerca-0');
      expect(conductores.llamadas.where((l) => l.startsWith('numeros')), [
        'numeros f1',
      ]);
      expect('${await guardado()}', isNot(contains('P123456')));
    });

    testWidgets('sin números o sin red no deja huecos ni rompe la tarjeta', (
      tester,
    ) async {
      movil(tester);
      final conductores = ConductoresFalso()..sinConexion = true;
      await abrir(tester, conductores: conductores);
      await tocar(tester, 'cerca-0');
      expect(clave('numeros-ficha'), findsNothing);
      expect(clave('pedir-a'), findsOneWidget);
      conductores.sinConexion = false;
      await tocar(tester, 'reintentar-numeros');
      expect(clave('reintentar-numeros'), findsNothing);
      expect(clave('numeros-ficha'), findsNothing);
    });

    testWidgets('tocar un marcador marca su fila', (tester) async {
      movil(tester);
      await abrir(tester, enMapa: true);
      await tester.tap(
        find.descendant(
          of: mapa,
          matching: find.byIcon(TipoTransporte.bicitaxi.icono),
        ),
      );
      await tester.pumpAndSettle();
      expect(clave('para-todos'), findsOneWidget);
      await tocar(tester, 'ver-en-lista');
      expect(
        find.descendant(
          of: clave('fila-marcada'),
          matching: find.byIcon(TipoTransporte.bicitaxi.icono),
        ),
        findsOneWidget,
      );
    });

    testWidgets('las fichas solo se piden cuando se van a ver', (tester) async {
      movil(tester);
      final cercania = tres();
      await abrir(tester, enMapa: true, cercania: cercania);
      expect(cercania.fichasPedidas, isEmpty);
      await tester.tap(
        find.descendant(
          of: mapa,
          matching: find.byIcon(TipoTransporte.moto.icono),
        ),
      );
      await tester.pumpAndSettle();
      expect(cercania.fichasPedidas, [
        ['f1'],
      ]);
      expect(find.text('Yunior Pérez'), findsOneWidget);
      await tocar(tester, 'ver-en-lista');
      expect(cercania.fichasPedidas, hasLength(1));
    });

    testWidgets('pasada media hora va atenuado y lo dice', (tester) async {
      movil(tester);
      final cercania = tres();
      await abrir(tester, enMapa: true, cercania: cercania);
      expect(
        find.descendant(of: mapa, matching: find.byIcon(Icons.schedule)),
        findsNothing,
      );
      // Con red se pondría al día sola.
      cercania.sinRed = true;
      await tester.pump(const Duration(minutes: 45));
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: mapa, matching: find.byIcon(Icons.schedule)),
        findsWidgets,
      );
      await tester.tap(
        find.descendant(
          of: mapa,
          matching: find.byIcon(TipoTransporte.moto.icono),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Visto hace rato (45 min)'), findsOneWidget);
      expect(find.textContaining('Disponible ahora'), findsNothing);
    });
  });

  group('desde fuera', () {
    Future<void> elegir(WidgetTester tester, Ficha f) async {
      ProviderScope.containerOf(
        tester.element(find.byType(ClienteInicio, skipOffstage: false)),
      ).read(conductorElegidoProvider.notifier).abrir(f);
      await tester.pumpAndSettle();
    }

    testWidgets('pasa al inicio y abre su tarjeta sin pedir la ficha', (
      tester,
    ) async {
      movil(tester);
      final cercania = tres();
      await abrir(tester, enMapa: true, cercania: cercania);
      await tocar(tester, 'destino-2');
      await elegir(tester, yunior);
      expect(clave('tarjeta-transporte').hitTestable(), findsOneWidget);
      expect(clave('transporte-elegido'), findsOneWidget);
      expect(find.text('Yunior Pérez'), findsOneWidget);
      expect(cercania.fichasPedidas, isEmpty);
    });

    testWidgets('si no se sabe dónde está, también, y lo dice', (tester) async {
      movil(tester);
      await abrir(tester);
      await elegir(
        tester,
        const Ficha(id: 'f9', nombre: 'Ana Díaz', tipo: TipoTransporte.auto),
      );
      expect(find.text('Ana Díaz'), findsOneWidget);
      expect(find.text('No disponible ahora'), findsOneWidget);
      expect(find.textContaining('Ahora no sale entre'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(clave('tarjeta-transporte'), findsNothing);
      expect(clave('cerca-0'), findsOneWidget);
    });
  });

  group('sin conexión', () {
    testWidgets('sigue todo, dice desde cuándo y al volver consulta una vez', (
      tester,
    ) async {
      movil(tester);
      await abrir(tester);
      final memoria = await guardado();
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(minutes: 5));

      final red = AvisoRedFalso();
      final cercania = tres()..sinRed = true;
      await abrir(tester, cercania: cercania, red: red, memoria: memoria);
      expect(titulo(tester), startsWith('Sin conexión desde'));
      expect(find.text('Yunior Pérez'), findsOneWidget);
      expect(red.escuchando, isTrue);

      cercania.sinRed = false;
      red
        ..avisar()
        ..avisar();
      await tester.pump();
      await tester.pump(const Duration(seconds: 21));
      await tester.pumpAndSettle();
      expect(cercania.consultas, 2);
      expect(titulo(tester), '3 conductores libres cerca');
      expect(red.escuchando, isFalse);
    });

    testWidgets('con red no se vigila nada', (tester) async {
      movil(tester);
      final red = AvisoRedFalso();
      await abrir(tester, red: red);
      expect(red.escuchando, isFalse);
    });

    testWidgets('en segundo plano deja de vigilar', (tester) async {
      movil(tester);
      final red = AvisoRedFalso();
      await abrir(tester, cercania: tres()..sinRed = true, red: red);
      [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
      ].forEach(tester.binding.handleAppLifecycleStateChanged);
      await tester.pump();
      expect(red.escuchando, isFalse);
      [
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ].forEach(tester.binding.handleAppLifecycleStateChanged);
      await tester.pumpAndSettle();
      expect(red.escuchando, isTrue);
    });
  });

  for (final (ancho, alto, escala, oscuro) in [
    (360.0, 640.0, 1.4, false),
    (360.0, 780.0, 2.0, true),
    (780.0, 360.0, 1.4, true),
  ]) {
    testWidgets(
      'cabe en ${ancho.round()} × ${alto.round()}, letra ${(escala * 100).round()} %, ${oscuro ? 'oscuro' : 'claro'}',
      (tester) async {
        movil(tester, ancho: ancho, alto: alto);
        tester.platformDispatcher.platformBrightnessTestValue = oscuro
            ? Brightness.dark
            : Brightness.light;
        addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
        await abrir(tester, escala: escala);
        expect(tester.takeException(), isNull);
        await tocar(tester, 'filtro-distancia');
        await tocar(tester, 'barra-menos');
        expect(tester.takeException(), isNull);
        await tocar(tester, 'ver-filtrados');
        await tocar(tester, 'cerca-0');
        expect(tester.takeException(), isNull);
        expect(clave('tarjeta-transporte'), findsOneWidget);
        await tocar(tester, 'ver-en-lista');
        expect(tester.takeException(), isNull);
      },
    );
  }
}
