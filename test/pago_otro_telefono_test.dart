/// 8B16 · Terminar el pago en un teléfono que no es el de la cuenta: eso y nada más. Todos los datos son inventados.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soliciviajemoto/core/router/router.dart';
import 'package:soliciviajemoto/features/licencia/licencia.dart';
import 'package:soliciviajemoto/features/licencia/licencia_pantalla.dart';
import 'package:soliciviajemoto/features/pago/en_espera.dart';

import 'falsos.dart' hide guardado;
import 'inicio_test.dart' as inicio;
import 'pago_servidor_test.dart' show buscando, porPagar;
import 'pago_test.dart'
    show clave, elegirPago, hastaLaPregunta, portapapeles, pulsar;
import 'pantallas_pago_test.dart' show Pago;

Licencia enOtro({
  bool debe = false,
  PasoEspera? espera,
  DateTime? cobroDesde,
  EstadoLicencia estado = EstadoLicencia.activa,
}) => Licencia(
  estado: estado,
  tipo: TipoLicencia.suscripcion,
  dias: 3,
  esteTelefono: false,
  pagarAntes: debe ? DateTime(2027, 7, 7) : null,
  cobroDesde: cobroDesde,
  espera: espera == null ? null : EnEspera(espera),
);

const empezado = [
  {'id': 'uno', 'estado': 'empezado'},
];

const historial = [
  {
    'en': '2027-06-02T12:00:00+00:00',
    'importe': 321,
    'moneda': 'CUP',
    'medio': 'transferencia',
  },
];

/// Pagaba por adelantado: a dónde, solo si se pide así.
class Adelantado extends Pago {
  @override
  Future<Map<String, dynamic>> miPago({
    required bool adelantado,
    String? id,
    String? pasos,
  }) async {
    await super.miPago(adelantado: adelantado, id: id, pasos: pasos);
    final todo = {...porPagar, 'avisos': empezado}..remove('debe');
    return adelantado ? todo : (todo..remove('cobro'));
  }
}

