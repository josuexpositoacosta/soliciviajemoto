/// El negocio propio: lo que dice el servidor, lo escrito sin mandar y cómo se manda.
library;

import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/core/copia_local.dart';
import 'package:soliciviajemoto/core/fallos.dart';
import 'package:soliciviajemoto/core/hora_cuba.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/features/funciones/funciones.dart';
import 'package:soliciviajemoto/features/negocios/negocio.dart';
import 'package:soliciviajemoto/features/negocios/negocios_repositorio.dart';
import 'package:soliciviajemoto/features/negocios/por_mandar.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

enum FaseNegocio { borrador, porRevisar, publicado, rechazado, pausado, vencido }

/// Cómo van los cambios de uno publicado que hay que aprobar.
enum CambiosNegocio { sinEnviar, porRevisar, rechazados }

/// Una fila de `mis_negocios`, con lo que ha propuesto. [crudo] es lo que se guarda en el teléfono.
class MiNegocio {
  const new(this.crudo);

  static MiNegocio? leer(Object? f) =>
      f is Map<String, dynamic> && f['id'] is String ? MiNegocio(f) : null;

  final Map<String, dynamic> crudo;

  String get id => crudo['id'] as String;
  String get nombre => _texto('nombre') ?? 'Mi negocio';
  String? get motivo => _texto('motivo');

  /// Por qué le quitaron la foto. null: no se la quitaron, o ya puso otra.
  String? get motivoFoto => _texto('foto_motivo');

  /// El WhatsApp al que preguntar por qué se rechazó. null: no hay, o no está rechazado.
  String? get ayuda => fase == FaseNegocio.rechazado ? _texto('ayuda') : null;

  String? _texto(String clave) => switch (crudo[clave]) {
    final String t when t.isNotEmpty => t,
    _ => null,
  };

  FaseNegocio get fase => switch (crudo['estado']) {
    'borrador' => FaseNegocio.borrador,
    'publicado' => FaseNegocio.publicado,
    'rechazado' => FaseNegocio.rechazado,
    'pausado' => FaseNegocio.pausado,
    'vencido' => FaseNegocio.vencido,
    _ => FaseNegocio.porRevisar,
  };

  /// Ya pasó la revisión: lo que se cambie del nombre, el sitio o las categorías espera a otra.
  bool get aprobado => switch (fase) {
    FaseNegocio.publicado || FaseNegocio.pausado || FaseNegocio.vencido => true,
    _ => false,
  };

  CambiosNegocio? get cambios => switch (crudo['cambios']) {
    'sin_enviar' => CambiosNegocio.sinEnviar,
    'por_revisar' => CambiosNegocio.porRevisar,
    'rechazados' => CambiosNegocio.rechazados,
    _ => null,
  };

  Set<String> get falta => {
    if (crudo['falta'] case final List<dynamic> f) ...f.whereType<String>(),
  };

  /// Hasta cuándo se ve. null: no vence.
  DateTime? get hasta =>
      DateTime.tryParse(_texto('hasta') ?? '')?.toLocal();

  bool get renovar => crudo['renovar'] == true;

  Map<dynamic, dynamic> get _pausa =>
      crudo['pausa'] is Map ? crudo['pausa'] as Map : const {};

  /// Por qué lo pausó un administrador: el dueño no puede quitar esa pausa.
  String? get motivoPausa =>
      _pausa['motivo'] is String ? _pausa['motivo'] as String : null;

  /// El día que vuelve a abrir solo.
  DateTime? get abreEl => diaSuelto(_pausa['hasta']);

  ({int visitas, int llamadas})? get semana => switch (crudo['semana']) {
    final Map<dynamic, dynamic> s => (
      visitas: s['visitas'] is int ? s['visitas'] as int : 0,
      llamadas: s['llamadas'] is int ? s['llamadas'] as int : 0,
    ),
    _ => null,
  };

  int _cuenta(String clave) => switch (crudo['articulos']) {
    final Map<dynamic, dynamic> a when a[clave] is int => a[clave] as int,
    _ => 0,
  };

  int get articulos => _cuenta('cuantos');
  int get servicios => _cuenta('servicios');
  int get precios => _cuenta('precios');

  /// Los que ya no se ven por viejos.
  int get preciosViejos => _cuenta('viejos');

  /// El último día que se ve el que antes caduca.
  DateTime? get preciosHasta => switch (crudo['articulos']) {
    {'hasta': final hasta} => diaSuelto(hasta),
    _ => null,
  };

