import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soliciviajemoto/features/licencia/licencia.dart';
import 'package:soliciviajemoto/features/licencia/licencia_copia.dart';
import 'package:soliciviajemoto/features/licencia/licencia_pantalla.dart';

import 'falsos.dart';
import 'inicio_test.dart' as inicio;

Licencia pausa(String causa, {String? motivo}) => Licencia(
  estado: causa == 'sin_pagar'
      ? EstadoLicencia.caducada
      : EstadoLicencia.desactivada,
  tipo: TipoLicencia.prueba,
  dias: 0,
  causa: causa,
  motivo: motivo,
);

const causas = [
  'sin_pagar',
  'pago_en_revision',
  'sin_uso',
  'numero_repetido',
  'numero_sin_comprobar',
  'bloqueado',
  'version',
  'una_causa_nueva',
];

void main() {
  test('cada causa tiene su título; al cliente no se le habla de planes', () {
    expect({
      for (final c in causas) LicenciaPantalla.textos(pausa(c)).$1,
    }, hasLength(causas.length));
    for (final c in causas) {
      final (titulo, texto) = LicenciaPantalla.textos(
        pausa(c),
        conductor: false,
      );
      expect(
        '$titulo $texto'.toLowerCase(),
        isNot(anyOf(contains('plan'), contains('licencia'), contains('pag'))),
        reason: c,
      );
    }
    expect(
      LicenciaPantalla.textos(pausa('bloqueado', motivo: 'Varias quejas')).$2,
      startsWith('Varias quejas. '),
    );
  });

  test('las fechas del aviso', () {
    final ahora = DateTime(2027, 6, 10, 12);
    Licencia l(int dias, {DateTime? antes, DateTime? cobro}) => Licencia(
      estado: EstadoLicencia.activa,
      tipo: TipoLicencia.prueba,
      dias: dias,
      pagarAntes: antes,
      cobroDesde: cobro,
    );
    expect(
      AvisoLicencia.texto(
        l(
          43,
          antes: DateTime(2027, 7, 23, 12),
          cobro: DateTime(2027, 6, 23, 12),
        ),
        ahora,
      ),
      'El 23 de junio se empieza a pagar. Sigues gratis hasta el 23 de julio.',
    );
    expect(
      AvisoLicencia.texto(l(5, antes: DateTime(2027, 6, 15, 12)), ahora),
      'Te quedan 5 días: paga tu plan antes del 15 de junio.',
    );
    expect(
      AvisoLicencia.texto(l(0, antes: DateTime(2027, 6, 12, 12)), ahora),
      'Paga tu plan antes del 12 de junio para no quedar en pausa. Quedan 2 días.',
    );
    expect(AvisoLicencia.texto(l(30), ahora), isNull);
  });

  test('lo que manda el servidor se guarda y se vuelve a leer', () {
    final l = Licencia.desde({
      'estado': 'activa',
      'tipo': 'prueba',
      'dias_restantes': 44,
      'este_telefono': true,
      'cobro_desde': '2027-06-23T04:00:00+00:00',
      'pagar_antes': '2027-07-23T04:00:00+00:00',
    });
    final copia = CopiaLicencia.desde(
      jsonDecode(jsonEncode(CopiaLicencia.nueva(l, DateTime(2027)).aMapa()))
          as Map<String, dynamic>,
    );
    expect(copia.servidor?.pagarAntes, DateTime.utc(2027, 7, 23, 4));
    expect(copia.servidor?.cobroDesde, DateTime.utc(2027, 6, 23, 4));
  });

  test('la copia de una versión anterior se lee, y su causa se deduce', () {
    CopiaLicencia vieja(String estado) => CopiaLicencia.desde({
      'licencia': {
        'estado': estado,
        'tipo': 'prueba',
        'dias_restantes': 0,
        'este_telefono': true,
        'motivo': null,
      },
      'comprobada': 0,
      'vista': 0,
      'reloj_atrasado': false,
    });
    expect(vieja('activa').servidor?.porAvisar, isFalse);
    expect(vieja('caducada').servidor?.enPausaPor, 'sin_pagar');
    expect(vieja('desactivada').servidor?.enPausaPor, 'bloqueado');
    // Un estado que no se conoce no rompe.
    expect(vieja('otro').servidor?.valida, isFalse);
  });

  for (final brillo in Brightness.values) {
    for (final (escala, alto) in [(1.4, 640.0), (2.0, 640.0)]) {
      testWidgets(
        'cada causa en 360 × ${alto.round()}, letra al ${(escala * 100).round()} %, ${brillo.name}',
        (tester) async {
          movil(tester, alto: alto);
          tester.platformDispatcher.platformBrightnessTestValue = brillo;
          addTearDown(
            tester.platformDispatcher.clearPlatformBrightnessTestValue,
          );
          for (final causa in causas) {
            await arrancar(
              tester,
              AuthFalso(conSesion: AuthFalso.yunior),
              perfil: inicio.conductor(),
              licencia: LicenciaFalsa(
                pausa(causa, motivo: 'Un motivo largo escrito a mano'),
              ),
              escalaTexto: escala,
            );
            expect(tester.takeException(), isNull, reason: causa);
            expect(
              find.text(
                LicenciaPantalla.textos(
                  pausa(causa, motivo: 'Un motivo largo escrito a mano'),
                ).$1,
              ),
              findsOneWidget,
              reason: causa,
            );
            expect(
              find.byKey(const Key('boton-comprobar-licencia')),
              findsOneWidget,
            );
            await tester.pumpWidget(const SizedBox());
          }
        },
      );
    }
  }

  testWidgets('tras actualizar, comprobar registra la versión nueva', (
    tester,
  ) async {
    movil(tester);
    final licencia = LicenciaFalsa(pausa('version'));
    final uso = UsoFalso();
    await arrancar(
      tester,
      AuthFalso(conSesion: AuthFalso.yunior),
      uso: uso,
      licencia: licencia,
    );
    final antes = uso.inicios;
    await tester.tap(find.byKey(const Key('boton-comprobar-licencia')));
    await tester.pumpAndSettle();
    expect(uso.inicios, antes + 1);
  });

  testWidgets('en pausa, el conductor puede borrar su cuenta', (tester) async {
    movil(tester);
    await arrancar(
      tester,
      AuthFalso(conSesion: AuthFalso.yunior),
      perfil: inicio.conductor(),
      licencia: LicenciaFalsa(pausa('sin_pagar')),
    );
    final boton = find.byKey(const Key('borrar-cuenta-pausa'));
    await tester.ensureVisible(boton);
    await tester.pumpAndSettle();
    await tester.tap(boton);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('que-se-borra')), findsOneWidget);
  });
}
