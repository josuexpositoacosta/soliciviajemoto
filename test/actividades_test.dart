import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/core/hora_cuba.dart';
import 'package:soliciviajemoto/features/actividades/actividad.dart';
import 'package:soliciviajemoto/features/actividades/avisos.dart';
import 'package:soliciviajemoto/features/pedidos/formato.dart';
import 'package:soliciviajemoto/features/ubicacion/ubicacion.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

import 'falsos.dart';
import 'inicio_test.dart' show conductor;
import 'pedir_test.dart' show escribir, tocar;

/// El reloj de las pruebas empieza el 31-12-2014 a las 7 de la noche, en Cuba.
Map<String, dynamic> _fila(
  String id,
  String nombre,
  String empieza,
  String acaba, {
  double lat = 22.408,
}) => {
  'id': id,
  'nombre': nombre,
  'tipo': 'Música',
  'icono': 'musica',
  'sitio': 'Parque Vidal',
  'lat': lat,
  'lon': -79.9647,
  'detalle': 'Orquesta en vivo.',
  'empieza': empieza,
  'acaba': acaba,
};

Map<String, dynamic> _hoy() => _fila(
  'a1',
  'Noche de música',
  '2015-01-01T03:00:00+00:00',
  '2015-01-01T05:00:00+00:00',
);

Map<String, dynamic> _manana() => _fila(
  'a2',
  'Juego de pelota',
  '2015-01-01T19:00:00+00:00',
  '2015-01-01T22:00:00+00:00',
);

class ServidorFalso {
  final llamadas = <(String, Map<String, dynamic>)>[];
  bool sinRed = false;
  bool mismo = false;
  PostgrestException? rechaza;
  List<Map<String, dynamic>> filas = [
    _fila(
      'a0',
      'La de por la mañana',
      '2014-12-31T14:00:00+00:00',
      '2014-12-31T18:00:00+00:00',
    ),
    _hoy(),
    _manana(),
  ];
  Map<String, dynamic>? tras;
  List<Map<String, dynamic>> pagina = const [];
  List<Map<String, dynamic>> mias = [];
  int? quedan = 3;

  List<Map<String, dynamic>> de(String funcion) => [
    for (final l in llamadas)
      if (l.$1 == funcion) l.$2,
  ];

  Future<Object?> call(String funcion, Map<String, dynamic> datos) async {
    llamadas.add((funcion, datos));
    if (sinRed) throw http.ClientException('sin red');
    if (rechaza case final r?) throw r;
    switch (funcion) {
      case 'proponer_actividad':
        final fila = {
          ...datos['p_datos'] as Map<String, dynamic>,
          'id': datos['p_id'],
          'estado': 'por_revisar',
        };
        mias = [fila];
        return fila;
      case 'dejar_propuesta':
        mias = [];
        return null;
      default:
        if (datos['p_tras'] != null) return {'filas': pagina};
        if (mismo && datos['p_tiene'] == 'v1') return null;
        return {
          'v': 'v1',
          'aviso_min': 60,
          'quedan': ?quedan,
          'tipos': [
            {'nombre': 'Música', 'icono': 'musica'},
            {'nombre': 'Fiesta', 'icono': 'fiesta'},
          ],
          'filas': filas,
          'mias': mias,
          'tras': ?tras,
        };
    }
  }
}

Map<String, Object> _memoria({
  bool actividades = true,
  bool negocios = false,
}) => {
  'copia.funciones': jsonEncode({
    'usuario': 'u1',
    'datos': {
      'v': '1',
      if (negocios) 'negocios': <String, dynamic>{},
      if (actividades) 'actividades': <String, dynamic>{},
    },
  }),
};

Finder _k(String clave) => find.byKey(Key(clave));

/// La clave de una fila: su id y cuándo empieza.
String _clave(Map<String, dynamic> f) => Actividad.leer(f)!.clave;