  List<Oferta> get ofertas => leerOfertas(crudo['ofertas']);

  /// Con la que espera revisión, si la hay.
  String? get foto => _texto('foto');

  MiNegocio con(String clave, Object? valor) =>
      MiNegocio({...crudo, clave: valor}..removeWhere((_, v) => v == null));

  /// «6 productos y 4 servicios».
  String get loQueOfrece {
    final productos = articulos - servicios;
    return switch ((productos, servicios)) {
      (<= 0, <= 0) => 'Todavía no has puesto nada',
      (final p, <= 0) => _productos(p),
      (<= 0, final s) => _servicios(s),
      (final p, final s) => '${_productos(p)} y ${_servicios(s)}',
    };
  }

  static String _productos(int n) => n == 1 ? '1 producto' : '$n productos';
  static String _servicios(int n) => n == 1 ? '1 servicio' : '$n servicios';

  /// Cómo van sus precios; null si no tiene ninguno.
  String? edadPrecios(DateTime ahora) {
    if (precios == 0) return null;
    final viejos = preciosViejos;
    if (viejos > 0) {
      return viejos == 1
          ? 'Un precio ya no se ve por viejo.'
          : '$viejos precios ya no se ven por viejos.';
    }
    final hasta = preciosHasta;
    if (hasta == null) return null;
    final dias = enCuba(hasta).fecha.difference(enCuba(ahora).fecha).inDays;
    final cuando = dias <= 0
        ? 'hoy'
        : dias == 1
        ? 'mañana'
        : 'en $dias días';
    return precios == 1
        ? 'Tu precio caduca $cuando.'
        : 'Tus precios caducan $cuando.';
  }
}

/// Lo escrito de un negocio y sin mandar. Los [datos] llevan los nombres del servidor; [base], lo que había al empezar.
class BorradorNegocio {
  const new({
    required this.id,
    this.nuevo = true,
    this.base = const {},
    this.datos = const {},
    this.articulos = const [],
    this.paso = 1,
    this.intentados = const {},
    this.articulosIntentados = const {},
  });

  /// Para cambiar uno que ya está en el servidor.
  factory de(MiNegocio n) {
    final base = {
      for (final c in campos)
        // Una lista vacía es lo mismo que nada.
        if (n.crudo[c] case final Object v when v is! List || v.isNotEmpty)
          c: v,
    };
    return BorradorNegocio(id: n.id, nuevo: false, base: base, datos: base);
  }

  static BorradorNegocio? leer(Object? f) {
    if (f case {
      'id': final String id,
      'nuevo': final bool nuevo,
      'base': final Map<String, dynamic> base,
      'datos': final Map<String, dynamic> datos,
      'articulos': final List<dynamic> articulos,
      'paso': final int paso,
      'intentados': final List<dynamic> intentados,
      'articulos_intentados': final List<dynamic> suyos,
    }) {
      return BorradorNegocio(
        id: id,
        nuevo: nuevo,
        base: base,
        datos: datos,
        articulos: articulos.whereType<Map<String, dynamic>>().toList(),
        paso: paso,
        intentados: intentados.whereType<String>().toSet(),
        articulosIntentados: suyos.whereType<String>().toSet(),
      );
    }
    return null;
  }

  static const campos = [
    'nombre',
    'categoria',
    'otras',
    'lat',
    'lon',
    'direccion',
    'ciudad',
    'telefono',
    'whatsapp',
    'horario',
    'descripcion',
    'domicilios',
    'foto',
  ];

  /// Los que, con el negocio aprobado, esperan a otra revisión.
  static const conRevision = {
    'nombre',
    'categoria',
    'otras',
    'lat',
    'lon',
    'direccion',
    'ciudad',
  };

  final String id;

  /// Se empezó aquí y no se ha visto en el servidor.
  final bool nuevo;
  final Map<String, dynamic> base;
  final Map<String, dynamic> datos;

  /// Los que se añaden: `{"id", "nombre", "precio", "clase"}`.
  final List<Map<String, dynamic>> articulos;

  /// Por cuál de los 4 pasos iba.
  final int paso;

  /// Lo que ya se intentó mandar: pudo llegar aunque no llegara la respuesta, así que va siempre, también si se borró.
  final Set<String> intentados;
  final Set<String> articulosIntentados;

