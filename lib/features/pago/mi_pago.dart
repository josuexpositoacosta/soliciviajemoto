/// Lo que contestan `mi_pago` y `avisar_pago` (docs/15-control-cobro-y-ayuda.md y docs/17-ola-8.md). Lo que falte o no se
/// entienda se salta: una versión nueva del servidor no rompe la pantalla.
library;

import 'package:soliciviajemoto/features/pago/en_espera.dart';

/// [clave] de [f] si es de ese tipo; si no, null.
T? _campo<T>(Map<dynamic, dynamic> f, String clave) {
  final v = f[clave];
  return v is T ? v : null;
}

/// Las filas de una lista que se entienden.
List<T> _filas<T>(Object? lista, T? Function(Map<dynamic, dynamic> f) leer) => [
  if (lista is List)
    for (final f in lista)
      if (f is Map) ?leer(f),
];

/// Una tarjeta de quien cobra. En el teléfono solo la guarda `TarjetaGuardada`, unos días. Nunca se escribe en registros.
class DatosCobro {
  const new({
    this.id,
    this.nombre,
    this.banco,
    this.tarjeta,
    this.titular,
    this.telefono,
  });

  factory desde(Map<dynamic, dynamic> f) => DatosCobro(
    id: _campo(f, 'id'),
    nombre: _campo(f, 'nombre'),
    banco: _campo(f, 'banco'),
    tarjeta: _campo(f, 'tarjeta'),
    titular: _campo(f, 'titular'),
    telefono: _campo(f, 'telefono'),
  );

  /// Cuál es, para apuntar la que se enseñó. Un servidor sin 8B2 no lo manda.
  final String? id;

  /// Cómo la llama quien cobra. Solo en `MiPago.tarjetas`.
  final String? nombre;
  final String? banco;
  final String? tarjeta;
  final String? titular;
  final String? telefono;
}

enum CanalAyuda {
  whatsapp('WhatsApp'),
  telegram('Telegram'),
  sms('SMS'),
  llamada('Llamar');

  new(this.titulo);

  final String titulo;

  /// Sin internet no sale nada por ahí.
  bool get pideInternet => this == whatsapp || this == telegram;
}

/// Con quién hablar si necesita ayuda con su pago (PA7). Los pone el administrador.
class ContactoAyuda {
  const new({required this.canal, required this.dato, this.nombre, this.horario});

  static final _numero = RegExp(r'^\+?\d{8,15}$');
  static final _usuario = RegExp(r'^[A-Za-z][A-Za-z0-9_]{3,31}$');

  /// null si es de un canal que esta versión no conoce o el dato no se puede abrir.
  static ContactoAyuda? desde(Map<dynamic, dynamic> f) {
    final canal = CanalAyuda.values.asNameMap()[f['canal']];
    final dato = f['dato'];
    if (canal == null || dato is! String) return null;
    final vale =
        _numero.hasMatch(dato) ||
        canal == CanalAyuda.telegram && _usuario.hasMatch(dato);
    return vale
        ? ContactoAyuda(
            canal: canal,
            dato: dato,
            nombre: _campo(f, 'nombre'),
            horario: _campo(f, 'horario'),
          )
        : null;
  }

  final CanalAyuda canal;

  /// El número o, en Telegram, también el usuario sin «@».
  final String dato;
  final String? nombre;
  final String? horario;

  /// Para escribirlo a mano en la otra app.
  String get aLaVista => !_numero.hasMatch(dato)
      ? '@$dato'
      : dato.startsWith('+')
      ? dato
      : '+$dato';
}

/// Lo que se marca para pagar sin internet. En [entrar], «XX» es el número del banco.
class CodigosPago {
  const new({this.entrar, this.transferir, this.salir, this.operaciones});

  final String? entrar;
  final String? transferir;
  final String? salir;

  /// Las últimas operaciones.
  final String? operaciones;

  /// El hueco de [entrar] donde va el número del banco.
  static const hueco = 'XX';

