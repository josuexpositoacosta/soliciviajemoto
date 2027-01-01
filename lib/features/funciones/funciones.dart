/// Lo que se enciende y se ajusta desde control (docs/17, «Funciones y sus ajustes») y las novedades. Llega con
/// `abrir_app`, se guarda en el teléfono y se lee sin red. Cómo se usa, para cada función:
///
///     final domicilio = ref.watch(funcionesProvider.select((f) => f.domicilio));
///     if (domicilio == null) return const SizedBox.shrink(); // apagada
///
/// Si el servidor rechaza algo porque se apagó (`errcode = 'PT410'`):
///
///     final texto = ref.read(funcionesProvider.notifier).siSeApago(error); // «Esto ya no está disponible», o null
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/core/copia_local.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

/// El mensaje común cuando algo se apagó con su pantalla delante.
const yaNoEsta = 'Esto ya no está disponible';

/// Con esto rechaza el servidor lo nuevo de una función apagada.
const codigoApagada = 'PT410';

typedef AjustesReferidos = ({
  int diasCodigo,
  int viajes,
  int plazoDias,
  int meta,
  int premioDias,
});

/// Sin [cobroMax], lo que se cobra al entregar no tiene máximo.
typedef AjustesDomicilio = ({int? cobroMax});

typedef AjustesAuxilio = ({int km, int minutos});

/// Cada cuánto se pregunta con el punto a mano, cuánto se espera al GPS y a la respuesta, y lo que tarda en volver el aviso
/// para mejorar la ubicación.
typedef AjustesUbicacion = ({
  int horas,
  int sinGpsMin,
  int esperaMin,
  int avisoDias,
});

/// Las funciones encendidas. Las que llevan ajustes son null si están apagadas. Lo que el servidor no mande de una
/// encendida sale con su valor inicial; lo que mande de más, se ignora.
@immutable
class Funciones {
  const new({
    this.referidos,
    this.domicilio,
    this.auxilio,
    this.negocios = false,
    this.actividades = false,
    this.niveles = false,
    this.avisos = false,
    this.cercaKm = 10,
    this.ubicacion = ubicacionInicial,
    this.recordarViajeMin = 30,
  });

  /// El `funciones` de `abrir_app`, tal como llegó.
  factory desde(Object? dato) {
    if (dato is! Map<String, dynamic>) return const Funciones();
    AjustesReferidos? referidos;
    AjustesDomicilio? domicilio;
    AjustesAuxilio? auxilio;
    if (dato['referidos'] case final Map<String, dynamic> a) {
      referidos = (
        diasCodigo: _numero(a, 'ref_dias_codigo', 7),
        viajes: _numero(a, 'ref_viajes', 5),
        plazoDias: _numero(a, 'ref_plazo', 60),
        meta: _numero(a, 'ref_meta', 10),
        premioDias: _numero(a, 'ref_premio_dias', 30),
      );
    }
    if (dato['domicilio'] case final Map<String, dynamic> a) {
      final max = _numero(a, 'dom_cobro_max', 5000);
      // Siete nueves es como el servidor dice «sin máximo» a las apps que esperan un número.
      domicilio = (cobroMax: max < 9999999 ? max : null);
    }
    if (dato['auxilio'] case final Map<String, dynamic> a) {
      auxilio = (
        km: _numero(a, 'aux_km', 5),
        minutos: _numero(a, 'aux_min', 60),
      );
    }
    return Funciones(
      referidos: referidos,
      domicilio: domicilio,
      auxilio: auxilio,
      negocios: dato['negocios'] is Map,
      actividades: dato['actividades'] is Map,
      niveles: dato['niveles'] is Map,
      avisos: dato['avisos'] is Map,
      cercaKm: switch (dato['cercania']) {
        final Map<String, dynamic> a => _numero(a, 'cer_km', 10),
        _ => 10,
      },
      ubicacion: switch (dato['ubicacion']) {
        final Map<String, dynamic> a => (
          horas: _numero(a, 'ubi_horas', ubicacionInicial.horas),
          sinGpsMin: _numero(a, 'ubi_sin_gps', ubicacionInicial.sinGpsMin),
          esperaMin: _numero(a, 'ubi_espera', ubicacionInicial.esperaMin),
          avisoDias: _numero(a, 'ubi_aviso', ubicacionInicial.avisoDias),
        ),
        _ => ubicacionInicial,
      },
      recordarViajeMin: switch (dato['acuerdos']) {
        final Map<String, dynamic> a => _numero(a, 'acu_recordar_min', 30),
        _ => 30,
      },
    );
  }

  static int _numero(Map<String, dynamic> a, String clave, int inicial) =>
      switch (a[clave]) {
        final int n => n,
        _ => inicial,
      };

  final AjustesReferidos? referidos;
  final AjustesDomicilio? domicilio;
  final AjustesAuxilio? auxilio;
  final bool negocios;
  final bool actividades;
  final bool niveles;

