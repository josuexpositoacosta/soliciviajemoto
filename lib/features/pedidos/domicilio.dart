import 'package:soliciviajemoto/features/pedidos/formato.dart';

/// Quién paga el envío al conductor.
enum PagaEnvio { manda, recibe }

/// Cómo quedó entregado. Con `por_aclarar` no se comprobó el código.
enum Entrega {
  entregado('entregado'),
  porAclarar('por_aclarar');

  const new(this.clave);

  /// Como lo llama la base.
  final String clave;
}

/// Por qué se entrega sin código.
enum MotivoSinCodigo {
  noLoTiene('no_lo_tiene'),
  otraPersona('otra_persona'),
  noContesta('no_contesta');

  const new(this.clave);

  final String clave;
}

/// Por qué el conductor deja un domicilio antes de recogerlo.
enum MotivoNoLlevar {
  noEsLoQueDecia('no_es_lo_que_decia'),
  prohibido('prohibido'),
  noPuedo('no_puedo');

  const new(this.clave);

  final String clave;
}

/// Lo que un domicilio tiene de más que un viaje (`domicilio` en las respuestas del servidor). Lo demás que quiera decir va en la
/// nota, que solo ve el elegido.
///
/// Se lee con tolerancia: lo que falte, o venga de otro modo, no impide enseñar lo demás.
class Domicilio {
  const new({
    required this.tipo,
    this.que,
    this.icono = '',
    this.tamano = '',
    this.cobro,
    this.paga = PagaEnvio.manda,
    this.cerca,
    this.recibe,
    this.telefono,
    this.codigo,
    this.recogidoEn,
    this.quedan = intentos,
    this.sinCodigo = true,
    this.entrega,
    this.entregadoEn,
    this.motivo,
    this.devueltoEn,
  });

  /// Las veces que se puede probar el código.
  static const intentos = 3;

  /// null si [dato] no es un domicilio: en un viaje no viene, o viene vacío.
  static Domicilio? leer(Object? dato) => dato is! Map
      ? null
      : Domicilio(
          tipo: _texto(dato['tipo']) ?? 'Domicilio',
          que: _texto(dato['que']),
          icono: _texto(dato['icono']) ?? '',
          tamano: _texto(dato['tamano']) ?? '',
          cobro: switch (dato['cobro']) {
            final num n when n > 0 => n.toInt(),
            _ => null,
          },
          paga: dato['paga'] == 'recibe' ? PagaEnvio.recibe : PagaEnvio.manda,
          cerca: _texto(dato['cerca']),
          recibe: _texto(dato['recibe']),
          telefono: _texto(dato['telefono']),
          codigo: _texto(dato['codigo']),
          recogidoEn: _hora(dato['recogido_en']),
          quedan: switch (dato['quedan']) {
            final num n => n.toInt(),
            _ => intentos,
          },
          sinCodigo: dato['sin_codigo'] != false,
          entrega: Entrega.values
              .where((e) => e.clave == dato['entrega'])
              .firstOrNull,
          entregadoEn: _hora(dato['entregado_en']),
          motivo: _texto(dato['motivo']),
          devueltoEn: _hora(dato['devuelto_en']),
        );

  static DateTime? _hora(Object? v) =>
      v is String ? DateTime.tryParse(v)?.toLocal() : null;

  static String? _texto(Object? v) =>
      v is String && v.trim().isNotEmpty ? v.trim() : null;

  /// El nombre que tenía al pedirlo: «Paquete».
  final String tipo;

  /// Qué es, si el tipo no lo dice: «Un ventilador». Lo ven todos los conductores antes de poner precio.
  final String? que;

  /// La clave del icono, como la manda el servidor.
  final String icono;
  final String tamano;

  /// CUP que el conductor cobra al entregar y lleva a quien manda; null = nada.
  final int? cobro;
  final PagaEnvio paga;

  /// La calle o el sitio de la entrega, sin el número: lo que se ve antes de aceptar.
  final String? cerca;

  /// Con [telefono]: solo para quien lo pide y para el conductor aceptado.
  final String? recibe;
  final String? telefono;

  /// Lo que quien recibe le dice al conductor. Solo para quien lo pide, y mientras lo llevan.
  final String? codigo;

  /// Cuándo dijo el conductor que ya lo tenía. Desde ahí no se cancela.
  final DateTime? recogidoEn;

  /// Conductor: las veces que aún puede probar el código.
  final int quedan;

  /// Conductor: puede entregarlo sin código aunque le queden intentos.
  final bool sinCodigo;

  /// null hasta que el servidor sabe que se entregó.
  final Entrega? entrega;
  final DateTime? entregadoEn;

  /// Por qué se entregó sin código o por qué no se llevó, como lo llama la base: [porQue] lo dice en palabras.
  final String? motivo;

  /// Cuándo apuntó el conductor que dio el dinero. Solo le llega a él.
  final DateTime? devueltoEn;

  String? get porQue => switch (motivo) {
    'no_lo_tiene' => 'Quien recibe no tenía el código',
    'otra_persona' => 'Lo recibió otra persona',
    'no_contesta' => 'No se pudo pedir el código',
    'codigo' => 'El código que dieron no era el bueno',
    'no_es_lo_que_decia' => 'No era lo que decía el pedido',
    'prohibido' => 'Es algo que no se puede llevar',
    'no_puedo' => 'No puede ir',
    _ => null,
  };

  /// «Paquete · una caja», «Un ventilador · una caja».
  String get resumen => [
    que ?? tipo,
    if (tamano.isNotEmpty) '${tamano[0].toLowerCase()}${tamano.substring(1)}',
  ].join(' · ');

  /// «Marta»; los datos de quien recibe se borran a los pocos días.
  String get aQuien => recibe == null ? 'quien recibe' : primerNombre(recibe!);

  /// Con los nombres de la base: sirve para [leer] y para `pedir_domicilio`.
  Map<String, dynamic> aMapa() => {
    'tipo': tipo,
    'que': ?que,
    'icono': icono,
    'tamano': tamano,
    'cobro': ?cobro,
    'paga': paga.name,
    'cerca': ?cerca,
    'recibe': ?recibe,
    'telefono': ?telefono,
    'codigo': ?codigo,
    'recogido_en': ?recogidoEn?.toUtc().toIso8601String(),
    if (quedan != intentos) 'quedan': quedan,
    if (!sinCodigo) 'sin_codigo': false,
    'entrega': ?entrega?.clave,
    'entregado_en': ?entregadoEn?.toUtc().toIso8601String(),
    'motivo': ?motivo,
    'devuelto_en': ?devueltoEn?.toUtc().toIso8601String(),
  };

  /// Con [cambios], por el nombre de la base; null borra.
  Domicilio con(Map<String, Object?> cambios) =>
      leer({...aMapa(), ...cambios})!;
}
