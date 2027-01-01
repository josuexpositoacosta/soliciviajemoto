/// La ficha de un pago en el diario (docs/17, «Si se interrumpe el pago»). Lógica pura: sin red y sin mirar la hora.
/// Nunca lleva el texto del SMS, el saldo ni el número entero de la tarjeta.
library;

import 'dart:convert';

import 'package:soliciviajemoto/core/reloj.dart' show Arranque;
import 'package:soliciviajemoto/features/pago/en_espera.dart';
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

  /// Por código: lo que ya marcó.
  static const codigoEntrar = 'codigo_entrar';

  /// Dijo que ya está dentro de su banco.
  static const codigoDentro = 'codigo_dentro';
  static const codigoTransferir = 'codigo_transferir';
  static const codigoSalir = 'codigo_salir';

  /// Tocó «No puedo ahora»: lo busca otro rato.
  static const luego = 'luego';

  /// Abrió el QR para que pague otra persona, u otro teléfono suyo.
  static const otroTelefono = 'otro_telefono';

  /// De qué banco es su tarjeta, por el número del banco. De la tarjeta no se guarda nada.
  static String banco(String codigo) => 'banco_$codigo';
}

/// Lo que contestó a «¿Llegaste a pagar?».
enum RespuestaPago {
  si('si'),
  no('no'),
  noSe('no_se');

  new(this.clave);

