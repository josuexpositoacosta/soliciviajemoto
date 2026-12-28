import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/core/copia_local.dart';
import 'package:soliciviajemoto/features/lugares/lugar.dart';
import 'package:soliciviajemoto/features/lugares/texto_lugares.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';

/// Cómo se llama un punto que no tiene nada con nombre cerca.
const sinNombre = 'Punto en el mapa';

extension TextoLugar on LugarMapa {
  bool get conNombre => nombre != sinNombre;

  /// Lo que se escribe como destino: con el barrio, para distinguir nombres repetidos.
  String get completo => switch (zona) {
    final zona? when conNombre && !yaNombra(nombre, zona) => '$nombre, $zona',
    _ => nombre,
  };
}

/// [punto] con [nombre], si ya se sabe, o con el de lo más próximo. Sin internet; si no hay nada cerca, con [direccion] o
/// [sinNombre].
Future<LugarMapa> nombrar(
  BuscadorLugares buscador,
  LatLng punto, {
  String? nombre,
  String? direccion,
}) async {
  LugarMapa? cerca;
  try {
    cerca = await buscador.masCercano(punto);
  } on Object {
    // Sin nombre el punto vale igual.
  }
  // El punto es el que se tocó, no el de la calle.
  return LugarMapa(
    nombre: nombre ?? cerca?.nombre ?? direccion ?? sinNombre,
    punto: punto,
    tipo: nombre == null || nombre == cerca?.nombre
        ? cerca?.tipo ?? TipoLugar.otro
        : TipoLugar.otro,
    zona: cerca?.zona,
  );
}

enum ClaseLugar {
  casa('Casa', Icons.home),
  trabajo('Trabajo', Icons.work),
  otro('Otro', Icons.bookmark);

  const new(this.nombre, this.icono);

  final String nombre;
  final IconData icono;
}

/// Un destino listo para pedir: de Mis lugares o usado antes. El que se escribió a mano no tiene [punto].
class DestinoViaje {
  const new({required this.texto, this.punto, this.tipo});

  factory desde(Map<String, dynamic> f) => DestinoViaje(
    texto: f['texto'] as String,
    punto: f['lat'] == null ? null : _punto(f),
    tipo: f['tipo'] == null ? null : TipoTransporte.desde(f['tipo'] as String),
  );

  final String texto;
  final LatLng? punto;

  /// En qué se pidió; null = cualquiera.
  final TipoTransporte? tipo;

  Map<String, dynamic> aMapa() => {
    'texto': texto,
    'lat': punto?.latitude,
    'lon': punto?.longitude,
    'tipo': tipo?.name,
  };
}

LatLng _punto(Map<String, dynamic> f) =>
    LatLng((f['lat'] as num).toDouble(), (f['lon'] as num).toDouble());

/// Un lugar con el nombre que le da el usuario. [etiqueta] no se repite: es lo que lo identifica.
class LugarGuardado {
  const new({required this.clase, required this.etiqueta, required this.lugar});

  factory desde(Map<String, dynamic> f) => LugarGuardado(
    clase: ClaseLugar.values.byName(f['clase'] as String),
    etiqueta: f['etiqueta'] as String,
    lugar: LugarMapa(
      nombre: f['nombre'] as String,
      punto: _punto(f),
      tipo: TipoLugar.values.asNameMap()[f['tipo']] ?? TipoLugar.otro,
      zona: f['zona'] as String?,
    ),
  );

  final ClaseLugar clase;

  /// «Casa», «Trabajo» o el nombre que eligió. Solo la ve él: al conductor le llega la dirección.
  final String etiqueta;
  final LugarMapa lugar;

  bool seLlama(String nombre) =>
      etiqueta.toLowerCase() == nombre.trim().toLowerCase();

  DestinoViaje get destino =>
      DestinoViaje(texto: lugar.completo, punto: lugar.punto);

  Map<String, dynamic> aMapa() => {
    'clase': clase.name,
    'etiqueta': etiqueta,
    'nombre': lugar.nombre,
    'lat': lugar.punto.latitude,
    'lon': lugar.punto.longitude,
    'tipo': lugar.tipo.name,
    'zona': lugar.zona,
  };
}

/// Casa, Trabajo, los demás y los últimos destinos pedidos.
class MisLugares {
  const new({this.guardados = const [], this.recientes = const []});

  factory desde(Map<String, dynamic> f) => MisLugares(
    guardados: [
      for (final g in f['guardados'] as List)
        LugarGuardado.desde(g as Map<String, dynamic>),
    ],
    recientes: [
      for (final r in f['recientes'] as List)
        DestinoViaje.desde(r as Map<String, dynamic>),
    ],
  );

  static const maxGuardados = 14;
  static const maxRecientes = 5;

