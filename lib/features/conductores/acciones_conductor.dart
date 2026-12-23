import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/features/pedidos/formato.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_viaje.dart';
import 'package:soliciviajemoto/features/pedidos/telefono.dart';

/// Marcar el [telefono]: no necesita internet.
void llamarA(BuildContext context, WidgetRef ref, String telefono) =>
    abrirFuera(
      context,
      ref.read(telefonoProvider).llamar(telefono),
      siNo: 'No se pudo abrir. Marca tú el $telefono.',
    ).ignore();

void enviarSmsA(BuildContext context, WidgetRef ref, String telefono) =>
    abrirFuera(
      context,
      ref.read(telefonoProvider).sms(telefono),
      siNo: 'No se pudo abrir. Escribe tú al $telefono.',
    ).ignore();

/// «Pedirle» y, al lado, botones redondos: SMS y Llamar si se sabe su [telefono], y [otros].
class PedirleYMas extends ConsumerWidget {
  const new({
    required this.nombre,
    required this.alPedir,
    super.key,
    this.telefono,
    this.otros = const [],
  });

  final String nombre;
  final VoidCallback alPedir;
  final String? telefono;
  final List<Widget> otros;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final quien = primerNombre(nombre);
    final pedir = Boton(
      key: const Key('pedirle'),
      texto: 'Pedirle',
      icono: Icons.hail,
      alto: Medidas.altoToque,
      alPulsar: alPedir,
    );
    final redondos = [
      ...otros,
      if (telefono case final telefono?) ...[
        BotonRedondo(
          key: const Key('boton-sms'),
          icono: Icons.sms,
          descripcion: 'Enviar SMS a $quien',
          alPulsar: () => enviarSmsA(context, ref, telefono),
        ),
        BotonRedondo(
          key: const Key('boton-llamar'),
          icono: Icons.call,
          descripcion: 'Llamar a $quien',
          tono: TonoRedondo.exito,
          alPulsar: () => llamarA(context, ref, telefono),
        ),
      ],
    ];
    if (redondos.isEmpty) return pedir;
    // Con la letra grande, o si son muchos, no caben al lado.
    if (redondos.length > 2 ||
        MediaQuery.textScalerOf(context).scale(1) > 1.5) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          pedir,
          const SizedBox(height: Medidas.sm),
          Wrap(spacing: Medidas.sm, children: redondos),
        ],
      );
    }
    return Row(
      children: [
        Expanded(child: pedir),
        for (final b in redondos) ...[const SizedBox(width: Medidas.sm), b],
      ],
    );
  }
}
