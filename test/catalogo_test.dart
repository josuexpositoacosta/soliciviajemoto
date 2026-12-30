import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soliciviajemoto/features/negocios/catalogo_pantalla.dart';
import 'package:soliciviajemoto/features/negocios/lista.dart';
import 'package:soliciviajemoto/features/negocios/negocio.dart';

import 'falsos.dart';
import 'negocios_test.dart' show ServidorFalso;
import 'pedidos_falso.dart';
import 'pedir_test.dart' show tocar;

/// El día de Cuba de hace [dias], como lo manda el servidor.
String _dia([int dias = 0]) => DateTime.now()
    .toUtc()
    .subtract(Duration(days: dias, hours: 5))
    .toIso8601String()
    .substring(0, 10);

class _Servidor extends ServidorFalso {
  int servicios = 2;

  List<Map<String, dynamic>> get productos => [
    {
      'id': 'a1',
      'nombre': 'Aceite de girasol',
      'precio': 1250,
      'de': _dia(),
      'unidad': 'la botella',
      'seccion': 'Comida',
    },
    {
      'id': 'a2',
      'nombre': 'Café molido',
      'precio': 900,
      'de': _dia(),
      'hay': false,
    },
    {'id': 'a3', 'nombre': 'Arroz', 'caducado': _dia(30), 'seccion': 'Comida'},
  ];

  @override
  Future<Object?> call(String funcion, Map<String, dynamic> datos) async {
    final base = await super.call(funcion, datos);
    if (funcion == 'negocio') {
      return {
        ...base! as Map<String, dynamic>,
        'articulos': {
          'cuantos': 5,
          'servicios': servicios,
          'filas': [productos.first],
        },
      };
    }
    if (funcion != 'negocio_articulos') return base;
    if (datos['p_clase'] == 'servicio') {
      return {
        'filas': [
          {
            'id': 's1',
            'nombre': 'Imprimir',
            'clase': 'servicio',
            'tipo_precio': 'desde',
            'precio': 10,
            'de': _dia(),
          },
          {
            'id': 's2',
            'nombre': 'Fiestas',
            'clase': 'servicio',
            'tipo_precio': 'acordar',
          },
        ],
      };
    }
    return {
      'filas': productos,
      'secciones': ['Comida', 'Bebidas'],
    };
  }
}

Map<String, Object> _memoria() => {
  'copia.funciones':
      '{"usuario":"u1","datos":{"v":"1","negocios":{},"domicilio":{"dom_cobro_max":1000}}}',
};

Future<void> _catalogo(
  WidgetTester tester,
  _Servidor servidor, {
  TelefonoFalso? telefono,
  TelefonoPagoFalso? pago,
  double escala = 1,
}) async {
  await arrancar(
    tester,
    AuthFalso(conSesion: AuthFalso.yunior),
    negocios: servidor.call,
    telefono: telefono,
    telefonoPago: pago,
    memoria: _memoria(),
    escalaTexto: escala,
  );
  await tocar(tester, 'servicio-negocios');
  await tocar(tester, 'negocio-n1');
  await tocar(tester, 'ver-todo');
}