  final List<LugarGuardado> guardados;

  /// El último pedido, primero.
  final List<DestinoViaje> recientes;

  LugarGuardado? de(ClaseLugar clase) =>
      guardados.where((g) => g.clase == clase).firstOrNull;

  List<LugarGuardado> get otros => [
    for (final g in guardados)
      if (g.clase == ClaseLugar.otro) g,
  ];

  LugarGuardado? llamado(String nombre) =>
      guardados.where((g) => g.seLlama(nombre)).firstOrNull;

  /// Para enseñar en el buscador antes de escribir. Lo elegido se pasa por [destinoDe].
  List<LugarMapa> get sugeridos => [
    for (final g in guardados)
      LugarMapa(
        nombre: g.etiqueta,
        punto: g.lugar.punto,
        tipo: g.lugar.tipo,
        zona: g.lugar.completo,
      ),
    for (final r in recientes)
      if (r.punto case final punto?) ...[
        if (!guardados.any((g) => g.lugar.punto == punto))
          LugarMapa(nombre: r.texto, punto: punto),
      ] else
        LugarEscrito(r.texto),
  ];

  /// Lo elegido en el buscador. Si es un lugar guardado, con su dirección: «Casa» no le dice nada al conductor. Vale
  /// también para quien escribe «casa» a mano, que no trae punto.
  DestinoViaje destinoDe(LugarMapa elegido) {
    final punto = elegido.puntoConocido;
    final guardado = llamado(elegido.nombre);
    return guardado != null && (punto == null || guardado.lugar.punto == punto)
        ? guardado.destino
        : DestinoViaje(texto: elegido.completo, punto: punto);
  }

  Map<String, dynamic> aMapa() => {
    'guardados': [for (final g in guardados) g.aMapa()],
    'recientes': [for (final r in recientes) r.aMapa()],
  };
}

/// Mis lugares del usuario con sesión. Solo viven en el teléfono y se borran al salir (`CopiaLocal.borrar`).
class MisLugaresControl extends AsyncNotifier<MisLugares> {
  @override
  Future<MisLugares> build() async {
    final copia = ref.read(copiaLocalProvider);
    final id = ref.watch(usuarioConPerfilProvider);
    if (id == null) return const MisLugares();
    final datos = await copia.leer(id, ParteCopia.lugares);
    if (datos == null) return const MisLugares();
    try {
      return MisLugares.desde(datos);
    } on Object {
      // Guardados por otra versión de la app.
      return const MisLugares();
    }
  }

  Future<void> _cambiar(MisLugares Function(MisLugares) cambio) async {
    final id = ref.read(usuarioConPerfilProvider);
    if (id == null) return;
    await future;
    // Pudo salir de la cuenta mientras se leían.
    if (!ref.mounted || ref.read(usuarioConPerfilProvider) != id) return;
    final nuevo = cambio(state.value ?? const MisLugares());
    state = AsyncData(nuevo);
    await ref
        .read(copiaLocalProvider)
        .guardar(id, ParteCopia.lugares, nuevo.aMapa());
  }

  /// Guarda [nuevo] en lugar del que se llame igual y de [antes], si se está cambiando uno.
  Future<void> guardar(LugarGuardado nuevo, {LugarGuardado? antes}) => _cambiar(
    (m) {
      bool sale(LugarGuardado g) =>
          g.seLlama(nuevo.etiqueta) ||
          (antes != null && g.seLlama(antes.etiqueta));
      final sitio = m.guardados.indexWhere(sale);
      final lista = [
        for (final g in m.guardados)
          if (!sale(g)) g,
      ];
      lista.insert(sitio < 0 ? lista.length : min(sitio, lista.length), nuevo);
      return MisLugares(guardados: lista, recientes: m.recientes);
    },
  );

  Future<void> quitar(LugarGuardado lugar) => _cambiar(
    (m) => MisLugares(
      guardados: [
        for (final g in m.guardados)
          if (!g.seLlama(lugar.etiqueta)) g,
      ],
      recientes: m.recientes,
    ),
  );

  /// Se pidió un viaje a [destino].
  Future<void> usado(DestinoViaje destino) => _cambiar(
    (m) => MisLugares(
      guardados: m.guardados,
      recientes: [
        destino,
        for (final r in m.recientes)
          if (r.texto.toLowerCase() != destino.texto.toLowerCase()) r,
      ].take(MisLugares.maxRecientes).toList(),
    ),
  );

  Future<void> olvidarRecientes() =>
      _cambiar((m) => MisLugares(guardados: m.guardados));
}

final misLugaresProvider = AsyncNotifierProvider<MisLugaresControl, MisLugares>(
  MisLugaresControl.new,
);
