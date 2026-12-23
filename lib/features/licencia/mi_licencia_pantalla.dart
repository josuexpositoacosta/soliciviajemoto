import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/cabecera.dart';
import 'package:soliciviajemoto/core/ui/fila.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/features/licencia/licencia.dart';
import 'package:soliciviajemoto/features/licencia/volver_a_comprobar.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart' show Nota;

/// «Mi prueba» o «Mi plan», desde el perfil: cuántos días quedan. Cuando se acaba, el router abre `LicenciaPantalla`.
class MiLicenciaPantalla extends ConsumerWidget {
  const new({super.key});

  static void abrir(BuildContext context) => Navigator.of(context)
      .push(MaterialPageRoute<void>(builder: (_) => const MiLicenciaPantalla()))
      .ignore();

  static String titulo(Licencia? l) =>
      l?.tipo == TipoLicencia.suscripcion ? 'Mi plan' : 'Mi prueba';

  /// «Te quedan 21 días».
  static String dias(Licencia l) => switch (l.dias) {
    <= 0 => 'Hoy es tu último día',
    1 => 'Te queda 1 día',
    final n => 'Te quedan $n días',
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = ref.watch(licenciaProvider).value;
    final que = l?.tipo == TipoLicencia.suscripcion
        ? 'de tu plan'
        : 'de prueba';
    return PantallaConPie(
      cabecera: Cabecera(titulo: titulo(l)),
      cuerpo: [
        MensajeCentrado(
          icono: Icons.schedule,
          tono: Tono.primario,
          titulo: l == null
              ? 'Aún no pudimos comprobar tu licencia'
              : '${dias(l)} $que',
          detalle:
              'Tus datos y tus conductores guardados seguirán ahí al terminar.',
        ),
        const Nota(
          texto: 'Muy pronto podrás activar tu plan desde aquí, por transferencia.',
          icono: Icons.info,
        ),
      ],
      pie: const [
        VolverAComprobar(
          tipo: TipoBoton.tonal,
          siBien: 'Comprobado ahora mismo.',
        ),
      ],
    );
  }
}
