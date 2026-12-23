import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/estado_viaje.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart';

import 'ui_test.dart' show pintar;

Widget _todo(VoidCallback alTocar) => Column(
  crossAxisAlignment: CrossAxisAlignment.stretch,
  children: [
    const PasosViaje(paso: 1),
    const LineaEstado(texto: 'Pedido enviado', avance: Avance.hecho),
    const LineaEstado(texto: 'Esperando sus precios', avance: Avance.ahora),
    const TarjetaSiguiente(
      titulo: 'Yunior va a por ti',
      detalle: 'Visto hace 1 min',
    ),
    FilaAcciones(
      acciones: [
        AccionRedonda(
          icono: Icons.call,
          texto: 'Llamar',
          descripcion: 'Llamar a Yunior',
          tono: TonoRedondo.exito,
          alPulsar: alTocar,
        ),
        AccionRedonda(icono: Icons.sms, texto: 'SMS', alPulsar: alTocar),
        AccionRedonda(icono: Icons.share, texto: 'Compartir', alPulsar: null),
        AccionRedonda(icono: Icons.more_horiz, texto: 'Más', alPulsar: alTocar),
      ],
    ),
    for (final tono in TonoNota.values)
      Nota(texto: 'Aviso ${tono.name}', icono: Icons.info, tono: tono),
  ],
);

void main() {
  for (final (tema, nombre) in [
    (Tema.oscuro, 'oscuro'),
    (Tema.claro, 'claro'),
  ]) {
    testWidgets('caben con la letra al 140 % y al 200 % en $nombre', (t) async {
      for (final escala in [1.4, 2.0]) {
        await pintar(t, _todo(() {}), escala: escala, tema: tema);
        expect(t.takeException(), isNull);
      }
    });
  }

  testWidgets('el lector de pantalla dice el paso y la acción entera', (
    t,
  ) async {
    final lector = t.ensureSemantics();
    var toques = 0;
    await pintar(t, _todo(() => toques++));
    expect(
      find.bySemanticsLabel('Paso 1 de 3: En camino, hecho'),
      findsOneWidget,
    );
    expect(find.bySemanticsLabel('Paso 2 de 3: Llegó, ahora'), findsOneWidget);
    await t.tap(find.bySemanticsLabel('Llamar a Yunior'));
    await t.tap(find.byIcon(Icons.share), warnIfMissed: false);
    expect(toques, 1);
    lector.dispose();
  });
}
