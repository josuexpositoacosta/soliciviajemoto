/// Lo que contestan `mi_pago` y `avisar_pago` (docs/15-control-cobro-y-ayuda.md).
library;

/// La tarjeta de quien cobra. Solo vive en la memoria de la pantalla de pago: no se guarda ni se escribe en registros.
class DatosCobro {
  const new({this.id, this.tarjeta, this.titular, this.telefono});

  /// Cuál es, para apuntar la que se enseñó. El servidor aún no lo manda (8B2).
  final String? id;

  final String? tarjeta;
  final String? titular;
  final String? telefono;
}

class Plan {
  const new({required this.importe, required this.moneda, required this.dias});

  final num importe;
  final String moneda;
  final int dias;
}

class PagoHecho {
  const new({
    required this.en,
    required this.importe,
    required this.moneda,
    this.medio,
    this.hasta,
  });

  final DateTime en;
  final num importe;
  final String moneda;
  final String? medio;
  final DateTime? hasta;
}

class MiPago {
  const new({
    this.gratis = false,
    this.debe = false,
    this.deuda,
    this.plan,
    this.despues,
    this.vence,
    this.para,
    this.estado,
    this.motivo,
    this.cobro,
    this.whatsapp,
    this.historial = const [],
  });

  factory desde(Map<String, dynamic> f) {
    final plan = f['plan'] as Map?;
    final cobro = f['cobro'] as Map?;
    return MiPago(
      gratis: f['gratis'] == true,
      debe: f['debe'] == true,
      deuda: f['deuda'] as String?,
      plan: plan == null
          ? null
          : Plan(
              importe: plan['importe'] as num,
              moneda: plan['moneda'] as String,
              dias: (plan['dias'] as num).toInt(),
            ),
      despues: f['despues'] as String?,
      vence: _fecha(f['vence']),
      para: _fecha(f['para']),
      estado: f['estado'] as String?,
      motivo: f['motivo'] as String?,
      cobro: cobro == null
          ? null
          : DatosCobro(
              id: cobro['id'] as String?,
              tarjeta: cobro['tarjeta'] as String?,
              titular: cobro['titular'] as String?,
              telefono: cobro['telefono'] as String?,
            ),
      whatsapp: f['whatsapp'] as String?,
      historial: [
        for (final p in (f['historial'] as List?) ?? const [])
          PagoHecho(
            en: _fecha((p as Map)['en'])!,
            importe: p['importe'] as num,
            moneda: p['moneda'] as String,
            medio: p['medio'] as String?,
            hasta: _fecha(p['hasta']),
          ),
      ],
    );
  }

  static DateTime? _fecha(Object? v) =>
      v is String ? DateTime.tryParse(v) : null;

  /// Lo que se puede guardar en el teléfono: todo menos a dónde pagar.
  static Map<String, dynamic> sinTarjeta(Map<String, dynamic> f) =>
      {...f}..remove('cobro');

  final bool gratis;
  final bool debe;

  /// Cuál es la deuda. El servidor aún no la manda (8B2).
  final String? deuda;
  final Plan? plan;

  /// Lo que se pagará después, si lo de ahora es de otro plan.
  final String? despues;
  final DateTime? vence;

  /// El día en que la cuenta queda en pausa.
  final DateTime? para;

  /// `en_revision`, `rechazado` o nada.
  final String? estado;
  final String? motivo;
  final DatosCobro? cobro;
  final String? whatsapp;
  final List<PagoHecho> historial;

  bool get enRevision => estado == 'en_revision';
  bool get rechazado => estado == 'rechazado';
}

/// Lo que contesta `avisar_pago`.
class ResultadoAviso {
  const new(this.estado, {this.hasta, this.motivo});

  factory desde(Map<String, dynamic> f) => ResultadoAviso(
    f['estado'] as String,
    hasta: MiPago._fecha(f['hasta']),
    motivo: f['motivo'] as String?,
  );

  /// `en_revision`, `confirmado` o `rechazado`.
  final String estado;
  final DateTime? hasta;
  final String? motivo;
}

/// «500 CUP», sin decimales de más.
String dinero(num importe, String moneda) =>
    '${importe == importe.roundToDouble() ? importe.toInt() : importe} $moneda';