  /// Avisos con la app cerrada, por Firebase.
  final bool avisos;

  /// Hasta dónde llega un pedido.
  final int cercaKm;

  final AjustesUbicacion ubicacion;

  /// Cuántos minutos antes de la hora se recuerda un viaje acordado; 0, no se recuerda.
  final int recordarViajeMin;

  static const AjustesUbicacion ubicacionInicial = (
    horas: 3,
    sinGpsMin: 20,
    esperaMin: 10,
    avisoDias: 7,
  );

  @override
  bool operator ==(Object other) =>
      other is Funciones &&
      other.referidos == referidos &&
      other.domicilio == domicilio &&
      other.auxilio == auxilio &&
      other.negocios == negocios &&
      other.actividades == actividades &&
      other.niveles == niveles &&
      other.avisos == avisos &&
      other.cercaKm == cercaKm &&
      other.ubicacion == ubicacion &&
      other.recordarViajeMin == recordarViajeMin;

  @override
  int get hashCode => Object.hash(
    referidos,
    domicilio,
    auxilio,
    negocios,
    actividades,
    niveles,
    avisos,
    cercaKm,
    ubicacion,
    recordarViajeMin,
  );
}

/// Un texto ya escrito por el servidor. El [tipo] no hace falta conocerlo para enseñarlo.
typedef Novedad = ({int id, String tipo, String texto});

/// Lo guardado en el teléfono, por cuenta.
class AlmacenFunciones {
  new([this._copia = const CopiaLocal()]);

  final CopiaLocal _copia;
  final _cambios = StreamController<void>.broadcast();

  /// Lo que se escribe, de uno en uno: recibir y dar por vista no se pisan.
  Future<void> _cola = Future.value();

  /// Pendientes de dar por vistas que se guardan como mucho: se quedan las últimas.
  static const tope = 12;

  Stream<void> get cambios => _cambios.stream;

  Future<Map<String, dynamic>?> funciones(String usuario) =>
      _copia.leer(usuario, ParteCopia.funciones);

  Future<List<Novedad>> novedades(String usuario) async =>
      _textos(await _copia.leer(usuario, ParteCopia.novedades));

  /// Lo que hay que mandar en `abrir_app`: la versión guardada y el id de la última novedad recibida.
  Future<Map<String, dynamic>> parametros(String usuario) async {
    final v = (await funciones(usuario))?['v'];
    final ultima = (await _copia.leer(
      usuario,
      ParteCopia.novedades,
    ))?['ultima'];
    return {
      'p_funciones': v is String ? v : '0',
      'p_novedad': ultima is int ? ultima : 0,
    };
  }

  /// Lo que contestó el servidor. Sin `funciones`, vale lo guardado; con ellas, lo sustituyen entero.
  Future<void> recibir(
    String usuario, {
    Object? funciones,
    Object? novedades,
  }) => _enCola(() async {
    var cambio = false;
    if (funciones is Map<String, dynamic>) {
      await _copia.guardar(usuario, ParteCopia.funciones, funciones);
      cambio = true;
    }
    if (novedades is List && novedades.isNotEmpty) {
      final antes = await this.novedades(usuario);
      final ids = [
        for (final n in novedades)
          if (n is Map && n['id'] is int) n['id'] as int,
      ];
      if (ids.isNotEmpty) {
        final llegadas = _textos({'textos': novedades});
        final nuevos = {for (final n in llegadas) n.id};
        final juntas = [
          for (final n in antes)
            if (!nuevos.contains(n.id)) n,
          ...llegadas,
        ];
        // «Todavía no se publica» sobra si detrás viene que ese mismo ya salió.
        final todas = [
          for (final (i, n) in juntas.indexed)
            if (!(_esRechazoDeNegocio(n) &&
                juntas
                    .skip(i + 1)
                    .any(
                      (p) =>
                          p.tipo == 'negocios' &&
                          p.texto ==
                              '${n.texto.split('» ').first}» ya está publicado.',
                    )))
              n,
        ];
        // El id va junto con los textos, en la misma escritura: no se confirma lo que no quedó guardado.
        await _guardarNovedades(
          usuario,
          ids.reduce((a, b) => a > b ? a : b),
          todas.length > tope ? todas.sublist(todas.length - tope) : todas,
        );
        cambio = true;
      }
    }
    if (cambio) _cambios.add(null);
  });

  /// El usuario ya las leyó: se quitan, sin olvidar hasta cuál se recibió.
  Future<void> vistas(String usuario, Set<int> ids) => _enCola(() async {
    final guardado = await _copia.leer(usuario, ParteCopia.novedades);
    if (guardado == null) return;
    final ultima = guardado['ultima'];
    await _guardarNovedades(usuario, ultima is int ? ultima : 0, [
      for (final n in _textos(guardado))
        if (!ids.contains(n.id)) n,
    ]);
    _cambios.add(null);
  });

  /// El texto lo escribe `control_negocio_decidir`.
  static bool _esRechazoDeNegocio(Novedad n) =>
      n.tipo == 'negocios' && n.texto.contains('» todavía no se publica');

