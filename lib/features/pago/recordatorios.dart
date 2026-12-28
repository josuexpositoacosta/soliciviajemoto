/// Los avisos del teléfono antes de vencer: dos como mucho, con lo que ya trajo `abrir_app`. Si hay un viaje, el teléfono
/// los deja para después (`RecordatorioPago.kt`).
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/features/licencia/licencia.dart';
import 'package:soliciviajemoto/features/pago/pago_guardado.dart';
import 'package:soliciviajemoto/features/pago/telefono_pago.dart';
import 'package:soliciviajemoto/features/pedidos/formato.dart';

/// Cuántos días antes de la fecha para pagar, a las 10 de la mañana.
const diasDeAviso = [3, 1];

List<Recordatorio> recordatorios(
  Licencia? l,
  DateTime ahora, {
  required bool enRevision,
}) {
  final antes = l?.pagarAntes?.toLocal();
  if (l == null ||
      !l.valida ||
      antes == null ||
      enRevision ||
      l.esperando) {
    return const [];
  }
  final cobro = l.cobroDesde;
  return [
    for (final dias in diasDeAviso)
      if (DateTime(antes.year, antes.month, antes.day - dias, 10)
          case final cuando
          when cuando.isAfter(ahora) &&
              (cobro == null || cuando.isAfter(cobro)))
        (
          cuando: cuando,
          titulo: dias == 1
              ? 'Queda 1 día para pagar tu plan'
              : 'Quedan $dias días para pagar tu plan',
          texto:
              'Paga antes del ${fechaLargaTexto(antes, ahora)} para no quedar en pausa. Si ya pagaste, abre la app.',
        ),
  ];
}

/// null = todavía no se sabe: se dejan los que hubiera.
final recordatoriosProvider = Provider<List<Recordatorio>?>((ref) {
  final licencia = ref.watch(licenciaProvider);
  final guardado = ref.watch(pagoGuardadoProvider);
  if (licencia.isLoading || !licencia.hasValue || !guardado.cargado) {
    return null;
  }
  final l = licencia.value;
  if (l?.estado == EstadoLicencia.sinComprobar) return null;
  return recordatorios(
    l,
    ref.read(relojProvider)(),
    enRevision: guardado.enRevision,
  );
});
