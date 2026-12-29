/// La tarjeta donde se paga, guardada para poder pagar sin internet (docs/17, «La tarjeta puede cambiar»). Lógica pura.
library;

import 'package:soliciviajemoto/core/reloj.dart' show Arranque;

/// Se guarda con cuándo se vio, y se borra al salir de la cuenta, al caducar o cuando el servidor deja de enseñarla.
class TarjetaGuardada {
  const new({
    required this.datos,
    required this.vista,
    this.arranque,
    this.gracia = graciaInicial,
  });

  /// Si el servidor no dice cuántos días.
  static const graciaInicial = Duration(days: 7);

  /// `tarjeta_gracia_dias` de `mi_pago`. Si no viene o no se entiende, [graciaInicial].
  static Duration graciaDe(Object? dias) =>
      dias is int && dias > 0 ? Duration(days: dias) : graciaInicial;

  /// Ajustes normales de la hora del teléfono.
  static const _tolerancia = Duration(minutes: 5);

  /// null si no se entiende.
  static TarjetaGuardada? desde(Map<String, dynamic>? f) {
    if (f == null) return null;
    final vista = f['vista'];
    final datos = f['datos'];
    final cuando = vista is String ? DateTime.tryParse(vista) : null;
    if (cuando == null || datos is! Map<String, dynamic>) return null;
    return TarjetaGuardada(
      datos: datos,
      vista: cuando,
      arranque: switch (f['arranque']) {
        {'numero': final int numero, 'ms': final int ms} => (
          numero: numero,
          ms: ms,
        ),
        _ => null,
      },
      gracia: graciaDe(f['gracia_dias']),
    );
  }

  /// `cobro` y `tarjetas` de `mi_pago`.
  final Map<String, dynamic> datos;

  /// La hora del teléfono al verla, y su contador, que no cambia al tocar la hora.
  final DateTime vista;
  final Arranque? arranque;

  /// Una tarjeta que se cambia sigue valiendo estos días desde que se vio: pasados, ya no se enseña sin internet.
  final Duration gracia;

  /// Cuánto hace que se vio. null si ya caducó o si no se puede saber: entonces no se enseña.
  Duration? hace(DateTime ahora, Arranque? contador) {
    final antes = arranque;
    var seguro = Duration.zero;
    Duration? exacto;
    if (antes != null && contador != null) {
      if (contador.numero == antes.numero && contador.ms >= antes.ms) {
        exacto = Duration(milliseconds: contador.ms - antes.ms);
      } else if (contador.numero > antes.numero) {
        // Se reinició: al menos ha pasado lo que lleva encendido.
        seguro = Duration(milliseconds: contador.ms);
      }
    }
    final porHora = ahora.difference(vista);
    // Con la hora atrasada no se sabe cuántos días han pasado.
    if (exacto == null && porHora < -_tolerancia) return null;
    final hace = exacto ?? (porHora > seguro ? porHora : seguro);
    return hace < gracia ? hace : null;
  }

  Map<String, dynamic> aMapa() => {
    'datos': datos,
    'vista': vista.toUtc().toIso8601String(),
    'gracia_dias': gracia.inDays,
    if (arranque case final a?) 'arranque': {'numero': a.numero, 'ms': a.ms},
  };
}

/// «hace 2 días», «hace 1 hora», «hace menos de 1 hora».
String haceTexto(Duration hace) => switch (hace) {
  Duration(inDays: 1) => 'hace 1 día',
  Duration(inDays: final d) when d > 1 => 'hace $d días',
  Duration(inHours: 1) => 'hace 1 hora',
  Duration(inHours: final h) when h > 1 => 'hace $h horas',
  _ => 'hace menos de 1 hora',
};
