import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/core/fallos.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/features/pago/ficha_pago.dart';
import 'package:soliciviajemoto/features/pago/mi_pago.dart';
import 'package:soliciviajemoto/features/pago/pago_repositorio.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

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
    this.descuadre,
  });

  factory de(FichaPago f, {Duration? hace}) => AvisoPago(
    id: f.idAviso,
    respuesta: f.respuesta ?? RespuestaPago.noSe,
    numero: f.numero.isEmpty ? null : f.numero,
    origen: f.origen,
    deuda: f.datos.deuda,
    importe: f.descuadre?.importe ?? f.datos.importe,
    tarjetaId: f.datos.tarjetaId,
    hace: hace,
    descuadre: f.descuadre,
  );

  static const _origenes = {'sms', 'lista', 'escrito'};

  final String id;
  final RespuestaPago respuesta;
  final String? numero;

  /// `sms`, `lista` o `escrito`.
  final String? origen;
  final String? deuda;

  /// Lo que pagó, si lo dice su SMS; si no, lo que se le enseñó.
  final num? importe;
  final String? tarjetaId;

  /// Cuánto hace que contestó, si se sabe.
  final Duration? hace;

  /// Lo que dice su SMS y no cuadra.
  final Descuadre? descuadre;

  /// Los datos de `avisar_pago`. [todo] en false: como los entiende un servidor sin L9.
  Map<String, dynamic> aParametros({bool todo = true}) => {
    'p_id': id,
    'p_respuesta': respuesta.clave,
    if (numero case final numero?) ...{
      'p_numero': numero,
      // Uno desconocido haría que no aceptara el aviso entero.
      if (_origenes.contains(origen)) 'p_origen': origen,
    },
    'p_deuda': ?deuda,
    'p_importe': ?importe,
    'p_tarjeta': ?tarjetaId,
    'p_hace_s': ?hace?.inSeconds,
    if (todo) ...{
      'p_moneda': ?descuadre?.moneda,
      'p_tarjeta_fin': ?descuadre?.tarjetaFin,
    },
  };
}

/// El servidor todavía no entiende el id de cada pago (8B2) y sin él este aviso no se manda: podría abrir otra deuda, o
/// decir que pagó quien dijo que no. La ficha se queda como está.
class AvisoSinId implements Exception {
  const new();
}

/// Lo que se le pregunta y se le dice al servidor de un pago.
abstract class ServidorAvisos {
  /// El mismo id es siempre el mismo pago. Se da por hecho hasta que el servidor diga que no lo entiende.
  bool get aceptaId;

  /// `mi_pago`. Con [id], si le enseña a dónde pagar lo apunta como empezado, y manda los pasos de cada banco si no son
  /// los de [pasos].
  Future<Map<String, dynamic>> miPago({
    required bool adelantado,
    String? id,
    String? pasos,
  });

  /// [solo]: lo manda la app, no la persona. Lanza lo que lance la red, [AvisoSinId] si no se puede mandar todavía, y
  /// [FormatException] si la respuesta no se entiende.
  Future<ResultadoAviso> avisar(AvisoPago aviso, {bool solo = false});
}

/// Con el id de cada pago y, si el servidor es el de antes, con la llamada de antes: da igual cuál se publique primero.
class AvisosConId implements ServidorAvisos {
  new(this._repositorio, this._ahora);

  /// Cada cuánto se vuelve a probar con un servidor que no lo entendió: puede actualizarse con la app abierta.
  static const otraVez = Duration(hours: 1);

  /// PostgREST no tiene ninguna función con esos datos. No llegó a hacer nada.
  static const _noLoConoce = 'PGRST202';

  final PagoRepositorio _repositorio;
  final DateTime Function() _ahora;
  DateTime? _dijoQueNo;

  @override
  bool get aceptaId {
    final cuando = _dijoQueNo;
    return cuando == null || _ahora().difference(cuando).abs() >= otraVez;
  }

