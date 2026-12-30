/// Las actividades del conductor: la lista guardada, los avisos puestos y las propuestas. Solo se pide al abrir la pantalla;
/// el mapa y los avisos usan lo guardado.
library;

import 'dart:async';
import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/core/copia_local.dart';
import 'package:soliciviajemoto/core/fallos.dart';
import 'package:soliciviajemoto/core/red/aviso_red.dart';
import 'package:soliciviajemoto/core/red/espera_red.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/features/actividades/actividad.dart';
import 'package:soliciviajemoto/features/actividades/avisos.dart';
import 'package:soliciviajemoto/features/auth/auth_repositorio.dart';
import 'package:soliciviajemoto/features/funciones/funciones.dart';
import 'package:soliciviajemoto/features/inicio/compartir_posicion.dart';
import 'package:soliciviajemoto/features/pedidos/pedidos_repositorio.dart'
    show nuevoIdProvider;
import 'package:soliciviajemoto/features/perfil/perfil.dart';
import 'package:soliciviajemoto/features/ubicacion/busqueda_gps.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

/// Llama a una función de la base. main.dart pone la de verdad.
typedef ServidorActividades =
    Future<Object?> Function(String funcion, Map<String, dynamic> datos);

final servidorActividadesProvider = Provider<ServidorActividades>(
  (ref) =>
      (_, _) async => null,
);

/// Por qué no se pudo traer la lista. [sinRed] se arregla solo; [sinSitio], diciendo dónde se está.
typedef FalloActividades = ({String texto, bool sinRed, bool sinSitio});

@immutable
class Actividades {
  const new({
    this.leido = false,
    this.encendida = false,
    this.lista,
    this.desde,
    this.visto,
    this.avisos = const [],
    this.enMapa = false,
    this.propias = const [],
    this.cargando = false,
    this.fallo,
    this.pidiendoMas = false,
    this.falloMas,
  });

  /// Ya se miró lo que hay en el teléfono.
  final bool leido;
  final bool encendida;

  /// null si nunca se ha traído.
  final Cartelera? lista;

  /// Desde dónde se pidió: las páginas siguientes van con el mismo punto. null si lo puso el servidor.
  final LatLng? desde;

  /// Cuándo se supo que [lista] estaba al día.
  final DateTime? visto;
  final List<AvisoPuesto> avisos;
  final bool enMapa;

  /// Las que aún no tiene el servidor: a medio escribir o sin mandar.
  final List<Propuesta> propias;
  final bool cargando;
  final FalloActividades? fallo;
  final bool pidiendoMas;
  final String? falloMas;

  /// Para el mapa. Es la misma lista mientras no cambie: así no se repinta de más.
  List<Actividad> get paraMapa =>
      encendida && enMapa ? lista?.filas ?? const [] : const [];

  AvisoPuesto? aviso(Actividad a) =>
      avisos.where((x) => x.actividad.clave == a.clave).firstOrNull;

  /// Las que ve quien propone: las del teléfono y, detrás, las del servidor que no se estén corrigiendo.
  List<Propuesta> get propuestas => [
    ...propias,
    for (final m in lista?.mias ?? const <Propuesta>[])
      if (!propias.any((p) => p.id == m.id)) m,
  ];

  Actividades con({
    bool? leido,
    bool? encendida,
    Cartelera? lista,
    LatLng? Function()? desde,
    DateTime? visto,
    List<AvisoPuesto>? avisos,
    bool? enMapa,
    List<Propuesta>? propias,
    bool? cargando,
    FalloActividades? Function()? fallo,
    bool? pidiendoMas,
    String? Function()? falloMas,
  }) => Actividades(
    leido: leido ?? this.leido,
    encendida: encendida ?? this.encendida,
    lista: lista ?? this.lista,
    desde: desde == null ? this.desde : desde(),
    visto: visto ?? this.visto,
    avisos: avisos ?? this.avisos,
    enMapa: enMapa ?? this.enMapa,
    propias: propias ?? this.propias,
    cargando: cargando ?? this.cargando,
    fallo: fallo == null ? this.fallo : fallo(),
    pidiendoMas: pidiendoMas ?? this.pidiendoMas,
    falloMas: falloMas == null ? this.falloMas : falloMas(),
  );
}

class ActividadesControl extends Notifier<Actividades> {
  /// Ir y venir no vuelve a preguntar; si nada cambió, el servidor contesta vacío.
  static const vale = Duration(minutes: 1);

  Future<void> _leido = Future.value();
  EsperaRed? _espera;

