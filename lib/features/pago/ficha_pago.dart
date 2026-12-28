/// La ficha de un pago en el diario (docs/17, «Si se interrumpe el pago»). Lógica pura: sin red y sin mirar la hora.
/// Nunca lleva el texto del SMS, el saldo ni el número entero de la tarjeta.
library;

import 'dart:convert';

import 'package:soliciviajemoto/core/reloj.dart' show Arranque;
import 'package:soliciviajemoto/features/pago/mi_pago.dart';
import 'package:soliciviajemoto/features/pago/numero_sms.dart';
import 'package:uuid/uuid.dart';

/// Los pasos que hoy se apuntan. Se guardan como texto: uno que esta versión no conozca se conserva.
abstract final class PasoPago {
  static const tarjeta = 'tarjeta';
  static const importe = 'importe';
  static const telefono = 'telefono';
  static const abrir = 'abrir';

  /// Se empezó a esperar el SMS, siempre antes de [abrir].
  static const esperarSms = 'esperar_sms';
}

/// Lo que contestó a «¿Llegaste a pagar?».
enum RespuestaPago { si, no, noSe }

/// Lo último que dijo el servidor de este pago. Cuando lo da por cerrado no hay estado: la ficha se borra.
enum ServidorPago {
  /// No consta que lo tenga.
  nada,
  loTiene,
  rechazado,

  /// Lo tuvo y ya no lo está mirando, sin decir que esté cerrado.
  olvidado,
}

/// Lo que la pantalla enseñaba al dar un paso. De la tarjeta, solo las 4 últimas.
class DatosVistos {
  const new({
    this.adelantado = false,
    this.debia = false,
    this.deuda,
    this.importe,
    this.moneda,
    this.tarjetaId,
    this.tarjetaFin,
    this.para,
    this.ultimoPago,
  });

  factory de(MiPago? p, {required bool adelantado}) => DatosVistos(
    adelantado: adelantado,
    debia: p?.debe ?? false,
    deuda: p?.deuda,
    importe: p?.plan?.importe,
    moneda: p?.plan?.moneda,
    tarjetaId: p?.cobro?.id,
    tarjetaFin: ultimas4(p?.cobro?.tarjeta),
    para: p?.para,
    ultimoPago: p == null ? null : ultimoPagoDe(p),
  );

  final bool adelantado;

  /// El servidor decía que le tocaba pagar.
  final bool debia;
  final String? deuda;
  final num? importe;
  final String? moneda;
  final String? tarjetaId;
  final String? tarjetaFin;

  /// El día de la pausa, según el servidor: dice de qué mes era lo que debía.
  final DateTime? para;

  /// Su último pago confirmado cuando empezó: `''` si no tenía ninguno, null si no se sabe.
  final String? ultimoPago;

  static String? ultimas4(String? tarjeta) {
    final cifras = tarjeta?.replaceAll(RegExp('[^0-9]'), '') ?? '';
    return cifras.length < 4 ? null : cifras.substring(cifras.length - 4);
  }

  static String ultimoPagoDe(MiPago p) =>
      p.historial.firstOrNull?.en.toUtc().toIso8601String() ?? '';
}

class FichaPago {
  const new({
    required this.id,
    required this.orden,
    this.datos = const DatosVistos(),
    this.pasos = const {},
    this.respuesta,
    this.numero = '',
    this.origen,
    this.servidor = ServidorPago.nada,
    this.numeroServidor,
    this.porMandar = false,
    this.negado,
    this.respondio,
    this.resto = const {},
  });

  /// Lo que no se puede leer: no se sabe si llegó a pagar, así que se le pregunta.
  const new dudosa(this.id, {this.orden = 0})
    : datos = const DatosVistos(),
      pasos = const {},
      respuesta = RespuestaPago.noSe,
      numero = '',
      origen = null,
      servidor = ServidorPago.nada,
      numeroServidor = null,
      porMandar = false,
      negado = null,
      respondio = null,
      resto = const {};

