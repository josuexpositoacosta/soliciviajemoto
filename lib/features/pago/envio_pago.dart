import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/features/pago/ficha_pago.dart';
import 'package:soliciviajemoto/features/pago/mi_pago.dart';
import 'package:soliciviajemoto/features/pago/pago_repositorio.dart';

/// Lo que se manda de un pago. Repetido, sale igual y con el mismo [id].
class AvisoPago {
  const new({
    required this.id,
    required this.respuesta,
    this.numero,
    this.origen,
    this.deuda,
    this.importe,
    this.tarjetaId,
    this.hace,
  });

  factory de(FichaPago f, {Duration? hace}) => AvisoPago(
    id: f.id,
    respuesta: f.respuesta ?? RespuestaPago.noSe,
    numero: f.numero.isEmpty ? null : f.numero,
    origen: f.origen,
    deuda: f.datos.deuda,
    importe: f.datos.importe,
    tarjetaId: f.datos.tarjetaId,
    hace: hace,
  );

  final String id;
  final RespuestaPago respuesta;
  final String? numero;

  /// `sms`, `lista` o `escrito`.
  final String? origen;
  final String? deuda;
  final num? importe;
  final String? tarjetaId;

  /// Cuánto hace que contestó, si se sabe.
  final Duration? hace;
}

/// Lo único que cambia cuando el servidor entienda el id de cada aviso (8B2).
abstract class ServidorAvisos {
  /// El mismo id es siempre el mismo pago. Sin esto no se repite solo un aviso sin número: si la deuda ya se pagó, el
  /// servidor de hoy lo apunta a la siguiente.
  bool get aceptaId;

  /// Lanza lo mismo que [PagoRepositorio.avisarPago], y [FormatException] si la respuesta no se entiende.
  Future<ResultadoAviso> avisar(AvisoPago aviso);
}

/// El contrato de hoy: `avisar_pago(p_numero)`.
class AvisosPorNumero implements ServidorAvisos {
  const new(this._repositorio);

  final PagoRepositorio _repositorio;

  @override
  bool get aceptaId => false;

  @override
  Future<ResultadoAviso> avisar(AvisoPago aviso) async {
    final r = await _repositorio.avisarPago(aviso.numero);
    if (r['estado'] is! String) {
      throw const FormatException('avisar_pago sin estado');
    }
    return ResultadoAviso.desde(r);
  }
}

final servidorAvisosProvider = Provider<ServidorAvisos>(
  (ref) => AvisosPorNumero(ref.watch(pagoRepositorioProvider)),
);
