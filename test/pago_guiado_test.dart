/// El pago paso a paso: cada banco y cada forma, el aviso que acompaña en Transfermóvil y salir del banco. Todo inventado.
@Timeout(Duration(seconds: 60))
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soliciviajemoto/features/pago/aviso_pasos.dart';
import 'package:soliciviajemoto/features/pago/pasos_banco.dart';

import 'falsos.dart' hide guardado;
import 'falsos.dart' as falsos show guardado;
import 'inicio_test.dart' as inicio;
import 'pago_servidor_test.dart' show buscando, porPagar;
import 'pago_test.dart'
    show clave, elegirPago, irYVolver, portapapeles, pulsar, seVe;
import 'pantallas_pago_test.dart' show Pago;
import 'pausa_test.dart' show pausa;

/// Hace lo que Android: guarda los pasos y los mueve aunque la app esté cerrada.
class AvisoFalso extends SinAvisoDePasos {
  bool puede = true;
  bool copia = true;
  final vistos = <String>[];
  List<PasoDelAviso>? pasos;
  int paso = 0;
  bool seVe = false;
  int quitados = 0;

  /// El que abrió la app sin nadie escuchando aún.
  String? pendiente;
  late final StreamController<String> _toques = StreamController.broadcast(
    onListen: () {
      final p = pendiente;
      pendiente = null;
      if (p != null) _toques.add(p);
    },
  );

  @override
  Stream<String> get toques => _toques.stream;

  /// [soloAndroid]: la app está cerrada y no se entera.
  Future<void> tocar(
    WidgetTester tester,
    String que, {
    bool soloAndroid = false,
  }) async {
    if (que != 'ya_pague') {
      paso = switch (que) {
        'atras' => paso - 1,
        'datos' => pasos!.indexWhere((p) => p.valor != null) + 1,
        _ => paso + 1,
      };
      _pintar();
      final valor = pasos![paso - 1].valor;
      if (valor != null && que != 'datos') await copiar(valor);
    }
    if (soloAndroid) {
      if (que == 'ya_pague') pendiente = que;
      return;
    }
    _toques.add(que);
    await tester.pumpAndSettle();
  }

  void _pintar() {
    seVe = true;
    vistos.add('$paso/${pasos!.length} ${pasos![paso - 1].titulo}');
  }

  @override
  Future<void> cargar(List<PasoDelAviso> pasos) async {
    this.pasos = pasos;
    paso = 1;
  }

  @override
  Future<bool> copiar(String valor) async => copia && await super.copiar(valor);

  @override
  Future<bool> mostrar({
    required int paso,
    required int total,
    required String titulo,
    required bool ultimo,
    String? detalle,
    String? copiar,
  }) async {
    expect(total, pasos!.length);
    expect(titulo, pasos![paso - 1].titulo);
    this.paso = paso;
    if (puede) _pintar();
    return puede;
  }

  @override
  Future<int?> pasoActual() async => pasos == null ? null : paso;

  @override
  Future<void> quitar() async {
    quitados++;
    pasos = null;
    seVe = false;
  }
}

/// En cuanto se le avisa, deja de decir que se debe.
class PagoAlDia extends Pago {
  @override
  Future<Map<String, dynamic>> avisarConId(Map<String, dynamic> d) {
    datos = buscando([
      {'id': d['p_id'], 'estado': 'esperando'},
    ]);
    return super.avisarConId(d);
  }
}

class SalirFalso implements SalirDelBanco {
  new(this.respuesta, [this.pago, this.explica = false]);

  final String respuesta;
  final Pago? pago;

  /// Todavía no tiene el permiso.
  final bool explica;
  bool? quiso;
  int veces = 0;

  @override
  Future<String> salir({required Future<bool> Function() explicar}) async {
    veces++;
    // Marcar puede cortar los datos: el aviso al servidor va antes.
    expect(pago?.conIds, hasLength(1));
    if (explica && !(quiso = await explicar())) return SalirDelBanco.sinPermiso;
    return respuesta;
  }
}

/// El servidor conoce también el Metropolitano.
Map<String, dynamic> get conTodos => {
  ...porPagar,
  'bancos': [
    ...porPagar['bancos'] as List,
    {'nombre': 'Metropolitano', 'codigo': '03'},
  ],
};

/// Lo escrito en la pantalla.
String leido(WidgetTester tester) => [
  for (final t in tester.widgetList<RichText>(find.byType(RichText)))
    t.text.toPlainText(),
].join('\n');

