import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/core/hora_cuba.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/core/ui/viaje.dart' show Hoja;
import 'package:soliciviajemoto/features/pedidos/formato.dart';
import 'package:soliciviajemoto/features/pedidos/pedido.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_viaje.dart';
import 'package:soliciviajemoto/features/pedidos/telefono.dart';
import 'package:soliciviajemoto/features/perfil/transporte.dart';

/// «Voy en moto con Yunior Pérez (Suzuki, roja, chapa P123456) a Hospital. Recogida: 22/12 a las 15:30.»
///
/// Corto, que por SMS se paga por trozos; con la fecha y no «hoy», que se puede leer otro día. Sin el teléfono del
/// conductor: no es quien comparte.
///
/// De un domicilio no dice a dónde va: es la casa de otra persona.
String textoParaCompartir(Viaje v, {required bool de24}) {
  final tipo = v.tipo;
  final paquete = v.domicilio != null;
  final transporte = paquete
      ? 'Mando un domicilio'
      : tipo == null || tipo == TipoTransporte.otro
      ? 'Voy de viaje'
      : 'Voy en ${tipo.nombre.toLowerCase()}';
  final sennas = [
    ?v.marca,
    ?v.color?.toLowerCase(),
    if (v.chapa case final chapa?) 'chapa $chapa',
  ].join(', ');
  final dia = enCuba(v.recogidaEn);
  return '$transporte con ${v.nombre}'
      '${sennas.isEmpty ? '' : ' ($sennas)'}'
      '${v.destino == null || paquete ? '' : ' a ${v.destino}'}. '
      'Recogida: ${dia.dia}/${dia.mes} a las ${horaTexto(v.recogidaEn, de24: de24)}';
}

/// Enseña lo que se va a mandar y abre el menú de compartir.
Future<void> compartirViaje(
  BuildContext context,
  WidgetRef ref,
  Viaje viaje,
) async {
  final texto = textoParaCompartir(
    viaje,
    de24: MediaQuery.alwaysUse24HourFormatOf(context),
  );
  final telefono = ref.read(telefonoProvider);
  final si = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _Compartir(texto, domicilio: viaje.domicilio != null),
  );
  if (!(si ?? false) || !context.mounted) return;
  await abrirFuera(
    context,
    telefono.compartir(texto),
    siNo: 'No se pudo abrir el menú de compartir.',
  );
}

class _Compartir extends StatelessWidget {
  const new(this.texto, {required this.domicilio});

  final String texto;
  final bool domicilio;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    child: Hoja(
      children: [
        Text(
          domicilio ? 'Compartir quién lo lleva' : 'Compartir tu viaje',
          style: Theme.of(context).textTheme.titleLarge,
        ),
        Tarjeta(
          color: Paleta.de(context).superficieAlta,
          child: Text(
            texto,
            key: const Key('texto-compartir'),
            style: const TextStyle(fontSize: Letra.cuerpo),
          ),
        ),
        const Nota(
          texto: 'Solo este texto. No verán dónde estás.',
          icono: Icons.lock,
        ),
        Boton(
          key: const Key('confirmar-si'),
          texto: 'Elegir a quién',
          icono: Icons.share,
          alPulsar: () => Navigator.of(context).pop(true),
        ),
        Boton(
          key: const Key('confirmar-no'),
          texto: 'Volver',
          tipo: TipoBoton.tonal,
          alPulsar: () => Navigator.of(context).pop(false),
        ),
        SizedBox(height: MediaQuery.paddingOf(context).bottom),
      ],
    ),
  );
}
