import 'package:soliciviajemoto/features/pedidos/domicilio.dart';
import 'package:soliciviajemoto/features/pedidos/domicilio_listas.dart';

/// Lo que se escribe en DO1 además del trayecto y la nota. Vive en el `Borrador`, que lo guarda en el teléfono.
class DomicilioEscrito {
  new();

  /// Otro igual que [d]. Sin [cerca]: se mira otra vez.
  factory de(Domicilio d) => DomicilioEscrito()
    ..tipo = d.tipo
    ..que = d.que ?? ''
    ..icono = d.icono
    ..tamano = d.tamano
    ..recibe = d.recibe ?? ''
    ..telefono = d.telefono ?? ''
    ..cobrar = d.cobro != null
    ..cobro = '${d.cobro ?? ''}'
    ..cobroDicho = true
    ..paga = d.paga;

  /// La copia del teléfono; con otra cosa, en blanco.
  factory desde(Object? f) {
    final d = DomicilioEscrito();
    if (f is! Map) return d;
    String texto(String clave) => switch (f[clave]) {
      final String t => t,
      _ => '',
    };
    return d
      ..tipo = texto('tipo')
      ..que = texto('que')
      ..icono = texto('icono')
      ..tamano = texto('tamano')
      ..recibe = texto('recibe')
      ..telefono = texto('telefono')
      ..cobrar = f['cobrar'] == true
      ..cobro = texto('cobro')
      ..cobroDicho = f['cobro_dicho'] == true
      ..paga = f['paga'] == 'recibe' ? PagaEnvio.recibe : PagaEnvio.manda
      ..cerca = f['cerca'] as String?;
  }

  static const maxNombre = 60;

  /// Lo que admite el servidor.
  static const maxQue = 40;

  String tipo = '';

  /// Qué es, si [tipo] no lo dice. Se conserva al cambiar de tipo, por si vuelve.
  String que = '';
  String icono = '';
  String tamano = '';
  String recibe = '';
  String telefono = '';

  /// Hay que cobrarle a quien recibe lo que dice [cobro], tal como se escribió.
  bool cobrar = false;
  String cobro = '';

  /// Ya dijo si se cobra algo: hasta entonces se le pregunta.
  bool cobroDicho = false;
  PagaEnvio paga = PagaEnvio.manda;

  /// La calle o el sitio de la entrega, que pone la app: lo que se ve antes de aceptar.
  String? cerca;

  /// Hay algo que merece la pena guardar.
  bool get algo => [tipo, tamano, recibe, telefono].any((t) => t.isNotEmpty);

  /// Lo que se cobra al entregar; null si nada, o si lo escrito no es un número entero.
  int? get importe {
    final cifras = cobro.replaceAll(RegExp(r'\s'), '');
    return cobrar && RegExp(r'^[0-9]{1,7}$').hasMatch(cifras)
        ? int.parse(cifras)
        : null;
  }

  /// Más de lo que se deja cobrar. [max] null: no se sabe, y lo dirá el servidor.
  bool pasa(int? max) => max != null && (importe ?? 0) > max;

  /// El nombre se pone en control: «Otro», «Otros», «Otra cosa».
  bool get _otro => RegExp(r'^otr[oa]', caseSensitive: false).hasMatch(tipo);

  bool pideQue(ListasDomicilio listas) => listas.conQue && _otro;

  /// Las mismas reglas que el servidor.
  String? errorQue(ListasDomicilio listas) {
    final t = que.trim();
    return !pideQue(listas)
        ? null
        : t.isEmpty
        ? 'Di qué es: sin eso no te pueden decir un precio.'
        : t.runes.length > maxQue
        ? 'Como mucho $maxQue letras.'
        : t.replaceAll(RegExp('[^0-9]'), '').length >= 6
        ? 'Sin teléfonos: lo ven todos los conductores.'
        : null;
  }

  String? get errorRecibe => recibe.trim().isEmpty
      ? 'Falta el nombre de quien recibe.'
      : recibe.trim().runes.length > maxNombre
      ? 'Como mucho $maxNombre letras.'
      : null;

  String? get errorTelefono {
    final t = telefono.trim();
    if (t.isEmpty) return 'Falta el teléfono de quien recibe.';
    // La misma regla que el servidor.
    return RegExp(r'^\+?[0-9 ]{6,20}$').hasMatch(t) &&
            t.replaceAll(RegExp('[^0-9]'), '').length >= 6
        ? null
        : 'Solo números, espacios y «+» delante.';
  }

  String? errorCobro(int? max) => !cobrar
      ? null
      : (importe ?? 0) == 0
      ? 'Escribe cuánto, en CUP y sin centavos.'
      : pasa(max)
      ? 'Pasa del máximo. Mándalo sin cobro o baja la cantidad.'
      : null;

  /// Cuánto ocupa: sin decirlo, lo primero de la lista, que es lo más pequeño.
  String ocupa(ListasDomicilio listas) =>
      tamano.isEmpty ? listas.tamanos.first : tamano;

  /// Lo primero que falta de «qué se lleva». Lo elegido tiene que seguir en las listas.
  String? faltaQue(ListasDomicilio listas) =>
      !listas.tipos.any((t) => t.nombre == tipo)
      ? 'Elige qué se lleva.'
      : tamano.isNotEmpty && !listas.tamanos.contains(tamano)
      ? 'Elige cuánto ocupa.'
      : errorQue(listas);

  String? faltaQuien(int? max) =>
      errorRecibe ?? errorTelefono ?? errorCobro(max);

  Domicilio get listo => Domicilio(
    tipo: tipo,
    que: _otro && que.trim().isNotEmpty ? que.trim() : null,
    icono: icono,
    tamano: tamano,
    cobro: importe,
    paga: paga,
    cerca: cerca,
    recibe: recibe.trim(),
    telefono: telefono.trim(),
  );

  Map<String, dynamic> aCopia() => {
    'tipo': tipo,
    'que': que,
    'icono': icono,
    'tamano': tamano,
    'recibe': recibe,
    'telefono': telefono,
    'cobrar': cobrar,
    'cobro': cobro,
    'cobro_dicho': cobroDicho,
    'paga': paga.name,
    'cerca': ?cerca,
  };
}
