import 'package:soliciviajemoto/features/perfil/transporte.dart';

/// Lo que enseña de sí un conductor que activó su ficha pública. Su teléfono y su chapa no van
/// aquí, porque esto se guarda en el teléfono: se piden al abrirla (`numerosFichaProvider`).
class Ficha {
  const new({
    required this.id,
    required this.nombre,
    required this.tipo,
    this.marca,
    this.color,
    this.disponible = false,
    this.nivel,
  });

  /// Una fila de `fichas` o de `buscar_conductor`, o lo guardado en el teléfono.
  factory desde(Map<String, dynamic> f) => Ficha(
    id: f['id'] as String,
    nombre: (f['nombre'] as String?) ?? '',
    tipo: TipoTransporte.desde(f['tipo'] as String?),
    marca: f['marca'] as String?,
    color: f['color'] as String?,
    disponible: (f['disponible'] as bool?) ?? false,
    nivel: f['nivel'] as String?,
  );

  /// No es el de su cuenta, y cambia si la apaga y la vuelve a encender.
  final String id;
  final String nombre;
  final TipoTransporte tipo;
  final String? marca;
  final String? color;

  /// Al preguntar por ella. No se guarda: de lo guardado manda cuándo se le vio.
  final bool disponible;

  /// El nombre de su nivel, si lo enseña y no es el primero.
  final String? nivel;

  Map<String, dynamic> aMapa() => {
    'id': id,
    'nombre': nombre,
    'tipo': tipo.name,
    'marca': ?marca,
    'color': ?color,
    'nivel': ?nivel,
  };
}

/// Una [ficha] y cuándo se pidió.
class FichaGuardada {
  const new(this.ficha, this.pedida);

  factory desde(Map<String, dynamic> f) => FichaGuardada(
    Ficha.desde(f),
    DateTime.fromMillisecondsSinceEpoch(f['pedida'] as int),
  );

  /// Después se vuelve a pedir: pudo cambiar de moto. Que siga activa se sabe en cada consulta.
  static const vale = Duration(days: 7);

  final Ficha ficha;
  final DateTime pedida;

  /// Con el reloj del teléfono atrasado tampoco se guarda para siempre.
  bool caducada(DateTime ahora) => ahora.difference(pedida).abs() > vale;

  Map<String, dynamic> aMapa() => {
    ...ficha.aMapa(),
    'pedida': pedida.millisecondsSinceEpoch,
  };
}
