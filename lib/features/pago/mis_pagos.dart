/// Lo que se enseña en «Mis pagos» (PA6). Lógica pura: junta lo que dice el servidor con lo último que quedó en el teléfono.
library;

import 'package:soliciviajemoto/features/pago/en_espera.dart';
import 'package:soliciviajemoto/features/pago/mi_pago.dart';

/// Un pago que ya tiene el servidor.
class PagoDeAntes {
  const new({
    required this.clave,
    required this.paso,
    this.importe,
    this.moneda,
    this.en,
    this.corto,
    this.hasta,
    this.motivo,
    this.deMas = false,
    this.efectivo = false,
    this.parte = false,
    this.falta,
  });

  /// Sin repetirse en la lista.
  final String clave;
  final PasoEspera paso;
  final num? importe;
  final String? moneda;
  final DateTime? en;

  /// El número corto del aviso, para decirlo por teléfono.
  final int? corto;
  final DateTime? hasta;
  final String? motivo;
  final bool deMas;
  final bool efectivo;

  /// Contó para su plan sin completarlo: no dio días.
  final bool parte;

  /// Lo que falta todavía tras esa parte. null: ya se completó, o no es una parte.
  final num? falta;

  /// Sigue abierto: «Tu pago» tiene algo que decir de él.
  bool get abierto =>
      paso.loTiene || paso == PasoEspera.rechazado || falta != null;
}

/// Una página de `mis_avisos_pago`.
typedef PaginaAvisos = ({List<AvisoServidor> avisos, bool mas});

PaginaAvisos paginaAvisos(Map<String, dynamic> f) {
  final filas = f['filas'];
  if (filas is! List) throw const FormatException('mis_avisos_pago sin filas');
  return (
    avisos: [
      for (final fila in filas)
        if (fila is Map) ?AvisoServidor.desde(fila),
    ],
    mas: f['mas'] == true,
  );
}

/// Del último al primero. [servidor]: lo que contestó, o null si no se pudo preguntar; entonces, lo último que se vio
/// ([visto]). [mas]: quedan otros más viejos por pedir. [aqui]: los que ya salen en «Sin mandar».
///
/// Lo cobrado en efectivo no tiene aviso: sale de [visto]. Lo empezado y sin contestar no es un pago.
List<PagoDeAntes> pagosDeAntes({
  required List<AvisoServidor>? servidor,
  required MiPago? visto,
  bool mas = false,
  Set<String> aqui = const {},
}) {
  final avisos = servidor ?? visto?.avisos ?? const <AvisoServidor>[];
  final confirmados = [
    for (final a in avisos)
      if (a.hasta case final hasta?) hasta,
  ];
  final ultimo = mas ? avisos.lastOrNull?.en : null;
  // Una parte no dice «hasta»: su aviso es el primero sin él de antes de contarse. De ahí sale cuánto llegó; el aviso lleva lo que debía.
  final partes = [...?visto?.historial.where((h) => h.parte && h.medio == 'transferencia')]
    ..sort((a, b) => a.en.compareTo(b.en));
  final deParte = <String, PagoHecho>{};
  for (final a in avisos.reversed) {
    final en = a.en;
    if (a.paso != PasoEspera.confirmado || a.hasta != null || en == null) {
      continue;
    }
    final h = partes.where((h) => !h.en.isBefore(en)).firstOrNull;
    if (h == null) continue;
    deParte[a.id] = h;
    partes.remove(h);
  }
  final lista = [
    for (final a in avisos)
      if (a.paso != PasoEspera.empezado && !aqui.contains(a.id))
        PagoDeAntes(
          clave: a.id,
          paso: a.paso,
          importe: a.falta != null || deParte[a.id] != null
              ? deParte[a.id]?.importe
              : a.importe,
          moneda: a.moneda,
          en: a.en,
          corto: a.corto,
          hasta: a.hasta,
          motivo: a.motivo,
          deMas: a.deMas,
          parte: a.falta != null || deParte[a.id] != null,
          falta: a.falta,
        ),
    for (final h in visto?.historial ?? const <PagoHecho>[])
      // Con su aviso delante no se repite. Los más viejos que lo cargado salen al llegar allí.
      if (!confirmados.any((c) => c == h.hasta) &&
          !deParte.containsValue(h) &&
          (ultimo == null || h.en.isAfter(ultimo)))
        PagoDeAntes(
          clave: 'hecho-${h.en.toIso8601String()}',
          paso: PasoEspera.confirmado,
          importe: h.importe,
          moneda: h.moneda,
          en: h.en,
          hasta: h.hasta,
          efectivo: h.medio == 'efectivo',
          parte: h.parte,
        ),
  ];
  final orden = {for (final (i, p) in lista.indexed) p.clave: i};
  return lista..sort((a, b) {
    final (x, y) = (a.en, b.en);
    final porFecha = x == null || y == null ? 0 : y.compareTo(x);
    return porFecha != 0 ? porFecha : orden[a.clave]! - orden[b.clave]!;
  });
}
