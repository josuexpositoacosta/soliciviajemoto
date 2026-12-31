import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:soliciviajemoto/features/cerca/ficha.dart';
import 'package:soliciviajemoto/features/niveles/nivel.dart';
import 'package:soliciviajemoto/features/pedidos/pedido.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';

import 'falsos.dart';
import 'registro_test.dart' show tocar;

class ServidorFalso {
  final llamadas = <String>[];
  bool sinRed = false;
  int nivel = 2;
  bool ensena = true;

  /// Lo que puede faltar: «aviso», «vuelve».
  Map<String, dynamic> extra = {};

  Future<Object?> call(String funcion, Map<String, dynamic> datos) async {
    llamadas.add(
      funcion == 'ensenar_en_ficha' ? '$funcion ${datos['p_nivel']}' : funcion,
    );
    if (sinRed) throw http.ClientException('sin red');
    if (funcion == 'ensenar_en_ficha') {
      ensena = datos['p_nivel'] as bool;
      return null;
    }
    return respuesta(nivel: nivel, ensena: ensena, extra: extra);
  }
}

Map<String, dynamic> respuesta({
  int nivel = 2,
  bool ensena = true,
  Map<String, dynamic> extra = const {},
}) => {
  'nivel': nivel,
  'nombre': ['Bronce', 'Plata', 'Oro'][nivel - 1],
  'viajes': nivel == 1 ? 3 : 62,
  'invitados': nivel == 1 ? 0 : 4,
  'nombres': ['Bronce', 'Plata', 'Oro'],
  'metas': {
    'viajes': [0, 50, 200],
    'invitados': [0, 10, 50],
  },
  'km': [0, 2, 5],
  'km_base': 10,
  'descuento': [0, 0, 5],
  'ensena': ensena,
  ...extra,
};

Map<String, Object> _memoria({
  bool encendida = true,
  List<Map<String, Object>>? novedades,
}) => {
  'copia.funciones': jsonEncode({
    'usuario': 'u1',
    'datos': {'v': 'a', if (encendida) 'niveles': <String, dynamic>{}},
  }),
  if (novedades != null)
    'copia.novedades': jsonEncode({
      'usuario': 'u1',
      'datos': {'ultima': 1, 'textos': novedades},
    }),
};

Finder _clave(String k) => find.byKey(Key(k));

PerfilFalso _conductor() => PerfilFalso()
  ..rol = Rol.conductor
  ..telefono = '+53 5 123 4567'
  ..vehiculo = const Vehiculo(
    tipo: TipoTransporte.moto,
    marca: 'Suzuki',
    color: 'Rojo',
  );

Future<void> _arrancar(
  WidgetTester tester,
  ServidorFalso servidor, {
  Map<String, Object>? memoria,
  AvisoRedFalso? red,
  double escala = 1,
}) => arrancar(
  tester,
  AuthFalso(conSesion: AuthFalso.yunior),
  perfil: _conductor(),
  memoria: memoria ?? _memoria(),
  nivel: servidor.call,
  red: red,
  escalaTexto: escala,
);

Future<void> _perfil(WidgetTester tester) async {
  await tester.tap(find.text('Perfil'));
  await tester.pumpAndSettle();
}

Future<void> _entrar(WidgetTester tester) async {
  await _perfil(tester);
  await tocar(tester, 'boton-mi-nivel');
}