  /// Como la entiende el servidor.
  final String clave;
}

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
    this.tarjetas = const {},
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
    tarjetas: {
      ?ultimas4(p?.cobro?.tarjeta),
      ...?p?.tarjetas.map((t) => ultimas4(t.tarjeta)).nonNulls,
      ...?p?.tarjetasValen,
    },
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

  /// El final de todas las de quien cobra que le valen en este pago. No se quitan al cambiar la tarjeta: quien empezó a pagar
  /// con una retirada pagó bien.
  final Set<String> tarjetas;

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
    this.descuadre,
    this.servidor = ServidorPago.nada,
    this.numeroServidor,
    this.porMandar = false,
    this.negado,
    this.respondio,
    this.soloVista = false,
    this.idServidor,
    this.espera,
    this.tuvoRechazo = false,
    this.deMas = false,
    this.contestadaEn,
    this.recordar,
    this.pasoEn,
    this.resto = const {},
  });

  /// Lo que no se puede leer: no se sabe si llegó a pagar, así que se le pregunta.
  const new dudosa(this.id, {this.orden = 0})
    : datos = const DatosVistos(),
      pasos = const {},
      respuesta = RespuestaPago.noSe,
      numero = '',
      origen = null,
      descuadre = null,
      servidor = ServidorPago.nada,
      numeroServidor = null,
      porMandar = false,
      negado = null,
      respondio = null,
      soloVista = false,
      idServidor = null,
      espera = null,
      tuvoRechazo = false,
      deMas = false,
      contestadaEn = null,
      recordar = null,
      pasoEn = null,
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
    // Solo se enseñan o ponen un aviso: si no se entienden, no están.
    DateTime? hora(String clave) => switch (f[clave]) {
      final String s => DateTime.tryParse(s)?.toLocal(),
      _ => null,
    };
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
      tarjetas: {...?campo<List<dynamic>>('tarjetas_fin')?.whereType<String>()},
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
      descuadre: descuadreDe(f['no_cuadra']),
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
      soloVista: campo<bool>('solo_vista') ?? false,
      idServidor: campo<String>('id_servidor'),
      espera: EnEspera.desde(f['espera']),
      tuvoRechazo:
          (campo<bool>('tuvo_rechazo') ?? false) ||
          servidor == ServidorPago.rechazado,
      deMas: campo<bool>('de_mas') ?? false,
      contestadaEn: hora('contestada_en'),
      recordar: hora('recordar'),
      pasoEn: hora('paso_en'),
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
    'respondio', 'solo_vista', 'id_servidor', 'espera', 'tuvo_rechazo',
    'de_mas', 'contestada_en', 'recordar', 'paso_en', 'no_cuadra',
    'tarjetas_fin',
  };

  /// Un uuid creado en el teléfono. No cambia nunca: con él se guarda y se espera el SMS.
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

  /// Lo que dice el SMS de ese [numero] y no cuadra con [datos].
  final Descuadre? descuadre;
  final ServidorPago servidor;

  /// Con qué número lo conoce el servidor.
  final String? numeroServidor;

  /// Contestó y el servidor todavía no ha dicho que lo sabe.
  final bool porMandar;

  /// El código con que el servidor no aceptó el aviso. No se repite solo.
  final String? negado;

  /// El contador del teléfono al contestar, que no cambia al tocar la hora.
  final Arranque? respondio;

  /// Se le enseñó a dónde pagar y no ha tocado nada más.
  final bool soloVista;

  /// Con qué id tiene el servidor este pago, si ya lo tenía con otro: de otro teléfono o de antes de reinstalar.
  final String? idServidor;

  /// En qué está, si lo tiene el servidor y lo dijo.
  final EnEspera? espera;

  /// El servidor la rechazó alguna vez: aunque la vuelva a buscar, puede que mientras no trabaje.
  final bool tuvoRechazo;

  /// Lo que debía ya se pagó con otro: el servidor la busca por si pagó dos veces, pero no es lo que debe ahora ni le deja
  /// trabajar.
  final bool deMas;

  /// Cuándo contestó, con la hora del teléfono: solo para enseñarla.
  final DateTime? contestadaEn;

  /// Cuándo le avisa el teléfono de este pago. Uno por pago: si ya pasó, no se pone otro.
  final DateTime? recordar;

  /// Cuándo dio el último paso para pagar, con la hora del teléfono. null: lo guardó una versión anterior.
  final DateTime? pasoEn;

  /// Lo que guardó una versión más nueva: se devuelve tal cual.
  final Map<String, dynamic> resto;

  /// Se empezó en otro teléfono, o antes de reinstalar, y aquí no se ha tocado nada: allí pudo llegar a pagar.
  bool get empezadaFuera => soloVista && idServidor != null;

  /// El mismo en todos los envíos de este pago.
  String get idAviso => idServidor ?? id;

  /// Iba pagando por código, sin internet.
  bool get porCodigo =>
      pasos.contains(PasoPago.codigoEntrar) ||
      pasos.contains(PasoPago.codigoTransferir);

  /// Se paga desde otro teléfono: el SMS y las últimas operaciones están allí, no en este.
  bool get desdeOtro => pasos.length == 1 && pasos.contains(PasoPago.otroTelefono);

  /// Ya abrió donde se paga: pudo llegar a pagar.
  bool get salioAPagar =>
      pasos.contains(PasoPago.abrir) ||
      pasos.contains(PasoPago.codigoTransferir);

  bool get recibida => servidor != ServidorPago.nada;

  bool get numeroSinMandar =>
      numero.isNotEmpty && numero != (numeroServidor ?? '');

  /// Queda algo por hacer con ella en el teléfono.
  bool get aMedias =>
      !soloVista &&
      respuesta != RespuestaPago.no &&
      (!recibida || porMandar || numeroSinMandar);

  /// Hay que preguntar «¿Llegaste a pagar?».
  bool get porPreguntar =>
      !recibida && (respuesta == null || respuesta == RespuestaPago.noSe);

  /// Contestó o puso su número, y el servidor todavía no lo tiene.
  bool get sinMandar =>
      aMedias && (porMandar || negado != null || numeroSinMandar);

  /// Pudo pagar y falta que diga si pagó.
  bool get sinContestar =>
      aMedias &&
      !sinMandar &&
      porPreguntar &&
      (salioAPagar || respuesta != null);

  /// El servidor lo busca y falta su número de transacción: con él se encuentra antes.
  bool get porBuscar =>
      servidor == ServidorPago.loTiene &&
      !deMas &&
      sinNumero &&
      (espera?.paso ?? PasoEspera.esperando) == PasoEspera.esperando;

  /// Nadie tiene su número de transacción.
  bool get sinNumero => numero.isEmpty && numeroServidor == null;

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
    Descuadre? Function()? descuadre,
    ServidorPago? servidor,
    String? Function()? numeroServidor,
    bool? porMandar,
    String? Function()? negado,
    Arranque? Function()? respondio,
    bool? soloVista,
    String? idServidor,
    EnEspera? Function()? espera,
    bool tuvoRechazo = false,
    bool? deMas,
    DateTime? contestadaEn,
    DateTime? Function()? recordar,
    DateTime? pasoEn,
  }) => FichaPago(
    id: id,
    orden: orden,
    datos: datos ?? this.datos,
    pasos: pasos ?? this.pasos,
    respuesta: respuesta == null ? this.respuesta : respuesta(),
    numero: numero ?? this.numero,
    origen: origen ?? this.origen,
    descuadre: descuadre == null ? this.descuadre : descuadre(),
    servidor: servidor ?? this.servidor,
    numeroServidor: numeroServidor == null
        ? this.numeroServidor
        : numeroServidor(),
    porMandar: porMandar ?? this.porMandar,
    negado: negado == null ? this.negado : negado(),
    respondio: respondio == null ? this.respondio : respondio(),
    soloVista: soloVista ?? this.soloVista,
    idServidor: idServidor ?? this.idServidor,
    espera: espera == null ? this.espera : espera(),
    tuvoRechazo:
        this.tuvoRechazo ||
        tuvoRechazo ||
        servidor == ServidorPago.rechazado,
    deMas: deMas ?? this.deMas,
    contestadaEn: contestadaEn ?? this.contestadaEn,
    recordar: recordar == null ? this.recordar : recordar(),
    pasoEn: pasoEn ?? this.pasoEn,
    resto: resto,
  );

  /// Va a dar [paso] con [vistos] delante. Quien había dicho «No» empieza de cero.
  FichaPago conPaso(String paso, DatosVistos vistos, {DateTime? cuando}) => _con(
    pasoEn: cuando,
    datos: _juntar(vistos, datos),
    pasos: {if (respuesta != RespuestaPago.no) ...pasos, paso},
    respuesta: respuesta == RespuestaPago.no ? () => null : null,
    // Un «No» sin mandar ya no vale.
    porMandar: porMandar && respuesta != RespuestaPago.no,
    soloVista: false,
  );

  /// Se le acaba de enseñar [vistos] y no ha tocado nada.
  FichaPago conVista(DatosVistos vistos) => _con(
    datos: _juntar(vistos, DatosVistos(tarjetas: datos.tarjetas)),
  );

  /// [nuevo] vacío lo quita. Lo que no sea un número no entra: así no se cuela un mensaje.
  FichaPago conNumero(
    String nuevo,
    DatosVistos vistos, {
    String? origen,
    Descuadre? descuadre,
  }) => _con(
    // La tarjeta y el importe de antes son los que copió: aquí solo se rellena lo que falte.
    datos: _juntar(datos, vistos),
    numero: numeroValido(nuevo) ?? '',
    origen: origen,
    // Lo que no cuadraba era del número de antes.
    descuadre: descuadre == null && numeroValido(nuevo) == numero
        ? null
        : () => descuadre,
    respuesta: respuesta == RespuestaPago.no && nuevo.isNotEmpty
        ? () => null
        : null,
    porMandar: porMandar && (respuesta != RespuestaPago.no || nuevo.isEmpty),
    soloVista: soloVista && nuevo.isEmpty,
  );

  /// Contestó a «¿Llegaste a pagar?».
  FichaPago contestada(
    RespuestaPago r,
    Arranque? arranque, {
    DateTime? cuando,
  }) => _con(
    respuesta: () => r,
    contestadaEn: cuando,
    pasos: {...pasos}..remove(PasoPago.luego),
    // Si no pagó, no hay nada que recordar; si sale otra vez a pagar, se pone de nuevo.
    recordar: r == RespuestaPago.no ? () => null : null,
    // También el «No»: cierra lo que el servidor apuntó como empezado.
    porMandar: true,
    soloVista: false,
    negado: () => null,
    respondio: () => arranque,
  );

  /// El teléfono le avisa a esa hora.
  FichaPago conRecordatorio(DateTime cuando) => _con(recordar: () => cuando);

  static DatosVistos _juntar(DatosVistos a, DatosVistos b) => DatosVistos(
    adelantado: a.adelantado || b.adelantado,
    debia: a.debia || b.debia,
    deuda: a.deuda ?? b.deuda,
    importe: a.importe ?? b.importe,
    moneda: a.moneda ?? b.moneda,
    tarjetaId: a.tarjetaId ?? b.tarjetaId,
    tarjetaFin: a.tarjetaFin ?? b.tarjetaFin,
    tarjetas: {...a.tarjetas, ...b.tarjetas},
    para: a.para ?? b.para,
    ultimoPago: a.ultimoPago ?? b.ultimoPago,
  );

  /// Lo que contestó el servidor a [enviada]. null: está cerrado y ya se puede borrar. [trasRechazo]: ya le habían rechazado
  /// otro aviso de lo que debe.
  FichaPago? conRespuesta(
    ResultadoAviso r,
    FichaPago enviada, {
    bool trasRechazo = false,
  }) {
    // Mientras viajaba puso otro número o contestó otra cosa: esa respuesta no es la suya.
    final otro = !mismoEnvio(enviada);
    if (r.cerrado) return otro ? this : null;
    if (r.confirmado && !otro) return null;
    final rechazado = r.estado == 'rechazado';
    return _con(
      servidor: rechazado ? ServidorPago.rechazado : ServidorPago.loTiene,
      numeroServidor: enviada.numero.isEmpty ? null : () => enviada.numero,
      porMandar: otro && porMandar,
      negado: () => null,
      idServidor: r.id,
      espera: () => rechazado ? null : r.espera,
      tuvoRechazo: trasRechazo,
      deMas: r.deMas,
    );
  }

  /// Mandarla ahora diría lo mismo que [otra].
  bool mismoEnvio(FichaPago otra) =>
      id == otra.id && numero == otra.numero && respuesta == otra.respuesta;

  /// Las dos son el mismo pago para el servidor: se queda esta, con los pasos de [otra].
  FichaPago juntaCon(FichaPago otra) => _con(
    datos: _juntar(datos, otra.datos),
    pasos: {...pasos, ...otra.pasos},
  );

  /// El servidor no aceptó el aviso. El número se conserva.
  FichaPago conNegativa(String codigo) =>
      _con(porMandar: false, negado: () => codigo);

  /// Lo que dice de ella `mi_pago`. null: el servidor lo tiene cerrado. [aceptaId]: el servidor distingue cada aviso; si no,
  /// uno sin número es el que ya está mirando. [aviso]: el suyo, de [repartirAvisos].
  FichaPago? conMiPago(
    MiPago p, {
    required bool aceptaId,
    AvisoServidor? aviso,
  }) {
    if (aviso != null && aviso.paso != PasoEspera.empezado) {
      return _conAviso(aviso);
    }
    final yo = aviso == null || aviso.id == idAviso
        ? this
        : _con(idServidor: aviso.id);
    // Un número que el servidor no ha visto se manda siempre: puede ser otro pago.
    final sinVer =
        porMandar &&
        respuesta != RespuestaPago.no &&
        (numeroSinMandar || aceptaId);
    // Si dice qué avisos tiene y este no está, lo que está en revisión es otro.
    if (p.enRevision && p.avisos.isEmpty) {
      return porMandar && !sinVer && respuesta == RespuestaPago.si
          ? yo._con(servidor: ServidorPago.loTiene, porMandar: false)
          : yo;
    }
    final antes = datos.ultimoPago;
    final ultimo = DatosVistos.ultimoPagoDe(p);
    final pagada =
        (antes != null && ultimo.isNotEmpty && ultimo != antes) ||
        // Si salió a pagar y no dijo nada, pudo dejar de deber por otra cosa: se le sigue preguntando.
        (datos.debia && !p.debe && !p.gratis && (recibida || !salioAPagar));
    if (pagada && !sinVer && !(numeroSinMandar && !recibida)) return null;
    if (servidor != ServidorPago.loTiene || p.enRevision) return yo;
    return yo._con(
      servidor: p.rechazado ? ServidorPago.rechazado : ServidorPago.olvidado,
      espera: () => null,
    );
  }

  FichaPago? _conAviso(AvisoServidor a) {
    if (a.paso == PasoEspera.confirmado && !numeroSinMandar) return null;
    final rechazado = a.paso == PasoEspera.rechazado;
    // Lo avisó con el servidor de antes, que no guardaba el número con el aviso: se le dice una vez más, ya con su id.
    final faltaNumero =
        a.id != idAviso && a.numero == null && numero.isNotEmpty;
    return _con(
      idServidor: a.id == id ? null : a.id,
      servidor: rechazado ? ServidorPago.rechazado : ServidorPago.loTiene,
      numeroServidor: faltaNumero
          ? () => null
          : a.numero == null
          ? null
          : () => a.numero,
      porMandar: porMandar || faltaNumero,
      espera: () => rechazado ? null : EnEspera(a.paso, antes: a.antes, pausa: a.pausa),
      soloVista: false,
      deMas: a.deMas,
    );
  }

  /// El servidor ya pide pagar otra fecha posterior: esto no es lo que está en revisión.
  FichaPago conFechaDePago(DateTime? pagarAntes) =>
      servidor == ServidorPago.loTiene &&
          !deMas &&
          esOtroMes(datos.para, pagarAntes)
      ? _con(servidor: ServidorPago.olvidado, espera: () => null)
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
    if (datos.tarjetas.isNotEmpty) 'tarjetas_fin': [...datos.tarjetas],
    'para': ?datos.para?.toIso8601String(),
    'ultimo_pago': ?datos.ultimoPago,
    'pasos': [...pasos],
    'respuesta': ?respuesta?.name,
    'numero': numero,
    'origen': ?origen,
    if (descuadre case final d?)
      'no_cuadra': {
        'importe': ?d.importe,
        'moneda': ?d.moneda,
        'tarjeta': ?d.tarjetaFin,
      },
    'servidor': servidor.name,
    'numero_servidor': ?numeroServidor,
    'por_mandar': porMandar,
    'negado': ?negado,
    if (respondio case final r?) 'respondio': {'numero': r.numero, 'ms': r.ms},
    if (soloVista) 'solo_vista': true,
    'id_servidor': ?idServidor,
    'espera': ?espera?.aMapa(),
    if (tuvoRechazo) 'tuvo_rechazo': true,
    if (deMas) 'de_mas': true,
    'contestada_en': ?contestadaEn?.toIso8601String(),
    'recordar': ?recordar?.toIso8601String(),
    'paso_en': ?pasoEn?.toIso8601String(),
  });
}