  Map<String, dynamic> get crudo => {
    'id': id,
    'nuevo': nuevo,
    'base': base,
    'datos': datos,
    'articulos': articulos,
    'paso': paso,
    'intentados': intentados.toList(),
    'articulos_intentados': articulosIntentados.toList(),
  };

  BorradorNegocio con({
    Map<String, dynamic>? datos,
    List<Map<String, dynamic>>? articulos,
    int? paso,
    Set<String>? intentados,
    Set<String>? articulosIntentados,
  }) => BorradorNegocio(
    id: id,
    nuevo: nuevo,
    base: base,
    datos: datos ?? this.datos,
    articulos: articulos ?? this.articulos,
    paso: paso ?? this.paso,
    intentados: intentados ?? this.intentados,
    articulosIntentados: articulosIntentados ?? this.articulosIntentados,
  );

  /// Solo lo que cambia, para `guardar_negocio`. Lo que se quitó va en null.
  Map<String, dynamic> get cambios {
    final c = {
      for (final k in campos)
        if (intentados.contains(k) ||
            jsonEncode(datos[k]) != jsonEncode(base[k]))
          k: datos[k],
    };
    // El servidor los quiere juntos.
    if (c.containsKey('lat') || c.containsKey('lon')) {
      c['lat'] = datos['lat'];
      c['lon'] = datos['lon'];
    }
    // Aquí solo se quita: ponerla va aparte (`ColaFotos`).
    if (c['foto'] != null) c.remove('foto');
    return c;
  }

  /// Para `guardar_articulos`.
  List<Map<String, dynamic>> get lote {
    final suyos = {for (final a in articulos) a['id']};
    return [
      ...articulos,
      for (final id in articulosIntentados)
        if (!suyos.contains(id)) {'id': id, 'borrar': true},
    ];
  }

  bool get sinCambios => cambios.isEmpty && lote.isEmpty;
  bool get hayQueRevisar => cambios.keys.any(conRevision.contains);

  /// En qué paso se pide cada dato.
  static const pasos = {
    'nombre': 1,
    'categoria': 1,
    'otras': 1,
    'sitio': 2,
    'direccion': 2,
    'ciudad': 2,
    'telefono': 2,
    'whatsapp': 2,
    'horario': 2,
    'articulos': 3,
    'precio': 3,
    'descripcion': 3,
    'domicilios': 3,
  };

  /// Lo que piden sus categorías.
  Set<String> pide(ListasNegocios listas) => {
    for (final id in [
      datos['categoria'],
      if (datos['otras'] case final List<dynamic> o) ...o,
    ])
      if (id is int) ...?listas.categoria(id)?.pide,
  };

  /// Qué falta o está mal, por dato, con lo que hay que hacer. Las mismas reglas que el servidor. [precios], los que ya
  /// tiene allí.
  Map<String, String> errores(ListasNegocios listas, {int precios = 0}) {
    final pide = this.pide(listas);
    String? texto(String clave, int min, int max, String falta) {
      final n = (datos[clave] as String? ?? '').runes.length;
      return n > max
          ? 'Como mucho $max letras: sobran ${n - max}.'
          : n < min
          ? falta
          : null;
    }

    final telefono = datos['telefono'] as String?;
    final whatsapp = datos['whatsapp'] as String?;
    return {
      'nombre': ?texto('nombre', 2, 60, 'Escribe cómo se llama.'),
      // Sin la lista no se puede elegir: lo dirá el servidor.
      if (datos['categoria'] == null && listas.categorias.isNotEmpty)
        'categoria': 'Elige qué es.',
      if (datos['lat'] == null) 'sitio': 'Marca dónde está en el mapa.',
      'direccion': ?texto(
        'direccion',
        3,
        120,
        'Escribe la dirección o cómo encontrarlo.',
      ),
      if (telefono == null)
        'telefono': 'Escribe el teléfono al que te llaman.'
      else if (telefono.length != 8)
        'telefono': 'El teléfono lleva 8 números.',
      if (whatsapp != null && !_whatsapp.hasMatch(whatsapp))
        'whatsapp': 'Ese WhatsApp no vale. Si no es de Cuba, ponlo con el código del país.',
      if (datos['horario'] == null && pide.contains('horario'))
        'horario': 'Pon a qué hora abres.',
      if (datos['descripcion'] != null || pide.contains('descripcion'))
        'descripcion': ?texto(
          'descripcion',
          3,
          300,
          'Cuenta en una frase qué haces.',
        ),
      if (pide.contains('precio') &&
          precios == 0 &&
          !articulos.any((a) => a['precio'] != null))
        'precio': 'Pon al menos una cosa con su precio.',
    };
  }