  /// Lee lo guardado por cualquier versión y nunca lanza. Lo que no se entiende se salta, y entonces, si no consta qué
  /// contestó, queda como «no sé».
  factory leer(String id, Object? texto) {
    final Map<String, dynamic> f;
    try {
      f = jsonDecode(texto! as String) as Map<String, dynamic>;
    } on Object {
      return FichaPago.dudosa(id);
    }
    var raro = f['v'] is! int;
    T? campo<T>(String clave) {
      final v = f[clave];
      if (v is T) return v;
      if (v != null) raro = true;
      return null;
    }

    E? uno<E extends Enum>(String clave, List<E> valores) {
      final v = campo<String>(clave);
      final e = valores.asNameMap()[v];
      if (v != null && e == null) raro = true;
      return e;
    }

    String numeroDe(String clave) {
      final v = campo<String>(clave) ?? '';
      final n = numeroValido(v) ?? '';
      if (v.isNotEmpty && n.isEmpty) raro = true;
      return n;
    }

    final fin = campo<String>('tarjeta_fin');
    final para = campo<String>('para');
    final pasos = campo<List<dynamic>>('pasos') ?? const [];
    final arranque = campo<Map<String, dynamic>>('respondio');
    final numero = numeroDe('numero');
    final numeroServidor = numeroDe('numero_servidor');
    final servidor = uno('servidor', ServidorPago.values) ?? ServidorPago.nada;
    final negado = campo<String>('negado');
    final respuesta = uno('respuesta', RespuestaPago.values);
    final porMandar = campo<bool>('por_mandar');
    final datos = DatosVistos(
      adelantado: campo<bool>('adelantado') ?? false,
      debia: campo<bool>('debia') ?? false,
      deuda: campo<String>('deuda'),
      importe: campo<num>('importe'),
      moneda: campo<String>('moneda'),
      tarjetaId: campo<String>('tarjeta_id'),
      tarjetaFin: fin != null && RegExp(r'^\d{4}$').hasMatch(fin) ? fin : null,
      para: para == null ? null : DateTime.tryParse(para),
      ultimoPago: campo<String>('ultimo_pago'),
    );
    final orden = campo<int>('orden') ?? 0;
    final origen = campo<String>('origen');
    return FichaPago(
      id: id,
      orden: orden,
      datos: datos,
      pasos: {...pasos.whereType<String>()},
      respuesta: respuesta ?? (raro ? RespuestaPago.noSe : null),
      numero: numero,
      origen: origen,
      servidor: servidor,
      numeroServidor: numeroServidor.isEmpty ? null : numeroServidor,
      // Repetir un aviso no hace daño; perderlo, sí.
      porMandar:
          porMandar ??
          (raro &&
              respuesta == RespuestaPago.si &&
              servidor == ServidorPago.nada &&
              negado == null),
      negado: negado,
      respondio: switch (arranque) {
        {'numero': final int numero, 'ms': final int ms} => (
          numero: numero,
          ms: ms,
        ),
        _ => null,
      },
      resto: {
        for (final e in f.entries)
          if (!_campos.contains(e.key)) e.key: e.value,
      },
    );
  }

  /// La forma en que se guarda. Al cambiarla, [leer] tiene que seguir entendiendo las anteriores.
  static const version = 1;

  static const _campos = {
    'v', 'orden', 'adelantado', 'debia', 'deuda', 'importe', 'moneda', //
    'tarjeta_id', 'tarjeta_fin', 'para', 'ultimo_pago', 'pasos', 'respuesta',
    'numero', 'origen', 'servidor', 'numero_servidor', 'por_mandar', 'negado',
    'respondio',
  };

  /// Un uuid creado en el teléfono: el mismo en todos los envíos de este pago.
  final String id;

  /// Cuál se empezó después, sin usar la hora.
  final int orden;
  final DatosVistos datos;
  final Set<String> pasos;
  final RespuestaPago? respuesta;

  /// El número de transacción; vacío si no lo ha dado.
  final String numero;

  /// De dónde salió el número: `sms`, `lista` o `escrito`.
  final String? origen;
  final ServidorPago servidor;

  /// Con qué número lo conoce el servidor.
  final String? numeroServidor;

  /// Contestó y el servidor todavía no ha dicho que lo sabe.
  final bool porMandar;

  /// El código con que el servidor no aceptó el aviso. No se repite solo.
  final String? negado;

  /// El contador del teléfono al contestar, que no cambia al tocar la hora.
  final Arranque? respondio;

  /// Lo que guardó una versión más nueva: se devuelve tal cual.
  final Map<String, dynamic> resto;

  bool get recibida => servidor != ServidorPago.nada;

  bool get numeroSinMandar =>
      numero.isNotEmpty && numero != (numeroServidor ?? '');

  /// Queda algo por hacer con ella en el teléfono.
  bool get aMedias =>
      respuesta != RespuestaPago.no &&
      (!recibida || porMandar || numeroSinMandar);

  /// Hay que preguntar «¿Llegaste a pagar?».
  bool get porPreguntar =>
      !recibida && (respuesta == null || respuesta == RespuestaPago.noSe);