Future<void> _app(
  WidgetTester tester,
  ServidorFalso servidor, {
  Map<String, Object>? memoria,
  PerfilFalso? perfil,
  ServicioTurnoFalso? servicio,
  GpsFalso? gps,
  AvisoRedFalso? red,
  AvisarActividades? avisar,
  double escala = 1,
}) => arrancar(
  tester,
  AuthFalso(conSesion: AuthFalso.yunior),
  perfil: perfil ?? conductor(),
  memoria: memoria ?? _memoria(),
  actividades: servidor.call,
  avisarActividades: avisar,
  servicio: servicio,
  gps: gps,
  red: red,
  escalaTexto: escala,
);

/// El último botón del cuadro: «Aceptar».
Future<void> _aceptar(WidgetTester tester, Type cuadro) async {
  await tester.tap(
    find
        .descendant(of: find.byType(cuadro), matching: find.byType(TextButton))
        .last,
  );
  await tester.pumpAndSettle();
}

Future<void> _escribirla(WidgetTester tester) async {
  await tocar(tester, 'proponer-actividad');
  await escribir(tester, 'campo-que-es', 'Fiesta de la cuadra');
  await tocar(tester, 'tipo-Fiesta');
  await tocar(tester, 'punto-propuesta');
  await tocar(tester, 'centrar-punto');
  await tocar(tester, 'boton-usar-punto');
  await escribir(tester, 'campo-sitio', 'Calle Maceo');
  await tocar(tester, 'dia-propuesta');
  await _aceptar(tester, DatePickerDialog);
  for (final clave in ['empieza-propuesta', 'acaba-propuesta']) {
    await tocar(tester, clave);
    if (clave == 'empieza-propuesta') {
      // La que propone: las 8 de la noche.
      await _aceptar(tester, TimePickerDialog);
    } else {
      Navigator.of(tester.element(find.byType(TimePickerDialog)))
          .pop(const TimeOfDay(hour: 8, minute: 0));
      await tester.pumpAndSettle();
    }
  }
}