  static final _whatsapp = RegExp(r'^[1-9]\d{9,14}$');

  /// Las 8 cifras, aunque lo escriban con espacios o con el +53. null si no hay ninguna.
  static String? cifrasTelefono(String v) {
    final c = v.replaceAll(RegExp('[^0-9]'), '');
    return c.isEmpty
        ? null
        : c.length == 10 && c.startsWith('53')
        ? c.substring(2)
        : c;
  }

  /// Con el código del país: a las 8 de Cuba se les pone el 53.
  static String? cifrasWhatsapp(String v) {
    final c = v.replaceAll(RegExp('[^0-9]'), '');
    return c.isEmpty
        ? null
        : c.length == 8
        ? '53$c'
        : c;
  }
}

/// Los negocios propios y lo escrito sin mandar.
class MisNegocios {
  const new({
    this.filas = const [],
    this.puedeOtro = true,
    this.en,
    this.borradores = const {},
    this.borrados = const {},
  });

  /// Los que se sabe que ya no están desde que se abrió la app (borrados aquí, o al abrirlos): lo ya buscado no los enseña.
  final Set<String> borrados;

  final List<MiNegocio> filas;
  final bool puedeOtro;

  /// Cuándo contestó el servidor por última vez. null: nunca.
  final DateTime? en;
  final Map<String, BorradorNegocio> borradores;

  MiNegocio? fila(String id) => filas.where((n) => n.id == id).firstOrNull;

  /// El que se empezó aquí y nunca llegó al servidor.
  BorradorNegocio? get empezado =>
      borradores.values.where((b) => b.nuevo && fila(b.id) == null).firstOrNull;

  bool get hay => filas.isNotEmpty || empezado != null;

  MisNegocios con({
    List<MiNegocio>? filas,
    bool? puedeOtro,
    DateTime? en,
    Map<String, BorradorNegocio>? borradores,
    Set<String>? borrados,
  }) => MisNegocios(
    borrados: borrados ?? this.borrados,
    filas: filas ?? this.filas,
    puedeOtro: puedeOtro ?? this.puedeOtro,
    en: en ?? this.en,
    borradores: borradores ?? this.borradores,
  );
}

/// Todo lo que cambia algo lanza si falla; lo escrito sigue en el teléfono.
class MisNegociosControl extends Notifier<MisNegocios> {
  Future<void> _lectura = Future.value();

  @override
  MisNegocios build() {
    final id = ref.watch(usuarioConPerfilProvider);
    _lectura = id == null ? Future.value() : _leer(ref, id);
    final r = ref;
    final subidas = r.read(porMandarProvider).fotos.cambios.listen((e) async {
      await _lectura;
      if (r.mounted && e.fila != null) await _ponerFila(r, e.fila);
    });
    r.onDispose(subidas.cancel);
    return const MisNegocios();
  }

  Future<void> _leer(Ref r, String usuario) async {
    final copia = r.read(copiaLocalProvider);
    final visto = await copia.leer(usuario, ParteCopia.misNegocios);
    final escritos = await copia.leer(usuario, ParteCopia.negociosBorradores);
    if (!r.mounted) return;
    state = MisNegocios(
      filas: _filas(visto?['filas']),
      puedeOtro: visto?['puede_otro'] != false,
      en: switch (visto?['en']) {
        final int ms => DateTime.fromMillisecondsSinceEpoch(ms),
        _ => null,
      },
      borradores: {
        for (final v in (escritos ?? const {}).values)
          if (BorradorNegocio.leer(v) case final b?) b.id: b,
      },
    );
  }

  static List<MiNegocio> _filas(Object? f) => [
    if (f is List)
      for (final n in f) ?MiNegocio.leer(n),
  ];

  Future<void> _poner(Ref r, MisNegocios nuevo) async {
    final usuario = r.read(usuarioConPerfilProvider);
    if (usuario == null) return;
    state = nuevo;
    final copia = r.read(copiaLocalProvider);
    await copia.guardar(usuario, ParteCopia.misNegocios, {
      'filas': [for (final n in nuevo.filas) n.crudo],
      'puede_otro': nuevo.puedeOtro,
      'en': nuevo.en?.millisecondsSinceEpoch,
    });
    await copia.guardar(usuario, ParteCopia.negociosBorradores, {
      for (final b in nuevo.borradores.values) b.id: b.crudo,
    });
  }

