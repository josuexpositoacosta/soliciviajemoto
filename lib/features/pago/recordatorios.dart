/// Los avisos del teléfono antes de vencer: dos como mucho, con lo que ya trajo `abrir_app`. Si hay un viaje, el teléfono
/// los deja para después (`RecordatorioPago.kt`). Y aparte, uno por cada pago que quedó a medias. Salen aunque se reinicie el
/// teléfono y no se abra la app.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/core/hora_cuba.dart';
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
  final antes = l?.pagarAntes;
  if (l == null ||
      !l.valida ||
      antes == null ||
      enRevision ||
      l.esperando) {
    return const [];
  }
  final cobro = l.cobroDesde;
  final dia = enCuba(antes);
  return [
    for (final dias in diasDeAviso)
      if (momentoEnCuba(dia.ano, dia.mes, dia.dia - dias, 10)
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

/// El aviso del pago en curso: no volvió, quedó sin mandar o falta su número. null si no le queda nada por hacer. La hora es la
/// de la ficha y no cambia al abrir la app: quien lo recibe sabe si ya salió.
Recordatorio? recordatorioPago(PagoGuardado guardado) {
  final f = guardado.enCurso;
  final cuando = f?.recordar;
  if (f == null || cuando == null) return null;
  final (String, String)? textos;
  if (f.sinMandar) {
    textos = (
      'Tu pago está sin mandar',
      f.porMandar
          ? 'Abre la app con internet para que salga. No pagues otra vez.'
          : 'Ábrelo para terminar de mandarlo. No pagues otra vez.',
    );
  } else if (f.sinContestar) {
    textos = ('¿Llegaste a pagar?', 'Abre la app para terminar tu pago.');
  } else if (f.porBuscar) {
    textos = (
      'Busca el número de tu pago',
      f.desdeOtro
          ? 'Está en el SMS de quien pagó. Pídeselo y ponlo en la app. No pagues otra vez.'
          : 'Sale entre tus 10 últimas operaciones. Abre la app y te decimos cómo. No pagues otra vez.',
    );
  } else {
    textos = null;
  }
  return textos == null
      ? null
      : (cuando: cuando, titulo: textos.$1, texto: textos.$2);
}

/// Uno o ninguno. null = todavía no se sabe. Al salir de la cuenta, ninguno.
final recordatorioPagoProvider = Provider<List<Recordatorio>?>((ref) {
  final guardado = ref.watch(pagoGuardadoProvider);
  return guardado.cargado ? [?recordatorioPago(guardado)] : null;
});
