import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soliciviajemoto/core/copia_local.dart';
import 'package:soliciviajemoto/core/hora_cuba.dart';
import 'package:soliciviajemoto/core/red/apertura.dart';
import 'package:soliciviajemoto/core/ui/dibujos.dart';
import 'package:soliciviajemoto/core/ui/iconos.dart';
import 'package:soliciviajemoto/features/cerca/cerca.dart';
import 'package:soliciviajemoto/features/funciones/funciones.dart';
import 'package:soliciviajemoto/features/inicio/inicio_pantalla.dart';
import 'package:soliciviajemoto/features/inicio/memoria_inicio.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';
import 'package:soliciviajemoto/features/uso/abrir_app.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'falsos.dart';

const _todo = <String, dynamic>{
  'v': '3f9a1c20',
  'referidos': {'ref_meta': 12},
  'domicilio': {'dom_cobro_max': 0},
  'auxilio': <String, dynamic>{},
  'negocios': <String, dynamic>{},
  'actividades': <String, dynamic>{},
  'niveles': <String, dynamic>{},
};

Map<String, dynamic> _novedad(int id, String texto) => {
  'id': id,
  // Un tipo que la app no conoce se enseña igual.
  'tipo': 'rara',
  'texto': texto,
};

/// Como lo deja `CopiaLocal` para la cuenta «u1».
Map<String, Object> _enElTelefono({
  Map<String, dynamic>? funciones,
  List<Map<String, dynamic>>? novedades,
}) => {
  if (funciones != null)
    'copia.funciones': jsonEncode({'usuario': 'u1', 'datos': funciones}),
  if (novedades != null)
    'copia.novedades': jsonEncode({
      'usuario': 'u1',
      'datos': {'ultima': novedades.last['id'], 'textos': novedades},
    }),
};

PerfilFalso _conductor() => PerfilFalso()
  ..rol = Rol.conductor
  ..telefono = '+53 5 123 4567'
  ..telefonoVisible = true
  ..vehiculo = const Vehiculo(
    tipo: TipoTransporte.moto,
    marca: 'Suzuki',
    chapa: 'P123456',
    color: 'Rojo',
  );

Future<void> _inicio(
  WidgetTester tester, {
  PerfilFalso? perfil,
  Map<String, Object> memoria = const {},
  double escala = 1,
}) => arrancar(
  tester,
  AuthFalso(conSesion: AuthFalso.yunior),
  perfil: perfil,
  memoria: memoria,
  escalaTexto: escala,
);

