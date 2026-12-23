import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soliciviajemoto/core/mapa/archivo_mapa.dart';
import 'package:soliciviajemoto/core/red/apertura.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/features/actualizar/actualizar_control.dart';
import 'package:soliciviajemoto/features/actualizar/actualizar_pantalla.dart';
import 'package:soliciviajemoto/features/actualizar/indice.dart';
import 'package:soliciviajemoto/features/actualizar/parche.dart';
import 'package:soliciviajemoto/features/actualizar/pasar_app.dart';
import 'package:soliciviajemoto/features/actualizar/telefono_actualizar.dart';
import 'package:soliciviajemoto/features/actualizar/textos.dart';
import 'package:soliciviajemoto/features/actualizar/version_app.dart';
import 'package:soliciviajemoto/features/licencia/licencia.dart';
import 'package:soliciviajemoto/features/pedidos/pedido.dart';
import 'package:soliciviajemoto/features/pedidos/pedidos_repositorio.dart';

import 'falsos.dart';
import 'inicio_test.dart' show conductor;
import 'licencia_con_viaje_test.dart' show caja, delCliente;
import 'pedidos_falso.dart';

Finder clave(String c) => find.byKey(Key(c));

final _enlaces = [
  Uri.parse('https://uno.test/indice.json'),
  Uri.parse('https://apklis.test/app'),
];
final nueva = AvisoVersion(ultima: '0.4.0', enlaces: _enlaces);
final conPlazo = AvisoVersion(
  ultima: '0.4.0',
  minima: '0.3.0',
  plazo: DateTime.utc(2030, 1, 10, 17),
  enlaces: _enlaces,
);
final obligatoria = AvisoVersion(
  ultima: '0.4.0',
  minima: '0.3.0',
  enlaces: _enlaces,
);

/// La pantalla en un estado fijo.
class _Quieto extends ActualizarControl {
  new(this.fijo);

  final EstadoActualizar fijo;
  final tocado = <String>[];

  @override
  EstadoActualizar build() => fijo;
  @override
  Future<void> mirar() async {}
  @override
  Future<void> bajar() async => tocado.add('bajar');
  @override
  Future<void> instalar() async => tocado.add('instalar');
  @override
  void parar() => tocado.add('parar');
}

/// Sin sitio para guardar el mapa.
class _MapaLleno extends ArchivoMapa {
  @override
  Future<ResultadoCopia> guardar() async => ResultadoCopia.sinEspacio;
}

/// Android dice que la armada con el mapa no es la nuestra.
class _TelefonoRechaza implements TelefonoActualizar {
  final pedidas = <ApkParaPasar>[];

