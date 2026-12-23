import 'dart:math';

import 'package:soliciviajemoto/features/licencia/licencia.dart';

/// Lo último que dijo el servidor sobre la licencia y cuánto hace, para decidir sin red.
///
/// El tiempo pasado se mide con la hora más avanzada que se ha visto: atrasar el reloj no lo reduce, y además corta la
/// gracia hasta la próxima comprobación buena.
class CopiaLicencia {
  const new({
    required this.servidor,
    required this.comprobada,
    required this.vista,
    this.relojAtrasado = false,
  });

  /// Recién comprobada (o, si nunca se ha podido, empieza a contar la gracia).
  const new nueva(this.servidor, DateTime ahora)
    : comprobada = ahora,
      vista = ahora,
      relojAtrasado = false;

  factory desde(Map<String, dynamic> f) {
    final l = f['licencia'] as Map<String, dynamic>?;
    DateTime hora(String campo) =>
        DateTime.fromMillisecondsSinceEpoch(f[campo] as int);
    return CopiaLicencia(
      servidor: l == null ? null : Licencia.desde(l),
      comprobada: hora('comprobada'),
      vista: hora('vista'),
      relojAtrasado: f['reloj_atrasado'] as bool,
    );
  }

  /// Cuánto se puede usar la app sin poder comprobar la licencia.
  static const gracia = Duration(hours: 72);

  /// Ajustes normales de la hora del teléfono que no cuentan como atrasarla.
  static const _tolerancia = Duration(minutes: 5);

  /// null = el servidor dijo que aún no hay licencia, o nunca respondió.
  final Licencia? servidor;
  final DateTime comprobada;

  /// La hora más avanzada vista desde entonces.
  final DateTime vista;
  final bool relojAtrasado;

  Duration get sinComprobar => vista.difference(comprobada);

  CopiaLicencia a(DateTime ahora) => CopiaLicencia(
    servidor: servidor,
    comprobada: comprobada,
    vista: ahora.isAfter(vista) ? ahora : vista,
    relojAtrasado: relojAtrasado || ahora.isBefore(vista.subtract(_tolerancia)),
  );

  /// La gracia terminó: hace falta internet.
  bool get agotada => relojAtrasado || sinComprobar >= gracia;

  /// La licencia que vale ahora mismo sin preguntar al servidor.
  Licencia? get licencia {
    final s = servidor;
    // Una licencia que ya se sabía no válida sigue bloqueando.
    if (s != null && !s.valida) return s;
    if (agotada) {
      return Licencia(
        estado: EstadoLicencia.sinComprobar,
        tipo: s?.tipo ?? TipoLicencia.prueba,
        dias: 0,
      );
    }
    if (s == null) return null;
    // Sin red solo para quien ya estaba en el margen y llega su último día. Sin fecha para pagar es gratis, y antes de
    // vencer queda el margen: decide el servidor al volver.
    final fin = s.pagarAntes;
    final acabada = fin != null && s.dias <= 0 && !vista.isBefore(fin);
    return Licencia(
      estado: acabada ? EstadoLicencia.caducada : s.estado,
      tipo: s.tipo,
      dias: max(0, s.dias - sinComprobar.inDays),
      esteTelefono: s.esteTelefono,
      motivo: s.motivo,
      causa: s.causa,
      pagarAntes: s.pagarAntes,
      cobroDesde: s.cobroDesde,
    );
  }

  Map<String, dynamic> aMapa() => {
    'licencia': servidor?.aMapa(),
    'comprobada': comprobada.millisecondsSinceEpoch,
    'vista': vista.millisecondsSinceEpoch,
    'reloj_atrasado': relojAtrasado,
  };
}
