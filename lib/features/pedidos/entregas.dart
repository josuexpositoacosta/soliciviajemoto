import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/core/copia_local.dart';
import 'package:soliciviajemoto/core/red/aviso_red.dart';
import 'package:soliciviajemoto/core/red/espera_red.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/features/pedidos/domicilio.dart';
import 'package:soliciviajemoto/features/pedidos/formato.dart';
import 'package:soliciviajemoto/features/pedidos/pedido.dart';
import 'package:soliciviajemoto/features/pedidos/pedidos_repositorio.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';

/// Lo que el conductor toca en un domicilio, en el orden en que se le manda al servidor.
enum Paso { recogido, entregar, dinero }

/// Un toque que el servidor aún no sabe, con su hora.
@immutable
class Toque {
  const new({
    required this.paso,
    required this.en,
    this.arranque,
    this.codigo,
    this.motivo,
    this.devuelto = true,
  });

  factory desde(Map<String, dynamic> f) => Toque(
    paso: Paso.values.byName(f['paso'] as String),
    en: DateTime.fromMillisecondsSinceEpoch(f['en'] as int),
    arranque: switch (f) {
      {'arranque': final int numero, 'ms': final int ms} => (
        numero: numero,
        ms: ms,
      ),
      _ => null,
    },
    codigo: f['codigo'] as String?,
    motivo: MotivoSinCodigo.values.asNameMap()[f['motivo']],
    devuelto: f['devuelto'] != false,
  );

  final Paso paso;
  final DateTime en;

  /// El reloj del teléfono que nadie puede cambiar, al tocar.
  final Arranque? arranque;
  final String? codigo;
  final MotivoSinCodigo? motivo;

  /// En [Paso.dinero]: false es «Fue sin querer».
  final bool devuelto;

  Map<String, dynamic> aMapa() => {
    'paso': paso.name,
    'en': en.millisecondsSinceEpoch,
    'arranque': ?arranque?.numero,
    'ms': ?arranque?.ms,
    'codigo': ?codigo,
    'motivo': ?motivo?.name,
    if (!devuelto) 'devuelto': false,
  };
}

/// Lo que el servidor no aceptó y hay que contar.
enum Rechazo {
  /// Quien lo mandó lo había cancelado.
  cancelado,

  /// Dijo que lo tenía mucho antes de la hora.
  pronto,
}

/// Un domicilio que lleva o ha entregado, según este teléfono.
@immutable
class EntregaLocal {
  const new({required this.viaje, this.pendientes = const [], this.rechazo});

  factory desde(Map<String, dynamic> f) {
    final e = EntregaLocal(
      viaje: Viaje.desde(f['viaje'] as Map<String, dynamic>),
      pendientes: [
        for (final t in f['pendientes'] as List)
          Toque.desde(t as Map<String, dynamic>),
      ],
      rechazo: Rechazo.values.asNameMap()[f['rechazo']],
    );
    // La app se cerró mientras se comprobaba: se le dio el paquete y se manda como lo demás.
    final entrega = e.pendientes
        .where((t) => t.paso == Paso.entregar)
        .firstOrNull;
    return entrega == null || e.entregada ? e : e.cerrada(entrega.en);
  }

  /// Con lo que ya se sabe aquí. Una vez entregado, sin la dirección ni el teléfono de quien recibe.
  final Viaje viaje;

  /// En el orden en que se mandan.
  final List<Toque> pendientes;
  final Rechazo? rechazo;

  Domicilio get domicilio => viaje.domicilio!;

  bool get entregada => domicilio.entregadoEn != null;

  /// Se entregó, y el servidor aún no lo sabe ni ha mirado el código.
  bool get sinComprobar => pendientes.any((t) => t.paso == Paso.entregar);

  /// Le queda llevar el dinero a quien lo manda.
  bool get debeDinero =>
      entregada && domicilio.cobro != null && domicilio.devueltoEn == null;

  /// Hay que poder volver a abrirlo.
  bool get porHacer =>
      rechazo == Rechazo.cancelado ||
      debeDinero ||
      entregada && pendientes.isNotEmpty;

  /// Ya no está en marcha: se enseña con sus cuentas y no como un viaje.
  bool get cerrado => entregada || rechazo == Rechazo.cancelado;