/// Qué aviso de `mi_pago` es el de cada ficha, por el id de la ficha. Casi siempre tienen el mismo id. Si no, es el mismo pago
/// visto desde otro teléfono, antes de reinstalar o avisado con el servidor de antes: ese no se duplica.
Map<String, AvisoServidor> repartirAvisos(List<FichaPago> fichas, MiPago p) {
  final libres = [...p.avisos];
  final suyos = <String, AvisoServidor>{};
  void dar(FichaPago f, AvisoServidor? a) {
    if (a == null) return;
    suyos[f.id] = a;
    libres.remove(a);
  }

  for (final f in fichas) {
    dar(f, libres.where((a) => a.id == f.idAviso).firstOrNull);
  }
  for (final f in fichas) {
    if (suyos.containsKey(f.id)) continue;
    final abiertos = libres.where((a) => a.paso.loTiene).toList();
    if (f.servidor == ServidorPago.loTiene) {
      // Los que ya tienen «espera» se avisaron con id: si no están, se cerraron.
      if (f.espera != null) continue;
      dar(
        f,
        abiertos
                .where((a) => a.numero != null && a.numero == f.numero)
                .firstOrNull ??
            (abiertos.length == 1 &&
                    (abiertos.single.numero == null || f.numero.isEmpty)
                ? abiertos.single
                : null),
      );
    } else if (!f.recibida &&
        !f.porMandar &&
        f.respuesta != RespuestaPago.no) {
      // Solo puede haber uno empezado: al enseñarle a dónde pagar, el servidor le puso también este id.
      dar(
        f,
        p.cobro != null
            ? libres.where((a) => a.paso == PasoEspera.empezado).firstOrNull
            : f.soloVista
            ? abiertos.where((a) => !a.deMas).firstOrNull
            : null,
      );
    }
  }
  return suyos;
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