  /// Las que se están mandando ahora.
  final _mandando = <String>{};

  @override
  Actividades build() {
    final id = ref.watch(usuarioConPerfilProvider);
    final r = ref;
    r.onDispose(() {
      _espera?.dejar();
      _espera = null;
    });
    if (id == null) {
      _leido = Future.value();
      return const Actividades();
    }
    r.listen(funcionesProvider.select((f) => f.actividades), (_, si) {
      if (state.leido) state = state.con(encendida: si);
    });
    _leido = _leer(r, id);
    return const Actividades();
  }

  /// Solo lo del teléfono: no gasta nada.
  Future<void> _leer(Ref r, String id) async {
    final copia = r.read(copiaLocalProvider);
    final guardado = await copia.leer(id, ParteCopia.actividades);
    final avisos = await copia.leer(id, ParteCopia.actividadesAvisos);
    final propias = await copia.leer(id, ParteCopia.actividadesPropuestas);
    final encendida = await _hayFuncion(r, id);
    if (!r.mounted) return;
    state = Actividades(
      leido: true,
      encendida: encendida,
      lista: switch (guardado?['datos']) {
        final Map<String, dynamic> datos => Cartelera(datos),
        _ => null,
      },
      desde: switch (guardado?['desde']) {
        [final num lat, final num lon] => LatLng(
          lat.toDouble(),
          lon.toDouble(),
        ),
        _ => null,
      },
      visto: switch (guardado?['visto']) {
        final String visto => DateTime.tryParse(visto),
        _ => null,
      },
      avisos: [
        if (avisos?['avisos'] case final List<dynamic> lista)
          for (final a in lista) ?AvisoPuesto.leer(a),
      ],
      enMapa: avisos?['mapa'] == true,
      propias: Propuesta.lista(propias?['filas']),
    );
    if (encendida && state.propias.any(_porMandar)) _alVolverLaRed();
  }

  static bool _porMandar(Propuesta p) => p.estado == EstadoPropuesta.porMandar;

  String? get _usuario => ref.read(usuarioConPerfilProvider);

  Future<Object?> _pedir(String funcion, Map<String, dynamic> datos) =>
      ref.read(servidorActividadesProvider)(funcion, datos);

  static Future<bool> _hayFuncion(Ref r, String id) async => Funciones.desde(
    await r.read(almacenFuncionesProvider).funciones(id),
  ).actividades;

  String _porQue(Object e) =>
      ref.read(funcionesProvider.notifier).siSeApago(e) ??
      switch (e) {
        // Los rechazos propios ya vienen escritos para la persona.
        PostgrestException(code: '23514' || 'PT409' || '22023', :final message) =>
          message,
        _ => Fallo.de(e).mensaje,
      };

  static bool _esDeRed(Object e) =>
      e is! PostgrestException && Fallo.de(e) == Fallo.red;

  /// Al entrar en «Actividades», con [punto] si se sabe dónde está. Con [yaMismo], aunque lo guardado aún valga.
  Future<void> abrir({LatLng? punto, bool yaMismo = false}) async {
    await _leido;
    final id = _usuario;
    if (id == null || state.cargando || !await _hayFuncion(ref, id)) return;
    if (!ref.mounted || _usuario != id) return;
    unawaited(mandarPendientes());
    final ahora = ref.read(relojProvider)();
    final visto = state.visto;
    if (!yaMismo &&
        state.lista != null &&
        visto != null &&
        ahora.difference(visto).abs() < vale) {
      return;
    }
    state = state.con(cargando: true, fallo: () => null);
    try {
      final respuesta = await _pedir('actividades', {
        'p_lat': ?punto?.latitude,
        'p_lon': ?punto?.longitude,
        'p_tiene': ?state.lista?.version,
      });
      if (!ref.mounted || _usuario != id) return;
      state = state.con(cargando: false, visto: ref.read(relojProvider)());
      if (respuesta is Map<String, dynamic>) {
        state = state.con(
          lista: Cartelera(respuesta),
          desde: () => punto,
          pidiendoMas: false,
          falloMas: () => null,
        );
      }
      await _alDia();
    } on Exception catch (e) {
      if (!ref.mounted) return;
      final fallo = (
        texto: _porQue(e),
        sinRed: _esDeRed(e),
        sinSitio: e is PostgrestException && e.details == 'sitio',
      );
      state = state.con(cargando: false, fallo: () => fallo);
    }
  }

