import 'dart:convert';

import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/features/auxilio/auxilio.dart';
import 'package:soliciviajemoto/features/pedidos/pedidos_repositorio.dart';

const sinRedAyuda = PedidoFallido(MotivoFallo.sinRed, 'Sin conexión.');

/// La ayuda entre conductores encendida, como la guarda la app para la cuenta «u1».
Map<String, Object> ayudaEncendida() => {
  'copia.funciones': jsonEncode({
    'usuario': 'u1',
    'datos': {'v': '1', 'auxilio': <String, dynamic>{}},
  }),
};

const osmany = {
  'nombre': 'Osmany Díaz',
  'telefono': '50000001',
  'transporte': 'moto',
  'marca': 'Jawa',
  'color': 'Azul',
};

const yuniorAyuda = {
  'nombre': 'Yunior Pérez',
  'telefono': '50000002',
  'transporte': 'moto',
  'marca': 'Suzuki',
  'color': 'Roja',
  'chapa': 'P123456',
};

/// Una ficha como la del servidor. [ahora]: cuándo se pidió.
Map<String, dynamic> ficha(
  DateTime ahora, {
  String id = 'p1',
  String soy = 'pide',
  String estado = 'buscando',
  Map<String, Object?> mas = const {},
}) => {
  'id': id,
  'soy': soy,
  'estado': estado,
  'tipo': 'Ponche',
  'icono': 'ponche',
  'pago': true,
  'creado_en': ahora.toUtc().toIso8601String(),
  if (estado == 'buscando' || estado == 'en_camino')
    'caduca_en': ahora
        .add(const Duration(hours: 1))
        .toUtc()
        .toIso8601String(),
  if (estado == 'buscando' && soy == 'pide') 'avisados': 6,
  'lat': 22.4067,
  'lon': -79.9647,
  if (estado != 'buscando')
    'con': estado == 'caducado'
        ? null
        : soy == 'pide'
        ? yuniorAyuda
        : osmany,
  ...mas,
};

/// El servidor de la ayuda: guarda una por id y apunta lo que se le pide.
class AuxilioFalso implements AuxilioRepositorio {
  DateTime Function() reloj = DateTime.now;

  final fichas = <String, Map<String, dynamic>>{};
  final llamadas = <String>[];

  /// No llega nada.
  bool caido = false;

  /// Llega y se guarda, pero la respuesta se pierde.
  bool pierdeRespuesta = false;

  /// Con esto contesta a lo siguiente que se pida.
  PedidoFallido? fallo;

  int veces(String que) => llamadas.where((l) => l.startsWith(que)).length;

  void _llega(String que) {
    llamadas.add(que);
    if (caido) throw sinRedAyuda;
    if (fallo case final f?) {
      fallo = null;
      throw f;
    }
  }

  Auxilio _dar(String id) => Auxilio.desde(fichas[id]!, ahora: reloj());

  @override
  Future<Auxilio> pedir(PedidoAuxilio p) async {
    _llega('pedir ${p.id} ${p.tipo} ${p.pago ? 'paga' : 'gratis'}');
    fichas.putIfAbsent(p.id, () => ficha(reloj(), id: p.id));
    if (pierdeRespuesta) throw sinRedAyuda;
    return _dar(p.id);
  }

  @override
  Future<Auxilio?> actual([String? id]) async {
    _llega('actual ${id ?? ''}'.trim());
    if (id != null) return fichas.containsKey(id) ? _dar(id) : null;
    for (final f in fichas.values) {
      if (f['estado'] == 'buscando' || f['estado'] == 'en_camino') {
        return Auxilio.desde(f, ahora: reloj());
      }
    }
    return null;
  }

  @override
  Future<Auxilio> voy(String id, {bool llegue = false}) async {
    _llega(llegue ? 'llegue $id' : 'voy $id');
    fichas[id] = {
      ...fichas[id]!,
      'soy': 'ayuda',
      'estado': 'en_camino',
      'con': osmany,
      if (llegue) 'llegada_en': reloj().toUtc().toIso8601String(),
    };
    return _dar(id);
  }

  @override
  Future<void> dejar(String id) async {
    _llega('dejar $id');
    fichas.remove(id);
  }

  @override
  Future<void> cerrar(
    String id, {
    String? gracias,
    bool cancelar = false,
  }) async {
    _llega(
      ['cerrar $id', if (cancelar) 'cancelar', ?gracias].join(' '),
    );
    final f = fichas[id];
    if (f == null) {
      throw const PedidoFallido(MotivoFallo.noExiste, 'No está.');
    }
    fichas[id] = {
      ...f,
      'estado': cancelar ? 'cancelado' : 'terminado',
      'gracias': ?gracias,
    };
  }

  @override
  Future<void> quieroAyudar({required bool si}) async =>
      _llega('quiero ${si ? 'si' : 'no'}');

  final posiciones = <LatLng>[];

  @override
  Future<RespuestaPosicion> enviarPosicion(
    LatLng punto, {
    required bool ayuda,
    List<String> viajes = const [],
  }) async {
    if (caido) throw sinRedAyuda;
    viajesMirados.add(viajes);
    ayuda ? posiciones.add(punto) : await alPosicion?.call(punto);
    return (
      auxilio: ayuda ? _dicho() : null,
      cerrados: viajes.where(cerrados.contains).toList(),
    );
  }

  /// Los viajes que se mandaron con cada posición, y los que ya no siguen.
  final viajesMirados = <List<String>>[];
  final cerrados = <String>{};

  /// Una posición de quien no pregunta por ayudas: para el servidor es la de siempre.
  Future<void> Function(LatLng)? alPosicion;

  AuxilioDicho? _dicho() {
    for (final MapEntry(key: id, value: f) in fichas.entries) {
      final estado = f['estado'] as String;
      if (estado == 'buscando' || estado == 'en_camino') {
        return (id: id, estado: estado);
      }
    }
    return null;
  }
}
