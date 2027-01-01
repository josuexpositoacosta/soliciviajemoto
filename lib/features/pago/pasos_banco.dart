/// Los pasos para pagar en cada banco por Transfermóvil (docs/18, «Formato de los pasos por banco»). Lógica pura.
///
/// Se cambian desde control y llegan con `mi_pago`. [pasosDeBancos] es la única entrada: con lo del servidor o, si no vino o
/// viene mal, con los de fábrica. La tarjeta, el monto y el móvil nunca van en el paso: los pone la app.
library;

import 'package:soliciviajemoto/features/pago/aviso_pasos.dart' show PasoDelAviso;

enum TipoPaso { ir, entrar, operacion, dato, elegir, revisar, otro }

/// Lo que se copia en un paso.
enum CampoPago {
  tarjeta('la tarjeta', 'tarjeta'),
  monto('el monto', 'monto'),
  movil('el móvil', 'móvil');

  new(this.nombre, this.corto);

  final String nombre;
  final String corto;
}

/// Lo que se pone en Transfermóvil, tal cual se copia.
typedef DatosPaso = ({
  String tarjeta,
  String monto,
  String moneda,
  String? movil,
});

class PasoBanco {
  const new({
    required this.tipo,
    required this.titulo,
    this.detalle,
    this.campo,
    this.rotulo,
    this.valor,
    this.marcar,
  });

  /// null si no dice qué hacer. Uno que esta versión no conoce se enseña como texto.
  static PasoBanco? desde(Object? f) {
    if (f is! Map) return null;
    String? texto(String clave) {
      final v = f[clave];
      return v is String && v.trim().isNotEmpty ? v.trim() : null;
    }

    final titulo = texto('titulo');
    if (titulo == null) return null;
    final campo = CampoPago.values.asNameMap()[f['campo']];
    var tipo = TipoPaso.values.asNameMap()[f['tipo']] ?? TipoPaso.otro;
    if (tipo == TipoPaso.dato && campo == null) tipo = TipoPaso.otro;
    return PasoBanco(
      tipo: tipo,
      titulo: titulo,
      detalle: texto('detalle'),
      campo: tipo == TipoPaso.dato ? campo : null,
      rotulo: texto('rotulo'),
      valor: texto('valor'),
      marcar: texto('marcar'),
    );
  }

  final TipoPaso tipo;
  final String titulo;
  final String? detalle;
  final CampoPago? campo;

  /// Cómo se llama ese campo en ese banco.
  final String? rotulo;

  /// Lo que se elige allí.
  final String? valor;

  /// El nombre de la casilla que se marca en ese paso.
  final String? marcar;

  /// Es una línea del formulario de Transfermóvil; lo demás es llegar hasta él.
  bool get enFormulario => switch (tipo) {
    TipoPaso.dato || TipoPaso.elegir || TipoPaso.revisar => true,
    _ => false,
  };
}

class PasosBanco {
  const new({required this.banco, required this.nombre, required this.pasos});

  static const otro = 'OTRO';

  /// null si no sirve para pagar: entonces valen los de fábrica.
  static PasosBanco? desde(Object? f) {
    if (f is! Map) return null;
    final (banco, nombre, lista) = (f['banco'], f['nombre'], f['pasos']);
    if (banco is! String || nombre is! String || lista is! List) return null;
    final pasos = [for (final paso in lista) ?PasoBanco.desde(paso)];
    final campos = [for (final paso in pasos) ?paso.campo];
    final vale =
        banco.isNotEmpty &&
        nombre.isNotEmpty &&
        pasos.length == lista.length &&
        pasos.length <= 12 &&
        campos.toSet().length == campos.length &&
        campos.contains(CampoPago.tarjeta) &&
        campos.contains(CampoPago.monto);
    return vale ? PasosBanco(banco: banco, nombre: nombre, pasos: pasos) : null;
  }

  /// `BPA`, `BANDEC`, `METROPOLITANO` u [otro].
  final String banco;
  final String nombre;
  final List<PasoBanco> pasos;