  Future<void> mas() async {
    final antes = state.lista;
    if (antes == null || antes.tras == null || state.pidiendoMas) return;
    state = state.con(pidiendoMas: true, falloMas: () => null);
    try {
      final pagina = await _pedir('actividades', {
        'p_lat': ?state.desde?.latitude,
        'p_lon': ?state.desde?.longitude,
        'p_tras': antes.tras,
      });
      if (!ref.mounted) return;
      // Si entretanto se volvió a pedir todo, esta página ya no sigue a nada.
      final sigue = identical(state.lista, antes) && pagina is Map;
      state = state.con(
        lista: sigue ? antes.mas(pagina) : null,
        pidiendoMas: false,
      );
      if (sigue) await _alDia();
    } on Exception catch (e) {
      if (!ref.mounted) return;
      final fallo = _esDeRed(e)
          ? 'Sin conexión: no se pudieron traer más.'
          : _porQue(e);
      state = state.con(pidiendoMas: false, falloMas: () => fallo);
    }
  }

  /// Con la lista nueva: los avisos se mueven o se quitan, y se guarda todo.
  Future<void> _alDia() async {
    final lista = state.lista;
    if (lista == null) return;
    state = state.con(
      avisos: avisosAlDia(
        state.avisos,
        lista.filas,
        ref.read(relojProvider)(),
        completa: lista.tras == null,
        desde: state.desde,
      ),
    );
    await _guardarLista();
    await _guardarAvisos();
  }

  Future<void> _guardar(ParteCopia parte, Map<String, dynamic> datos) async {
    if (_usuario case final id?) {
      await ref.read(copiaLocalProvider).guardar(id, parte, datos);
    }
  }

  Future<void> _guardarLista() => _guardar(ParteCopia.actividades, {
    'visto': ?state.visto?.toIso8601String(),
    if (state.desde case final p?) 'desde': [p.latitude, p.longitude],
    'datos': ?state.lista?.crudo,
  });

  Future<void> _guardarAvisos() => _guardar(ParteCopia.actividadesAvisos, {
    'avisos': [for (final a in state.avisos) a.json],
    'mapa': state.enMapa,
  });

  Future<void> verEnMapa({required bool si}) {
    state = state.con(enMapa: si);
    return _guardarAvisos();
  }

  Future<void> avisar(Actividad a, {required bool si}) {
    final minutos = state.lista?.avisoMin ?? 60;
    final desde = state.desde;
    state = state.con(
      avisos: [
        for (final x in state.avisos)
          if (x.actividad.clave != a.clave) x,
        if (si)
          AvisoPuesto(
            actividad: a,
            minutos: minutos,
            metros: desde == null ? null : a.metrosDesde(desde),
          ),
      ],
    );
    return _guardarAvisos();
  }

  /// La que estaba a medio escribir, o una nueva.
  Propuesta porEscribir() =>
      state.propias
          .where((p) => p.estado == EstadoPropuesta.borrador && !p.corrige)
          .firstOrNull ??
      Propuesta(id: ref.read(nuevoIdProvider)());

  /// La que no se publicó, para cambiarla: con el mismo id.
  Propuesta porCorregir(Propuesta p) =>
      state.propias.where((x) => x.id == p.id).firstOrNull ??
      p.con(estado: EstadoPropuesta.borrador, corrige: true);

  Future<void> _ponerPropia(String id, Propuesta? p) {
    state = state.con(
      propias: [
        for (final x in state.propias)
          if (x.id != id) x,
        ?p,
      ],
    );
    return _guardar(ParteCopia.actividadesPropuestas, {
      'filas': [for (final x in state.propias) x.json],
    });
  }

  /// Mientras se escribe.
  Future<void> guardarBorrador(Propuesta p) => _ponerPropia(
    p.id,
    p.vacia ? null : p.con(estado: EstadoPropuesta.borrador),
  );

  Future<void> olvidar(String id) => _ponerPropia(id, null);

  /// Cómo queda: con lo que diga el servidor, sin mandar si no hay internet, o a medio escribir y con su `fallo` si no la
  /// quiso.
  Future<Propuesta> mandar(Propuesta p) async {
    final lista = p.con(estado: EstadoPropuesta.porMandar, fallo: () => null);
    await _ponerPropia(p.id, lista);
    return await _mandar(lista);
  }