ProviderContainer _caja(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(InicioPantalla)));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('lo que está encendido', () {
    test('sin nada, o algo que no se entiende, todo apagado', () {
      for (final dato in [
        null,
        'raro',
        <String, dynamic>{},
        <String, dynamic>{'v': '0'},
        <String, dynamic>{'inventada': <String, dynamic>{}, 'domicilio': true},
      ]) {
        expect(Funciones.desde(dato), const Funciones(), reason: '$dato');
      }
    });

    test('lo que falta sale con su valor inicial', () {
      final f = Funciones.desde({
        ..._todo,
        'inventada': {'x': 1},
        'auxilio': {'aux_km': 'mucho', 'otro': 3},
      });
      expect(f.referidos, (
        diasCodigo: 7,
        viajes: 5,
        plazoDias: 60,
        meta: 12,
        premioDias: 30,
      ));
      expect(f.domicilio, (cobroMax: 0));
      expect(f.auxilio, (km: 5, minutos: 60));
      expect((f.negocios, f.actividades, f.niveles), (true, true, true));
    });

    test('siete nueves en el cobro al entregar es sin máximo', () {
      final f = Funciones.desde({
        'domicilio': {'dom_cobro_max': 9999999},
      });
      expect(f.domicilio, (cobroMax: null));
    });
  });

  group('lo guardado', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test(
      'hasta dónde llega un pedido: el filtro dice la cifra del servidor',
      () async {
        int km(Object? v) => Funciones.desde({
          'cercania': {'cer_km': v},
        }).cercaKm;
        expect(const Funciones().cercaKm, 10);
        expect(km(25), 25);
        expect(km('mucho'), 10);
        const memoria = MemoriaInicio();
        // Tenía puesto lo más lejos, que eran 10: sigue en lo más lejos.
        await memoria.guardarFiltro(const FiltroCerca());
        expect((await memoria.filtro(tope: 25000)).metros, 25000);
        await memoria.guardarFiltro(const FiltroCerca(metros: 2000));
        expect((await memoria.filtro(tope: 25000)).metros, 2000);
      },
    );

    test(
      'lo que llega sustituye entero; si no llega, vale lo que hay',
      () async {
        final almacen = AlmacenFunciones();
        expect(await almacen.parametros('u1'), {
          'p_funciones': '0',
          'p_novedad': 0,
        });
        await almacen.recibir('u1', funciones: _todo);
        await almacen.recibir('u1');
        expect(await almacen.funciones('u1'), _todo);
        expect((await almacen.parametros('u1'))['p_funciones'], '3f9a1c20');

        await almacen.recibir('u1', funciones: <String, dynamic>{'v': '0'});
        expect(await almacen.funciones('u1'), {'v': '0'});
        // Es de su cuenta, y se borra al salir.
        expect(await almacen.funciones('u2'), isNull);
        await const CopiaLocal().borrar();
        expect(await almacen.funciones('u1'), isNull);
      },
    );

    test('«ya está publicado» quita su «todavía no se publica»', () async {
      final almacen = AlmacenFunciones();
      Map<String, Object> aviso(int id, String texto) => {
        'id': id,
        'tipo': 'negocios',
        'texto': texto,
      };
      await almacen.recibir(
        'u1',
        novedades: [
          aviso(1, '«A» todavía no se publica. Mira por qué en «Mi negocio».'),
          aviso(2, '«B» todavía no se publica. Mira por qué en «Mi negocio».'),
        ],
      );
      await almacen.recibir(
        'u1',
        novedades: [aviso(3, '«A» ya está publicado.')],
      );
      expect([for (final n in await almacen.novedades('u1')) n.id], [2, 3]);
    });

    test('el id se confirma con los textos ya guardados', () async {
      final almacen = AlmacenFunciones();
      await almacen.recibir(
        'u1',
        novedades: [_novedad(4, 'uno'), _novedad(5, 'dos')],
      );
      // Otra instancia: lo que quedó en el teléfono.
      final otra = AlmacenFunciones();
      expect((await otra.parametros('u1'))['p_novedad'], 5);
      expect(
        [for (final n in await otra.novedades('u1')) n.texto],
        ['uno', 'dos'],
      );

      // Repetida y una más vieja que tardó en guardarse: ni se duplica ni se pierde.
      await almacen.recibir(
        'u1',
        novedades: [_novedad(3, 'tarde'), _novedad(5, 'dos')],
      );
      expect([for (final n in await almacen.novedades('u1')) n.id], [4, 3, 5]);

      await almacen.vistas('u1', {4, 3, 5});
      expect(await almacen.novedades('u1'), isEmpty);
      expect((await almacen.parametros('u1'))['p_novedad'], 5);
    });
  });

  group('abrir_app', () {
    late List<Map<String, dynamic>> enviado;
    late Future<http.Response> Function(http.Request) contesta;
    late SupabaseClient supabase;
    late AlmacenFunciones almacen;

    http.Response respuesta(
      http.Request r,
      Object cuerpo, [
      int estado = 200,
    ]) => http.Response(
      jsonEncode(cuerpo),
      estado,
      request: r,
      headers: {'content-type': 'application/json'},
    );

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      PackageInfo.setMockInitialValues(
        appName: 'SoliciViajeMoto',
        packageName: 'prueba',
        version: '0.3.0',
        buildNumber: '1',
        buildSignature: '',
      );
      enviado = [];
      almacen = AlmacenFunciones();
      supabase = SupabaseClient(
        'http://prueba.test',
        'clave',
        authOptions: const AuthClientOptions(autoRefreshToken: false),
        httpClient: MockClient((r) {
          enviado.add(jsonDecode(r.body) as Map<String, dynamic>);
          return contesta(r);
        }),
      );
      await supabase.auth.recoverSession(
        jsonEncode({
          'access_token': 'prueba',
          'token_type': 'bearer',
          'user': {'id': 'u1'},
        }),
      );
    });
    tearDown(() => supabase.dispose());

    test('manda lo que tiene y guarda lo que llega', () async {
      contesta = (r) async => respuesta(r, {
        'perfil': {'id': 'u1'},
        'funciones': _todo,
        'novedades': [_novedad(412, 'Ana ya cuenta.')],
        'hora_cuba': [-300, 1772946000, -240],
      });
      final deLaMaquina = cambiosDeHora;
      addTearDown(() => cambiosDeHora = deLaMaquina);
      await aperturaSupabase(
        supabase,
        almacen,
      ).tomar(ParteApertura.perfil, 'u1');
      expect(enviado.single['p_funciones'], '0');
      expect(enviado.single['p_novedad'], 0);
      expect(cambiosDeHora, [-300, 1772946000, -240]);
      expect(await almacen.funciones('u1'), _todo);

      // La siguiente vez que se abre: nada nuevo.
      contesta = (r) async => respuesta(r, {
        'perfil': {'id': 'u1'},
      });
      await aperturaSupabase(
        supabase,
        almacen,
      ).tomar(ParteApertura.perfil, 'u1');
      expect(enviado.last['p_funciones'], '3f9a1c20');
      expect(enviado.last['p_novedad'], 412);
      expect(await almacen.funciones('u1'), _todo);
      expect(await almacen.novedades('u1'), hasLength(1));
    });

    test('sin la migración aplicada, cada parte se pide aparte', () async {
      await almacen.recibir('u1', funciones: _todo);
      contesta = (r) async => respuesta(r, {
        'code': 'PGRST202',
        'message': 'Could not find the function public.abrir_app',
      }, 404);
      final apertura = aperturaSupabase(supabase, almacen);
      for (final parte in ParteApertura.values) {
        expect(await apertura.tomar(parte, 'u1'), isNull, reason: parte.name);
      }
      expect(enviado, hasLength(1));
      expect(await almacen.funciones('u1'), _todo);
    });

    test('un corte no toca lo guardado', () async {
      await almacen.recibir('u1', novedades: [_novedad(7, 'siete')]);
      contesta = (_) async => throw http.ClientException('sin red');
      await expectLater(
        aperturaSupabase(supabase, almacen).tomar(ParteApertura.perfil, 'u1'),
        throwsA(isA<http.ClientException>()),
      );
      expect((await almacen.parametros('u1'))['p_novedad'], 7);
      expect(await almacen.novedades('u1'), hasLength(1));
    });
  });

  group('en la app', () {
    testWidgets('se lee sin red, y lo apagado se vuelve a pedir', (
      tester,
    ) async {
      movil(tester);
      await _inicio(tester, memoria: _enElTelefono(funciones: _todo));
      final caja = _caja(tester)..listen(funcionesProvider, (_, _) {});
      await tester.pumpAndSettle();
      expect(caja.read(funcionesProvider).domicilio, (cobroMax: 0));

      final control = caja.read(funcionesProvider.notifier);
      expect(control.siSeApago(Exception('otra cosa')), isNull);
      expect(
        control.siSeApago(
          const PostgrestException(message: 'x', code: 'PT409'),
        ),
        isNull,
      );
      // Sin nada que conteste, sigue lo guardado.
      expect(
        control.siSeApago(
          const PostgrestException(message: 'x', code: codigoApagada),
        ),
        'Esto ya no está disponible',
      );
      await tester.pumpAndSettle();
      expect(caja.read(funcionesProvider).domicilio, isNotNull);
    });

    testWidgets('al volver a pedir se manda la versión y se sustituye', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues(_enElTelefono(funciones: _todo));
      final pedidas = <String>[];
      final caja = ProviderContainer(
        overrides: [
          usuarioConPerfilProvider.overrideWithValue('u1'),
          pedirFuncionesProvider.overrideWithValue((tiene) async {
            pedidas.add(tiene);
            return <String, dynamic>{'v': '0'};
          }),
        ],
      );
      addTearDown(caja.dispose);
      caja.listen(funcionesProvider, (_, _) {});
      await tester.pump();
      await caja.read(funcionesProvider.notifier).volverAPedir();
      await tester.pump();
      expect(pedidas, ['3f9a1c20']);
      expect(caja.read(funcionesProvider), const Funciones());
    });

    for (final (rol, perfil) in [
      ('cliente', PerfilFalso.new),
      ('conductor', _conductor),
    ]) {
      testWidgets('$rol: con todo encendido no cambia lo demás', (
        tester,
      ) async {
        movil(tester);
        List<String?> loQueSeVe() => [
          for (final t in tester.widgetList<Text>(find.byType(Text))) t.data,
        ];
        await _inicio(tester, perfil: perfil());
        final antes = loQueSeVe();
        await tester.pumpWidget(const SizedBox.shrink());
        await _inicio(
          tester,
          perfil: perfil(),
          memoria: _enElTelefono(funciones: _todo),
        );
        // Lo que ya tiene entrada en el inicio: la ayuda entre conductores, los negocios en «Más servicios» y, del
        // cliente, el selector de arriba.
        final nuevos = [
          for (final t in loQueSeVe())
            if (t != null && t.startsWith('Más') && t.endsWith('servicios')) t,
          if (rol == 'cliente') ...[
            'Viaje',
            'Domicilio',
            'Negocios',
          ] else ...[
            'Actividades',
            'Negocios',
          ],
        ];
        expect(nuevos, hasLength(rol == 'cliente' ? 3 : 2));
        final ahora = loQueSeVe();
        for (final nuevo in nuevos) {
          expect(ahora.remove(nuevo), isTrue, reason: nuevo);
        }
        expect(ahora, [if (rol == 'conductor') 'Necesito ayuda', ...antes]);
        expect(find.byKey(const Key('novedades')), findsNothing);
      });
    }

    for (final escala in [1.4, 2.0]) {
      for (final (rol, perfil) in [
        ('cliente', PerfilFalso.new),
        ('conductor', _conductor),
      ]) {
        testWidgets('$rol: novedades a 360 dp con letra al ${escala * 100} %', (
          tester,
        ) async {
          movil(tester);
          final largo = 'Ana ya cuenta. ' * 13;
          await _inicio(
            tester,
            perfil: perfil(),
            escala: escala,
            memoria: _enElTelefono(
              novedades: [
                _novedad(1, largo),
                _novedad(2, 'Dos'),
                _novedad(3, 'Tres'),
                _novedad(4, 'Cuatro'),
              ],
            ),
          );
          expect(tester.takeException(), isNull);
          final tira = find.byKey(const Key('novedades'));
          // Una tira: deja la pantalla a lo demás.
          expect(tester.getSize(tira).height, lessThan(130));
          expect(find.text('+2'), findsOneWidget);

          await tester.tap(tira);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(find.text('Dos'), findsOneWidget);
          expect(find.text('Tres'), findsOneWidget);
          expect(find.text('Cuatro'), findsNothing);
          await tester.tap(find.byKey(const Key('novedades-entendido')));
          await tester.pumpAndSettle();
          // Queda la que no cupo.
          expect(find.text('Cuatro'), findsOneWidget);
          expect(find.text('+2'), findsNothing);
          final copia = (await guardado())['copia.novedades']! as String;
          expect(jsonDecode(copia), {
            'usuario': 'u1',
            'datos': {
              'ultima': 4,
              'textos': [_novedad(4, 'Cuatro')],
            },
          });
        });
      }
    }
  });

  group('iconos', () {
    test('están las claves del plan y una que no se conoce es «otros»', () {
      expect(
        iconosClave.keys,
        containsAll([
          'comida', 'medicina', 'papeles', 'paquete', 'otros', 'dinero', //
          'fuego', 'animales', 'ponche', 'gasolina', 'averia', 'remolque',
          'policia', 'bomberos', 'ambulancia', 'musica', 'feria', 'deporte',
          'fiesta', 'mecanico', 'ponchera', 'piezas', 'combustible', 'tienda',
        ]),
      );
      expect(iconosClave.length, greaterThanOrEqualTo(40));
      expect(iconoDeClave('cohete'), iconoDeClave('otros'));
      expect(iconoDeClave(null), iconoDeClave('otros'));
      expect(iconoDeClave('comida'), Icons.restaurant);
    });

    test('los siete propios se dibujan dentro de su caja', () {
      expect(IconoPropio.values, hasLength(7));
      for (final i in IconoPropio.values) {
        final caja = trazadoSvg(i.trazado).getBounds();
        expect(caja.width, greaterThan(14), reason: i.name);
        expect(caja.left >= 0 && caja.top >= 0, isTrue, reason: i.name);
        expect(caja.right <= 24 && caja.bottom <= 24, isTrue, reason: i.name);
      }
    });
  });
}
