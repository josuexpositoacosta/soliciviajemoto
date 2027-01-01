import 'dart:math';

import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/features/licencia/licencia.dart';
import 'package:soliciviajemoto/features/pago/en_espera.dart';

/// Lo último que dijo el servidor sobre la licencia y cuánto hace, para decidir sin red.
///
/// El tiempo se mide con el contador de Android, que no cambia al poner la hora. Tras reiniciar, o si no hay contador, con
/// la hora. Lo ya contado nunca baja. Si la hora no cuadra se sigue trabajando con lo que se sabe seguro que pasó: puede
/// ser un teléfono que se quedó sin batería, y lo aclara el servidor al volver la red.
class CopiaLicencia {
  const new({
    required this.servidor,
    required this.comprobada,
    required this.vista,
    required this.sinComprobar,
    this.arranque,
  });

  /// Recién comprobada (o, si nunca se ha podido, empieza a contar la gracia).
  const new nueva(this.servidor, DateTime ahora, [this.arranque])
    : comprobada = ahora,
      vista = ahora,
      sinComprobar = Duration.zero;

  /// Lo guardado por una versión anterior solo trae las horas: lo pasado sale de ellas.
  factory desde(Map<String, dynamic> f) {
    final l = f['licencia'] as Map<String, dynamic>?;
    DateTime hora(String campo) =>
        DateTime.fromMillisecondsSinceEpoch(f[campo] as int);
    final comprobada = hora('comprobada');
    final vista = hora('vista');
    final pasado = f['pasado'] as int?;
    final numero = f['arranque'] as int?;
    final ms = f['ms'] as int?;
    return CopiaLicencia(
      servidor: l == null ? null : Licencia.desde(l),
      comprobada: comprobada,
      vista: vista,
      sinComprobar: pasado == null
          ? _mayor(vista.difference(comprobada), Duration.zero)
          : Duration(milliseconds: pasado),
      arranque: numero == null || ms == null ? null : (numero: numero, ms: ms),
    );
  }

  /// Cuánto se puede usar la app sin poder comprobar la licencia.
  static const gracia = Duration(hours: 72);

  /// Ajustes normales de la hora del teléfono.
  static const _tolerancia = Duration(minutes: 5);

  /// null = el servidor dijo que aún no hay licencia, o nunca respondió.
  final Licencia? servidor;

  /// La hora que tenía el teléfono al comprobarla.
  final DateTime comprobada;

  /// La hora que tenía la última vez que se miró.
  final DateTime vista;

  /// Cuánto hace de la comprobación.
  final Duration sinComprobar;

  /// El contador de Android la última vez que se miró. null si no lo dijo.
  final Arranque? arranque;

  static Duration _mayor(Duration a, Duration b) => a > b ? a : b;

  /// Pasa el tiempo: ahora el teléfono tiene esta hora y este contador.
  CopiaLicencia a(DateTime ahora, [Arranque? contador]) => CopiaLicencia(
    servidor: servidor,
    comprobada: comprobada,
    vista: ahora,
    sinComprobar: _pasado(ahora, contador),
    arranque: contador,
  );

  /// El servidor busca su pago. A quien estaba en el margen ya no se le cuenta la fecha, como hace el servidor, salvo que ese pago lo pare.
  CopiaLicencia conEspera(EnEspera espera) {
    final s = servidor;
    if (s == null || !s.valida || !espera.loTiene) return this;
    return CopiaLicencia(
      servidor: Licencia(
        estado: s.estado,
        tipo: s.tipo,
        dias: s.dias,
        esteTelefono: s.esteTelefono,
        motivo: s.motivo,
        causa: s.causa,
        pagarAntes: s.dias <= 0 && espera.pausa == null ? null : s.pagarAntes,
        cobroDesde: s.cobroDesde,
        espera: espera,
      ),
      comprobada: comprobada,
      vista: vista,
      sinComprobar: sinComprobar,
      arranque: arranque,
    );
  }

  Duration _pasado(DateTime ahora, Arranque? contador) {
    final antes = arranque;
    var seguro = sinComprobar;
    if (antes != null && contador != null) {
      if (contador.numero == antes.numero && contador.ms >= antes.ms) {
        return sinComprobar + Duration(milliseconds: contador.ms - antes.ms);
      }
      // Se reinició: al menos ha pasado lo que lleva encendido.
      if (contador.numero > antes.numero) {
        seguro += Duration(milliseconds: contador.ms);
      }
    }
    // La hora de ahora puede seguir como la última vista o como al comprobar, si entre medias estuvo mal. De las cuentas
    // posibles vale la menor.
    Duration? porHora;
    for (final d in [
      sinComprobar + ahora.difference(vista),
      ahora.difference(comprobada),
    ]) {
      if (d >= seguro - _tolerancia && (porHora == null || d < porHora)) {
        porHora = d;
      }
    }
    return _mayor(porHora ?? seguro, seguro);
  }

  /// La hora del teléfono avanzó lo mismo que el tiempo contado.
  bool get horaCuadra =>
      (vista.difference(comprobada) - sinComprobar).abs() <= _tolerancia;

  /// La gracia terminó: hace falta internet.
  bool get agotada => sinComprobar >= gracia;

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
        horaMal: !horaCuadra,
      );
    }
    if (s == null) return null;
    // Sin red solo para quien ya estaba en el margen y llega su último día. Sin fecha para pagar es gratis, y antes de
    // vencer queda el margen: decide el servidor al volver.
    final fin = s.pagarAntes;
    // Si al comprobar la hora ya pasaba de esa fecha y el servidor la dio por buena, la que está mal es la hora.
    final acabada =
        fin != null &&
        s.dias <= 0 &&
        comprobada.isBefore(fin) &&
        !comprobada.add(sinComprobar).isBefore(fin);
    return Licencia(
      estado: acabada ? EstadoLicencia.caducada : s.estado,
      tipo: s.tipo,
      dias: max(0, s.dias - sinComprobar.inDays),
      esteTelefono: s.esteTelefono,
      motivo: s.motivo,
      causa: s.causa,
      pagarAntes: s.pagarAntes,
      cobroDesde: s.cobroDesde,
      espera: s.espera,
    );
  }

  Map<String, dynamic> aMapa() => {
    'licencia': servidor?.aMapa(),
    'comprobada': comprobada.millisecondsSinceEpoch,
    'vista': vista.millisecondsSinceEpoch,
    'pasado': sinComprobar.inMilliseconds,
    'arranque': ?arranque?.numero,
    'ms': ?arranque?.ms,
  };
}