void main() {
  Future<void> entrar(
    WidgetTester tester,
    Licencia licencia,
    Pago pago, {
    double escala = 1,
    double alto = 780,
    UsoFalso? uso,
  }) async {
    movil(tester, alto: alto);
    await arrancar(
      tester,
      AuthFalso(conSesion: AuthFalso.yunior),
      perfil: inicio.conductor(),
      licencia: LicenciaFalsa(licencia),
      pago: pago,
      uso: uso,
      escalaTexto: escala,
    );
  }

  void sigueEnElOtro() {
    expect(find.byType(LicenciaPantalla), findsOneWidget);
    expect(find.text('Tu cuenta está en otro teléfono'), findsOneWidget);
  }

  testWidgets('sin nada que pagar, o antes de empezar el cobro, como siempre', (
    tester,
  ) async {
    for (final l in [
      enOtro(),
      enOtro(debe: true, cobroDesde: DateTime(2100)),
    ]) {
      final pago = Pago();
      await entrar(tester, l, pago);
      sigueEnElOtro();
      expect(clave('pagar-mi-plan'), findsNothing);
      expect(clave('pago-desde-aqui'), findsNothing);
      expect(pago.pedidos, isEmpty);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    }
  });

  testWidgets('se paga y se avisa; la cuenta sigue en el otro', (tester) async {
    portapapeles(tester);
    final pago = Pago({...porPagar, 'historial': historial});
    await entrar(tester, enOtro(debe: true), pago);
    expect(clave('pago-desde-aqui'), findsOneWidget);
    await pulsar(tester, 'pagar-mi-plan');
    await hastaLaPregunta(tester);
    expect(clave('sigues-trabajando'), findsNothing);
    await pulsar(tester, 'si-pague');
    expect(pago.conIds.single['p_respuesta'], 'si');
    expect(find.text('Tu pago quedó registrado'), findsOneWidget);
    // Ni lo de otros meses ni nada con que trabajar.
    expect(find.textContaining('321 CUP'), findsNothing);
    expect(clave('ver-mis-pagos'), findsNothing);
    expect(clave('ver-solicitudes'), findsNothing);
    await pulsar(tester, 'boton-volver');
    sigueEnElOtro();
    expect(find.text('Ver mi pago'), findsOneWidget);
  });

  testWidgets('empezado en el otro: pregunta antes de enseñar dónde pagar, y es el mismo pago', (
    tester,
  ) async {
    final pago = Pago({...porPagar, 'avisos': empezado});
    await entrar(
      tester,
      enOtro(debe: true, espera: PasoEspera.empezado),
      pago,
    );
    expect(find.text('Seguir pagando'), findsOneWidget);
    await pulsar(tester, 'pagar-mi-plan');
    expect(find.text('¿Ya pagaste?'), findsOneWidget);
    expect(find.textContaining('ya estaba empezado'), findsOneWidget);
    expect(clave('elegir-banco'), findsNothing);
    await pulsar(tester, 'si-pague');
    expect(pago.conIds.single['p_id'], 'uno');
  });

  testWidgets('empezado en el otro: «Todavía no» deja seguir aquí', (
    tester,
  ) async {
    final pago = Pago({...porPagar, 'avisos': empezado});
    await entrar(tester, enOtro(debe: true), pago);
    await pulsar(tester, 'pagar-mi-plan');
    await pulsar(tester, 'todavia-no');
    expect(pago.conIds, isEmpty);
    expect(clave('copiar-tarjeta'), findsOneWidget);
  });

  testWidgets('empezado en el otro y no pagó: se cierra', (tester) async {
    final pago = Pago({...porPagar, 'avisos': empezado});
    await entrar(tester, enOtro(debe: true), pago);
    await pulsar(tester, 'pagar-mi-plan');
    pago
      ..respuesta = {'estado': 'cerrado'}
      ..datos = {...porPagar};
    await pulsar(tester, 'no-pague');
    await pulsar(tester, 'confirmar-si');
    expect(pago.conIds.single, containsPair('p_id', 'uno'));
    expect(pago.conIds.single, containsPair('p_respuesta', 'no'));
    expect(find.text('Pago cerrado'), findsOneWidget);
  });

  testWidgets('empezado por adelantado en el otro: también se termina aquí', (
    tester,
  ) async {
    final pago = Adelantado();
    await entrar(tester, enOtro(espera: PasoEspera.empezado), pago);
    await pulsar(tester, 'pagar-mi-plan');
    expect(pago.pedidos, [false, true]);
    expect(find.text('¿Ya pagaste?'), findsOneWidget);
  });

  testWidgets('los dos a la vez: avisó en el otro y aquí ya no se le deja pagar', (
    tester,
  ) async {
    final pago = Pago();
    await entrar(tester, enOtro(debe: true), pago);
    await pulsar(tester, 'pagar-mi-plan');
    await elegirPago(tester);
    pago.datos = buscando([
      {'id': 'uno', 'estado': 'esperando'},
    ]);
    salirYVolver(tester);
    await tester.pumpAndSettle();
    expect(find.text('Tu pago quedó registrado'), findsOneWidget);
    expect(clave('abrir-transfermovil'), findsNothing);
    expect(pago.conIds, isEmpty);
  });

  testWidgets('se corta internet al contestar: queda guardado y sale una vez', (
    tester,
  ) async {
    final pago = Pago({...porPagar, 'avisos': empezado});
    await entrar(tester, enOtro(debe: true), pago);
    await pulsar(tester, 'pagar-mi-plan');
    pago.sinRed = true;
    await pulsar(tester, 'si-pague');
    expect(clave('se-manda-solo'), findsOneWidget);
    // Volver sin red no lo da por no pagado.
    salirYVolver(tester);
    await tester.pumpAndSettle();
    expect(clave('se-manda-solo'), findsOneWidget);
    pago
      ..sinRed = false
      ..datos = buscando([
        {'id': 'uno', 'estado': 'esperando'},
      ]);
    await pulsar(tester, 'mandar-ahora');
    expect(pago.conIds.map((d) => (d['p_id'], d['p_respuesta'])), [
      ('uno', 'si'),
    ]);
    expect(find.text('Tu pago quedó registrado'), findsOneWidget);
  });

  testWidgets('confirmado: se dice y se vuelve, sin entrar en la cuenta', (
    tester,
  ) async {
    final pago = Pago({...porPagar, 'avisos': empezado})
      ..respuesta = {'estado': 'confirmado'};
    await entrar(tester, enOtro(debe: true), pago);
    await pulsar(tester, 'pagar-mi-plan');
    await pulsar(tester, 'si-pague');
    expect(find.text('Pago confirmado'), findsOneWidget);
    expect(find.textContaining('Ya puedes trabajar'), findsNothing);
    await pulsar(tester, 'ver-solicitudes');
    sigueEnElOtro();
  });

  testWidgets('lo demás de la cuenta no se abre, deba o no deba', (
    tester,
  ) async {
    await entrar(tester, enOtro(debe: true), Pago());
    final router = ProviderScope.containerOf(
      tester.element(find.byType(LicenciaPantalla)),
    ).read(routerProvider);
    for (final ruta in [
      Rutas.inicio,
      Rutas.conductor,
      Rutas.pedir,
      Rutas.ofertas,
      Rutas.buscarConductor,
      Rutas.ayudar,
      Rutas.invitar,
      Rutas.negocios,
      Rutas.miNegocio,
      Rutas.miDia,
      Rutas.viajeConductor('cualquiera'),
    ]) {
      router.go(ruta);
      await tester.pumpAndSettle();
      sigueEnElOtro();
    }
  });

  for (final (escala, alto) in [(1.4, 640.0), (2.0, 780.0)]) {
    testWidgets('en 360 dp con letra al ${(escala * 100).round()} %', (
      tester,
    ) async {
      final semantica = tester.ensureSemantics();
      final pago = Pago({...porPagar, 'avisos': empezado});
      await entrar(
        tester,
        enOtro(debe: true),
        pago,
        escala: escala,
        alto: alto,
      );
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      expect(tester.takeException(), isNull);
      await pulsar(tester, 'pagar-mi-plan');
      expect(tester.takeException(), isNull);
      await pulsar(tester, 'si-pague');
      expect(tester.takeException(), isNull);
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      semantica.dispose();
    });
  }
}
