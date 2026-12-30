import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/dibujos.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/core/ui/viaje.dart';

/// Pinta [hijo] en un móvil de 360 dp de ancho con la letra a [escala] y el tema dado.
Future<void> pintar(
  WidgetTester tester,
  Widget hijo, {
  double escala = 1,
  ThemeData? tema,
  Size tamano = const Size(360, 760),
}) async {
  tester.view
    ..physicalSize = tamano
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: tema ?? Tema.oscuro,
      home: MediaQuery(
        data: MediaQueryData(
          size: tamano,
          textScaler: TextScaler.linear(escala),
        ),
        child: Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(Medidas.m),
            child: hijo,
          ),
        ),
      ),
    ),
  );
  await tester.pump();
}

Widget catalogo() => Column(
  crossAxisAlignment: CrossAxisAlignment.stretch,
  children: [
    Boton(texto: 'Continuar', alPulsar: () {}),
    Boton(
      texto: 'Continuar con Google',
      tipo: TipoBoton.claro,
      inicio: const LogoGoogle(),
      alPulsar: () {},
    ),
    Boton(
      texto: 'Cancelar solicitud',
      tipo: TipoBoton.peligro,
      alPulsar: () {},
    ),
    const Boton(texto: 'Deshabilitado', alPulsar: null),
    Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        BotonRedondo(icono: Icons.call, descripcion: 'Llamar', alPulsar: () {}),
        const Etiqueta(texto: 'Disponible', icono: Icons.check_circle),
        const IconoCirculo(icono: Icons.home),
        const Avatar(iniciales: 'YP'),
      ],
    ),
    Segmentado<int>(
      opciones: const [
        (valor: 1, texto: 'Ahora', icono: Icons.bolt),
        (valor: 2, texto: 'Más tarde', icono: Icons.schedule),
      ],
      valor: 1,
      alCambiar: (_) {},
    ),
    Campo(
      etiqueta: 'Teléfono',
      controlador: TextEditingController(text: '+53 5 123 4567'),
      icono: Icons.call,
    ),
    Casilla(
      texto: 'Mostrar mi teléfono a mis clientes',
      valor: true,
      alCambiar: (_) {},
    ),
    const ProgresoPasos(paso: 2),
    const Tarjeta(
      child: Ruta(
        recogida: 'Independencia 52, frente a la farmacia',
        destino: 'Hospital Arnaldo Milián',
      ),
    ),
  ],
);

void main() {
  test('una barra de progreso a cero se ve vacía', () {
    for (final (tema, p) in [
      (Tema.oscuro, Paleta.oscura),
      (Tema.claro, Paleta.clara),
    ]) {
      expect(tema.progressIndicatorTheme.linearTrackColor, p.superficieAlta);
    }
  });

  for (final escala in [1.0, 1.4, 2.0]) {
    testWidgets(
      'los componentes caben a 360 dp con letra al ${(escala * 100).round()} %',
      (tester) async {
        await pintar(tester, catalogo(), escala: escala);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('también en tema claro', (tester) async {
    await pintar(tester, catalogo(), tema: Tema.claro, escala: 1.4);
    expect(tester.takeException(), isNull);
  });

  testWidgets('un botón deshabilitado no responde y uno normal sí', (
    tester,
  ) async {
    var toques = 0;
    await pintar(
      tester,
      Column(
        children: [
          Boton(key: const Key('si'), texto: 'Sí', alPulsar: () => toques++),
          const Boton(key: Key('no'), texto: 'No', alPulsar: null),
        ],
      ),
    );
    await tester.tap(find.byKey(const Key('si')));
    await tester.tap(find.byKey(const Key('no')), warnIfMissed: false);
    expect(toques, 1);
  });

  testWidgets('lo que se toca mide al menos 48 dp', (tester) async {
    await pintar(tester, catalogo());
    for (final tipo in [Boton, BotonRedondo, ChipOpcion, Casilla]) {
      for (final e in find.byType(tipo).evaluate()) {
        final caja = tester.getSize(find.byWidget(e.widget));
        expect(
          caja.height,
          greaterThanOrEqualTo(48),
          reason: '$tipo mide ${caja.height}',
        );
      }
    }
  });

  test('el trazado SVG de la «G» se interpreta entero', () {
    final caja = trazadoSvg(
      'M 12 24c 3.24 0 5.965 -1.065 7.945 -2.905l -3.865 -3c -1.075 0.725 -2.46 1.15 -4.08 1.15 '
      '-3.13 0 -5.785 -2.11 -6.735 -4.955l -3.99 3.095C 3.255 21.31 7.31 24 12 24z',
    ).getBounds();
    expect(caja.left, closeTo(1.28, 0.01));
    expect(caja.bottom, closeTo(24, 0.01));
  });
}