  EntregaLocal con({
    Map<String, Object?> domicilio = const {},
    List<Toque>? pendientes,
    Rechazo? Function()? rechazo,
  }) => EntregaLocal(
    viaje: domicilio.isEmpty
        ? viaje
        : viaje.conDomicilio(this.domicilio.con(domicilio)),
    pendientes: pendientes ?? this.pendientes,
    rechazo: rechazo == null ? this.rechazo : rechazo(),
  );

  /// Entregado a las [en]. De quien recibe solo queda el nombre de pila, para las cuentas.
  EntregaLocal cerrada(DateTime en) => EntregaLocal(
    viaje: Viaje.desde({
      ...viaje.aMapa(),
      'destino': null,
      'destino_lat': null,
      'destino_lon': null,
      'nota': null,
      'domicilio': domicilio.con({
        'entregado_en': en.toUtc().toIso8601String(),
        'telefono': null,
        'cerca': null,
        'recibe': domicilio.recibe == null
            ? null
            : primerNombre(domicilio.recibe!),
      }).aMapa(),
    }),
    pendientes: pendientes,
  );

  Map<String, dynamic> aMapa() => {
    'viaje': viaje.aMapa(),
    'pendientes': [for (final t in pendientes) t.aMapa()],
    'rechazo': ?rechazo?.name,
  };
}

/// Recoger, entregar y dar el dinero, también sin internet: cada toque se guarda en el teléfono con su hora antes de
/// mandarlo, y se manda en orden en cuanto se puede. Repetirlo no hace daño.
///
/// Lo que se guarda sigue aquí después de entregar: el servidor deja de dar ese domicilio, y aún falta llevar el dinero.
class EntregasControl extends Notifier<Map<String, EntregaLocal>> {
  /// Lo ya mandado se olvida a los días que el servidor guarda, de fábrica, los datos de quien recibe.
  static const dias = Duration(days: 7);

  late EsperaRed _espera;
  String? _usuario;
  Future<void> _leido = Future.value();

  /// false: el teléfono no pudo guardar lo último, por ejemplo por estar lleno. Si se cierra la app, se pierde.
  bool get escrito => _escrito;
  bool _escrito = true;

  /// La entrega que espera respuesta con quien recibe al lado. Nadie más la manda: iría como ya hecha y no podría probar otro
  /// código.
  Toque? _delante;

  /// Se manda de uno en uno: el orden importa.
  Future<void> _cola = Future.value();

  PedidosRepositorio get _repo => ref.read(pedidosRepositorioProvider);

  @override
  Map<String, EntregaLocal> build() {
    final r = ref;
    final espera = _espera = EsperaRed(
      vuelve: () => r.read(avisoRedProvider).vuelve,
      ahora: r.read(relojProvider),
      intentar: () => unawaited(mandar()),
    );
    r.onDispose(espera.dejar);
    final id = _usuario = r.watch(usuarioConPerfilProvider);
    _cola = Future.value();
    _leido = id == null ? Future.value() : _leer(r, id);
    return const {};
  }

  Future<void> _leer(Ref r, String usuario) async {
    final datos = await r
        .read(copiaLocalProvider)
        .leer(usuario, ParteCopia.entregas);
    if (datos == null || !r.mounted) return;
    final limite = r.read(relojProvider)().subtract(dias);
    final leidas = <String, EntregaLocal>{};
    for (final f in (datos['lista'] as List?) ?? const <dynamic>[]) {
      try {
        final e = EntregaLocal.desde(f as Map<String, dynamic>);
        final hora = e.domicilio.entregadoEn ?? e.viaje.recogidaEn;
        if (e.pendientes.isNotEmpty || hora.isAfter(limite)) {
          leidas[e.viaje.id] = e;
        }
      } on Object {
        // Guardada por otra versión de la app.
      }
    }
    if (leidas.isEmpty) return;
    state = leidas;
    if (leidas.values.any((e) => e.pendientes.isNotEmpty)) unawaited(mandar());
  }

  void _poner(String id, EntregaLocal? e) {
    state = {
      for (final MapEntry(:key, :value) in state.entries)
        if (key != id) key: value,
      id: ?e,
    };
  }

