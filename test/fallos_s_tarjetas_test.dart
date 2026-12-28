import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/features/lugares/donde.dart';
import 'package:soliciviajemoto/features/lugares/lugar.dart';
import 'package:soliciviajemoto/features/lugares/mis_lugares.dart';
import 'package:soliciviajemoto/features/pedidos/pedido.dart';
import 'package:soliciviajemoto/features/pedidos/pedido_en_curso.dart';
import 'package:soliciviajemoto/features/perfil/transporte.dart';

import 'falsos.dart';
import 'mapa_inicio_test.dart' show alLado, clave, huecoDelMapa, marcador, tocarMapa;

const _nombre = 'Policlínico Municipal Docente (Reparto Norte)';

/// Un sitio de nombre largo que ya dice su barrio, y lo que se sabe del punto que se toque.
class _Lugares extends LugaresFalsos {
  new() {
    cerca = const LugarMapa(
      nombre: _nombre,
      punto: LatLng(22.4, -79.9),
      zona: 'Reparto Norte',
    );
  }

  @override
  Future<Donde?> donde(LatLng punto) async =>
      const Donde(barrio: 'Reparto Norte', ciudad: 'Santa Clara');
}

/// S-F2 a S-F5 y S-F12 (docs/08-tareas.md). S-F2 se prueba además en `camino_inicio_test.dart`.
void main() {
  // La de las pruebas es mucho más ancha, y aquí importa lo que cabe.
  setUpAll(letraReal);

  Future<void> abrir(
    WidgetTester tester, {
    double escala = 1,
    GpsFalso? gps,
  }) async {
    movil(tester);
    sinAnimaciones(tester);
    await arrancar(
      tester,
      AuthFalso(conSesion: AuthFalso.yunior),
      cercania: alLado(),
      lugares: _Lugares(),
      gps: gps,
      escalaTexto: escala,
    );
  }

  test('S-F12 · el barrio que ya va en el nombre no se repite', () {
    const lugar = LugarMapa(
      nombre: _nombre,
      punto: LatLng(22.4, -79.9),
      zona: 'Reparto Norte',
    );
    expect(lugar.completo, _nombre);
    const otro = LugarMapa(
      nombre: 'Calle Maceo',
      punto: LatLng(22.4, -79.9),
      zona: 'Centro',
    );
    expect(otro.completo, 'Calle Maceo, Centro');
    // Solo palabras enteras: «Centro» no está en «Centrocomercial».
    const junto = LugarMapa(
      nombre: 'Centrocomercial',
      punto: LatLng(22.4, -79.9),
      zona: 'Centro',
    );
    expect(junto.completo, 'Centrocomercial, Centro');
    const donde = Donde(barrio: 'Reparto Norte', ciudad: 'Santa Clara');
    expect(donde.partes(ya: _nombre), ['Santa Clara']);
    expect(donde.partes(), ['Reparto Norte', 'Santa Clara']);
  });

  for (final escala in [1.4, 2.0]) {
    testWidgets('S-F3, S-F5 y S-F12 · la tarjeta de un punto al '
        '${(escala * 100).round()} %', (tester) async {
      await abrir(tester, escala: escala);
      await tocarMapa(tester, huecoDelMapa(tester));
      expect(tester.takeException(), isNull);
      expect(find.text(_nombre), findsOneWidget);
      expect(find.textContaining('Reparto Norte'), findsOneWidget);
      // S-F3 · La ciudad, en la columna del título.
      expect(
        tester
            .getTopLeft(
              find.descendant(
                of: clave('tarjeta-punto'),
                matching: find.text('Santa Clara'),
              ),
            )
            .dx,
        tester.getTopLeft(clave('titulo-tarjeta')).dx,
      );
      // S-F5 · Un solo botón principal en la tarjeta.
      expect(
        find.descendant(
          of: clave('tarjeta-punto'),
          matching: find.byType(Boton),
        ),
        findsOneWidget,
      );
      // S-F12 · A todos se llega arrastrando la tarjeta, como con el dedo.
      for (final c in ['ir-aqui', 'recogerme-aqui', 'guardar-punto']) {
        for (var i = 0; i < 6; i++) {
          if (clave(c).hitTestable().evaluate().isNotEmpty) break;
          // Desde dentro de la hoja: la tarjeta puede ser más alta que lo que se ve.
          await tester.dragFrom(const Offset(180, 620), const Offset(0, -150));
          await tester.pumpAndSettle();
        }
        expect(clave(c).hitTestable(), findsOneWidget, reason: c);
      }
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('S-F5 · al terminar el viaje se cierra la ficha del conductor', (
    tester,
  ) async {
    await abrir(tester);
    await tester.tap(marcador(TipoTransporte.moto));
    await tester.pumpAndSettle();
    expect(clave('tarjeta-transporte'), findsOneWidget);

    final control = ProviderScope.containerOf(
      tester.element(find.byType(MaterialApp)),
    ).read(pedidoEnCursoProvider.notifier);
    final ahora = tester.binding.clock.now();
    EnCurso viaje(EstadoSolicitud estado) => EnCurso(
      solicitud: Solicitud(
        id: 's1',
        estado: estado,
        caducaEn: ahora.add(const Duration(minutes: 20)),
      ),
      caduca: ahora.add(const Duration(minutes: 20)),
    );
    control.poner(viaje(EstadoSolicitud.asignada));
    await tester.pumpAndSettle();
    expect(clave('tarjeta-transporte'), findsOneWidget);
    control.poner(viaje(EstadoSolicitud.completada));
    await tester.pumpAndSettle();
    expect(clave('tarjeta-transporte'), findsNothing);
  });
}
