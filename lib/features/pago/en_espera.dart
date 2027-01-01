/// En qué está un pago que aún no se ha cerrado, según el servidor (docs/17, «La lista de espera»). Lo dicen `mi_pago`,
/// `avisar_pago` y la licencia.
library;

enum PasoEspera {
  /// Se le enseñó a dónde pagar y no ha dicho si pagó.
  empezado('empezado'),
  esperando('esperando'),

  /// Llegó su dinero y falta confirmarlo.
  encontrado('encontrado'),

  /// Lo está mirando una persona.
  aMano('a_mano'),
  confirmado('confirmado'),
  rechazado('rechazado'),

  /// Uno que esta versión no conoce.
  otro('otro');

  new(this.clave);

  /// null si no viene nada.
  static PasoEspera? de(Object? v) => v is! String
      ? null
      : values.where((p) => p.clave == v).firstOrNull ?? otro;

  /// Como lo escribe el servidor.
  final String clave;

  /// Contestó, el servidor lo tiene y no está decidido. Uno desconocido cuenta como que sí.
  bool get loTiene => switch (this) {
    esperando || encontrado || aMano || otro => true,
    empezado || confirmado || rechazado => false,
  };
}

class EnEspera {
  const new(this.paso, {this.antes, this.pausa});

  /// `{"estado": …, "antes": …, "pausa": …}`. null si no hay nada o no se entiende.
  static EnEspera? desde(Object? f) {
    if (f is! Map) return null;
    final paso = PasoEspera.de(f['estado']);
    final pausa = f['pausa'];
    return paso == null
        ? null
        : EnEspera(
            paso,
            antes: fechaDe(f['antes']),
            pausa: pausa is String ? pausa : null,
          );
  }

  static DateTime? fechaDe(Object? v) =>
      v is String ? DateTime.tryParse(v) : null;

  final PasoEspera paso;

  /// Cuándo se cumplen las horas para encontrarlo. Nadie queda en pausa por eso. Solo con [PasoEspera.esperando].
  final DateTime? antes;

  /// Por una regla del pago no le deja trabajar: `ya`, o `al_vencer` los días que le quedan. null: no es el caso, o el servidor no lo dice.
  final String? pausa;

  bool get enPausa => pausa == 'ya';

  bool get loTiene => paso.loTiene;

  Map<String, dynamic> aMapa() => {
    'estado': paso.clave,
    'antes': ?antes?.toIso8601String(),
    'pausa': ?pausa,
  };
}