  /// Hecho de leer lo guardado: antes no se sabe si hay algo escrito.
  Future<void> leido() => _lectura;

  Future<void> pedir() async {
    final r = ref;
    await _lectura;
    final d = await r.read(negociosRepositorioProvider).mios();
    if (!r.mounted) return;
    final filas = _filas(d is Map ? d['filas'] : null);
    final ids = {for (final n in filas) n.id};
    final usuario = r.read(usuarioConPerfilProvider);
    if (usuario != null && !filas.any((n) => n.fase == FaseNegocio.rechazado)) {
      await r.read(almacenFuncionesProvider).quitarRechazosDeNegocio(usuario);
      if (!r.mounted) return;
    }
    await _poner(
      r,
      state.con(
        filas: filas,
        puedeOtro: d is! Map || d['puede_otro'] != false,
        en: r.read(relojProvider)(),
        // Los cambios de uno que ya se borró lo crearían otra vez.
        borradores: {
          for (final b in state.borradores.values)
            if (b.nuevo || ids.contains(b.id)) b.id: b,
        },
      ),
    );
  }

  /// Al abrir su ficha, el servidor dijo que ya no está: sale de la lista sin buscar otra vez.
  // shortcut: si vuelve a publicarse no se ve hasta reabrir la app; vaciarlo al buscar si llega a molestar.
  Future<void> yaNoEsta(String id) async {
    final r = ref;
    await _lectura;
    if (r.mounted) state = state.con(borrados: {...state.borrados, id});
  }

  /// Guarda lo escrito en el teléfono. Si no cambia nada, lo olvida.
  Future<void> escribir(BorradorNegocio b) async {
    final r = ref;
    await _lectura;
    if (!r.mounted) return;
    final antes = state.borradores[b.id];
    final suyo = b.con(
      intentados: {...b.intentados, ...?antes?.intentados},
      articulosIntentados: {
        ...b.articulosIntentados,
        ...?antes?.articulosIntentados,
      },
    );
    await _poner(
      r,
      state.con(
        borradores: {...state.borradores, b.id: suyo}
          ..removeWhere((id, v) => id == b.id && !v.nuevo && v.sinCambios),
      ),
    );
  }

  Future<void> _ponerFila(Ref r, Object? fila, {bool olvidar = false}) async {
    final n = MiNegocio.leer(fila);
    if (n == null || !r.mounted) return;
    await _poner(
      r,
      state.con(
        // Uno recién creado puede ser el último que cabe: lo confirma el próximo `mis_negocios`.
        puedeOtro: state.fila(n.id) == null ? false : null,
        filas: state.fila(n.id) == null
            ? [...state.filas, n]
            : [for (final v in state.filas) v.id == n.id ? n : v],
        borradores: olvidar
            ? ({...state.borradores}..remove(n.id))
            : state.borradores,
      ),
    );
  }

  /// Guarda en el servidor lo escrito y, si hace falta que lo miren, lo manda a revisar. Si se corta a la mitad se repite
  /// entera: el id es el mismo y no se crea otro.
  Future<void> mandar(BorradorNegocio b) async {
    final r = ref;
    final usuario = r.read(usuarioConPerfilProvider);
    // Antes de mandar, queda apuntado qué se intentó.
    await escribir(
      b.con(
        intentados: {...b.intentados, ...b.cambios.keys},
        articulosIntentados: {
          ...b.articulosIntentados,
          for (final a in b.articulos) a['id'] as String,
        },
      ),
    );
    _misma(r, usuario);
    final d = state.borradores[b.id] ?? b;
    final repo = r.read(negociosRepositorioProvider);
    var fila = state.fila(b.id);
    if (fila == null || d.cambios.isNotEmpty) {
      final f = await repo.guardar(d.id, d.cambios);
      _misma(r, usuario);
      fila = MiNegocio.leer(f);
      if (fila == null) throw const FormatException('guardar_negocio');
      await _ponerFila(r, fila.crudo);
    }
    if (d.lote.isNotEmpty) {
      final resumen = await repo.guardarArticulos(d.id, d.lote);
      _misma(r, usuario);
      fila = fila.con('articulos', resumen);
    }
    if (porMandar(fila)) {
      final f = await repo.enviar(d.id);
      _misma(r, usuario);
      fila = MiNegocio.leer(f) ?? fila;
    }
    await _ponerFila(r, fila.crudo, olvidar: true);
    // La foto va sola detrás: no hace esperar a lo demás y, si no llega, se repite.
    final fotos = r.read(porMandarProvider).fotos;
    await fotos.soltar(b.id);
    if (r.mounted) fotos.enviar(r.read(servidorNegociosProvider)).ignore();
  }

