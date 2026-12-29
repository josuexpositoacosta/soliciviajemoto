import 'package:soliciviajemoto/features/pedidos/formato.dart';

/// Quién paga el envío al conductor.
enum PagaEnvio { manda, recibe }

/// Lo que un domicilio tiene de más que un viaje (`domicilio` en las respuestas del servidor). Qué es va en la nota.
///
/// Se lee con tolerancia: lo que falte, o venga de otro modo, no impide enseñar lo demás.
class Domicilio {
  const new({
    required this.tipo,
    this.icono = '',
    this.tamano = '',
    this.cobro,
    this.paga = PagaEnvio.manda,
    this.cerca,
    this.recibe,
    this.telefono,
    this.codigo,
  });

  /// null si [dato] no es un domicilio: en un viaje no viene, o viene vacío.
  static Domicilio? leer(Object? dato) => dato is! Map
      ? null
      : Domicilio(
          tipo: _texto(dato['tipo']) ?? 'Domicilio',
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
        );

  static String? _texto(Object? v) =>
      v is String && v.trim().isNotEmpty ? v.trim() : null;

  /// El nombre que tenía al pedirlo: «Paquete».
  final String tipo;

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

  /// Lo que quien recibe le dice al conductor. Solo para quien lo pide; null mientras el servidor no lo dé (8C2).
  final String? codigo;

  /// «Paquete · una caja».
  String get resumen => tamano.isEmpty
      ? tipo
      : '$tipo · ${tamano[0].toLowerCase()}${tamano.substring(1)}';

  /// «Marta»; los datos de quien recibe se borran a los pocos días.
  String get aQuien => recibe == null ? 'quien recibe' : primerNombre(recibe!);

  /// Con los nombres de la base: sirve para [leer] y para `pedir_domicilio`.
  Map<String, dynamic> aMapa() => {
    'tipo': tipo,
    'icono': icono,
    'tamano': tamano,
    'cobro': ?cobro,
    'paga': paga.name,
    'cerca': ?cerca,
    'recibe': ?recibe,
    'telefono': ?telefono,
    'codigo': ?codigo,
  };
}