  static final _marcable = RegExp(r'^[0-9*#]{2,20}$');

  /// [codigo] si se puede poner en el marcador: solo cifras, «*» y «#».
  static String? limpio(String? codigo) =>
      codigo != null && _marcable.hasMatch(codigo) ? codigo : null;

  bool get pideBanco => entrar?.contains(hueco) ?? false;

  /// Con qué entra en Transfermóvil. null si no hay código o falta saber su banco.
  String? entrarCon(BancoPago? banco) => limpio(
    banco == null ? entrar : entrar?.replaceAll(hueco, banco.codigo),
  );
}

class BancoPago {
  const new({required this.nombre, required this.codigo});

  static BancoPago? desde(Map<dynamic, dynamic> f) => switch (f) {
    {'nombre': final String nombre, 'codigo': final String codigo} =>
      BancoPago(nombre: nombre, codigo: codigo),
    _ => null,
  };

  final String nombre;
  final String codigo;
}

/// Lo que dice el SMS, o lo que llegó, y no es lo que se debe. null en cada cosa: coincide o no se sabe.
typedef Descuadre = ({num? importe, String? moneda, String? tarjetaFin});

/// Lee un [Descuadre] con las claves del servidor. null si no dice nada.
Descuadre? descuadreDe(Object? f) {
  if (f is! Map) return null;
  final d = (
    importe: _campo<num>(f, 'importe'),
    moneda: _campo<String>(f, 'moneda'),
    tarjetaFin: _campo<String>(f, 'tarjeta'),
  );
  return d == (importe: null, moneda: null, tarjetaFin: null) ? null : d;
}

/// Un pago suyo que el servidor tiene apuntado.
class AvisoServidor {
  const new({
    required this.id,
    required this.paso,
    this.corto,
    this.numero,
    this.importe,
    this.moneda,
    this.tarjetaFin,
    this.descuadre,
    this.en,
    this.antes,
    this.motivo,
    this.hasta,
    this.deMas = false,
    this.pausa,
    this.falta,
  });

  static AvisoServidor? desde(Map<dynamic, dynamic> f) {
    final id = f['id'];
    final paso = PasoEspera.de(f['estado']);
    if (id is! String || paso == null) return null;
    return AvisoServidor(
      id: id,
      paso: paso,
      corto: _campo<num>(f, 'aviso')?.toInt(),
      numero: _campo(f, 'numero'),
      importe: _campo(f, 'importe'),
      moneda: _campo(f, 'moneda'),
      tarjetaFin: _campo(f, 'tarjeta'),
      descuadre: descuadreDe(f['no_cuadra']),
      en: EnEspera.fechaDe(f['en']),
      antes: EnEspera.fechaDe(f['antes']),
      motivo: _campo(f, 'motivo'),
      hasta: EnEspera.fechaDe(f['hasta']),
      deMas: f['de_mas'] == true,
      pausa: _campo(f, 'pausa'),
      falta: _campo(f, 'falta'),
    );
  }

  final String id;
  final PasoEspera paso;

  /// El número corto, para decirlo por teléfono o por chat.
  final int? corto;

  /// El número de transacción, si lo dio.
  final String? numero;
  final num? importe;
  final String? moneda;

  /// Las 4 últimas de la tarjeta a la que pagó.
  final String? tarjetaFin;

  /// Lo que no cuadra, mientras no se decide.
  final Descuadre? descuadre;

  /// Cuándo avisó o, si no lo ha hecho, cuándo empezó.
  final DateTime? en;
  final DateTime? antes;

  /// Por qué se rechazó.
  final String? motivo;

  /// Hasta cuándo quedó pagado, si se confirmó. Solo lo dice `mis_avisos_pago`.
  final DateTime? hasta;

  /// Lo que debía ya se pagó con otro: este se busca por si pagó dos veces, pero no le deja trabajar ni es lo que debe ahora.
  final bool deMas;