void main() {
  test('lo que no se entiende no se lee; la ficha y la oferta, con y sin nivel', () {
    expect(MiNivel.leer(null), isNull);
    expect(MiNivel.leer({...respuesta(), 'nivel': 4}), isNull);
    expect(MiNivel.leer(respuesta())!.aviso, isNull);
    final ficha = Ficha.desde({'id': 'f1', 'nivel': 'Plata'});
    expect(Ficha.desde(ficha.aMapa()).nivel, 'Plata');
    expect(Ficha.desde({'id': 'f1', 'nivel': null}).nivel, isNull);
    expect(Oferta.desde({'id': 'o1'}).nivel, isNull);
    expect(Oferta.desde({'id': 'o1', 'nivel': 'Oro'}).nivel, 'Oro');
  });

  testWidgets('apagada: ni fila, ni interruptor, ni consulta', (tester) async {
    movil(tester, alto: 1600);
    final servidor = ServidorFalso();
    await _arrancar(tester, servidor, memoria: _memoria(encendida: false));
    await _perfil(tester);
    expect(_clave('boton-mi-nivel'), findsNothing);
    expect(_clave('interruptor-insignia'), findsNothing);
    expect(servidor.llamadas, isEmpty);
  });

  testWidgets('al empezar no se le dice que le falte nada para trabajar', (
    tester,
  ) async {
    movil(tester, alto: 1200);
    await _arrancar(tester, ServidorFalso()..nivel = 1);
    await _entrar(tester);
    for (final t in [
      'Te faltan 47 viajes para Plata',
      'Llevas 3 de 50.',
      'Todo para trabajar',
      'Con Plata',
      'Ves 2 km más lejos',
    ]) {
      expect(find.text(t), findsOneWidget, reason: t);
    }
    expect(_clave('interruptor-insignia'), findsNothing);
    expect(find.text('Lo que perderías'), findsNothing);
  });

  testWidgets('cuántos suman con cada cliente: solo si hay tope, con el número del servidor', (
    tester,
  ) async {
    expect(MiNivel.leer(respuesta())!.topeCliente, isNull);
    movil(tester, alto: 1200);
    final servidor = ServidorFalso();
    await _arrancar(tester, servidor);
    await _entrar(tester);
    expect(_clave('nivel-falta'), findsOneWidget);
    expect(_clave('nivel-tope'), findsNothing);
    for (final (tope, texto) in [
      (4, 'Suman hasta 4 viajes al mes con cada cliente; los demás los cobras igual.'),
      (1, 'Suma 1 viaje al mes con cada cliente; los demás los cobras igual.'),
    ]) {
      servidor.extra = {'tope_cliente': tope};
      await ProviderScope.containerOf(tester.element(_clave('nivel-falta')))
          .read(nivelProvider.notifier)
          .abrir();
      await tester.pumpAndSettle();
      expect(find.text(texto), findsOneWidget);
    }
  });

  testWidgets('avisado: hasta cuándo, cómo evitarlo y qué cambiaría', (
    tester,
  ) async {
    movil(tester, alto: 1200);
    await _arrancar(
      tester,
      ServidorFalso()
        ..extra = {
          'aviso': {'dias': 76, 'limite': 90, 'baja': '2099-01-10'},
        },
    );
    await _entrar(tester);
    expect(find.textContaining('Haz un viaje antes del 10 de enero'), findsOneWidget);
    expect(find.textContaining('a los 90 bajas a Bronce'), findsOneWidget);
    expect(find.text('Volverías a 10 km'), findsOneWidget);
  });

  testWidgets('sin red se ve lo último con su fecha', (tester) async {
    movil(tester, alto: 1200);
    await _arrancar(
      tester,
      ServidorFalso()..sinRed = true,
      memoria: {
        ..._memoria(),
        'copia.nivel': jsonEncode({
          'usuario': 'u1',
          'datos': {'visto': '2020-03-18T16:12:00', 'datos': respuesta()},
        }),
      },
    );
    await _entrar(tester);
    expect(find.textContaining('18 mar 2020'), findsOneWidget);
    expect(find.text('Te faltan 138 viajes para Oro'), findsOneWidget);
    expect(find.text('Ves solicitudes 2 km más lejos'), findsOneWidget);
  });

  testWidgets('el cuadro del perfil se refresca al entrar solo si es viejo', (
    tester,
  ) async {
    movil(tester, alto: 1600);
    final servidor = ServidorFalso()..nivel = 3;
    Map<String, Object> visto(Duration hace) => {
      ..._memoria(),
      'copia.nivel': jsonEncode({
        'usuario': 'u1',
        'datos': {
          'visto': tester.binding.clock.now().subtract(hace).toIso8601String(),
          'datos': respuesta(),
        },
      }),
    };
    await _arrancar(tester, servidor, memoria: visto(const Duration(hours: 1)));
    await _perfil(tester);
    expect(find.textContaining('Plata · '), findsOneWidget);
    expect(servidor.llamadas, isEmpty);

    await tester.tap(find.text('Solicitudes'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(hours: 6));
    expect(servidor.llamadas, isEmpty);
    await _perfil(tester);
    expect(servidor.llamadas, ['mi_nivel']);
    expect(find.textContaining('Oro · '), findsOneWidget);
  });

  testWidgets('la insignia se oculta sin red y se manda al volver', (
    tester,
  ) async {
    movil(tester, alto: 1200);
    final servidor = ServidorFalso();
    final red = AvisoRedFalso();
    await _arrancar(tester, servidor, red: red);
    await _entrar(tester);
    servidor.sinRed = true;
    await tocar(tester, 'interruptor-insignia');
    expect(find.textContaining('Falta enviarlo'), findsOneWidget);
    expect(servidor.ensena, isTrue);

    servidor.sinRed = false;
    red.avisar();
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(servidor.ensena, isFalse);
    expect(find.text('Oculta: los clientes no la ven'), findsOneWidget);

    await tocar(tester, 'interruptor-insignia');
    expect(servidor.llamadas.last, 'ensenar_en_ficha true');
    expect(find.textContaining('Los clientes ven «Plata»'), findsOneWidget);
  });

  testWidgets('la novedad lleva a «Mi nivel»', (tester) async {
    movil(tester);
    await _arrancar(
      tester,
      ServidorFalso(),
      memoria: _memoria(
        novedades: [
          {'id': 1, 'tipo': 'niveles', 'texto': '¡Ya eres Plata!'},
        ],
      ),
    );
    await tocar(tester, 'novedades');
    await tocar(tester, 'novedades-mi-nivel');
    expect(find.text('Lo que tienes'), findsOneWidget);
  });

  for (final escala in [1.4, 2.0]) {
    testWidgets('a 360 dp con letra al ${(escala * 100).round()} % no desborda', (
      tester,
    ) async {
      movil(tester);
      await _arrancar(
        tester,
        ServidorFalso()
          ..extra = {
            'vuelve': 3,
            'aviso': {'dias': 76, 'limite': 90, 'baja': '2099-01-10'},
          },
        escala: escala,
      );
      await _entrar(tester);
      expect(tester.takeException(), isNull);
    });

    testWidgets('sin aviso, a 360 dp con letra al ${(escala * 100).round()} % no desborda', (
      tester,
    ) async {
      movil(tester);
      await _arrancar(
        tester,
        ServidorFalso()..extra = {'tope_cliente': 3},
        escala: escala,
      );
      await _entrar(tester);
      expect(_clave('nivel-tope'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