  /// Hay que esperarlo antes de mandar nada.
  Future<void> _guardar() async {
    final usuario = _usuario;
    if (usuario == null) return;
    final copia = ref.read(copiaLocalProvider);
    if (state.isEmpty) return await copia.quitar(ParteCopia.entregas);
    final escrito = await copia.guardar(usuario, ParteCopia.entregas, {
      // `CopiaLocal.borrar` no se lleva lo que falta por mandar.
      if (state.values.any((e) => e.pendientes.isNotEmpty)) 'pendiente': true,
      'lista': [for (final e in state.values) e.aMapa()],
    });
    if (escrito == _escrito || !ref.mounted) return;
    _escrito = escrito;
    // Que se vuelva a dibujar.
    state = {...state};
  }

  Future<Toque> _tocar(
    Paso paso, {
    String? codigo,
    MotivoSinCodigo? motivo,
    bool devuelto = true,
  }) async {
    // La hora, antes de esperar a nada.
    final en = ref.read(relojProvider)();
    return Toque(
      paso: paso,
      en: en,
      arranque: await ref.read(arranqueProvider)(),
      codigo: codigo,
      motivo: motivo,
      devuelto: devuelto,
    );
  }

  /// «Ya tengo el paquete». Sin internet vale igual.
  Future<void> recogido(Viaje v) async {
    final t = await _tocar(Paso.recogido);
    await _leido;
    if (!ref.mounted) return;
    if (state[v.id]?.domicilio.recogidoEn != null) return;
    _poner(
      v.id,
      EntregaLocal(viaje: v, pendientes: [t])
          .con(domicilio: {'recogido_en': _iso(t.en)}),
    );
    await _guardar();
    unawaited(mandar());
  }

  /// Da el paquete, con el [codigo] o con el [motivo] de no tenerlo. false: el código no era ese y puede probar otro.
  ///
  /// Si el servidor no contesta queda guardado, y entonces el código no se ha comprobado. Lanza [PedidoFallido] solo si el
  /// servidor lo rechaza.
  Future<bool> entregar(
    Viaje v, {
    String? codigo,
    MotivoSinCodigo? motivo,
  }) async {
    final t = await _tocar(Paso.entregar, codigo: codigo, motivo: motivo);
    await _leido;
    if (!ref.mounted) return true;
    final antes = state[v.id];
    if (antes != null && (antes.cerrado || antes.sinComprobar)) return true;
    _delante = t;
    _poner(
      v.id,
      antes?.con(pendientes: [...antes.pendientes, t]) ??
          EntregaLocal(viaje: v, pendientes: [t]),
    );
    try {
      await _guardar();
      final quedo = await _enCola<bool?>(
        () => _mandarDe(v.id, delante: t),
      );
      return quedo ?? true;
    } finally {
      _delante = null;
    }
  }

  /// «Ya le di el dinero» y, con [devuelto] false, «Fue sin querer». Solo para el conductor.
  Future<void> dinero(String id, {required bool devuelto}) async {
    final t = await _tocar(Paso.dinero, devuelto: devuelto);
    if (!ref.mounted) return;
    final e = state[id];
    if (e == null || !e.entregada) return;
    _poner(
      id,
      e.con(
        domicilio: {'devuelto_en': devuelto ? _iso(t.en) : null},
        // Vale lo último que dijo.
        pendientes: [
          for (final p in e.pendientes)
            if (p.paso != Paso.dinero) p,
          t,
        ],
      ),
    );
    await _guardar();
    unawaited(mandar());
  }

  /// Ya no hace falta enseñarlo. Lo que falte por mandar se queda.
  Future<void> olvidar(String id) async {
    final e = state[id];
    if (e == null || e.pendientes.isNotEmpty) return;
    _poner(id, null);
    await _guardar();
  }

  /// Manda lo pendiente de todos. Sin nada pendiente no usa la red.
  Future<void> mandar() => _enCola(() async {
    await _leido;
    if (!ref.mounted) return;
    for (final id in [...state.keys]) {
      await _mandarDe(id);
      if (!ref.mounted) return;
    }
  });

  Future<T> _enCola<T>(Future<T> Function() hacer) {
    final r = _cola.then((_) => hacer());
    _cola = r.then<void>((_) {}, onError: (_) {});
    return r;
  }