  /// Como [EnEspera.pausa].
  final String? pausa;

  /// Llegó, pero es una parte: aún falta esto y no dio días.
  final num? falta;
}

/// Lo que ya pagó de su plan, si lo paga por partes. Los días llegan al completarlo.
typedef PartesPago = ({num total, num pagado, num falta, String moneda});

class Plan {
  const new({
    required this.importe,
    required this.moneda,
    required this.dias,
    this.descuento,
  });

  static Plan? desde(Object? f) => switch (f) {
    final Map<dynamic, dynamic> m && {
      'importe': final num importe,
      'moneda': final String moneda,
      'dias': final num dias,
    } =>
      Plan(
        importe: importe,
        moneda: moneda,
        dias: dias.toInt(),
        descuento: switch (m['descuento']) {
          final Map<dynamic, dynamic> d => _descuento(d),
          _ => null,
        },
      ),
    _ => null,
  };

  /// Ya rebajado: es el único que se paga y se compara.
  final num importe;
  final String moneda;
  final int dias;

  /// Lo de antes de la rebaja. Solo se enseña.
  final ({num antes, num porciento, Object? por})? descuento;

  static ({num antes, num porciento, Object? por})? _descuento(
    Map<dynamic, dynamic> d,
  ) => switch (d) {
    {'antes': final num antes, 'porciento': final num porciento} => (
      antes: antes,
      porciento: porciento,
      por: d['por'],
    ),
    _ => null,
  };

  /// «Antes 500 CUP, con 10 % de descuento…». null si no hay rebaja.
  String? get rebaja {
    final d = descuento;
    if (d == null) return null;
    final por = switch (d.por) {
      'invitados' => ' por invitar',
      'nivel' => ' por tu nivel',
      _ => '',
    };
    return 'Antes ${dinero(d.antes, moneda)}, con ${d.porciento} % de descuento$por: son ${dinero(importe, moneda)}.';
  }
}

class PagoHecho {
  const new({
    required this.en,
    required this.importe,
    required this.moneda,
    this.medio,
    this.hasta,
    this.parte = false,
  });

  static PagoHecho? desde(Map<dynamic, dynamic> f) {
    final en = EnEspera.fechaDe(f['en']);
    final importe = f['importe'];
    final moneda = f['moneda'];
    if (en == null || importe is! num || moneda is! String) return null;
    return PagoHecho(
      en: en,
      importe: importe,
      moneda: moneda,
      medio: _campo(f, 'medio'),
      hasta: EnEspera.fechaDe(f['hasta']),
      parte: f['parte'] == true,
    );
  }

  final DateTime en;
  final num importe;
  final String moneda;
  final String? medio;
  final DateTime? hasta;

