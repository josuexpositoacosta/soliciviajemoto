import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:maplibre/maplibre.dart' as ml;
import 'package:soliciviajemoto/core/mapa/archivo_mapa.dart';
import 'package:soliciviajemoto/core/mapa/mapa_cuba.dart';
import 'package:soliciviajemoto/core/mapa/motor_mapa.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';

import 'falsos.dart';

const santiago = LatLng(20.0217, -75.8294);

/// Los sitios de `tool/mapa/referencias.mjs`.
Iterable<Map<String, dynamic>> referencias() =>
    ((jsonDecode(File('assets/mapa/referencias.json').readAsStringSync())
                as Map)['features']
            as List)
        .map((f) => (f as Map)['properties'] as Map<String, dynamic>);

void main() {
  late DatosMotor motor;
  late List<LatLng> movidos;

  Future<void> abrir(
    WidgetTester tester, {
    ArchivoMapa? archivo,
    ThemeData? tema,
    double letra = 1,
    MapaCuba? mapa,
    VoidCallback? antes,
  }) async {
    movidos = [];
    // Leer los estilos es trabajo de verdad con archivos: va fuera del reloj de la prueba.
    await tester.runAsync(() async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            archivoMapaProvider.overrideWithValue(
              archivo ?? ArchivoMapaFalso(),
            ),
            motorMapaProvider.overrideWithValue((d) {
              motor = d;
              // Lo que se pida mientras el motor arranca.
              antes?.call();
              d.alCrear((p, z) => movidos.add(p));
              return Stack(children: [for (final m in d.marcadores) m.hijo]);
            }),
          ],
          child: MaterialApp(
            theme: tema ?? Tema.claro,
            home: MediaQuery(
              data: MediaQueryData(textScaler: TextScaler.linear(letra)),
              child: Scaffold(body: mapa ?? const MapaCuba(centro: santiago)),
            ),
          ),
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pumpAndSettle();
  }

  Map<String, dynamic> estilo() =>
      jsonDecode(motor.estilo) as Map<String, dynamic>;

  testWidgets('dibuja el mapa del teléfono, sin internet y con atribución', (
    tester,
  ) async {
    final archivo = ArchivoMapaFalso();
    await abrir(tester, archivo: archivo);
    expect(motor.centro, santiago);
    expect(motor.zoom, 16);
    expect(motor.estilo, contains('pmtiles://asset://mapa/cuba.pmtiles'));
    expect(motor.estilo, isNot(contains('http')));
    expect(find.text('© OpenStreetMap'), findsOneWidget);
    expect(archivo.guardados, 1);
  });

  testWidgets('usa el estilo del tema', (tester) async {
    await abrir(tester, tema: Tema.oscuro);
    expect(estilo()['name'], 'Cuba oscuro');
    await abrir(tester);
    expect(estilo()['name'], 'Cuba claro');
  });

  testWidgets('los nombres crecen la mitad que la letra del teléfono', (
    tester,
  ) async {
    Object? tamano() {
      final capa = (estilo()['layers'] as List)
          .cast<Map<String, dynamic>>()
          .firstWhere((c) => c['id'] == 'water_label_lakes');
      return (capa['layout'] as Map)['text-size'];
    }

    await abrir(tester);
    expect(tamano(), 12);
    await abrir(tester, letra: 1.4);
    expect(tamano(), closeTo(14.4, 0.01));
    await abrir(tester, letra: 3);
    expect(tamano(), 18, reason: 'nunca más de la mitad más');
    await abrir(tester, letra: 0.9);
    expect(tamano(), closeTo(10.8, 0.01));
    expect(motor.estilo, isNot(contains('LETRA')));
  });

  testWidgets('avisa de toques y arrastres, y se mueve desde fuera', (
    tester,
  ) async {
    final control = ControlMapa();
    final avisos = <String>[];
    await abrir(
      tester,
      mapa: MapaCuba(
        centro: santiago,
        control: control,
        marcadores: const [MarcadorMapa(punto: santiago, hijo: Text('moto'))],
        alTocar: (p, {sitio}) =>
            avisos.add('toque ${p.latitude} ${sitio?.nombre}'),
        alMover: (p, {required conGesto}) =>
            avisos.add('${conGesto ? 'gesto' : 'app'} ${p.latitude}'),
        alParar: (p) => avisos.add('parado ${p.latitude}'),
      ),
    );
    expect(find.text('moto'), findsOneWidget);
    expect(control.centro, santiago);
    motor
      ..alTocar(const LatLng(20, -75))
      ..alTocar(
        const LatLng(20, -75),
        sitio: const SitioDibujado(nombre: 'Hospital', punto: santiago),
      );
    motor.alMover(const LatLng(21, -76), 17, conGesto: true);
    motor.alParar();
    expect(avisos, [
      'toque 20.0 null',
      'toque 20.0 Hospital',
      'gesto 21.0',
      'parado 21.0',
    ]);
    expect(control.zoom, 17);
    control.mover(const LatLng(23.1, -82.4));
    expect(movidos, [const LatLng(23.1, -82.4)]);
  });

  testWidgets('va al sitio pedido antes de que el motor esté listo', (
    tester,
  ) async {
    final control = ControlMapa();
    await abrir(
      tester,
      mapa: MapaCuba(centro: santiago, control: control),
      antes: () => control.mover(const LatLng(23.1, -82.4), zoom: 17),
    );
    expect(movidos.toSet(), {const LatLng(23.1, -82.4)});
    expect(control.zoom, 17);
  });

  testWidgets('al reconstruirse, el motor recibe el mismo estilo y el mismo '
      'punto de partida', (tester) async {
    await abrir(tester);
    final primero = motor;
    // Salir de Cuba y volver reconstruye el mapa dos veces.
    for (final sitio in const [LatLng(40.4, -3.7), LatLng(23.1, -82.4)]) {
      final antes = motor;
      motor.alMover(sitio, 12, conGesto: true);
      await tester.pump();
      expect(motor, isNot(same(antes)), reason: 'se reconstruyó');
      expect(motor.estilo, same(primero.estilo));
      expect(motor.centro, santiago);
      expect(motor.zoom, 16);
    }
  });

  testWidgets('fuera de Cuba lo dice, y deja de decirlo al volver', (
    tester,
  ) async {
    await abrir(tester, mapa: const MapaCuba(centro: LatLng(40.4, -3.7)));
    final aviso = find.byKey(const Key('fuera-de-cuba'));
    expect(aviso, findsOneWidget);
    motor.alMover(santiago, 16, conGesto: true);
    await tester.pump();
    expect(aviso, findsNothing);
  });

  testWidgets('el pin del centro solo sale si hay mapa', (tester) async {
    const mapa = MapaCuba(centro: santiago, enCentro: Text('pin'));
    await abrir(tester, mapa: mapa);
    expect(find.text('pin'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await abrir(tester, mapa: mapa, archivo: ArchivoMapaFalso(url: null));
    expect(find.text('pin'), findsNothing);
  });

  testWidgets('sin mapa lo dice con claridad, también con letra grande', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(320, 240)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await abrir(tester, archivo: ArchivoMapaFalso(url: null), letra: 2);
    expect(find.byKey(const Key('sin-mapa')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  String hex(Color c) =>
      '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';

  /// Colores «#rrggbb» de un valor del estilo, que puede ser una expresión.
  List<Color> colores(Object? valor) => [
    for (final m in RegExp('#([0-9a-f]{6})').allMatches(jsonEncode(valor)))
      Color(0xFF000000 | int.parse(m[1]!, radix: 16)),
  ];

  for (final (nombre, p, escudo) in [
    ('claro', Paleta.clara, Colores.blanco),
    ('oscuro', Paleta.oscura, const Color(0xFF000000)),
  ]) {
    test('todos los nombres del mapa $nombre se leen (4,5:1)', () {
      final texto = File('assets/mapa/$nombre.json').readAsStringSync();
      final capas = ((jsonDecode(texto) as Map)['layers'] as List)
          .cast<Map<String, dynamic>>();
      final vias = [
        for (final c in capas)
          if (RegExp(r'^roads_(minor|major|highway|link|other)$')
              .hasMatch(c['id'] as String))
            ...colores((c['paint'] as Map)['line-color']),
      ];
      expect(vias.length, greaterThanOrEqualTo(5));
      final vistas = <String>{};
      for (final c in capas) {
        final id = c['id'] as String;
        if (c['type'] != 'symbol') continue;
        if ((c['layout'] as Map)['text-field'] == null) continue;
        vistas.add(id);
        final pinta = c['paint'] as Map;
        final letras = colores(pinta['text-color']);
        final halo = colores(pinta['text-halo-color']);
        expect(letras, isNotEmpty, reason: id);
        // Sin halo solo va el número de carretera, que lleva su propio escudo.
        if (id != 'roads_shields') expect(halo, isNotEmpty, reason: id);
        final fondos = switch (id) {
          'roads_shields' => [escudo],
          _ when id.startsWith('water_') => [...halo, p.agua],
          _ when id.startsWith('roads_') => [...halo, ...vias, p.manzana],
          _ => [...halo, p.manzana],
        };
        for (final l in letras) {
          for (final f in fondos) {
            expect(
              contraste(l, f),
              greaterThanOrEqualTo(4.5),
              reason: '$id: letra ${hex(l)} sobre ${hex(f)}',
            );
          }
        }
      }
      expect(
        vistas,
        containsAll([
          'roads_labels_minor',
          'roads_labels_major',
          'roads_shields',
          'places_subplace',
          'pois',
          'referencias',
          'places_ciudad',
        ]),
      );
      // Con el mapa a su zoom de inicio (15 en MapLibre), las calles ya llevan nombre.
      final calles = capas.firstWhere((c) => c['id'] == 'roads_labels_minor');
      expect(calles['minzoom'], lessThan(MapaCuba.zoomInicial - 1));
    });

    test('los dibujos de los sitios existen en el mapa $nombre', () {
      final texto = File('assets/mapa/$nombre.json').readAsStringSync();
      final estilo = jsonDecode(texto) as Map<String, dynamic>;
      final base = (estilo['sprite'] as String).replaceFirst('asset://', '');
      final dibujos =
          (jsonDecode(File('$base.json').readAsStringSync()) as Map).keys;
      final capas = (estilo['layers'] as List).cast<Map<String, dynamic>>();
      final pois = capas.firstWhere((c) => c['id'] == 'pois');
      // ["match", ["get", "kind"], [tipos], dibujo, …, dibujo del resto]
      final imagen = (pois['layout'] as Map)['icon-image'] as List;
      final propios = {
        for (var i = 3; i < imagen.length; i += 2) imagen[i] as String,
        imagen.last as String,
      };
      expect(propios, containsAll(['parque', 'farmacia', 'iglesia', 'hotel']));
      expect(dibujos, containsAll(propios));
      expect(
        dibujos,
        containsAll({for (final r in referencias()) r['icono']! as String}),
      );
    });

    test('en el mapa $nombre ningún nombre ni icono pisa a otro', () {
      final texto = File('assets/mapa/$nombre.json').readAsStringSync();
      for (final c
          in ((jsonDecode(texto) as Map)['layers'] as List)
              .cast<Map<String, dynamic>>()) {
        if (c['type'] != 'symbol') continue;
        final l = c['layout'] as Map;
        for (final clave in const [
          'text-allow-overlap',
          'text-ignore-placement',
          'icon-allow-overlap',
          'icon-ignore-placement',
        ]) {
          expect(l[clave] ?? false, isFalse, reason: '${c['id']}: $clave');
        }
        expect(l['text-overlap'] ?? 'never', 'never', reason: '${c['id']}');
        expect(l['icon-overlap'] ?? 'never', 'never', reason: '${c['id']}');
      }
    });
  }

  test(
    'las letras de las referencias van en la app, y las mismas series en las '
    'tres',
    () {
      Set<String> series(String tipo) => {
        for (final f in Directory('assets/mapa/letras/$tipo').listSync())
          f.uri.pathSegments.last,
      };
      final normal = series('NotoSans-Regular');
      expect(series('NotoSans-Medium'), normal);
      expect(series('NotoSans-Italic'), normal);
      for (final r in referencias()) {
        for (final n in [r['corto'], r['name']].whereType<String>()) {
          for (final u in n.codeUnits) {
            final s = u ~/ 256 * 256;
            expect(normal, contains('$s-${s + 255}.pbf'), reason: n);
          }
        }
      }
    },
  );

  group('al tocar un sitio', () {
    ml.RenderedFeature sitio(
      double lat,
      Map<String, Object?> p, {
      ml.Geometry? forma,
    }) => ml.RenderedFeature(
      id: null,
      properties: p,
      geometry: forma ?? ml.Point(ml.Geographic(lon: -79.96, lat: lat)),
    );
    const dedo = LatLng(22.4, -79.96);

    test('gana el más próximo, con su nombre entero', () {
      final s = sitioTocado([
        sitio(22.41, {'name': 'Lejos'}),
        sitio(22.4001, {
          'corto': 'Hospital Milián',
          'name': 'Hospital Provincial Arnaldo Milián Castro',
        }),
        sitio(22.4, {'kind': 'park'}),
      ], dedo);
      expect(s?.nombre, 'Hospital Provincial Arnaldo Milián Castro');
      expect(s?.punto, const LatLng(22.4001, -79.96));
      expect(
        sitioTocado([
          sitio(22.4, {'corto': 'PNR'}),
        ], dedo)?.nombre,
        'PNR',
      );
    });

    test('sin sitios, o sin nombre, ninguno', () {
      expect(sitioTocado(const [], dedo), isNull);
      expect(sitioTocado([sitio(22.4, {})], dedo), isNull);
    });
  });

  test('los estilos usan los colores del tema y solo archivos que existen', () {
    for (final (nombre, p) in [
      ('claro', Paleta.clara),
      ('oscuro', Paleta.oscura),
    ]) {
      final texto = File('assets/mapa/$nombre.json').readAsStringSync();
      for (final c in [p.agua, p.parque, p.via, p.manzana, p.mapa, p.texto]) {
        expect(
          texto,
          contains(hex(c)),
          reason: 'repite tool/mapa/estilo.mjs ($nombre)',
        );
      }
      expect(texto, isNot(contains('http')));
      final sprite = (jsonDecode(texto) as Map)['sprite'] as String;
      final base = sprite.replaceFirst('asset://', '');
      for (final fin in ['.json', '.png', '@2x.json', '@2x.png']) {
        expect(File('$base$fin').existsSync(), isTrue);
      }
      for (final m in RegExp('NotoSans-[A-Za-z]+').allMatches(texto)) {
        expect(
          File('assets/mapa/letras/${m[0]}/0-255.pbf').existsSync(),
          isTrue,
        );
      }
    }
  });
}