void main() {
  Future<void> abrir(
    WidgetTester tester,
    Pago pago, {
    TelefonoPagoFalso? telefono,
    LectorSmsFalso? lector,
    AvisoDePasos? aviso,
    SalirDelBanco? salir,
    ServicioTurnoFalso? servicio,
    AuthFalso? auth,
    Map<String, Object> memoria = const {},
  }) async {
    movil(tester);
    await arrancar(
      tester,
      auth ?? AuthFalso(conSesion: AuthFalso.yunior),
      perfil: inicio.conductor(),
      licencia: LicenciaFalsa(pausa('sin_pagar')),
      pago: pago,
      telefonoPago: telefono,
      avisoPasos: aviso,
      salirBanco: salir,
      servicio: servicio,
      lectorSms: lector,
      memoria: memoria,
    );
    await pulsar(tester, 'pagar-mi-plan');
  }

  Future<Map<String, Object>> apagar(WidgetTester tester) async {
    final antes = await falsos.guardado();
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    return antes;
  }

  /// Lo que nunca va en ninguna pantalla de pagar.
  void nadaPedido(WidgetTester tester) {
    expect(find.byType(TextField), findsNothing);
    expect(leido(tester).toLowerCase(), isNot(contains('omitir')));
  }

  for (final (banco, total, suyo) in [
    ('BPA', 8, 'Moneda y Tipo de cuenta a operar'),
    ('BANDEC', 8, 'Indique el monto a transferir'),
    ('METROPOLITANO', 8, 'Transferir Efectivo'),
    ('OTRO', 7, 'Busca «Transferir»'),
  ]) {
    testWidgets('$banco por Transfermóvil: sus pasos, y nada de códigos', (
      tester,
    ) async {
      final copiado = portapapeles(tester);
      final pago = Pago(conTodos);
      await abrir(tester, pago);
      await elegirPago(tester, banco: banco);
      expect(leido(tester), contains(suyo));
      for (var i = 0; i < 6 && !seVe('si-pague'); i++) {
        final texto = leido(tester);
        expect(texto, isNot(contains('*444')));
        expect(texto, isNot(contains('Toca llamar')));
        if (seVe('paso-y-flechas')) expect(texto, contains('de $total'));
        nadaPedido(tester);
        await pulsar(tester, 'abrir-transfermovil');
        await irYVolver(tester);
      }
      expect(copiado, ['0000111122223333', '500', '50000000']);
      await pulsar(tester, 'si-pague');
      expect(pago.conIds.single['p_respuesta'], 'si');
      expect(clave('marcar-salir'), findsNothing);
      expect(find.text('Tu pago quedó registrado'), findsOneWidget);
    });
  }

  for (final (banco, codigo) in [
    ('BPA', '01'),
    ('BANDEC', '02'),
    ('METROPOLITANO', '03'),
  ]) {
    testWidgets('$banco por código: entrar, transferir y salir, sin nombrar '
        'Transfermóvil', (tester) async {
      final copiado = portapapeles(tester);
      final telefono = TelefonoPagoFalso();
      final pago = Pago(conTodos);
      await abrir(tester, pago, telefono: telefono);
      await elegirPago(tester, banco: banco, porCodigo: true);
      void limpia() {
        expect(leido(tester), isNot(contains('Transfermóvil')));
        nadaPedido(tester);
      }

      limpia();
      expect(leido(tester), contains('*444*40*$codigo#'));
      await pulsar(tester, 'empezar-a-pagar');
      limpia();
      await pulsar(tester, 'marcar');
      await irYVolver(tester);
      limpia();
      await pulsar(tester, 'si-entro');
      limpia();
      await pulsar(tester, 'marcar');
      await irYVolver(tester);
      limpia();
      expect(telefono.marcados, ['*444*40*$codigo#', '*444*45#']);
      expect(copiado, ['0000111122223333']);
      await pulsar(tester, 'si-pague');
      limpia();
      // Sin quien lo marque solo, el botón.
      await pulsar(tester, 'marcar-salir');
      expect(telefono.marcados.last, '*444*70#');
      expect(clave('marcar-salir'), findsNothing);
    });
  }

  testWidgets('el banco que no tiene código no ofrece elegir la forma', (
    tester,
  ) async {
    await abrir(tester, Pago());
    await pulsar(tester, 'banco-METROPOLITANO');
    expect(clave('pasos-pago'), findsOneWidget);
    expect(clave('pagar-por-codigo'), findsNothing);
  });

  group('se recuerda', () {
    testWidgets('el banco y la forma, sin haber empezado', (tester) async {
      await abrir(tester, Pago());
      await elegirPago(tester, banco: 'BANDEC', porCodigo: true);
      final memoria = await apagar(tester);
      await abrir(tester, Pago(), memoria: memoria);
      expect(find.text('Esto vas a hacer'), findsOneWidget);
      expect(leido(tester), contains('BANDEC, por código'));
      // Se puede cambiar.
      await pulsar(tester, 'cambiar-pago');
      await pulsar(tester, 'pagar-con-app');
      expect(leido(tester), contains('BANDEC, Transfermóvil'));
    });

    testWidgets('el paso por el que iba', (tester) async {
      portapapeles(tester);
      await abrir(tester, Pago());
      await elegirPago(tester, banco: 'BANDEC');
      // Mira los primeros pasos sin abrir nada, y copia.
      await pulsar(tester, 'abrir-transfermovil');
      expect(leido(tester), contains('5 de 8'));
      final memoria = await apagar(tester);
      await abrir(tester, Pago(), memoria: memoria);
      // Pudo pagar: antes se le pregunta.
      await pulsar(tester, 'todavia-no');
      expect(leido(tester), contains('5 de 8'));
      expect(find.text('Copiar 500 y volver'), findsOneWidget);
    });

    testWidgets('por código, dentro del banco', (tester) async {
      portapapeles(tester);
      await abrir(tester, Pago());
      await elegirPago(tester, porCodigo: true);
      await pulsar(tester, 'empezar-a-pagar');
      await pulsar(tester, 'marcar');
      await pulsar(tester, 'si-entro');
      final memoria = await apagar(tester);
      await abrir(tester, Pago(), memoria: memoria);
      // Quizá el banco ya lo sacó.
      expect(find.text('¿Sigues dentro de tu banco?'), findsOneWidget);
      await pulsar(tester, 'si-entro');
      expect(find.text('Copiar tarjeta y marcar'), findsOneWidget);
    });

    testWidgets('solo para quien lo eligió', (tester) async {
      final auth = AuthFalso(conSesion: AuthFalso.yunior);
      await abrir(tester, Pago(), auth: auth);
      await elegirPago(tester);
      await auth.salir();
      await tester.pumpAndSettle();
      expect((await falsos.guardado()).toString(), isNot(contains('BPA')));
    });
  });

  testWidgets('con las flechas se va y se vuelve; del último, la pregunta', (
    tester,
  ) async {
    portapapeles(tester);
    await abrir(tester, Pago());
    await elegirPago(tester);
    await pulsar(tester, 'abrir-transfermovil');
    await irYVolver(tester);
    await pulsar(tester, 'paso-anterior');
    expect(find.text('Copiar tarjeta y volver'), findsOneWidget);
    for (var i = 0; i < 4; i++) {
      await pulsar(tester, 'paso-siguiente');
    }
    expect(leido(tester), contains('8 de 8'));
    await pulsar(tester, 'paso-siguiente');
    expect(find.text('¿Ya pagaste?'), findsOneWidget);
  });

  group('el aviso en Transfermóvil', () {
    testWidgets('lleva de la mano hasta «Ya pagué»', (tester) async {
      final copiado = portapapeles(tester);
      final aviso = AvisoFalso();
      final pago = Pago();
      await abrir(tester, pago, aviso: aviso);
      await elegirPago(tester);
      await pulsar(tester, 'abrir-transfermovil');
      expect(aviso.vistos, ['1/8 Ve a tu banco']);
      expect(copiado, ['0000111122223333']);
      await aviso.tocar(tester, 'siguiente');
      await aviso.tocar(tester, 'atras');
      expect(leido(tester), contains('1 de 8'));
      await aviso.tocar(tester, 'datos');
      expect(leido(tester), contains('4 de 8'));
      await aviso.tocar(tester, 'copiar');
      await aviso.tocar(tester, 'siguiente');
      await aviso.tocar(tester, 'copiar');
      await aviso.tocar(tester, 'siguiente');
      expect(leido(tester), contains('8 de 8'));
      // Ya lo copió Android: la app no lo copia otra vez, que detrás no puede.
      expect(copiado, ['0000111122223333', '500', '50000000']);
      await aviso.tocar(tester, 'ya_pague');
      await pulsar(tester, 'si-pague');
      expect(pago.conIds.single['p_respuesta'], 'si');
      expect(aviso.seVe, isFalse);
      // Un toque que llegue tarde no manda otro.
      await aviso.tocar(tester, 'ya_pague');
      expect(pago.conIds, hasLength(1));
      expect(find.text('Tu pago quedó registrado'), findsOneWidget);
    });

    testWidgets('al volver a la app sigue en ese paso', (
      tester,
    ) async {
      portapapeles(tester);
      final aviso = AvisoFalso();
      await abrir(tester, Pago(), aviso: aviso);
      await elegirPago(tester);
      await pulsar(tester, 'abrir-transfermovil');
      await aviso.tocar(tester, 'siguiente', soloAndroid: true);
      await irYVolver(tester);
      expect(aviso.seVe, isTrue);
      expect(leido(tester), contains('2 de 8'));
      // Y sale otra vez por el mismo.
      await pulsar(tester, 'abrir-transfermovil');
      expect(aviso.vistos.last, startsWith('2/8'));
    });

    testWidgets('sin poder enseñarlo, al volver espera el dato siguiente', (
      tester,
    ) async {
      portapapeles(tester);
      final aviso = AvisoFalso()..puede = false;
      await abrir(tester, Pago(), aviso: aviso);
      await elegirPago(tester);
      await pulsar(tester, 'abrir-transfermovil');
      await irYVolver(tester);
      expect(leido(tester), contains('5 de 8'));
    });

    testWidgets('lo que no se pudo copiar no sale como copiado', (
      tester,
    ) async {
      final aviso = AvisoFalso()..copia = false;
      await abrir(tester, Pago(), aviso: aviso);
      await pulsar(tester, 'otras-formas');
      await pulsar(tester, 'copiar-datos');
      await pulsar(tester, 'copiar-tarjeta');
      expect(find.byIcon(Icons.copy), findsNWidgets(3));
    });

    for (var paso = 1; paso <= 8; paso++) {
      testWidgets('Android cerró la app en el paso $paso: sigue en él', (
        tester,
      ) async {
        portapapeles(tester);
        final aviso = AvisoFalso();
        await abrir(tester, Pago(), aviso: aviso);
        await elegirPago(tester);
        await pulsar(tester, 'abrir-transfermovil');
        final memoria = await apagar(tester);
        // Apagar cierra la pantalla; un corte de Android, no.
        aviso
          ..pasos = pasosDelAviso(pasosDeBancos(null).first.pasos, (
            tarjeta: '0000111122223333',
            monto: '500',
            moneda: 'CUP',
            movil: '50000000',
          ))
          ..paso = paso;
        await abrir(tester, Pago(), aviso: aviso, memoria: memoria);
        // Pudo pagar: antes se le pregunta, y «Todavía no» no cierra nada.
        expect(find.text('¿Ya pagaste?'), findsOneWidget);
        expect(aviso.pasos, isNotNull);
        await pulsar(tester, 'todavia-no');
        expect(leido(tester), contains('$paso de 8'));
      });
    }

    testWidgets('«Ya pagué» con la app cerrada: se abre su pago, se le '
        'pregunta y se manda una vez', (tester) async {
      portapapeles(tester);
      final aviso = AvisoFalso();
      final pago = PagoAlDia();
      await abrir(tester, pago, aviso: aviso);
      await elegirPago(tester);
      await pulsar(tester, 'abrir-transfermovil');
      final memoria = await apagar(tester);
      await aviso.tocar(tester, 'ya_pague', soloAndroid: true);
      await arrancar(
        tester,
        AuthFalso(conSesion: AuthFalso.yunior),
        perfil: inicio.conductor(),
        licencia: LicenciaFalsa(pausa('sin_pagar')),
        pago: pago,
        avisoPasos: aviso,
        memoria: memoria,
      );
      // Se abre un fotograma después de la pantalla de abajo.
      await tester.pump();
      await tester.pumpAndSettle();
      expect(pago.conIds, isEmpty);
      await pulsar(tester, 'si-pague');
      expect(find.text('Tu pago quedó registrado'), findsOneWidget);
      expect(pago.conIds.single['p_respuesta'], 'si');
    });

    testWidgets('sin haber salido a pagar, «Ya pagué» no manda nada', (
      tester,
    ) async {
      final aviso = AvisoFalso();
      final pago = Pago();
      await abrir(tester, pago, aviso: aviso);
      await aviso.tocar(tester, 'ya_pague');
      expect(pago.conIds, isEmpty);
    });

    testWidgets('al salir de la cuenta se quita', (tester) async {
      portapapeles(tester);
      final aviso = AvisoFalso();
      final auth = AuthFalso(conSesion: AuthFalso.yunior);
      await abrir(tester, Pago(), aviso: aviso, auth: auth);
      await elegirPago(tester);
      await pulsar(tester, 'abrir-transfermovil');
      expect(aviso.seVe, isTrue);
      await auth.salir();
      await tester.pumpAndSettle();
      expect(aviso.seVe, isFalse);
      expect(aviso.pasos, isNull);
    });

    testWidgets('el permiso se pide una sola vez', (tester) async {
      portapapeles(tester);
      final servicio = ServicioTurnoFalso()..conNotificaciones = false;
      await abrir(tester, Pago(), servicio: servicio);
      await elegirPago(tester);
      await pulsar(tester, 'abrir-transfermovil');
      await irYVolver(tester);
      await pulsar(tester, 'abrir-transfermovil');
      expect(servicio.permisosPedidos, 1);
    });
  });

  group('salir del banco', () {
    Future<Pago> registrar(
      WidgetTester tester,
      SalirFalso Function(Pago) s,
    ) async {
      portapapeles(tester);
      final pago = Pago();
      await abrir(tester, pago, salir: s(pago));
      await elegirPago(tester, porCodigo: true);
      await pulsar(tester, 'empezar-a-pagar');
      await pulsar(tester, 'marcar');
      await pulsar(tester, 'si-entro');
      await pulsar(tester, 'marcar');
      await irYVolver(tester);
      await pulsar(tester, 'si-pague');
      return pago;
    }

    testWidgets('solo: no hay nada que tocar', (tester) async {
      late SalirFalso salir;
      await registrar(tester, (p) => salir = SalirFalso('hecho', p));
      expect(salir.veces, 1);
      expect(clave('marcar-salir'), findsNothing);
      expect(find.text('Tu pago quedó registrado'), findsOneWidget);
    });

    for (final no in ['sin_permiso', 'no_se_pudo']) {
      testWidgets('$no: queda el botón', (tester) async {
        await registrar(tester, (p) => SalirFalso(no, p));
        expect(find.text('Salir de mi banco'), findsOneWidget);
      });
    }

    for (final quiere in [true, false]) {
      testWidgets('explica para qué es el permiso, y dice '
          '${quiere ? 'que sí' : 'que no'}', (tester) async {
        late SalirFalso salir;
        await registrar(tester, (p) => salir = SalirFalso('hecho', p, true));
        expect(find.textContaining('salir de tu banco por ti'), findsOneWidget);
        await pulsar(tester, quiere ? 'confirmar-si' : 'confirmar-no');
        expect(salir.quiso, quiere);
        expect(
          clave('marcar-salir'),
          quiere ? findsNothing : findsOneWidget,
        );
      });
    }

    testWidgets('confirmado al momento y sin poder salir: queda el botón', (
      tester,
    ) async {
      await registrar(tester, (p) {
        p.respuesta = {'estado': 'confirmado'};
        return SalirFalso('no_se_pudo', p);
      });
      expect(find.text('Pago confirmado'), findsOneWidget);
      await pulsar(tester, 'marcar-salir');
      expect(clave('marcar-salir'), findsNothing);
    });

    testWidgets('probó por código y pagó por Transfermóvil: no se llama', (
      tester,
    ) async {
      portapapeles(tester);
      final salir = SalirFalso('hecho');
      await abrir(tester, Pago(), salir: salir);
      await elegirPago(tester, porCodigo: true);
      await pulsar(tester, 'empezar-a-pagar');
      await pulsar(tester, 'ya-entre');
      await pulsar(tester, 'marcar');
      await irYVolver(tester);
      await pulsar(tester, 'todavia-no');
      await pulsar(tester, 'boton-volver');
      await pulsar(tester, 'cambiar-pago');
      await pulsar(tester, 'pagar-con-app');
      await pulsar(tester, 'abrir-transfermovil');
      await pulsar(tester, 'ya-termine');
      await pulsar(tester, 'si-pague');
      expect(salir.veces, 0);
      expect(clave('marcar-salir'), findsNothing);
    });

    testWidgets('por Transfermóvil no se llama', (tester) async {
      portapapeles(tester);
      final salir = SalirFalso('hecho');
      await abrir(tester, Pago(), salir: salir);
      await elegirPago(tester);
      await pulsar(tester, 'abrir-transfermovil');
      await pulsar(tester, 'ya-termine');
      await pulsar(tester, 'si-pague');
      expect(find.text('Tu pago quedó registrado'), findsOneWidget);
      expect(salir.veces, 0);
    });
  });

  group('cambia a mitad', () {
    /// Con todo copiado, sin salir de la pantalla, y el servidor dice otra cosa.
    Future<Pago> hasta(
      WidgetTester tester,
      Map<String, dynamic> nuevo, {
      AvisoFalso? aviso,
    }) async {
      portapapeles(tester);
      final pago = Pago();
      await abrir(tester, pago, aviso: aviso);
      await elegirPago(tester);
      for (var i = 0; i < 3; i++) {
        await pulsar(tester, 'abrir-transfermovil');
        await irYVolver(tester);
      }
      final memoria = await apagar(tester);
      pago.datos = {...porPagar, ...nuevo};
      await abrir(tester, pago, memoria: memoria);
      await pulsar(tester, 'todavia-no');
      return pago;
    }

    testWidgets('el importe: vuelve a ese paso y no le dice que pague otra '
        'vez', (tester) async {
      await hasta(tester, {
        'plan': {...porPagar['plan'] as Map, 'importe': 600},
      });
      expect(leido(tester), contains('5 de 8'));
      expect(find.text('Copiar 600 y volver'), findsOneWidget);
      expect(clave('importe-cambio'), findsOneWidget);
      await pulsar(tester, 'pague-el-de-antes');
      expect(find.text('¿Ya pagaste?'), findsOneWidget);
    });

    testWidgets('la tarjeta: vuelve a ese paso', (tester) async {
      await hasta(tester, {
        'cobro': {
          ...porPagar['cobro'] as Map,
          'id': 'otra',
          'tarjeta': '0000111122225555',
        },
        'tarjetas': <Object>[],
      });
      expect(leido(tester), contains('4 de 8'));
      expect(clave('tarjeta-cambio'), findsOneWidget);
    });

    testWidgets('menos pasos de por el que iba: el último', (tester) async {
      await hasta(tester, {
        'pasos': {
          'v': 'menos',
          'bancos': [
            {
              'banco': 'BPA',
              'nombre': 'BPA',
              'pasos': (pasosDeFabrica.first['pasos'] as List)
                  .skip(3)
                  .toList(),
            },
          ],
        },
      });
      expect(leido(tester), contains('5 de 5'));
    });
  });

  group('los pasos del servidor', () {
    Map<String, dynamic> con(Object pasos) => {...porPagar, 'pasos': pasos};
    final cambiados = {
      'v': 'abcd1234',
      'bancos': [
        {
          'banco': 'BPA',
          'nombre': 'BPA',
          'pasos': [
            {'tipo': 'ir', 'titulo': 'Un menú nuevo'},
            ...(pasosDeFabrica.first['pasos'] as List).skip(1),
          ],
        },
      ],
    };

    testWidgets('valen los suyos, y sin internet también', (tester) async {
      final pago = Pago(con(cambiados));
      await abrir(tester, pago);
      await elegirPago(tester);
      expect(leido(tester), contains('Un menú nuevo'));
      expect(pago.versiones.first, versionDeFabrica);
      final memoria = await apagar(tester);
      // Ya los tiene: no vuelven a venir.
      pago.datos = {...porPagar};
      await abrir(tester, pago, memoria: memoria);
      expect(pago.versiones.last, 'abcd1234');
      expect(leido(tester), contains('Un menú nuevo'));
      final despues = await apagar(tester);
      pago.sinRed = true;
      await abrir(tester, pago, memoria: despues);
      expect(leido(tester), contains('Un menú nuevo'));
    });

    for (final mal in <Object>[
      'x',
      {'v': 'z', 'bancos': <Object>[]},
      {
        'v': 'z',
        'bancos': [
          {'banco': 'BPA', 'nombre': 'BPA', 'pasos': <Object>[]},
        ],
      },
    ]) {
      testWidgets('mal puestos, los de fábrica: $mal', (tester) async {
        await abrir(tester, Pago(con(mal)));
        await elegirPago(tester);
        expect(leido(tester), contains('Menú → Bancos → BPA'));
      });
    }
  });
}