  /// Contó para su plan, pero no lo completó: no dio días.
  final bool parte;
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
    this.tarjetas = const [],
    this.tarjetasValen = const [],
    this.confirmacion,
    this.buscar,
    this.codigos,
    this.bancos = const [],
    this.avisos = const [],
    this.contactos = const [],
    this.whatsapp,
    this.historial = const [],
    this.partes,
  });

  factory desde(Map<String, dynamic> f) {
    final cobro = f['cobro'];
    final codigos = f['codigos'];
    final horas = _campo<num>(f, 'buscar_h');
    return MiPago(
      gratis: f['gratis'] == true,
      debe: f['debe'] == true,
      deuda: _campo(f, 'deuda'),
      plan: Plan.desde(f['plan']),
      despues: _campo(f, 'despues'),
      vence: EnEspera.fechaDe(f['vence']),
      para: EnEspera.fechaDe(f['para']),
      estado: _campo(f, 'estado'),
      motivo: _campo(f, 'motivo'),
      cobro: cobro is Map ? DatosCobro.desde(cobro) : null,
      tarjetas: _filas(
        f['tarjetas'],
        (t) => t['tarjeta'] is String ? DatosCobro.desde(t) : null,
      ),
      tarjetasValen: _cifras(f['tarjetas_valen']),
      confirmacion: _campo(f, 'confirmacion'),
      buscar: horas == null ? null : Duration(hours: horas.toInt()),
      codigos: codigos is Map
          ? CodigosPago(
              entrar: _campo(codigos, 'entrar'),
              transferir: _campo(codigos, 'transferir'),
              salir: _campo(codigos, 'salir'),
              operaciones: _campo(codigos, 'operaciones'),
            )
          : null,
      bancos: _filas(f['bancos'], BancoPago.desde),
      avisos: _filas(f['avisos'], AvisoServidor.desde),
      contactos: _filas(f['contactos'], ContactoAyuda.desde),
      whatsapp: _campo(f, 'whatsapp'),
      historial: _filas(f['historial'], PagoHecho.desde),
      partes: switch (f['partes']) {
        {
          'total': final num total,
          'pagado': final num pagado,
          'falta': final num falta,
          'moneda': final String moneda,
        } =>
          (total: total, pagado: pagado, falta: falta, moneda: moneda),
        _ => null,
      },
    );
  }

  static const _seGuarda = {
    'gratis', 'debe', 'deuda', 'plan', 'despues', 'vence', 'para', //
    'estado', 'motivo', 'confirmacion', 'buscar_h', 'codigos', 'bancos',
    'avisos', 'contactos', 'whatsapp', 'historial', 'pasos', 'partes',
  };

  static List<String> _cifras(Object? lista) => [
    if (lista is List) ...lista.whereType<String>(),
  ];

  static const _deTarjeta = {
    'id', 'nombre', 'banco', 'tarjeta', 'titular', 'telefono', //
  };

  /// Lo que se guarda sin límite de días: nunca a dónde pagar (`cobro` y `tarjetas`) ni nada que no se conozca.
  static Map<String, dynamic> sinTarjeta(Map<String, dynamic> f) => {
    for (final e in f.entries)
      if (_seGuarda.contains(e.key)) e.key: e.value,
  };

  /// Solo a dónde pagar, para `TarjetaGuardada`.
  static Map<String, dynamic> soloTarjetas(Map<String, dynamic> f) {
    Map<String, dynamic> una(Map<dynamic, dynamic> t) => {
      for (final campo in _deTarjeta)
        if (t[campo] case final String v) campo: v,
    };
    final cobro = f['cobro'];
    return {
      if (cobro is Map) 'cobro': una(cobro),
      'tarjetas': _filas(f['tarjetas'], una),
      if (_cifras(f['tarjetas_valen']) case final valen when valen.isNotEmpty)
        'tarjetas_valen': valen,
    };
  }

  /// Un estado que esta versión no conoce cuenta como que el servidor lo tiene.
  static bool revisando(Object? estado) =>
      estado is String && estado != 'rechazado';

  final bool gratis;
  final bool debe;

  /// Cuál es la deuda. Un servidor sin 8B2 no la manda.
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

  /// A dónde pagar. null si no le toca o ya se está buscando su pago.
  final DatosCobro? cobro;

  /// Las demás, para «Pagar a otro banco».
  final List<DatosCobro> tarjetas;

  /// El final de las retiradas que todavía le valen: no se enseñan para pagar, pero quien pagó con una pagó bien.
  final List<String> tarjetasValen;

  /// `obligatoria` o `recomendada`.
  final String? confirmacion;

  /// Cuánto se espera para recordarle que busque su número.
  final Duration? buscar;
  final CodigosPago? codigos;
  final List<BancoPago> bancos;

  /// Los que siguen abiertos y el rechazado de lo que aún debe, el último primero.
  final List<AvisoServidor> avisos;

  /// Con quién hablar, por el orden que puso el administrador. Vacío con un servidor sin 8B8: entonces, solo [whatsapp].
  final List<ContactoAyuda> contactos;
  final String? whatsapp;
  final List<PagoHecho> historial;

  /// Con ellas, el importe de [plan] es lo que falta. null: no hay ninguna pagada, o el servidor no lo dice.
  final PartesPago? partes;

  /// Está todo lo que hace falta para pagar: cuánto y a dónde.
  bool get sePuedePagar => cobro?.tarjeta != null && plan != null && !gratis;

  /// Lo mismo, pagando a [otra] de las [tarjetas].
  MiPago pagandoA(DatosCobro otra) => MiPago(
    gratis: gratis,
    debe: debe,
    deuda: deuda,
    plan: plan,
    despues: despues,
    vence: vence,
    para: para,
    estado: estado,
    motivo: motivo,
    cobro: otra,
    tarjetas: [
      ?cobro,
      for (final t in tarjetas)
        if (!identical(t, otra)) t,
    ],
    tarjetasValen: tarjetasValen,
    confirmacion: confirmacion,
    buscar: buscar,
    codigos: codigos,
    bancos: bancos,
    avisos: avisos,
    contactos: contactos,
    whatsapp: whatsapp,
    historial: historial,
    partes: partes,
  );

  bool get enRevision => revisando(estado);
  bool get rechazado => estado == 'rechazado';

  /// Lo mismo, con lo que contestó `avisar_pago`.
  MiPago conResultado(ResultadoAviso r) => MiPago(
    debe: debe,
    deuda: deuda,
    plan: plan,
    vence: vence,
    para: para,
    estado: r.confirmado ? null : r.estado,
    motivo: r.motivo,
    cobro: cobro,
    tarjetas: tarjetas,
    tarjetasValen: tarjetasValen,
    confirmacion: confirmacion,
    buscar: buscar,
    codigos: codigos,
    bancos: bancos,
    avisos: avisos,
    contactos: contactos,
    whatsapp: whatsapp,
    historial: historial,
    partes: partes,
  );
}

