import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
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
String textoParaCompartir(Viaje v, {required bool de24}) {
  final tipo = v.tipo;
  final transporte = tipo == null || tipo == TipoTransporte.otro
      ? 'Voy de viaje'
      : 'Voy en ${tipo.nombre.toLowerCase()}';
  final sennas = [
    ?v.marca,
    ?v.color?.toLowerCase(),
    if (v.chapa case final chapa?) 'chapa $chapa',
  ].join(', ');
  final hora = v.recogidaEn;
  return '$transporte con ${v.nombre}'
      '${sennas.isEmpty ? '' : ' ($sennas)'}'
      '${v.destino == null ? '' : ' a ${v.destino}'}. '
      'Recogida: ${hora.day}/${hora.month} a las ${horaTexto(hora, de24: de24)}';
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
  final si = await confirmar(
    context,
    titulo: 'Compartir tu viaje',
    detalle:
        'Se manda solo este texto, sin enlaces. Quien lo reciba no verá dónde estás:\n\n$texto',
    si: 'Elegir a quién',
    no: 'Volver',
    peligro: false,
  );
  if (!si || !context.mounted) return;
  await abrirFuera(
    context,
    telefono.compartir(texto),
    siNo: 'No se pudo abrir el menú de compartir.',
  );
}