void main() {
  late List<int> deLaMaquina;

  setUp(() {
    deLaMaquina = cambiosDeHora;
    cambiosDeHora = const [-300];
  });
  tearDown(() => cambiosDeHora = deLaMaquina);

  group('la lista', () {
    test('hoy, pasadas y lo que no se entiende', () {
      final ahora = DateTime.utc(2015);
      final lista = Actividad.lista([
        _hoy(),
        {'id': 'x'},
        'nada',
        {..._hoy(), 'lat': 'x'},
      ]);
      final a = lista.single;
      expect(a.esDeHoy(ahora), isTrue);
      expect(a.pasada(ahora), isFalse);
      // Justo al acabar ya no sale.
      expect(a.pasada(a.acaba), isTrue);
      // Empezó ayer y sigue: es de hoy.
      expect(a.esDeHoy(DateTime.utc(2015, 1, 1, 5, 30)), isTrue);
      expect(Actividad.leer(_manana())!.esDeHoy(ahora), isFalse);
      expect(a.horario(de24: false), '10:00 p. m. a 12:00 a. m.');
    });

    test('la página siguiente va detrás y una propuesta gasta la del día', () {
      final c = Cartelera({
        'v': '1',
        'quedan': 1,
        'filas': [_hoy()],
        'tras': {'id': 'a1'},
      });
      final d = c.mas({
        'filas': [_manana()],
      });
      expect([for (final a in d.filas) a.id], ['a1', 'a2']);
      expect(d.tras, isNull);
      const p = Propuesta(id: 'p1', estado: EstadoPropuesta.porRevisar);
      final e = d.conMia('p1', p, gasta: true);
      expect(e.quedan, 0);
      expect(e.mias.single.id, 'p1');
      expect(e.conMia('p1', null).mias, isEmpty);
      // Sin la clave no se puede proponer, y sigue sin ella.
      final sin = Cartelera(const {}).conMia('p1', p, gasta: true);
      expect(sin.quedan, isNull);
    });

    test('lo que falta de una propuesta, y si ya pasó', () {
      const vacia = Propuesta(id: 'p1');
      expect(vacia.vacia, isTrue);
      expect(vacia.falta, 'Escribe qué es.');
      final p = vacia.con(
        nombre: 'Fiesta',
        tipo: (nombre: 'Fiesta', icono: 'fiesta'),
        sitio: 'Calle Maceo',
        punto: const LatLng(22.4, -79.9),
        dia: '2014-12-31',
        de: '20:00',
        a: '01:00',
      );
      expect(p.falta, isNull);
      // Acaba al día siguiente a la una: aún no ha pasado.
      expect(p.pasada(DateTime.utc(2015, 1, 1, 5, 59)), isFalse);
      expect(p.pasada(DateTime.utc(2015, 1, 1, 6)), isTrue);
      expect(p.con(a: '20:00').falta, 'Empieza y acaba a la misma hora.');
      expect(p.con(detalle: 'no').falta, isNotNull);
      final otra = Propuesta.leer(jsonDecode(jsonEncode(p.json)))!;
      expect(otra.igualQue(p), isTrue);
      expect(
        p.cuando(DateTime.utc(2015), de24: false),
        'Hoy, 8:00 p. m. a 1:00 a. m.',
      );
      expect([cuantoAntes(60), cuantoAntes(90)], ['1 hora', '90 minutos']);
    });
  });

  group('los avisos, con la lista nueva', () {
    final ahora = DateTime.utc(2015);
    const aqui = LatLng(22.4067, -79.9647);
    final a = Actividad.leer(_hoy())!;
    final b = Actividad.leer(_manana())!;
    AvisoPuesto de(Actividad x) =>
        AvisoPuesto(actividad: x, minutos: 60, metros: x.metrosDesde(aqui));
    List<AvisoPuesto> alDia(
      List<Actividad> filas, {
      bool completa = true,
      LatLng desde = aqui,
    }) => avisosAlDia(
      [de(a), de(b)],
      filas,
      ahora,
      completa: completa,
      desde: desde,
    );

    test('si cambia de hora se mueve, sin duplicarse', () {
      final otra = Actividad.leer({
        ..._hoy(),
        'empieza': '2015-01-01T04:00:00+00:00',
      })!;
      final salen = alDia([otra, b]);
      expect(salen, hasLength(2));
      expect(salen.first.actividad.clave, otra.clave);
      expect(salen.first.cuando, DateTime.utc(2015, 1, 1, 3));
    });

    test('si ya no está se quita, pero solo si se sabe', () {
      expect(
        [
          for (final x in alDia([b])) x.actividad.id,
        ],
        ['a2'],
      );
      // Quedan páginas: de lo que va detrás no se sabe.
      expect(alDia([a], completa: false), hasLength(2));
      expect(alDia([b], completa: false), hasLength(1));
      // Pedida desde La Habana no sale, y no por eso la quitaron.
      expect(alDia([], desde: const LatLng(23.13, -82.38)), hasLength(2));
    });

    test('empezada, no queda aviso; lo que lee la persona', () {
      expect(
        avisosAlDia([de(a)], [a], a.empieza, completa: true, desde: aqui),
        isEmpty,
      );
      final t = avisoTelefono(de(a), de24: false);
      expect(t.cuando, DateTime.utc(2015, 1, 1, 2));
      expect(t.texto, 'Empieza a las 10:00 p. m. en Parque Vidal.');
      final dia = avisoTelefono(
        AvisoPuesto(actividad: a, minutos: 1440, metros: null),
        de24: false,
      );
      expect(dia.texto, 'Empieza mañana a las 10:00 p. m. en Parque Vidal.');
      expect(
        AvisoPuesto.leer(jsonDecode(jsonEncode(de(a).json)))!.actividad.clave,
        a.clave,
      );
    });
  });

  group('la entrada', () {
    testWidgets('solo actividades: se abre directamente', (tester) async {
      movil(tester);
      final servidor = ServidorFalso();
      await _app(tester, servidor);
      expect(servidor.llamadas, isEmpty);
      await tocar(tester, 'ir-actividades');
      expect(find.text('Noche de música'), findsOneWidget);
      // Ya acabó, y mañana es otro día.
      expect(find.text('La de por la mañana'), findsNothing);
      expect(find.text('Juego de pelota'), findsNothing);
      await tester.tap(find.text('Esta semana'));
      await tester.pumpAndSettle();
      expect(find.text('Juego de pelota'), findsOneWidget);
      expect(find.text('Mañana'), findsOneWidget);
      expect(servidor.llamadas, hasLength(1));
    });

    testWidgets('con las dos, cada una a un toque', (tester) async {
      movil(tester);
      final servidor = ServidorFalso();
      await _app(tester, servidor, memoria: _memoria(negocios: true));
      expect(_k('ir-negocios'), findsOneWidget);
      expect(servidor.llamadas, isEmpty);
      await tocar(tester, 'ir-actividades');
      expect(find.text('Noche de música'), findsOneWidget);
    });

    testWidgets('apagada: ni botón ni consulta', (tester) async {
      movil(tester);
      final servidor = ServidorFalso();
      List<AvisoTelefono>? puestos;
      await _app(
        tester,
        servidor,
        memoria: {
          ..._memoria(actividades: false),
          'copia.actividadesAvisos': jsonEncode({
            'usuario': 'u1',
            'datos': {
              'mapa': true,
              'avisos': [
                AvisoPuesto(
                  actividad: Actividad.leer(_hoy())!,
                  minutos: 60,
                  metros: 100,
                ).json,
              ],
            },
          }),
          'copia.actividades': jsonEncode({
            'usuario': 'u1',
            'datos': {
              'datos': {
                'filas': [_hoy()],
              },
            },
          }),
        },
        avisar: (avisos) async => puestos = avisos,
      );
      for (final k in ['mas-servicios', 'ir-actividades', 'ir-negocios']) {
        expect(_k(k), findsNothing, reason: k);
      }
      expect(_k('punto-actividad-${_clave(_hoy())}'), findsNothing);
      expect(servidor.llamadas, isEmpty);
      // Lo que hubiera puesto deja de sonar.
      expect(puestos, isEmpty);
    });

    testWidgets('el cliente no las ve', (tester) async {
      movil(tester);
      final servidor = ServidorFalso();
      await _app(tester, servidor, perfil: PerfilFalso());
      expect(_k('mas-servicios'), findsNothing);
      expect(servidor.llamadas, isEmpty);
    });
  });

  testWidgets('al entrar pide lo nuevo si lo guardado es viejo; sin internet, lo último', (
    tester,
  ) async {
    movil(tester);
    final servidor = ServidorFalso();
    await _app(tester, servidor);
    await tocar(tester, 'ir-actividades');
    await tocar(tester, 'boton-volver');
    await tocar(tester, 'ir-actividades');
    expect(servidor.llamadas, hasLength(1));

    // Lo que contesta vacío es que no cambió.
    servidor.mismo = true;
    await tocar(tester, 'refrescar-actividades');
    expect(servidor.llamadas.last.$2['p_tiene'], 'v1');
    expect(find.text('Noche de música'), findsOneWidget);

    servidor.sinRed = true;
    await tocar(tester, 'refrescar-actividades');
    expect(
      find.textContaining('Sin internet. Esta lista es de hoy a las 7:'),
      findsOneWidget,
    );
    expect(find.text('Noche de música'), findsOneWidget);
    servidor.sinRed = false;
    await tocar(tester, 'actualizar-actividades');
    expect(_k('actividades-guardadas'), findsNothing);

    // Al abrir otra vez la app sale de lo guardado; si ya es de hace un rato, se pregunta.
    final memoria = await guardado();
    await tester.pumpWidget(const SizedBox());
    await _app(tester, servidor, memoria: memoria);
    final antes = servidor.llamadas.length;
    await tocar(tester, 'ir-actividades');
    expect(servidor.llamadas, hasLength(antes));
    expect(find.text('Noche de música'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    final copia = jsonDecode(
      memoria['copia.actividades']! as String,
    ) as Map<String, dynamic>;
    (copia['datos'] as Map<String, dynamic>)['visto'] =
        '2014-12-31T23:42:00.000Z';
    await _app(
      tester,
      servidor,
      memoria: {...memoria, 'copia.actividades': jsonEncode(copia)},
    );
    await tocar(tester, 'ir-actividades');
    expect(servidor.llamadas, hasLength(antes + 1));
  });

  testWidgets('proponer: tras el mapa o el calendario no vuelve el teclado', (
    tester,
  ) async {
    movil(tester, alto: 1400);
    await _app(tester, ServidorFalso());
    await tocar(tester, 'ir-actividades');
    await tocar(tester, 'proponer-actividad');
    await escribir(tester, 'campo-que-es', 'Fiesta');
    await tocar(tester, 'punto-propuesta');
    await tocar(tester, 'centrar-punto');
    await tocar(tester, 'boton-usar-punto');
    expect(tester.testTextInput.isVisible, isFalse);
    await escribir(tester, 'campo-que-es', 'Fiesta de');
    await tocar(tester, 'dia-propuesta');
    await _aceptar(tester, DatePickerDialog);
    expect(tester.testTextInput.isVisible, isFalse);
  });

  test('«Avisarme antes» pide alarma exacta; los demás avisos, no', () {
    const kotlin = 'android/app/src/main/kotlin/com/josuexpositoacosta/soliciviajemoto';
    final manifiesto = File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
    expect(manifiesto, contains('android.permission.USE_EXACT_ALARM"'));
    expect(manifiesto, contains('android.permission.SCHEDULE_EXACT_ALARM" android:maxSdkVersion="32"'));
    expect(File('$kotlin/Alarmas.kt').readAsStringSync(), contains('canScheduleExactAlarms()'));
    expect(File('$kotlin/AvisoActividad.kt').readAsStringSync(), contains('exacta = true'));
    expect(File('$kotlin/RecordatorioPago.kt').readAsStringSync(), isNot(contains('exacta')));
  });

  test('una frase que acaba en «a. m.» no lleva otro punto', () {
    expect(sinPuntoDoble('a las 11:34 a. m..'), 'a las 11:34 a. m.');
    expect(sinPuntoDoble('a las 1:00 p.\u00A0m.. Sigue'), 'a las 1:00 p.\u00A0m. Sigue');
    expect(sinPuntoDoble('a las 11:34 a. m...'), 'a las 11:34 a. m...');
    expect(sinPuntoDoble('a las 15:04.'), 'a las 15:04.');
  });

  testWidgets('la página siguiente se pide al llegar al final', (tester) async {
    movil(tester);
    final servidor = ServidorFalso()
      ..tras = {'en': '2015-01-01T19:00:00+00:00', 'id': 'a2'}
      ..pagina = [
        _fila(
          'a3',
          'Feria',
          '2015-01-02T14:00:00+00:00',
          '2015-01-02T18:00:00+00:00',
        ),
      ];
    await _app(tester, servidor);
    await tocar(tester, 'ir-actividades');
    // Las de hoy están todas: no se pide más.
    expect(servidor.llamadas, hasLength(1));
    await tester.tap(find.text('Esta semana'));
    await tester.pumpAndSettle();
    expect(find.text('Feria'), findsOneWidget);
    expect(servidor.llamadas, hasLength(2));
    expect(servidor.llamadas.last.$2['p_tras'], servidor.tras);
  });

  testWidgets('sin saber dónde está, se pregunta; sin nada, se dice', (
    tester,
  ) async {
    movil(tester);
    final servidor = ServidorFalso()
      ..rechaza = const PostgrestException(
        message: 'Falta dónde estás',
        code: '23514',
        details: 'sitio',
      );
    await _app(tester, servidor);
    await tocar(tester, 'ir-actividades');
    expect(find.text('¿Cerca de dónde busco?'), findsOneWidget);
    servidor
      ..rechaza = null
      ..quedan = null
      ..filas = [];
    await tocar(tester, 'encender-ubicacion');
    expect(servidor.llamadas.last.$2['p_lat'], isNotNull);
    expect(find.text('Hoy no hay nada apuntado'), findsOneWidget);
    // El servidor no deja proponer: sin botón.
    expect(_k('proponer-actividad'), findsNothing);
    await tocar(tester, 'ver-semana');
    expect(find.text('Esta semana no hay nada apuntado'), findsOneWidget);
  });

  testWidgets(
    'avisarme antes: se explica el permiso una vez y lleva a los ajustes',
    (tester) async {
      movil(tester);
      final servidor = ServidorFalso();
      final servicio = ServicioTurnoFalso()..conNotificaciones = false;
      final gps = GpsFalso();
      List<AvisoTelefono>? puestos;
      await _app(
        tester,
        servidor,
        servicio: servicio,
        gps: gps,
        avisar: (avisos) async => puestos = avisos,
      );
      await tocar(tester, 'ir-actividades');
      await tester.tap(find.text('Noche de música'));
      await tester.pumpAndSettle();
      expect(find.text('1 hora antes de que empiece'), findsOneWidget);
      await tocar(tester, 'avisarme-antes');
      expect(find.text('Para avisarte hace falta un permiso'), findsOneWidget);
      await tocar(tester, 'confirmar-si');
      expect(servicio.permisosPedidos, 1);
      expect(puestos!.single.cuando, DateTime.utc(2015, 1, 1, 2));
      await tocar(tester, 'ajustes-notificaciones');
      expect(gps.ajustesAbiertos, [AjustesGps.app]);

      // Quitarlo y volver a ponerlo: ni se repite la explicación ni se duplica.
      await tocar(tester, 'avisarme-antes');
      expect(puestos, isEmpty);
      await tocar(tester, 'avisarme-antes');
      expect(find.text('Para avisarte hace falta un permiso'), findsNothing);
      expect(puestos, hasLength(1));

      // Le cambian la hora: el aviso se mueve al actualizar la lista.
      servidor.filas = [
        {..._hoy(), 'empieza': '2015-01-01T04:00:00+00:00'},
      ];
      await tocar(tester, 'boton-volver');
      await tocar(tester, 'refrescar-actividades');
      expect(puestos!.single.cuando, DateTime.utc(2015, 1, 1, 3));
      servidor.filas = [];
      await tocar(tester, 'refrescar-actividades');
      expect(puestos, isEmpty);
    },
  );

  testWidgets('cómo llegar sale sin internet', (tester) async {
    movil(tester);
    final servidor = ServidorFalso();
    await _app(tester, servidor);
    await tocar(tester, 'ir-actividades');
    await tester.tap(find.text('Noche de música'));
    await tester.pumpAndSettle();
    final antes = servidor.llamadas.length;
    servidor.sinRed = true;
    await tocar(tester, 'como-llegar');
    expect(_k('fila-camino'), findsOneWidget);
    expect(_k('como-llegar'), findsNothing);
    expect(servidor.llamadas, hasLength(antes));
  });

  testWidgets('en el mapa: apagado al principio y sin pedir nada', (
    tester,
  ) async {
    movil(tester);
    final servidor = ServidorFalso();
    await _app(tester, servidor);
    final punto = _k('punto-actividad-${_clave(_hoy())}');
    await tocar(tester, 'ir-actividades');
    await tocar(tester, 'boton-volver');
    expect(punto, findsNothing);
    await tocar(tester, 'ir-actividades');
    await tocar(tester, 'actividades-en-mapa');
    await tocar(tester, 'boton-volver');
    expect(punto, findsOneWidget);
    // Solo las de hoy.
    expect(_k('punto-actividad-${_clave(_manana())}'), findsNothing);
    expect(servidor.llamadas, hasLength(1));
  });

  testWidgets('proponer sin internet: se guarda y sale una sola vez', (
    tester,
  ) async {
    movil(tester, alto: 1400);
    final servidor = ServidorFalso();
    final red = AvisoRedFalso();
    await _app(tester, servidor, red: red);
    await tocar(tester, 'ir-actividades');
    await tocar(tester, 'proponer-actividad');
    await tocar(tester, 'mandar-propuesta');
    expect(find.text('Escribe qué es.'), findsOneWidget);
    // A medio escribir se guarda, y se sigue donde se dejó.
    await escribir(tester, 'campo-que-es', 'Fiesta de');
    await tocar(tester, 'boton-volver');
    expect(find.text('Sin terminar'), findsOneWidget);
    await _escribirla(tester);

    servidor.sinRed = true;
    await tocar(tester, 'mandar-propuesta');
    expect(find.text('Sale sola al volver internet'), findsOneWidget);
    servidor.sinRed = false;
    red.avisar();
    await tester.pumpAndSettle();
    expect(find.text('La estamos revisando'), findsOneWidget);
    final mandadas = servidor.de('proponer_actividad');
    expect(mandadas, hasLength(2));
    expect(mandadas.first, mandadas.last);
    expect(mandadas.last['p_datos'], containsPair('de', '20:00'));
    expect(mandadas.last['p_datos'], containsPair('a', '08:00'));
    expect(mandadas.last['p_datos'], containsPair('dia', '2014-12-31'));
    // Ya salió: ni al volver la red ni al abrir se manda otra vez.
    red.avisar();
    await tester.pumpAndSettle();
    await tocar(tester, 'volver-a-actividades');
    expect(_k('mis-propuestas'), findsOneWidget);
    expect(find.text('La estamos revisando'), findsOneWidget);
    expect(servidor.de('proponer_actividad'), hasLength(2));
  });

  testWidgets(
    'la que no se publicó: el motivo, corregirla con su id y dejarla',
    (tester) async {
      movil(tester, alto: 1400);
      final servidor = ServidorFalso()
        ..mias = [
          {
            'id': 'm1',
            'estado': 'rechazada',
            'motivo': 'El sitio no es ese.',
            'nombre': 'Fiesta de la cuadra',
            'tipo': 'Fiesta',
            'icono': 'fiesta',
            'sitio': 'Reparto Escambray',
            'lat': 22.4,
            'lon': -79.9,
            'dia': '2015-01-02',
            'de': '20:00',
            'a': '00:00',
          },
        ];
      await _app(tester, servidor);
      await tocar(tester, 'ir-actividades');
      await tocar(tester, 'propuesta-m1');
      expect(find.text('El sitio no es ese.'), findsOneWidget);
      await tocar(tester, 'corregir-propuesta');
      await tocar(tester, 'mandar-propuesta');
      expect(find.textContaining('Cambia algo'), findsOneWidget);
      expect(servidor.de('proponer_actividad'), isEmpty);

      // El servidor dice que no: se queda escrito y lo dice.
      await escribir(tester, 'campo-sitio', 'Calle Maceo');
      servidor.rechaza = const PostgrestException(
        message: 'Ya propusiste 3 actividades hoy',
        code: 'PT409',
        details: 'al_dia',
      );
      await tocar(tester, 'mandar-propuesta');
      expect(find.text('Ya propusiste 3 actividades hoy'), findsOneWidget);
      servidor.rechaza = null;
      await tocar(tester, 'mandar-propuesta');
      expect(find.text('La estamos revisando'), findsOneWidget);
      expect(servidor.de('proponer_actividad').last['p_id'], 'm1');

      await tocar(tester, 'dejar-propuesta');
      await tocar(tester, 'confirmar-si');
      expect(servidor.de('dejar_propuesta').single, {'p_id': 'm1'});
      expect(_k('propuesta-m1'), findsNothing);
    },
  );

  for (final escala in [1.4, 2.0]) {
    testWidgets('a 360 dp con la letra al $escala no se desborda', (
      tester,
    ) async {
      movil(tester);
      final servidor = ServidorFalso()
        ..mias = [
          {
            'id': 'm1',
            'estado': 'rechazada',
            'motivo': 'La hora o el día no están bien.',
            'nombre': 'Fiesta de la cuadra',
            'sitio': 'Reparto Escambray',
          },
        ];
      await _app(
        tester,
        servidor,
        memoria: _memoria(negocios: true),
        escala: escala,
      );
      await tocar(tester, 'ir-actividades');
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('Esta semana'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tocar(tester, 'propuesta-m1');
      expect(tester.takeException(), isNull);
      await tocar(tester, 'corregir-propuesta');
      expect(tester.takeException(), isNull);
      await tocar(tester, 'boton-volver');
      // La lista sigue donde se dejó, al final.
      await tester.drag(find.byType(CustomScrollView), const Offset(0, 5000));
      await tester.pumpAndSettle();
      await tocar(tester, 'actividad-${_clave(_hoy())}');
      expect(_k('como-llegar'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
