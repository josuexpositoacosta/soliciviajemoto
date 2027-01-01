import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soliciviajemoto/features/pago/eleccion_pago.dart';
import 'package:soliciviajemoto/features/pago/pasos_banco.dart';

const DatosPaso datos = (
  tarjeta: '0000111122221234',
  monto: '500',
  moneda: 'CUP',
  movil: '50000000',
);

/// Como escribe Postgres un `jsonb`: las claves por largo y luego por orden.
String jsonb(Object? v) => switch (v) {
  final Map<String, dynamic> m =>
    '{${(m.keys.toList()..sort((a, b) => a.length != b.length ? a.length - b.length : a.compareTo(b))).map((k) => '${jsonEncode(k)}: ${jsonb(m[k])}').join(', ')}}',
  final List<dynamic> l => '[${l.map(jsonb).join(', ')}]',
  _ => jsonEncode(v),
};

PasosBanco banco(String cual, [Object? servidor]) =>
    pasosDeBancos(servidor).firstWhere((b) => b.banco == cual);

void main() {
  test('los de fábrica son los de la base: no se vuelven a bajar', () {
    expect(
      md5
          .convert(utf8.encode(jsonb(pasosDeFabrica)))
          .toString()
          .substring(0, 8),
      versionDeFabrica,
    );
    expect(versionDePasos(null), versionDeFabrica);
  });

  test('cada banco con los suyos', () {
    expect(pasosDeBancos(null).map((b) => b.banco), [
      'BPA',
      'BANDEC',
      'METROPOLITANO',
      'OTRO',
    ]);
    expect(banco('METROPOLITANO').pasos, hasLength(8));
    expect(banco('OTRO').pasos, hasLength(7));
    expect(banco('BANDEC').pasos[4].rotulo, 'Indique el monto a transferir');
    expect(
      banco('OTRO').pasos.where((p) => p.tipo == TipoPaso.elegir),
      isEmpty,
    );
  });

  group('los del servidor', () {
    final otros = [
      {'tipo': 'ir', 'titulo': 'Otro menú'},
      {'tipo': 'bailar', 'titulo': 'Algo nuevo', 'detalle': 'Así'},
      {'tipo': 'dato', 'campo': 'tarjeta', 'titulo': 'Tarjeta', 'rotulo': 'T'},
      {'tipo': 'dato', 'campo': 'monto', 'titulo': 'Monto', 'rotulo': 'M'},
      {'tipo': 'revisar', 'titulo': 'Mira'},
    ];
    Map<String, dynamic> con(Object? pasos) => {
      'v': 'nueva',
      'bancos': [
        {'banco': 'BANDEC', 'nombre': 'BANDEC', 'pasos': pasos},
      ],
    };

    test('valen los suyos, y los bancos que no manda son los de fábrica', () {
      expect(versionDePasos(con(otros)), 'nueva');
      expect(banco('BANDEC', con(otros)).pasos.first.titulo, 'Otro menú');
      expect(pasosDeBancos(con(otros)).map((b) => b.banco), [
        'BANDEC',
        'BPA',
        'METROPOLITANO',
        'OTRO',
      ]);
      // Uno que no se conoce se enseña como texto.
      expect(banco('BANDEC', con(otros)).pasos[1].tipo, TipoPaso.otro);
    });

    for (final (que, pasos) in <(String, Object?)>[
      ('vacíos', const <Object>[]),
      ('no son una lista', 'pasos'),
      ('demasiados', [for (var i = 0; i < 3; i++) ...otros]),
      (
        'uno sin título',
        [
          ...otros,
          {'tipo': 'ir'},
        ],
      ),
      ('sin la tarjeta', [otros[0], otros[3], otros[4]]),
      ('la tarjeta dos veces', [otros[2], ...otros]),
    ]) {
      test('si vienen mal, los de fábrica: $que', () {
        expect(banco('BANDEC', con(pasos)).pasos, hasLength(8));
      });
    }
  });

  test('sin móvil que confirmar queda su casilla', () {
    final pasos = banco('BPA').para(conMovil: false);
    expect(pasos, hasLength(8));
    expect(pasos.where((p) => p.campo == CampoPago.movil), isEmpty);
    expect(pasos[6].rotulo, contains('recibe mi número'));
  });

  test('el aviso de cada paso, Metropolitano', () {
    final avisos = pasosDelAviso(
      banco('METROPOLITANO').para(conMovil: true),
      datos,
    );
    expect(
      [
        for (final a in avisos) [a.titulo, a.detalle, a.copiar].nonNulls.join(' / '),
      ],
      [
        'Ve a tu banco / Menú → Bancos → Metropolitano',
        'Autentícate / Con la línea de tu banco',
        'Toca «Transferir Efectivo» / Está en Operaciones',
        'Pega la tarjeta / Ya va copiada. Termina en 1234 / tarjeta',
        'Pega el monto / 500, ya va copiado / monto',
        'Elige CUP y tu cuenta / En Moneda y Tipo de cuenta',
        'Pega el móvil / Y marca «El destinatario recibe mi número de móvil» / móvil',
        'Mira bien y acepta / Que termine en 1234 y sean 500 CUP',
      ],
    );
    expect([for (final a in avisos) ?a.valor], [
      '0000111122221234',
      '500',
      '50000000',
    ]);
    // Sin copiar se dice qué escribir, y la casilla también.
    expect(avisos[4].tituloSinCopiar, 'Escribe el monto: 500');
    expect(
      avisos[6].detalleSinCopiar,
      'O toca aquí para copiarlo en la app. Marca «El destinatario recibe mi número de móvil»',
    );
  });

  test('lo elegido vuelve igual, y lo que no se entiende se salta', () {
    final e = const EleccionPago()
        .conBanco('BPA')
        .conForma(FormaPago.codigo)
        .enPaso(4, 'f1');
    final vuelta = EleccionPago.desde(
      jsonDecode(jsonEncode(e.aMapa())) as Map<String, dynamic>,
    );
    expect(vuelta.aMapa(), e.aMapa());
    // Con otro banco los pasos son otros.
    expect(e.conBanco('BANDEC').paso, 0);
    final raro = EleccionPago.desde({'banco': 3, 'forma': 'x', 'paso': -1});
    expect((raro.banco, raro.forma, raro.paso), (null, null, 0));
  });
}