void main() {
  final ahora = DateTime.utc(2027, 3, 20, 15);
  Articulo leer(Map<String, dynamic> f) => Articulo.leer(f)!;

  test('el precio: fijo, desde, a acordar y caducado', () {
    final fijo = leer({'nombre': 'a', 'precio': 1250, 'de': '2027-03-19'});
    expect(fijo.precioDicho(ahora, 15), '1\u00A0250 CUP');
    expect(fijo.resumen(ahora, 15), 'Hay · precio de ayer');
    // Lo guardado sin internet que pasó del plazo se enseña sin precio.
    final viejo = leer({'nombre': 'a', 'precio': 5, 'de': '2027-03-01'});
    expect(viejo.precioDicho(ahora, 15), 'Pregunta');
    expect(viejo.fechaDicha(ahora, 15), 'hace 19 días');
    final caducado = leer({'nombre': 'a', 'caducado': '2027-02-28'});
    expect(caducado.fechaDicha(ahora, 15), 'hace 20 días');
    expect(caducado.aMapa()['caducado'], '2027-02-28');
    expect(
      leer({'nombre': 'a', 'precio': 10, 'tipo_precio': 'desde'})
          .precioDicho(ahora, 15),
      'desde 10 CUP',
    );
    expect(
      leer({'nombre': 'a', 'tipo_precio': 'acordar'}).precioDicho(ahora, 15),
      'A acordar',
    );
    final vuelta = leer(
      leer({
        'id': 'x',
        'nombre': 'a',
        'hay': false,
        'unidad': 'la libra',
        'precio': 3,
        'de': '2027-03-19',
      }).aMapa(),
    );
    expect((vuelta.hay, vuelta.unidad, vuelta.precio), (false, 'la libra', 3));
    expect(vuelta.fechaDicha(ahora, 15), 'de ayer');
  });

  test('total solo con todo fijo y vigente; el mensaje y la nota', () {
    final a = leer({
      'nombre': 'Aceite',
      'precio': 100,
      'de': '2027-03-19',
      'unidad': 'la botella',
    });
    final desde = leer({'nombre': 'b', 'precio': 1, 'tipo_precio': 'desde'});
    final viejo = leer({'nombre': 'c', 'caducado': '2027-02-01'});
    expect(totalDe([(articulo: a, cantidad: 3)], ahora, 15), 300);
    for (final otro in [desde, viejo]) {
      expect(
        totalDe(
          [(articulo: a, cantidad: 1), (articulo: otro, cantidad: 1)],
          ahora,
          15,
        ),
        isNull,
      );
    }
    final mensaje = mensajeLista([(articulo: a, cantidad: 2)], total: 200);
    expect(mensaje, contains('- 2 × Aceite (la botella)'));
    expect(mensaje, contains('Total aproximado: 200 CUP.'));
    expect(mensajeLista([(articulo: a, cantidad: 2)]), isNot(contains('Total')));

    final servicio = leer({'nombre': 'Ponche', 'clase': 'servicio'});
    final agotado = leer({'nombre': 'Café', 'hay': false});
    expect(
      notaDomicilio([
        (articulo: a, cantidad: 2),
        (articulo: servicio, cantidad: 1),
        (articulo: agotado, cantidad: 1),
      ]),
      (nota: 'Recoger: 2 × Aceite', cabe: true),
    );
    expect(notaDomicilio([(articulo: servicio, cantidad: 1)]), isNull);
    final muchos = notaDomicilio([
      for (var i = 0; i < 20; i++)
        (articulo: leer({'nombre': 'Producto número $i'}), cantidad: 1),
    ])!;
    expect(muchos.cabe, isFalse);
    expect(muchos.nota.runes.length, lessThanOrEqualTo(200));
    expect(muchos.nota, endsWith(' más'));
  });

  test('lo guardado se busca sin tildes y por sección', () {
    final a = leer({'nombre': 'Café molido', 'seccion': 'Comida'});
    expect(cuadra(a, texto: 'cafe'), isTrue);
    expect(cuadra(a, seccion: 'Aseo'), isFalse);
    expect(cuadra(a, texto: 'arroz'), isFalse);
  });

  testWidgets('se marca, se manda la lista y se vacía al decir que sí', (
    tester,
  ) async {
    movil(tester);
    final servidor = _Servidor();
    final pago = TelefonoPagoFalso();
    await _catalogo(tester, servidor, pago: pago);
    expect(servidor.llamadas.last.$2['p_clase'], 'producto');
    expect(find.text('Agotado'), findsOneWidget);
    expect(find.byKey(const Key('poner-a2')), findsNothing);
    expect(find.byKey(const Key('precios-caducados')), findsOneWidget);
    await tocar(tester, 'seccion-Comida');
    expect(servidor.llamadas.last.$2['p_seccion'], 'Comida');

    await tocar(tester, 'poner-a1');
    await tocar(tester, 'mas-a1');
    await tocar(tester, 'ver-mi-lista');
    expect(find.text('Total aproximado'), findsOneWidget);
    expect(find.text('2\u00A0500 CUP'), findsNWidgets(2));
    // Pasa del cobro máximo al entregar.
    expect(find.byKey(const Key('pasa-del-cobro')), findsOneWidget);
    await tocar(tester, 'mandar-lista');
    expect(pago.mensajes.single, startsWith('5350000000 Hola'));
    expect(pago.mensajes.single, contains('2 × Aceite de girasol'));
    await tocar(tester, 'ya-la-mande');
    expect(find.byKey(const Key('ver-mi-lista')), findsNothing);
  });

  testWidgets('al marcar, ni la fila crece ni el «+» se mueve', (tester) async {
    movil(tester);
    await _catalogo(tester, _Servidor());
    double arriba(String clave) => tester.getTopLeft(find.byKey(Key(clave))).dy;
    Offset mas(String clave) =>
        tester.getCenter(find.byKey(Key(clave))) - Offset(0, arriba('articulo-a1'));
    final antes = mas('poner-a1');
    final alto = arriba('articulo-a2') - arriba('articulo-a1');
    await tocar(tester, 'poner-a1');
    expect(mas('mas-a1'), antes);
    expect(arriba('articulo-a2') - arriba('articulo-a1'), alto);
  });

  testWidgets('quitar deja deshacer, y a domicilio va en la nota', (
    tester,
  ) async {
    movil(tester);
    await _catalogo(tester, _Servidor());
    await tocar(tester, 'poner-a1');
    await tocar(tester, 'menos-a1');
    await tester.tap(find.text('Deshacer'));
    await tester.pumpAndSettle();
    await tocar(tester, 'ver-mi-lista');
    await tocar(tester, 'pedir-lista-domicilio');
    expect(find.byKey(const Key('fichas-tipo')), findsOneWidget);
    expect(find.textContaining('Recoger: 1 × Aceite'), findsWidgets);
  });

  testWidgets('un artículo: preguntar por SMS y denunciar solo ese', (
    tester,
  ) async {
    movil(tester);
    final servidor = _Servidor();
    final telefono = TelefonoFalso();
    await _catalogo(tester, servidor, telefono: telefono);
    await tocar(tester, 'articulo-a1');
    await tocar(tester, 'articulo-sms');
    expect(telefono.llamadas.single, startsWith('sms 50000000 Hola'));

    await tocar(tester, 'articulo-a2');
    // Agotado: solo preguntar.
    expect(find.byKey(const Key('articulo-domicilio')), findsNothing);
    await tocar(tester, 'articulo-denunciar');
    await tocar(tester, 'motivo-El precio no es ese');
    await tocar(tester, 'mandar-denuncia');
    expect(servidor.llamadas.last.$2['p_articulo'], 'a2');
  });

  testWidgets('los servicios no se agotan, y sin internet se ve lo último', (
    tester,
  ) async {
    movil(tester);
    final servidor = _Servidor();
    await _catalogo(tester, servidor);
    await tester.tap(find.text('Servicios'));
    await tester.pumpAndSettle();
    expect(find.text('desde 10 CUP'), findsOneWidget);
    expect(find.text('A acordar'), findsOneWidget);
    expect(find.text('Hay'), findsNothing);

    servidor.sinRed = true;
    await tester.tap(find.text('Productos'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('catalogo-guardado')), findsOneWidget);
    expect(find.text('Aceite de girasol'), findsOneWidget);
  });

  for (final escala in [1.4, 2.0]) {
    testWidgets(
      'a 360 con letra al ${(escala * 100).round()} %, catálogo, hoja y lista caben',
      (tester) async {
        movil(tester, alto: 640);
        await _catalogo(tester, _Servidor(), escala: escala);
        expect(tester.takeException(), isNull);
        await tocar(tester, 'poner-a1');
        expect(tester.takeException(), isNull);
        await tocar(tester, 'articulo-a3');
        expect(tester.takeException(), isNull);
        Navigator.of(tester.element(find.byKey(const Key('articulo-sms')))).pop();
        await tester.pumpAndSettle();
        await tocar(tester, 'ver-mi-lista');
        expect(tester.takeException(), isNull);
        await tocar(tester, 'mandar-lista');
        expect(tester.takeException(), isNull);
      },
    );
  }
}