  /// null si el servidor no entiende el id.
  Future<Map<String, dynamic>?> _conId(
    Future<Map<String, dynamic>> Function() pedir,
  ) async {
    if (!aceptaId) return null;
    try {
      final r = await pedir();
      _dijoQueNo = null;
      return r;
    } on PostgrestException catch (e) {
      if (e.code != _noLoConoce) rethrow;
      _dijoQueNo = _ahora();
      return null;
    }
  }

  @override
  Future<Map<String, dynamic>> miPago({
    required bool adelantado,
    String? id,
    String? pasos,
  }) async =>
      (id == null
          ? null
          : await _conId(
              () => _repositorio.miPago(
                adelantado: adelantado,
                id: id,
                pasos: pasos,
              ),
            )) ??
      await _repositorio.miPago(adelantado: adelantado);

  Future<Map<String, dynamic>> _mandar(AvisoPago aviso) async {
    final d = aviso.descuadre;
    try {
      return await _repositorio.avisarConId(aviso.aParametros());
    } on PostgrestException catch (e) {
      if (e.code != _noLoConoce || d?.moneda == null && d?.tarjetaFin == null) {
        rethrow;
      }
      // Entiende el id, pero no lo que no cuadra: el aviso no espera por eso.
      return await _repositorio.avisarConId(aviso.aParametros(todo: false));
    }
  }

  @override
  Future<ResultadoAviso> avisar(AvisoPago aviso, {bool solo = false}) async {
    var r = await _conId(() => _mandar(aviso));
    if (r == null) {
      // Sin id, uno sin número repetido se apuntaría a la deuda siguiente si esta ya se pagó.
      if (aviso.respuesta == RespuestaPago.no ||
          solo && aviso.numero == null) {
        throw const AvisoSinId();
      }
      r = await _repositorio.avisarPago(aviso.numero);
    }
    return ResultadoAviso.desde(r);
  }
}

final servidorAvisosProvider = Provider<ServidorAvisos>(
  (ref) => AvisosConId(
    ref.watch(pagoRepositorioProvider),
    ref.watch(relojProvider),
  ),
);

/// Por ahora no, pero el mismo aviso valdrá dentro de un rato: no es un rechazo.
bool esPasajero(PostgrestException e) => e.code == 'PT429' || _sinTarifa(e);

/// El servidor no le pone `detail`: solo se distingue por lo que dice.
bool _sinTarifa(PostgrestException e) =>
    e.code == 'PT409' &&
    e.message.startsWith('Todavía no hay una tarifa puesta');

/// Por qué el servidor no aceptó un aviso: su `detail` si esta versión lo conoce y, si no, el código.
String motivoNegado(PostgrestException e) {
  final detalle = e.details;
  return detalle is String && _negados.containsKey(detalle)
      ? detalle
      : e.code ?? '';
}

/// Lo que se le dice a la persona, con lo que puede hacer. [motivo] es `FichaPago.negado`; null si no hay un texto para él.
String? textoNegado(String? motivo) => _negados[motivo];

const _negados = {
  'avisos_abiertos':
      'Ya estamos buscando varios pagos tuyos. Este queda guardado en tu teléfono: cuando se aclare alguno, mándalo otra vez, o escríbenos.',
  'muchos_numeros':
      'Hoy ya mandaste muchos números. Este queda guardado en tu teléfono: mándalo otra vez mañana, o escríbenos.',
};

/// Lo que se enseña cuando el servidor no acepta un aviso.
String textoRechazo(PostgrestException e) => _sinTarifa(e)
    ? 'Falta poner el precio. Es cosa nuestra, no tuya.'
    : e.code == 'PT429'
    ? 'Fueron muchos intentos seguidos.'
    : textoNegado(motivoNegado(e)) ??
          // Los demás rechazos del servidor ya vienen escritos para la persona.
          (const {'22023', 'PT409', 'PT412'}.contains(e.code)
              ? e.message
              : Fallo.servidor.mensaje);