  @override
  Future<Pase> pasar(ApkParaPasar cual) async {
    pedidas.add(cual);
    return Pase.rechazada;
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

const _sinRed = PedidoFallido(MotivoFallo.sinRed, 'Sin conexión');

const _huella = Huella(
  45000000,
  'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
);

PlanActualizar plan({bool parche = true}) => PlanActualizar(
  version: '0.4.0',
  apk: _huella,
  esParche: parche,
  principal: Bajable('x.svmp', Huella(parche ? 2460000 : 24100000, 'a')),
);

void main() {
  test('versiones por números, como el servidor', () {
    expect(compararVersiones('0.10', '0.9'), 1);
    expect(compararVersiones('v1.2.0+5', '1.2'), 0);
    expect(compararVersiones('1.2.3', '1.2.4-beta'), -1);
    for (final mala in ['', 'x', '1..2', '1.2.3.4.5', '1.2\n3']) {
      expect(compararVersiones(mala, '1'), isNull, reason: mala);
    }
  });

  test('los tres niveles', () {
    final antes = DateTime.utc(2030);
    final despues = DateTime.utc(2030, 1, 10, 17);
    expect(nueva.nivel('0.3.0', antes), NivelVersion.nueva);
    expect(nueva.nivel('0.4.0', antes), isNull);
    expect(conPlazo.nivel('0.2.0', antes), NivelVersion.conPlazo);
    expect(conPlazo.nivel('0.2.0', despues), NivelVersion.obligatoria);
    expect(conPlazo.nivel('0.3.0', despues), NivelVersion.nueva);
    expect(obligatoria.nivel('0.2.0', antes), NivelVersion.obligatoria);
  });

  test('del servidor solo se aceptan enlaces https, y se guarda igual', () {
    final a = AvisoVersion.desde({
      'ultima': '0.4.0',
      'plazo': '2027-01-10T05:00:00+00:00',
      'minima': '0.3.0',
      'enlaces': [
        'http://uno.test/indice.json',
        'https://u:p@uno.test/indice.json',
        'https://uno.test/indice.json',
        'https://apklis.test/app',
        7,
      ],
    })!;
    // El quinto ya no se mira: son 4 como mucho.
    expect(a.indices, [Uri.parse('https://uno.test/indice.json')]);
    expect(a.paginas, [Uri.parse('https://apklis.test/app')]);
    expect(AvisoVersion.desde(a.aMapa())!.aMapa(), a.aMapa());
    for (final malo in <Object?>[
      null,
      7,
      <String, dynamic>{},
      <String, dynamic>{'ultima': 'x'},
    ]) {
      expect(AvisoVersion.desde(malo), isNull);
    }
  });

  test('sale de abrir_app, sin otra consulta', () async {
    var llamadas = 0;
    final r = VersionDeApertura(
      Apertura(
        pedir: () async {
          llamadas++;
          return {
            'perfil': <String, dynamic>{},
            'version': {'ultima': '0.4.0'},
          };
        },
      ),
    );
    expect((await r.leer('u1'))!.datos!.ultima, '0.4.0');
    expect(llamadas, 1);
    // Sin el objeto no hay nada que avisar; si no se pudo preguntar, no se sabe.
    final nada = VersionDeApertura(
      Apertura(pedir: () async => {'perfil': <String, dynamic>{}}),
    );
    expect(await nada.leer('u1'), (datos: null));
    final vieja = VersionDeApertura(Apertura(pedir: () async => null));
    expect(await vieja.leer('u1'), isNull);
  });

  test('los pesos se leen', () {
    expect(pesoTexto(784295), '785 KB');
    expect(pesoTexto(2460000), '2,5 MB');
    expect(pesoTexto(182775692), '183 MB');
  });

  group('el aviso en el inicio', () {
    Future<void> abrir(
      WidgetTester tester,
      VersionFalsa version, {
      Map<String, Object> memoria = const {},
      double escala = 1,
      bool conViaje = false,
      LicenciaFalsa? licencia,
    }) => arrancar(
      tester,
      AuthFalso(conSesion: AuthFalso.yunior),
      version: version,
      memoria: memoria,
      escalaTexto: escala,
      licencia: licencia,
      pedidos: conViaje ? delCliente(tester) : null,
    );

    testWidgets('sin versión nueva no hay nada', (tester) async {
      movil(tester);
      await abrir(tester, VersionFalsa());
      expect(clave('aviso-version'), findsNothing);
    });

    testWidgets('los textos de cada nivel, con botón para el lector', (
      tester,
    ) async {
      final lector = tester.ensureSemantics();
      for (final (aviso, texto) in [
        (nueva, 'Hay una versión nueva'),
        (conPlazo, 'Actualiza antes del 10 de enero'),
        (obligatoria, 'Hay que actualizar la app'),
      ]) {
        movil(tester);
        await abrir(tester, VersionFalsa(aviso));
        expect(find.text(texto), findsOneWidget);
        expect(
          tester.getSemantics(clave('aviso-version')),
          isSemantics(label: texto, isButton: true, hasTapAction: true),
        );
        await tester.pumpWidget(const SizedBox());
      }
      lector.dispose();
    });

    testWidgets('sin red vale lo último que se supo, y se quita al saberse', (
      tester,
    ) async {
      movil(tester);
      await abrir(tester, VersionFalsa(nueva));
      final memoria = await guardado();
      await tester.pumpWidget(const SizedBox());
      await abrir(tester, VersionFalsa(null, false), memoria: memoria);
      expect(clave('aviso-version'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await abrir(tester, VersionFalsa(), memoria: memoria);
      expect(clave('aviso-version'), findsNothing);
      expect((await guardado()).keys, isNot(contains('copia.version')));
    });

    testWidgets('con un viaje acordado no sale', (tester) async {
      movil(tester);
      await abrir(tester, VersionFalsa(obligatoria), conViaje: true);
      expect(clave('pedido-en-curso'), findsOneWidget);
      expect(clave('aviso-version'), findsNothing);
    });

    testWidgets('en el perfil también', (tester) async {
      movil(tester);
      await abrir(tester, VersionFalsa(nueva));
      await tester.tap(clave('destino-2'));
      await tester.pumpAndSettle();
      expect(clave('boton-actualizar'), findsOneWidget);
      expect(clave('boton-pasar-app'), findsOneWidget);
    });

    testWidgets('en pausa por la versión, lo primero es actualizar', (
      tester,
    ) async {
      movil(tester);
      await abrir(
        tester,
        VersionFalsa(obligatoria),
        licencia: LicenciaFalsa(
          const Licencia(
            estado: EstadoLicencia.desactivada,
            tipo: TipoLicencia.prueba,
            dias: 10,
          ),
        ),
      );
      expect(clave('titulo-licencia'), findsOneWidget);
      expect(clave('boton-actualizar'), findsOneWidget);
    });

    for (final escala in [1.4, 2.0]) {
      testWidgets('cabe a 360 dp con letra al ${(escala * 100).round()} %', (
        tester,
      ) async {
        movil(tester);
        await abrir(tester, VersionFalsa(conPlazo), escala: escala);
        expect(tester.takeException(), isNull);
        expect(clave('aviso-version'), findsOneWidget);
      });
    }
  });

  group('si hay viaje', () {
    Future<bool?> otraVez(WidgetTester tester) async {
      final c = caja(tester);
      await c.read(mirarViajeProvider)();
      await tester.pumpAndSettle();
      return c.read(enViajeProvider);
    }

    testWidgets('el cliente: con un fallo no se sabe, no es que no', (
      tester,
    ) async {
      movil(tester);
      final pedidos = delCliente(tester)..fallos['enCurso'] = [_sinRed];
      await arrancar(
        tester,
        AuthFalso(conSesion: AuthFalso.yunior),
        pedidos: pedidos,
      );
      expect(caja(tester).read(enViajeProvider), isNull);
      expect(await otraVez(tester), isTrue);
    });

    testWidgets('el cliente sin nada pedido: se sabe que no', (tester) async {
      movil(tester);
      await arrancar(tester, AuthFalso(conSesion: AuthFalso.yunior));
      expect(caja(tester).read(enViajeProvider), isFalse);
    });

    testWidgets('un pedido abierto sin comprobar pudo aceptarse', (
      tester,
    ) async {
      movil(tester);
      final pedidos = delCliente(tester);
      final acordada = pedidos.solicitudes['s1']!;
      pedidos.solicitudes['s1'] = acordada.conEstado(EstadoSolicitud.abierta);
      await arrancar(
        tester,
        AuthFalso(conSesion: AuthFalso.yunior),
        pedidos: pedidos,
      );
      final memoria = await guardado();
      await tester.pumpWidget(const SizedBox());

      pedidos
        ..solicitudes['s1'] = acordada
        ..fallos['enCurso'] = [_sinRed];
      await arrancar(
        tester,
        AuthFalso(conSesion: AuthFalso.yunior),
        pedidos: pedidos,
        memoria: memoria,
      );
      expect(caja(tester).read(enViajeProvider), isNull);
      expect(await otraVez(tester), isTrue);
    });

    testWidgets('el conductor: hasta que contesta el servidor no se sabe', (
      tester,
    ) async {
      movil(tester);
      final pedidos = PedidosFalso()
        ..fallos['viajes'] = [_sinRed, _sinRed, _sinRed];
      await arrancar(
        tester,
        AuthFalso(conSesion: AuthFalso.yunior),
        perfil: conductor(),
        pedidos: pedidos,
      );
      expect(caja(tester).read(enViajeProvider), isNull);
      pedidos.fallos.clear();
      expect(await otraVez(tester), isFalse);
    });
  });

  group('la pantalla', () {
    Future<_Quieto> abrir(
      WidgetTester tester,
      EstadoActualizar estado, {
      double escala = 1,
      AvisoVersion? aviso,
      Widget pantalla = const ActualizarPantalla(),
      AppParaPasar? pasar,
      ArchivoMapa? mapa,
      TelefonoActualizar? telefono,
    }) async {
      movil(tester, alto: 640);
      sinAnimaciones(tester);
      final control = _Quieto(estado);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            actualizarProvider.overrideWith(() => control),
            avisoVersionProvider.overrideWith(() => _Fijo(aviso ?? nueva)),
            versionInstaladaProvider.overrideWith((ref) => '0.1.0'),
            if (pasar != null)
              appParaPasarProvider.overrideWith((ref) async => pasar),
            if (mapa != null) archivoMapaProvider.overrideWithValue(mapa),
            if (telefono != null)
              telefonoActualizarProvider.overrideWithValue(telefono),
          ],
          child: MaterialApp(
            theme: Tema.claro,
            home: Builder(
              builder: (context) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: TextScaler.linear(escala)),
                child: pantalla,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      return control;
    }

    testWidgets('dice el peso antes y solo baja al tocar', (tester) async {
      final c = await abrir(
        tester,
        EstadoActualizar(PasoActualizar.elegir, plan: plan()),
      );
      expect(find.text('2,5 MB'), findsOneWidget);
      expect(find.text('Bajar 2,5 MB'), findsOneWidget);
      expect(c.tocado, isEmpty);
      await tester.tap(clave('bajar-version'));
      expect(c.tocado, ['bajar']);
    });

    testWidgets('sin parche explica que es la entera, sin el mapa', (
      tester,
    ) async {
      await abrir(
        tester,
        EstadoActualizar(
          PasoActualizar.elegir,
          plan: plan(parche: false),
          fallo: FalloActualizar.parche,
        ),
      );
      expect(find.text('Bajar 24 MB'), findsOneWidget);
      expect(
        find.textContaining('es la app entera, sin el mapa'),
        findsOneWidget,
      );
    });

    testWidgets('a medias dice cuánto falta', (tester) async {
      await abrir(
        tester,
        EstadoActualizar(
          PasoActualizar.elegir,
          plan: plan(),
          hecho: 1230000,
          fallo: FalloActualizar.red,
        ),
      );
      expect(find.text('Seguir: faltan 1,2 MB'), findsOneWidget);
    });

    testWidgets('si ningún enlace sirve, queda la página', (tester) async {
      await abrir(
        tester,
        const EstadoActualizar(
          PasoActualizar.sinSaber,
          fallo: FalloActualizar.enlaces,
        ),
      );
      expect(clave('abrir-pagina'), findsOneWidget);
      expect(clave('mirar-otra-vez'), findsOneWidget);
    });

    testWidgets('la página no se abre si el mapa no queda a salvo', (
      tester,
    ) async {
      await abrir(
        tester,
        const EstadoActualizar(
          PasoActualizar.sinSaber,
          fallo: FalloActualizar.enlaces,
        ),
        mapa: _MapaLleno(),
      );
      await tester.tap(clave('abrir-pagina'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Falta espacio para guardar'), findsOneWidget);
      // Ni siquiera se intentó: eso daría otro aviso.
      expect(find.text('No se pudo abrir la página.'), findsNothing);
    });

    testWidgets('con un Android viejo lo dice y no manda a la página', (
      tester,
    ) async {
      await abrir(
        tester,
        const EstadoActualizar(
          PasoActualizar.sinSaber,
          fallo: FalloActualizar.android,
        ),
      );
      expect(find.textContaining('un Android más nuevo'), findsOneWidget);
      expect(clave('abrir-pagina'), findsNothing);
    });

    testWidgets('la armada que no es la nuestra no se pasa, y se dice', (
      tester,
    ) async {
      final carpeta = Directory.systemTemp.createTempSync('pasar');
      addTearDown(() => carpeta.deleteSync(recursive: true));
      File('${carpeta.path}/${TelefonoActualizar.apkConMapa}')
          .writeAsBytesSync([1, 2, 3]);
      final telefono = _TelefonoRechaza();
      await abrir(
        tester,
        const EstadoActualizar(PasoActualizar.mirando),
        pantalla: const PasarAppPantalla(),
        telefono: telefono,
        pasar: AppParaPasar(
          instalada: 50000000,
          // Mide lo justo: aun así Android la comprueba.
          conMapa: const Huella(3, 'a'),
          parche: '${carpeta.path}/con-mapa-0.1.0.svmp',
          mapa: '${carpeta.path}/mapa',
          carpeta: carpeta.path,
          apk: '${carpeta.path}/apk',
        ),
      );
      await tester.tap(clave('pasar-con-mapa'));
      await tester.pumpAndSettle();
      expect(telefono.pedidas, [ApkParaPasar.conMapa]);
      expect(find.textContaining('no es la app original'), findsOneWidget);
    });

    testWidgets('el lector oye el avance y los botones miden 48', (
      tester,
    ) async {
      final lector = tester.ensureSemantics();
      await abrir(
        tester,
        EstadoActualizar(PasoActualizar.bajando, plan: plan(), hecho: 1230000),
      );
      expect(
        find.bySemanticsLabel('Llevas 1,2 MB de 2,5 MB, 50 por ciento'),
        findsOneWidget,
      );
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      lector.dispose();
    });

    final estados = [
      const EstadoActualizar(PasoActualizar.mirando),
      const EstadoActualizar(PasoActualizar.tienda),
      EstadoActualizar(PasoActualizar.bajando, plan: plan(), hecho: 5),
      EstadoActualizar(PasoActualizar.armando, plan: plan(), hecho: 5),
      for (final f in FalloActualizar.values)
        EstadoActualizar(
          switch (f) {
            FalloActualizar.permiso ||
            FalloActualizar.instalador => PasoActualizar.lista,
            FalloActualizar.firma ||
            FalloActualizar.android ||
            FalloActualizar.vieja => PasoActualizar.sinSaber,
            _ => PasoActualizar.elegir,
          },
          plan: switch (f) {
            FalloActualizar.firma ||
            FalloActualizar.android ||
            FalloActualizar.vieja => null,
            _ => plan(parche: false),
          },
          fallo: f,
          falta: 120000000,
        ),
    ];
    for (final escala in [1.4, 2.0]) {
      testWidgets('todo cabe a 360 dp al ${(escala * 100).round()} %', (
        tester,
      ) async {
        for (final e in estados) {
          for (final a in [nueva, conPlazo, obligatoria]) {
            await abrir(tester, e, escala: escala, aviso: a);
            expect(tester.takeException(), isNull, reason: '${e.fallo}');
            await tester.pumpWidget(const SizedBox());
          }
        }
      });

      testWidgets('pasar la app, a 360 dp al ${(escala * 100).round()} %', (
        tester,
      ) async {
        for (final (que, texto, botones) in [
          (
            const AppParaPasar(instalada: 182775692, instaladaConMapa: true),
            'Va completa, con el mapa de Cuba: 183 MB.',
            1,
          ),
          (
            const AppParaPasar(
              instalada: 50000000,
              conMapa: Huella(187000000, 'a'),
            ),
            'Con el mapa de Cuba pesa 187 MB.',
            2,
          ),
          (
            const AppParaPasar(instalada: 50000000),
            'Va sin el mapa de Cuba: 50 MB.',
            1,
          ),
          (const AppParaPasar(instalada: null), 'Google Play', 0),
        ]) {
          await abrir(
            tester,
            const EstadoActualizar(PasoActualizar.mirando),
            escala: escala,
            pantalla: const PasarAppPantalla(),
            pasar: que,
          );
          expect(tester.takeException(), isNull, reason: texto);
          expect(find.textContaining(texto), findsOneWidget);
          expect(
            clave('pasar-instalada').evaluate().length +
                clave('pasar-con-mapa').evaluate().length,
            botones,
          );
          await tester.pumpWidget(const SizedBox());
        }
      });
    }
  });
}

class _Fijo extends AvisoVersionControl {
  new(this.aviso);

  final AvisoVersion aviso;

  @override
  Future<AvisoVersion?> build() async => aviso;
}