  /// Cuánto hace que contestó. null si el teléfono se reinició entre medias: entonces no se sabe.
  Duration? hace(Arranque? ahora) {
    final antes = respondio;
    if (antes == null || ahora == null || antes.numero != ahora.numero) {
      return null;
    }
    final ms = ahora.ms - antes.ms;
    return ms < 0 ? null : Duration(milliseconds: ms);
  }

  FichaPago _con({
    DatosVistos? datos,
    Set<String>? pasos,
    RespuestaPago? Function()? respuesta,
    String? numero,
    String? origen,
    ServidorPago? servidor,
    String? numeroServidor,
    bool? porMandar,
    String? Function()? negado,
    Arranque? Function()? respondio,
  }) => FichaPago(
    id: id,
    orden: orden,
    datos: datos ?? this.datos,
    pasos: pasos ?? this.pasos,
    respuesta: respuesta == null ? this.respuesta : respuesta(),
    numero: numero ?? this.numero,
    origen: origen ?? this.origen,
    servidor: servidor ?? this.servidor,
    numeroServidor: numeroServidor ?? this.numeroServidor,
    porMandar: porMandar ?? this.porMandar,
    negado: negado == null ? this.negado : negado(),
    respondio: respondio == null ? this.respondio : respondio(),
    resto: resto,
  );

  /// Va a dar [paso] con [vistos] delante. Quien había dicho «No» vuelve a empezar.
  FichaPago conPaso(String paso, DatosVistos vistos) => _con(
    datos: _juntar(vistos, datos),
    pasos: {...pasos, paso},
    respuesta: respuesta == RespuestaPago.no ? () => null : null,
  );

  /// [nuevo] vacío lo quita. Lo que no sea un número no entra: así no se cuela un mensaje.
  FichaPago conNumero(String nuevo, DatosVistos vistos, {String? origen}) =>
      _con(
        // La tarjeta y el importe de antes son los que copió: aquí solo se rellena lo que falte.
        datos: _juntar(datos, vistos),
        numero: numeroValido(nuevo) ?? '',
        origen: origen,
        respuesta: respuesta == RespuestaPago.no && nuevo.isNotEmpty
            ? () => null
            : null,
      );

  /// Contestó a «¿Llegaste a pagar?».
  FichaPago contestada(RespuestaPago r, Arranque? arranque) => _con(
    respuesta: () => r,
    porMandar: r != RespuestaPago.no,
    negado: () => null,
    respondio: () => arranque,
  );

  static DatosVistos _juntar(DatosVistos a, DatosVistos b) => DatosVistos(
    adelantado: a.adelantado || b.adelantado,
    debia: a.debia || b.debia,
    deuda: a.deuda ?? b.deuda,
    importe: a.importe ?? b.importe,
    moneda: a.moneda ?? b.moneda,
    tarjetaId: a.tarjetaId ?? b.tarjetaId,
    tarjetaFin: a.tarjetaFin ?? b.tarjetaFin,
    para: a.para ?? b.para,
    ultimoPago: a.ultimoPago ?? b.ultimoPago,
  );

  /// Lo que contestó el servidor a un aviso con [enviado] como número. null: está cerrado y ya se puede borrar.
  FichaPago? conRespuesta(ResultadoAviso r, String enviado) {
    // Mientras viajaba puso otro número: esa respuesta no es la suya.
    final otro = numero != enviado;
    if (r.estado == 'confirmado' && !otro) return null;
    return _con(
      servidor: r.estado == 'rechazado'
          ? ServidorPago.rechazado
          : ServidorPago.loTiene,
      numeroServidor: enviado.isEmpty ? null : enviado,
      porMandar: otro && porMandar,
      negado: () => null,
    );
  }

  /// El servidor no aceptó el aviso. El número se conserva.
  FichaPago conNegativa(String codigo) =>
      _con(porMandar: false, negado: () => codigo);

  /// Lo que dice de ella `mi_pago`. null: el servidor lo tiene cerrado. [aceptaId]: el servidor distingue cada aviso; si no,
  /// uno sin número es el que ya está mirando.
  FichaPago? conMiPago(MiPago p, {required bool aceptaId}) {
    // Un número que el servidor no ha visto se manda siempre: puede ser otro pago.
    final sinVer = porMandar && (numeroSinMandar || aceptaId);
    if (p.enRevision) {
      return porMandar && !sinVer && respuesta == RespuestaPago.si
          ? _con(servidor: ServidorPago.loTiene, porMandar: false)
          : this;
    }
    final antes = datos.ultimoPago;
    final ultimo = DatosVistos.ultimoPagoDe(p);
    final pagada =
        (antes != null && ultimo.isNotEmpty && ultimo != antes) ||
        (datos.debia && !p.debe && !p.gratis);
    if (pagada && !sinVer && !(numeroSinMandar && !recibida)) return null;
    if (servidor != ServidorPago.loTiene) return this;
    return _con(
      servidor: p.rechazado ? ServidorPago.rechazado : ServidorPago.olvidado,
    );
  }