  /// Cuando ya no hay ninguno sin publicar: ese aviso quedó viejo.
  Future<void> quitarRechazosDeNegocio(String usuario) async {
    final viejas = {
      for (final n in await novedades(usuario))
        if (_esRechazoDeNegocio(n)) n.id,
    };
    if (viejas.isNotEmpty) await vistas(usuario, viejas);
  }

  Future<void> _enCola(Future<void> Function() hacer) =>
      _cola = _cola.then((_) => hacer()).catchError((Object e) {
        debugPrint('No se pudo guardar lo que llegó al abrir: $e');
      });

  Future<void> _guardarNovedades(
    String usuario,
    int ultima,
    List<Novedad> textos,
  ) => _copia.guardar(usuario, ParteCopia.novedades, {
    'ultima': ultima,
    'textos': [
      for (final n in textos) {'id': n.id, 'tipo': n.tipo, 'texto': n.texto},
    ],
  });

  static List<Novedad> _textos(Map<String, dynamic>? guardado) {
    final textos = guardado?['textos'];
    if (textos is! List) return const [];
    return [
      for (final n in textos)
        if (n case {'id': final int id, 'texto': final String texto}
            when texto.trim().isNotEmpty)
          (
            id: id,
            tipo: switch (n) {
              {'tipo': final String t} => t,
              _ => '',
            },
            texto: texto,
          ),
    ];
  }
}

final almacenFuncionesProvider = Provider<AlmacenFunciones>(
  (ref) => AlmacenFunciones(ref.watch(copiaLocalProvider)),
);

/// Vuelve a preguntar lo que hay, diciendo la versión que se tiene: null si es la misma. main.dart pone la de verdad.
typedef PedirFunciones = Future<Object?> Function(String tiene);

final pedirFuncionesProvider = Provider<PedirFunciones>(
  (ref) =>
      (_) async => null,
);

/// Lo guardado de la cuenta con sesión. Sin nada guardado, todo apagado.
class FuncionesControl extends Notifier<Funciones> {
  @override
  Funciones build() {
    final id = ref.watch(usuarioConPerfilProvider);
    if (id == null) return const Funciones();
    final r = ref;
    final almacen = r.watch(almacenFuncionesProvider);
    final escucha = almacen.cambios.listen((_) => unawaited(_leer(r, id)));
    r.onDispose(escucha.cancel);
    unawaited(_leer(r, id));
    return const Funciones();
  }

  Future<void> _leer(Ref r, String usuario) async {
    final guardado = await r.read(almacenFuncionesProvider).funciones(usuario);
    if (!r.mounted) return;
    state = Funciones.desde(guardado);
  }

  /// null si [error] es por otra cosa. Si es porque se apagó, el mensaje que hay que enseñar, y de paso se vuelve a
  /// pedir lo que hay.
  String? siSeApago(Object error) {
    if (error is! PostgrestException || error.code != codigoApagada) {
      return null;
    }
    unawaited(volverAPedir());
    return yaNoEsta;
  }

  Future<void> volverAPedir() async {
    final id = ref.read(usuarioConPerfilProvider);
    if (id == null) return;
    final almacen = ref.read(almacenFuncionesProvider);
    final pedir = ref.read(pedirFuncionesProvider);
    try {
      final tiene = (await almacen.parametros(id))['p_funciones'] as String;
      await almacen.recibir(id, funciones: await pedir(tiene));
    } on Exception catch (e) {
      // Sin red sigue lo guardado; se corrige al volver a abrir.
      debugPrint('No se pudieron volver a pedir las funciones: $e');
    }
  }
}

final funcionesProvider = NotifierProvider<FuncionesControl, Funciones>(
  FuncionesControl.new,
);

/// Las que el usuario aún no ha dado por leídas, de la más vieja a la más nueva.
class NovedadesControl extends Notifier<List<Novedad>> {
  @override
  List<Novedad> build() {
    final id = ref.watch(usuarioConPerfilProvider);
    if (id == null) return const [];
    final r = ref;
    final almacen = r.watch(almacenFuncionesProvider);
    final escucha = almacen.cambios.listen((_) => unawaited(_leer(r, id)));
    r.onDispose(escucha.cancel);
    unawaited(_leer(r, id));
    return const [];
  }

  Future<void> _leer(Ref r, String usuario) async {
    final guardadas = await r.read(almacenFuncionesProvider).novedades(usuario);
    if (!r.mounted || listEquals(guardadas, state)) return;
    state = guardadas;
  }

  Future<void> vistas(List<Novedad> leidas) async {
    final id = ref.read(usuarioConPerfilProvider);
    if (id == null) return;
    await ref.read(almacenFuncionesProvider).vistas(id, {
      for (final n in leidas) n.id,
    });
  }
}

final novedadesProvider = NotifierProvider<NovedadesControl, List<Novedad>>(
  NovedadesControl.new,
);