  bool get esOtro => banco == otro;

  /// El nombre entero, para quien no conoce las siglas.
  String? get nombreLargo => switch (banco) {
    'BPA' => 'Banco Popular de Ahorro',
    'BANDEC' => 'Banco de Crédito y Comercio',
    'METROPOLITANO' => 'Banco Metropolitano',
    otro => 'Otro banco, o no lo sé',
    _ => null,
  };

  /// El número con que se entra por código. null: no se sabe.
  String? get codigo => switch (banco) {
    'BPA' => '01',
    'BANDEC' => '02',
    'METROPOLITANO' => '03',
    // Uno que solo llegó con su número.
    _ => RegExp(r'^\d+$').hasMatch(banco) ? banco : null,
  };

  /// Los de este pago. Sin móvil que confirmar, de ese paso queda solo su casilla.
  List<PasoBanco> para({required bool conMovil}) => [
    for (final paso in pasos)
      if (conMovil || paso.campo != CampoPago.movil)
        paso
      else if (paso.marcar case final casilla?)
        PasoBanco(
          tipo: TipoPaso.elegir,
          titulo: 'Marca la casilla',
          rotulo: casilla,
          valor: 'Márcala',
        ),
  ];
}

/// Los bancos, por el orden que puso control y «Otro» el último. [servidor]: el `pasos` de `mi_pago` que quedó guardado.
List<PasosBanco> pasosDeBancos(Object? servidor) {
  final lista = servidor is Map ? servidor['bancos'] : null;
  final suyos = [
    if (lista is List)
      for (final f in lista) ?PasosBanco.desde(f),
  ];
  if (suyos.isEmpty) return _deFabrica;
  final faltan = [
    for (final b in _deFabrica)
      if (!suyos.any((s) => s.banco == b.banco)) b,
  ];
  final todos = [...suyos, ...faltan];
  return [
    ...todos.where((b) => !b.esOtro),
    ...todos.where((b) => b.esOtro).take(1),
  ];
}

/// La versión que ya tiene el teléfono: el servidor solo manda los pasos si los suyos son otros.
String versionDePasos(Object? servidor) => switch (servidor) {
  {'v': final String v, 'bancos': List<dynamic>()} => v,
  _ => versionDeFabrica,
};

/// La que da el servidor a [pasosDeFabrica].
const versionDeFabrica = '8b8f80a2';

final List<PasosBanco> _deFabrica = [
  for (final f in pasosDeFabrica) PasosBanco.desde(f)!,
];

Map<String, dynamic> _fabrica(
  String banco,
  String nombre, {
  required String enMenu,
  required String operacion,
  required String donde,
  String monto = 'Monto',
  Map<String, String>? elegir,
}) => {
  'banco': banco,
  'nombre': nombre,
  'pasos': [
    {
      'tipo': 'ir',
      'titulo': 'Menú → Bancos → $enMenu',
      'detalle': 'No es «Monedero MiTransfer»',
    },
    {
      'tipo': 'entrar',
      'titulo': 'Autentícate',
      'detalle': 'Con la línea de tu banco',
    },
    {'tipo': 'operacion', 'titulo': operacion, 'detalle': donde},
    {
      'tipo': 'dato',
      'campo': 'tarjeta',
      'titulo': 'Pega la tarjeta',
      'rotulo': 'Tarjeta',
    },
    {
      'tipo': 'dato',
      'campo': 'monto',
      'titulo': 'Pega el monto',
      'rotulo': monto,
    },
    if (elegir != null) {'tipo': 'elegir', ...elegir},
    {
      'tipo': 'dato',
      'campo': 'movil',
      'titulo': 'Pega el móvil',
      'rotulo': 'Móvil a confirmar',
      'marcar': 'El destinatario recibe mi número de móvil',
    },
    {
      'tipo': 'revisar',
      'titulo': 'Mira bien y acepta',
      'rotulo': 'Mira esto y toca «Aceptar»',
    },
  ],
};