  Future<Propuesta> _mandar(Propuesta p) async {
    final id = _usuario;
    if (id == null || !_mandando.add(p.id)) return p;
    try {
      final respuesta = await _pedir('proponer_actividad', {
        'p_id': p.id,
        'p_datos': p.datos,
      });
      if (!ref.mounted || _usuario != id) return p;
      final queda = Propuesta.leer(respuesta);
      if (queda == null) {
        return await _noLaQuiso(p, Fallo.servidor.mensaje);
      }
      if (_sigueIgual(p)) await _ponerPropia(p.id, null);
      final antes = state.lista;
      if (antes != null) {
        final esperaba = antes.mias.any(
          (m) => m.id == p.id && m.estado != EstadoPropuesta.rechazada,
        );
        final suya =
            queda.estado != EstadoPropuesta.publicada &&
            queda.estado != EstadoPropuesta.quitada;
        state = state.con(
          lista: antes.conMia(p.id, suya ? queda : null, gasta: !esperaba),
        );
        await _guardarLista();
      }
      return queda;
    } on Exception catch (e) {
      if (!ref.mounted || _usuario != id) return p;
      if (_esDeRed(e)) {
        _alVolverLaRed();
        return p;
      }
      if (e case PostgrestException(code: 'PT409', details: 'id')) {
        // Ese id ya es de otra: la misma propuesta, con uno nuevo.
        final otra = p.con(id: ref.read(nuevoIdProvider)(), corrige: false);
        await _ponerPropia(p.id, null);
        return await _noLaQuiso(otra, 'No se pudo mandar. Inténtalo otra vez.');
      }
      return await _noLaQuiso(p, _porQue(e));
    } finally {
      _mandando.remove(p.id);
    }
  }

  /// La que se mandó no se ha tocado mientras tanto.
  bool _sigueIgual(Propuesta p) => state.propias.any(
    (x) => x.id == p.id && _porMandar(x) && x.igualQue(p),
  );

  /// Vuelve a estar a medio escribir: no se manda otra vez sola.
  Future<Propuesta> _noLaQuiso(Propuesta p, String fallo) async {
    final queda = p.con(estado: EstadoPropuesta.borrador, fallo: () => fallo);
    final tocada = state.propias.any((x) => x.id == p.id && !x.igualQue(p));
    if (!tocada) await _ponerPropia(p.id, queda);
    return queda;
  }

  void _alVolverLaRed() => (_espera ??= EsperaRed(
    vuelve: () => ref.read(avisoRedProvider).vuelve,
    ahora: ref.read(relojProvider),
    intentar: () => unawaited(mandarPendientes()),
  )).falto();

  /// Al volver la red o al abrir la pantalla: cada una sale una vez.
  Future<void> mandarPendientes() async {
    await _leido;
    if (!ref.mounted) return;
    final id = _usuario;
    if (id == null || !state.propias.any(_porMandar)) return;
    if (!await _hayFuncion(ref, id) || !ref.mounted) return;
    for (final p in state.propias.where(_porMandar).toList()) {
      final queda = await _mandar(p);
      // Sin red, las demás tampoco saldrían.
      if (!ref.mounted || _porMandar(queda)) return;
    }
    _espera?.dejar();
  }

  /// null = quitada. Si no, lo que hay que decir.
  Future<String?> dejar(Propuesta p) async {
    try {
      await _pedir('dejar_propuesta', {'p_id': p.id});
    } on Exception catch (e) {
      return ref.mounted ? _porQue(e) : null;
    }
    if (!ref.mounted) return null;
    await _ponerPropia(p.id, null);
    if (state.lista case final lista?) {
      state = state.con(lista: lista.conMia(p.id, null));
      await _guardarLista();
    }
    return null;
  }
}

final actividadesProvider = NotifierProvider<ActividadesControl, Actividades>(
  ActividadesControl.new,
);

/// Dónde está, si ya se sabe: no enciende el GPS.
final aquiProvider = Provider<LatLng?>(
  (ref) =>
      ref.watch(compartirPosicionProvider.select((e) => e.lectura?.punto)) ??
      ref.watch(ultimaLecturaProvider.select((l) => l?.lectura.punto)),
);

/// Los avisos que tiene que tener el teléfono. null = todavía no se sabe: se dejan los que hubiera. Sin cuenta o con la
/// función apagada, ninguno.
final avisosActividadesProvider = Provider<List<AvisoTelefono>?>((ref) {
  final sesion = ref.watch(usuarioProvider);
  if (sesion.hasValue && sesion.value == null) return const [];
  final (leido, encendida, avisos) = ref.watch(
    actividadesProvider.select((a) => (a.leido, a.encendida, a.avisos)),
  );
  if (!leido) return null;
  if (!encendida) return const [];
  final de24 = PlatformDispatcher.instance.alwaysUse24HourFormat;
  return [for (final a in avisos) avisoTelefono(a, de24: de24)];
});