  /// Los toques de [id], en orden. [delante]: la entrega que está haciendo ahora, con quien recibe al lado; devuelve si quedó
  /// entregado.
  Future<bool?> _mandarDe(String id, {Toque? delante}) async {
    bool? quedo;
    while (ref.mounted) {
      final t = state[id]?.pendientes.firstOrNull;
      if (t == null) {
        if (!_hayPendientes) _espera.dejar();
        return quedo;
      }
      if (identical(t, _delante) && !identical(t, delante)) return quedo;
      try {
        final cambios = await _mandarUno(id, t, ahora: identical(t, delante));
        if (!ref.mounted) return quedo;
        if (identical(t, delante)) quedo = cambios.containsKey('entrega');
        _mandado(id, t, cambios);
      } on PedidoFallido catch (e) {
        if (!ref.mounted) return quedo;
        if (e.dudoso || e.motivo == MotivoFallo.sinSesion) {
          final actual = state[id]!;
          if (delante != null && !actual.entregada) {
            _poner(id, actual.cerrada(delante.en));
            await _guardar();
          }
          _espera.falto();
          return delante == null ? null : true;
        }
        _rechazado(id, t, e);
        await _guardar();
        // Si lo rechazado fue otro toque, la entrega sigue su camino.
        if (delante != null &&
            !(state[id]?.pendientes.contains(delante) ?? false)) {
          rethrow;
        }
        continue;
      }
      await _guardar();
    }
    return quedo;
  }

  bool get _hayPendientes => state.values.any((e) => e.pendientes.isNotEmpty);

  /// Lo que cambia en el domicilio, con los nombres de la base.
  Future<Map<String, Object?>> _mandarUno(
    String id,
    Toque t, {
    required bool ahora,
  }) async {
    final hace = haceDesde(
      en: t.en,
      numero: t.arranque?.numero,
      ms: t.arranque?.ms,
      ahora: ref.read(relojProvider)(),
      arranque: await ref.read(arranqueProvider)(),
    );
    switch (t.paso) {
      case Paso.recogido:
        final hora = await _repo.recogido(id, hace: hace);
        return hora == null ? const {} : {'recogido_en': _iso(hora)};
      case Paso.entregar:
        final r = await _repo.entregar(
          id,
          codigo: t.codigo,
          motivo: t.motivo,
          hace: ahora ? null : hace,
        );
        return switch (r.entrega) {
          null => {'quedan': r.quedan},
          final entrega => {
            'entrega': entrega.clave,
            'entregado_en': _iso(r.en ?? t.en),
            'motivo': entrega == Entrega.entregado
                ? null
                : t.motivo?.clave ?? 'codigo',
          },
        };
      case Paso.dinero:
        await _repo.dineroDevuelto(id, devuelto: t.devuelto, hace: hace);
        return const {};
    }
  }

  void _mandado(String id, Toque t, Map<String, Object?> cambios) {
    var e = state[id]!;
    // Mientras se mandaba pudo tocar otra cosa: se quita solo este.
    e = e.con(
      pendientes: [
        for (final p in e.pendientes)
          if (!identical(p, t)) p,
      ],
    );
    if (cambios.containsKey('entrega') && !e.entregada) e = e.cerrada(t.en);
    _poner(id, e.con(domicilio: cambios));
  }

  void _rechazado(String id, Toque t, PedidoFallido fallo) {
    final e = state[id]!;
    final cancelado = fallo.campo == 'cancelado';
    final quedan = [
      for (final p in e.pendientes)
        if (!identical(p, t)) p,
    ];
    if (cancelado) {
      return _poner(
        id,
        e.con(pendientes: const [], rechazo: () => Rechazo.cancelado),
      );
    }
    // Borrado o ya no es suyo: lo demás tampoco entraría.
    if (fallo.motivo == MotivoFallo.noExiste) {
      return _poner(id, e.entregada ? e.con(pendientes: const []) : null);
    }
    _poner(id, switch (t.paso) {
      Paso.recogido when !e.entregada => e.con(
        domicilio: {'recogido_en': null},
        pendientes: quedan,
        rechazo: () => Rechazo.pronto,
      ),
      Paso.entregar => e.con(
        domicilio: {
          'entregado_en': null,
          if (fallo.campo == 'sin_codigo') 'sin_codigo': false,
        },
        pendientes: quedan,
      ),
      Paso.dinero => e.con(
        domicilio: {'devuelto_en': null},
        pendientes: quedan,
      ),
      Paso.recogido => e.con(pendientes: quedan),
    });
  }

  static String _iso(DateTime hora) => hora.toUtc().toIso8601String();
}

final entregasProvider =
    NotifierProvider<EntregasControl, Map<String, EntregaLocal>>(
      EntregasControl.new,
    );