  /// El servidor ya pide pagar otra fecha posterior: esto no es lo que está en revisión.
  FichaPago conFechaDePago(DateTime? pagarAntes) =>
      servidor == ServidorPago.loTiene && esOtroMes(datos.para, pagarAntes)
      ? _con(servidor: ServidorPago.olvidado)
      : this;

  /// Compara dos fechas del servidor: aquí no entra la hora del teléfono.
  static bool esOtroMes(DateTime? antes, DateTime? ahora) =>
      antes != null &&
      ahora != null &&
      ahora.difference(antes) > const Duration(days: 1);

  String aTexto() => jsonEncode({
    ...resto,
    'v': version,
    'orden': orden,
    'adelantado': datos.adelantado,
    'debia': datos.debia,
    'deuda': ?datos.deuda,
    'importe': ?datos.importe,
    'moneda': ?datos.moneda,
    'tarjeta_id': ?datos.tarjetaId,
    'tarjeta_fin': ?datos.tarjetaFin,
    'para': ?datos.para?.toIso8601String(),
    'ultimo_pago': ?datos.ultimoPago,
    'pasos': [...pasos],
    'respuesta': ?respuesta?.name,
    'numero': numero,
    'origen': ?origen,
    'servidor': servidor.name,
    'numero_servidor': ?numeroServidor,
    'por_mandar': porMandar,
    'negado': ?negado,
    if (respondio case final r?) 'respondio': {'numero': r.numero, 'ms': r.ms},
  });
}

/// Lo que guardaba la app antes del diario (`copia.pago`), ya convertido.
typedef PagoViejo = ({FichaPago? ficha, Map<String, dynamic>? datos});

final _deQuien = RegExp(r'"usuario"\s*:\s*"([^"]+)"');

/// Convierte el [texto] de la versión anterior. null si es de otra cuenta. No mira cuánto tiempo tiene: un pago a medias lo
/// sigue siendo.
PagoViejo? pagoViejo(String texto, String usuario) {
  // Sale del propio texto: si la app se cierra a mitad y se repite, es la misma ficha.
  final id = const Uuid().v5(Namespace.url.value, 'pago-viejo:$texto');
  final Map<String, dynamic> f;
  Map<String, dynamic>? datos;
  try {
    final copia = jsonDecode(texto) as Map<String, dynamic>;
    if (copia['usuario'] is String && copia['usuario'] != usuario) return null;
    f = copia['datos'] as Map<String, dynamic>;
  } on Object {
    final dueno = _deQuien.firstMatch(texto)?.group(1);
    if (dueno != null && dueno != usuario) return null;
    return (ficha: FichaPago.dudosa(id), datos: null);
  }
  var raro = false;
  MiPago? visto;
  if (f['datos'] != null) {
    try {
      final leidos = MiPago.sinTarjeta(f['datos'] as Map<String, dynamic>);
      visto = MiPago.desde(leidos);
      datos = leidos;
    } on Object {
      // Es lo último visto, no el pago: se vuelve a pedir.
    }
  }
  final pasos = f['hechos'];
  final escrito = f['numero'];
  final numero = escrito is String ? numeroValido(escrito) ?? '' : '';
  final enRevision = f['revision'] is int;
  if (f['revision'] == null && f['pagando'] == null && numero.isEmpty) {
    return (ficha: null, datos: datos);
  }
  raro =
      (f['pagando'] != null && f['pagando'] is! int) ||
      (f['revision'] != null && f['revision'] is! int) ||
      (pasos != null && pasos is! List) ||
      (escrito != null && escrito is! String);
  return (
    ficha: FichaPago(
      id: id,
      orden: 1,
      datos: DatosVistos.de(visto, adelantado: f['adelantado'] == true),
      pasos: {if (pasos is List) ...pasos.whereType<String>()},
      respuesta: enRevision
          ? RespuestaPago.si
          : raro
          ? RespuestaPago.noSe
          : null,
      numero: numero,
      servidor: enRevision ? ServidorPago.loTiene : ServidorPago.nada,
    ),
    datos: datos,
  );
}