/// Lo que contesta `avisar_pago`.
class ResultadoAviso {
  const new(
    this.estado, {
    this.hasta,
    this.motivo,
    this.espera,
    this.id,
    this.corto,
    this.deMas = false,
    this.falta,
  });

  /// Uno desconocido cuenta como que el servidor lo tiene. Lanza [FormatException] si no trae ninguno.
  factory desde(Map<String, dynamic> f) {
    final estado = f['estado'];
    if (estado is! String) {
      throw const FormatException('avisar_pago sin estado');
    }
    final paso = PasoEspera.de(f['espera']);
    return ResultadoAviso(
      const {'confirmado', 'rechazado', 'cerrado'}.contains(estado)
          ? estado
          : 'en_revision',
      hasta: EnEspera.fechaDe(f['hasta']),
      motivo: _campo(f, 'motivo'),
      espera: paso == null
          ? null
          : EnEspera(
              paso,
              antes: EnEspera.fechaDe(f['antes']),
              pausa: _campo(f, 'pausa'),
            ),
      id: _campo(f, 'id'),
      corto: _campo<num>(f, 'aviso')?.toInt(),
      deMas: f['de_mas'] == true,
      falta: _campo(f, 'falta'),
    );
  }

  /// `en_revision`, `confirmado`, `rechazado` o, si dijo que no pagó, `cerrado`.
  final String estado;
  final DateTime? hasta;
  final String? motivo;

  /// En qué está de verdad. Un servidor sin 8B2 no lo manda.
  final EnEspera? espera;

  /// Con qué id lo tiene el servidor, si no es el que se le mandó.
  final String? id;

  /// El número corto del aviso.
  final int? corto;

  /// Como [AvisoServidor.deMas].
  final bool deMas;

  /// Como [AvisoServidor.falta]: confirmado, y aun así el plan no está pagado.
  final num? falta;

  bool get confirmado => estado == 'confirmado';
  bool get cerrado => estado == 'cerrado';
}

/// «500 CUP», sin decimales de más.
String dinero(num importe, String moneda) =>
    '${importe == importe.roundToDouble() ? importe.toInt() : importe} $moneda';