  /// Se salió de la cuenta a la mitad: lo que falta no se manda con otra.
  static void _misma(Ref r, String? usuario) {
    if (!r.mounted || r.read(usuarioConPerfilProvider) != usuario) {
      throw const FormatException('otra cuenta');
    }
  }

  static bool porMandar(MiNegocio n) => switch (n.fase) {
    FaseNegocio.borrador || FaseNegocio.rechazado => true,
    FaseNegocio.porRevisar => false,
    _ =>
      n.cambios == CambiosNegocio.sinEnviar ||
          n.cambios == CambiosNegocio.rechazados,
  };

  Future<void> cerrar(String id, DateTime? hasta) =>
      _conFila((repo) => repo.pausar(id, hasta));

  Future<void> abrir(String id) => _conFila((repo) => repo.abrir(id));

  Future<void> renovar(String id) => _conFila((repo) => repo.renovar(id));

  Future<void> _conFila(
    Future<Object?> Function(NegociosRepositorio repo) hacer,
  ) async {
    final r = ref;
    await _ponerFila(r, await hacer(r.read(negociosRepositorioProvider)));
  }

  /// Lo que contesta es solo una parte de la fila.
  Future<void> _conParte(
    String id,
    String clave,
    Future<Object?> Function(NegociosRepositorio repo) hacer,
  ) async {
    final r = ref;
    final parte = await hacer(r.read(negociosRepositorioProvider));
    if (!r.mounted) return;
    await _ponerFila(r, state.fila(id)?.con(clave, parte).crudo);
  }

  /// Lo que contestó `guardar_articulos`, para las cuentas de «Mi negocio».
  Future<void> resumenArticulos(String id, Object? resumen) async {
    await _lectura;
    if (!ref.mounted) return;
    await _ponerFila(ref, state.fila(id)?.con('articulos', resumen).crudo);
  }

  Future<void> confirmarPrecios(String id) =>
      _conParte(id, 'articulos', (repo) => repo.confirmarPrecios(id));

  Future<void> ponerOferta(
    String id, {
    required String oferta,
    required String texto,
    required DateTime hasta,
  }) => _conParte(
    id,
    'ofertas',
    (repo) =>
        repo.ponerOferta(id, oferta: oferta, texto: texto, hasta: hasta),
  );

  Future<void> quitarOferta(String id, String oferta) =>
      _conParte(id, 'ofertas', (repo) => repo.quitarOferta(id, oferta));

  /// Del servidor y del teléfono, también lo que tuviera sin mandar: mandado después, lo crearía otra vez.
  Future<void> borrar(String id) async {
    final r = ref;
    await _lectura;
    final b = state.borradores[id];
    final soloAqui = state.fila(id) == null && (b?.intentados.isEmpty ?? true);
    if (!soloAqui) await r.read(negociosRepositorioProvider).borrar(id);
    if (!r.mounted) return;
    await r.read(porMandarProvider).articulos.olvidar(id);
    if (!r.mounted) return;
    await r.read(porMandarProvider).fotos.quitar(id);
    if (!r.mounted) return;
    await _poner(
      r,
      state.con(
        filas: [
          for (final n in state.filas)
            if (n.id != id) n,
        ],
        puedeOtro: true,
        borradores: {...state.borradores}..remove(id),
        borrados: {...state.borrados, id},
      ),
    );
    await r.read(negociosGuardadosProvider).guardarFicha(id, null);
  }
}

final misNegociosProvider = NotifierProvider<MisNegociosControl, MisNegocios>(
  MisNegociosControl.new,
);

/// Qué pasó y qué hacer. Los avisos de estos códigos los escribe el servidor para enseñarlos.
String falloNegocio(FuncionesControl funciones, Object error) =>
    funciones.siSeApago(error) ??
    switch (error) {
      PostgrestException(code: 'PT409' || 'PT404' || '23514', :final message)
          when message.isNotEmpty =>
        '$message.',
      PostgrestException(code: '22023') =>
        'Esta versión de la app no sirve para eso. Actualízala y prueba otra vez.',
      _ => Fallo.de(error).mensaje,
    };