/// Los mismos que pone la base (`20261231140000_pasos_por_banco.sql`).
final List<Map<String, dynamic>> pasosDeFabrica = [
  _fabrica(
    'BPA',
    'BPA',
    enMenu: 'BPA',
    operacion: 'Toca «Transferencia»',
    donde: 'Está en Operaciones',
    elegir: {
      'titulo': 'Elige CUP y tu cuenta',
      'detalle': 'Moneda y Tipo de cuenta a operar',
      'rotulo': 'Moneda y Tipo de cuenta a operar',
      'valor': 'CUP y la tuya',
    },
  ),
  _fabrica(
    'BANDEC',
    'BANDEC',
    enMenu: 'BANDEC',
    operacion: 'Toca «Transferencia»',
    donde: 'Está en Operaciones',
    monto: 'Indique el monto a transferir',
    elegir: {
      'titulo': 'Elige tu cuenta',
      'detalle': 'Toca «Tipo de cuenta a operar»',
      'rotulo': 'Tipo de cuenta a operar',
      'valor': 'la tuya',
    },
  ),
  _fabrica(
    'METROPOLITANO',
    'Metropolitano',
    enMenu: 'Metropolitano',
    operacion: 'Toca «Transferir Efectivo»',
    donde: 'Está en Operaciones',
    elegir: {
      'titulo': 'Elige CUP y tu cuenta',
      'detalle': 'En Moneda y Tipo de cuenta',
      'rotulo': 'Moneda y Tipo de cuenta',
      'valor': 'CUP y la tuya',
    },
  ),
  _fabrica(
    PasosBanco.otro,
    'Otro',
    enMenu: 'tu banco',
    operacion: 'Busca «Transferir»',
    donde: 'En las operaciones de tu banco',
  ),
];

/// Lo que se pone en [campo], para copiarlo. null: no lo hay.
String? valorDe(CampoPago campo, DatosPaso d) => switch (campo) {
  CampoPago.tarjeta => d.tarjeta,
  CampoPago.monto => d.monto,
  CampoPago.movil => d.movil,
};

/// Las cuatro últimas de la tarjeta, para comprobarla.
String _fin(DatosPaso d) => d.tarjeta.length < 4
    ? d.tarjeta
    : d.tarjeta.substring(d.tarjeta.length - 4);

/// «1234 y 500 CUP».
String paraRevisar(DatosPaso d) => '${_fin(d)} y ${d.monto} ${d.moneda}';

/// Lo que dice el aviso en cada paso de este pago.
List<PasoDelAviso> pasosDelAviso(List<PasoBanco> pasos, DatosPaso d) => [
  for (final paso in pasos)
    if (paso.campo case final campo?)
      _datoDelAviso(paso, campo, d)
    else
      switch (paso.tipo) {
        TipoPaso.ir => PasoDelAviso('Ve a tu banco', paso.titulo),
        TipoPaso.revisar => PasoDelAviso(
          paso.titulo,
          'Que termine en ${_fin(d)} y sean ${d.monto} ${d.moneda}',
        ),
        _ => PasoDelAviso(
          paso.titulo,
          paso.detalle ??
              (paso.marcar == null ? null : 'Marca «${paso.marcar}»') ??
              paso.rotulo,
        ),
      },
];

PasoDelAviso _datoDelAviso(PasoBanco paso, CampoPago campo, DatosPaso d) {
  final valor = valorDe(campo, d)!;
  final deTarjeta = campo == CampoPago.tarjeta;
  final casilla = paso.marcar == null ? null : 'arca «${paso.marcar}»';
  return PasoDelAviso(
    paso.titulo,
    deTarjeta
        ? 'Ya va copiada. Termina en ${_fin(d)}${casilla == null ? '' : '. M$casilla'}'
        : casilla == null
        ? '$valor, ya va copiado'
        : 'Y m$casilla',
    campo.corto,
    valor,
    'Escribe ${campo.nombre}: $valor',
    'O toca aquí para ${deTarjeta ? 'copiarla' : 'copiarlo'} en la app${casilla == null ? '' : '. M$casilla'}',
  );
}
