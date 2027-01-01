import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/core/copia_local.dart';
import 'package:soliciviajemoto/core/fallos.dart';
import 'package:soliciviajemoto/core/red/aviso_red.dart';
import 'package:soliciviajemoto/core/red/espera_red.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/core/red/apertura.dart';
import 'package:soliciviajemoto/features/auth/auth_repositorio.dart';
import 'package:soliciviajemoto/features/pago/almacen_pago.dart';
import 'package:soliciviajemoto/features/perfil/transporte.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

export 'package:soliciviajemoto/features/perfil/transporte.dart';

/// Tipo de usuario (el enum `rol_usuario` de la base).
enum Rol { cliente, conductor }

/// Fila de `perfiles` que usa la app (sin la ubicación, que va aparte).
class Perfil {
  const new({
    required this.id,
    required this.nombre,
    required this.rol,
    this.telefono,
    this.telefonoVisible = false,
    this.registroCompleto = false,
    this.ciudad,
    this.disponible = false,
    this.aceptaDomicilios = true,
    this.quiereAyudar = false,
  });

  factory desde(Map<String, dynamic> fila) => Perfil(
    id: fila['id'] as String,
    nombre: (fila['nombre'] as String?) ?? '',
    rol: Rol.values.byName((fila['rol'] as String?) ?? 'cliente'),
    telefono: fila['telefono'] as String?,
    telefonoVisible: (fila['telefono_visible'] as bool?) ?? false,
    registroCompleto: (fila['registro_completo'] as bool?) ?? false,
    ciudad: fila['ciudad'] as String?,
    disponible: (fila['disponible'] as bool?) ?? false,
    // Al abrir la app solo viene cuando es que no.
    aceptaDomicilios: (fila['acepta_domicilios'] as bool?) ?? true,
    // Y este, cuando es que sí.
    quiereAyudar: (fila['quiere_ayudar'] as bool?) ?? false,
  );

  final String id;
  final String nombre;
  final Rol rol;
  final String? telefono;
  final bool telefonoVisible;
  final bool registroCompleto;
  final String? ciudad;
  final bool disponible;

  /// Conductor: le salen los domicilios con las demás solicitudes.
  final bool aceptaDomicilios;

  /// Conductor: le avisan si otro pide ayuda cerca. Lo que vale es lo que diga `quiereAyudar()`.
  final bool quiereAyudar;

  Map<String, dynamic> aMapa() => {
    'id': id,
    'nombre': nombre,
    'rol': rol.name,
    'telefono': telefono,
    'telefono_visible': telefonoVisible,
    'registro_completo': registroCompleto,
    'ciudad': ciudad,
    'disponible': disponible,
    'acepta_domicilios': aceptaDomicilios,
    'quiere_ayudar': quiereAyudar,
  };

  Perfil conCiudad(String ciudad) =>
      Perfil.desde({...aMapa(), 'ciudad': ciudad});

  Perfil conDomicilios({required bool acepta}) =>
      Perfil.desde({...aMapa(), 'acepta_domicilios': acepta});

  Perfil conAyudar({required bool si}) =>
      Perfil.desde({...aMapa(), 'quiere_ayudar': si});

  Perfil sinDisponible() => Perfil.desde({...aMapa(), 'disponible': false});
}

/// No se pudo guardar el registro; [mensaje] se enseña tal cual.
class RegistroFallido implements Exception {
  const new(this.mensaje, {this.sinRed = false});

  final String mensaje;

  /// No llegó a tener respuesta: vale la pena repetirlo cuando vuelva internet.
  final bool sinRed;

  @override
  String toString() => mensaje;
}

/// El motivo para el usuario: el del servidor si lo escribimos nosotros; si no, falta de red o fallo del servidor.
RegistroFallido registroFallido(Exception e) {
  if (e is PostgrestException) {
    switch (e.code) {
      case '23514':
        // Los motivos de las funciones ya vienen para el usuario; los de una restricción de la tabla, no.
        return RegistroFallido(
          e.message.contains('violates check')
              ? 'Revisa los datos: alguno no tiene el formato correcto.'
              : e.message,
        );
      case 'P0002':
        return RegistroFallido(e.message);
      case '42501' || 'PGRST301' || 'PGRST302' || 'PGRST303' || '401':
        return const RegistroFallido(
          'Tu sesión terminó. Sal y vuelve a entrar.',
        );
    }
  }
  final fallo = Fallo.de(e);
  return RegistroFallido(fallo.mensaje, sinRed: fallo == Fallo.red);
}

/// Leer y guardar el perfil propio. En las pruebas se sustituye por uno falso.
abstract class PerfilRepositorio {
  /// El perfil del usuario; si aún no existe (la primera entrada falló sin red), lo crea.
  Future<Perfil> leer(Usuario usuario);

  /// El transporte propio, si lo hay.
  Future<Vehiculo?> leerVehiculo();

  /// Alta en una llamada (función `completar_registro` del servidor). Lanza [RegistroFallido].
  Future<Perfil> completarRegistro({
    required Rol rol,
    String? telefono,
    bool telefonoVisible = false,
    Vehiculo? vehiculo,
  });

  /// Cliente: guarda o quita (null) su teléfono. Lanza [RegistroFallido].
  Future<Perfil> guardarTelefono(String? telefono);

  /// Guarda dónde está el usuario y su ciudad (P04). Lanza [RegistroFallido].
  Future<Perfil> guardarUbicacion(LatLng punto, String ciudad);

  /// Posición al día (conductor disponible o cliente al abrir el inicio). Sin red no pasa nada.
  Future<void> actualizarPosicion(LatLng punto);

  /// Conductor: el punto que puso él en el mapa. Lanza [RegistroFallido]; sin `sinRed`, el servidor no lo quiere.
  Future<void> ponerAMano(LatLng punto);

  /// Conductor: aparecer o no a los clientes. Lanza [RegistroFallido] (p. ej. sin transporte o sin teléfono).
  Future<Perfil> cambiarDisponible({required bool disponible});

  /// Conductor: ver domicilios o no. Repetirlo no hace daño. Lanza el error tal cual: puede ser que la función se apagó.
  Future<void> aceptarDomicilios({required bool acepta});
}

/// La sesión sigue abierta en este teléfono, pero su cuenta ya no existe.
class CuentaBorrada implements Exception {
  const new();
}

class SupabasePerfilRepositorio implements PerfilRepositorio {
  new(this._supabase, [this._apertura]);

  final SupabaseClient _supabase;
  final Apertura? _apertura;

  static const _columnas =
      'id, nombre, rol, telefono, telefono_visible, registro_completo, ciudad, disponible, acepta_domicilios, quiere_ayudar';

  @override
  Future<Perfil> leer(Usuario usuario) async {
    try {
      return await _leer(usuario);
    } on PostgrestException catch (e) {
      // Su perfil ya no puede apuntar a ninguna cuenta: se borró desde otro teléfono.
      if (e.code == '23503') throw const CuentaBorrada();
      rethrow;
    }
  }

  Future<Perfil> _leer(Usuario usuario) async {
    final junto = await _apertura?.tomar(ParteApertura.perfil, usuario.id);
    if (junto?.datos case final Map<String, dynamic> datos) {
      return Perfil.desde(datos);
    }
    final fila = await _supabase
        .from('perfiles')
        .select(_columnas)
        .eq('id', usuario.id)
        .maybeSingle();
    if (fila != null) return Perfil.desde(fila);
    await _supabase
        .from('perfiles')
        .upsert(
          {
            'id': usuario.id,
            'nombre': usuario.nombre.length > 80
                ? usuario.nombre.substring(0, 80)
                : usuario.nombre,
            'email': usuario.email,
            'foto_url': usuario.fotoUrl,
          },
          onConflict: 'id',
          ignoreDuplicates: true,
        );
    return Perfil.desde(
      await _supabase
          .from('perfiles')
          .select(_columnas)
          .eq('id', usuario.id)
          .single(),
    );
  }

  @override
  Future<Vehiculo?> leerVehiculo() async {
    final id = _supabase.auth.currentUser?.id;
    if (id == null) return null;
    final fila = await _supabase
        .from('vehiculos')
        .select('tipo, marca, chapa, color, plazas')
        .eq('conductor_id', id)
        .maybeSingle();
    return fila == null ? null : Vehiculo.desde(fila);
  }

  @override
  Future<Perfil> completarRegistro({
    required Rol rol,
    String? telefono,
    bool telefonoVisible = false,
    Vehiculo? vehiculo,
  }) async {
    _apertura?.olvidar(ParteApertura.perfil);
    try {
      final r = await _supabase.rpc<dynamic>(
        'completar_registro',
        params: {
          'p_rol': rol.name,
          'p_telefono': telefono,
          'p_telefono_visible': telefonoVisible,
          'p_marca': vehiculo?.marca,
          'p_chapa': vehiculo?.chapa,
          'p_color': vehiculo?.color,
          'p_tipo': vehiculo?.tipo.name,
          'p_plazas': vehiculo?.plazas,
        },
      );
      final fila = r is List ? r.first : r;
      return Perfil.desde(Map<String, dynamic>.from(fila as Map));
    } on Exception catch (e) {
      throw registroFallido(e);
    }
  }

  @override
  Future<Perfil> guardarTelefono(String? telefono) async {
    _apertura?.olvidar(ParteApertura.perfil);
    final id = _supabase.auth.currentUser?.id;
    if (id == null) throw const RegistroFallido('Vuelve a entrar.');
    try {
      return Perfil.desde(
        await _supabase
            .from('perfiles')
            .update({'telefono': telefono})
            .eq('id', id)
            .select(_columnas)
            .single(),
      );
    } on Exception catch (e) {
      throw registroFallido(e);
    }
  }

  @override
  Future<Perfil> guardarUbicacion(LatLng punto, String ciudad) async {
    _apertura
      ?..olvidar(ParteApertura.perfil)
      ..olvidar(ParteApertura.solicitudes);
    final id = _supabase.auth.currentUser?.id;
    if (id == null) throw const RegistroFallido('Vuelve a entrar.');
    try {
      return Perfil.desde(
        await _supabase
            .from('perfiles')
            .update({
              'ubicacion': puntoPostgis(punto),
              'ubicacion_en': ahoraDeVerdad().toUtc().toIso8601String(),
              'ciudad': ciudad,
            })
            .eq('id', id)
            .select(_columnas)
            .single(),
      );
    } on Exception catch (e) {
      throw registroFallido(e);
    }
  }

  @override
  Future<void> actualizarPosicion(LatLng punto) async {
    if (_supabase.auth.currentUser == null) return;
    // No devuelve nada y la hora la pone el servidor (docs/09-ahorro-de-datos.md).
    await _supabase.rpc<void>(
      'enviar_posicion',
      params: {'p_lat': punto.latitude, 'p_lon': punto.longitude},
    );
  }

  @override
  Future<void> ponerAMano(LatLng punto) async {
    try {
      await _supabase.rpc<void>(
        'enviar_posicion_a_mano',
        params: {'p_lat': punto.latitude, 'p_lon': punto.longitude},
      );
    } on Exception catch (e) {
      throw registroFallido(e);
    }
  }

  @override
  Future<Perfil> cambiarDisponible({required bool disponible}) async {
    _apertura
      ?..olvidar(ParteApertura.perfil)
      ..olvidar(ParteApertura.solicitudes);
    final id = _supabase.auth.currentUser?.id;
    if (id == null) throw const RegistroFallido('Vuelve a entrar.');
    try {
      return Perfil.desde(
        await _supabase
            .from('perfiles')
            .update({'disponible': disponible})
            .eq('id', id)
            .select(_columnas)
            .single(),
      );
    } on Exception catch (e) {
      throw registroFallido(e);
    }
  }

  @override
  Future<void> aceptarDomicilios({required bool acepta}) {
    _apertura
      ?..olvidar(ParteApertura.perfil)
      ..olvidar(ParteApertura.solicitudes);
    return _supabase
        .rpc<void>('acepto_domicilios', params: {'p_acepta': acepta})
        .timeout(const Duration(seconds: 20));
  }
}

/// Punto en el formato que entiende PostGIS (longitud primero).
String puntoPostgis(LatLng p) =>
    'SRID=4326;POINT(${p.longitude.toStringAsFixed(6)} ${p.latitude.toStringAsFixed(6)})';

/// Se sobrescribe en main.dart con la implementación real y en las pruebas con una falsa.
final perfilRepositorioProvider = Provider<PerfilRepositorio>(
  (ref) => throw UnimplementedError('perfilRepositorioProvider sin configurar'),
);

/// El perfil del usuario con sesión (null sin sesión). Si hay copia en el teléfono sale al momento y se pone al día
/// después; sin red, se sigue con ella. Al salir de la cuenta, la copia se borra.
class PerfilControl extends AsyncNotifier<Perfil?> {
  /// Esperas para volver a intentar ponerse al día; la última se repite.
  static const reintentos = [
    Duration(minutes: 1),
    Duration(minutes: 2),
    Duration(minutes: 5),
    Duration(minutes: 10),
  ];

  /// Lo que se espera al servidor al dejar de estar disponible.
  static const _plazoApagar = Duration(seconds: 8);

  /// Cambios hechos aquí: una lectura empezada antes de uno ya no vale.
  int _cambios = 0;

  /// Dónde está, según el teléfono, sin que el servidor lo sepa todavía. Mientras, la ciudad es esta.
  ({LatLng punto, String ciudad})? _porSubir;
  EsperaRed? _espera;

  CopiaLocal get _copia => ref.read(copiaLocalProvider);

  @override
  Future<Perfil?> build() async {
    final r = ref;
    // Solo cuenta quién es: renovar la sesión no vuelve a pedir el perfil.
    final (sabido, usuario) = r.watch(
      usuarioProvider.select((u) => (u.hasValue, u.value)),
    );
    final repo = r.watch(perfilRepositorioProvider);
    _porSubir = null;
    r.onDispose(() {
      _espera?.dejar();
      _espera = null;
    });
    if (usuario == null) {
      if (sabido) await _copia.borrar();
      return null;
    }
    final guardado = await _leerCopia(usuario.id);
    if (!r.mounted) return null;
    if (guardado != null) {
      _porSubir = await _leerPorSubir(usuario.id);
      if (!r.mounted) return null;
      unawaited(Future(() => _ponerAlDia(r, repo, usuario, 0)));
      return guardado;
    }
    final copia = _copia;
    final Perfil leido;
    try {
      leido = await repo.leer(usuario);
    } on CuentaBorrada {
      await olvidarCuenta(usuario.id);
      return null;
    }
    Perfil perfil;
    try {
      perfil = await _cumplirApagado(copia, repo, leido);
    } on Exception {
      perfil = leido.sinDisponible();
    }
    if (r.mounted) _guardarCopia(perfil);
    return perfil;
  }

  Future<void> _ponerAlDia(
    Ref r,
    PerfilRepositorio repo,
    Usuario usuario,
    int intento,
  ) async {
    if (!r.mounted) return;
    final antes = _cambios;
    final copia = _copia;
    try {
      final perfil = await _cumplirApagado(
        copia,
        repo,
        // Primero lo suyo: si no, volvería la ciudad de antes.
        await _subirUbicacion(repo) ?? await repo.leer(usuario),
      );
      if (!r.mounted || antes != _cambios) return;
      final igual = mapEquals(perfil.aMapa(), state.value?.aMapa());
      if (!igual) _poner(perfil);
    } on CuentaBorrada {
      if (r.mounted) await olvidarCuenta(usuario.id);
    } on Exception {
      if (!r.mounted) return;
      final espera = Timer(
        reintentos[min(intento, reintentos.length - 1)],
        () => _ponerAlDia(r, repo, usuario, intento + 1),
      );
      r.onDispose(espera.cancel);
    }
  }

  /// Con la cuenta ya borrada en el servidor: quita lo suyo del teléfono y sale. false: el teléfono no pudo quitarlo todo.
  // shortcut: solo si la app se abre antes de que caduque la sesión (1 h). Después sale sola y queda el diario del pago, sin
  // nombre y a nombre de una cuenta que no existe; si molesta, limpiar al arrancar los diarios sin cuenta.
  Future<bool> olvidarCuenta(String usuario) async {
    final copia = _copia;
    final auth = ref.read(authRepositorioProvider);
    final pago = await ref.read(almacenPagoProvider).borrarCuenta(usuario);
    await auth.salir();
    // Lo último: con la sesión cerrada ya nadie vuelve a escribir.
    return await copia.borrarCuenta(usuario) && pago;
  }

  /// Dejó de estar disponible sin red: hasta que el servidor lo sepa, lo que él diga no vale.
  static Future<Perfil> _cumplirApagado(
    CopiaLocal copia,
    PerfilRepositorio repo,
    Perfil p,
  ) async {
    if (!p.disponible || !await copia.marcado(p.id, Marca.apagadoPendiente)) {
      return p;
    }
    final apagado = await repo.cambiarDisponible(disponible: false);
    await copia.desmarcar(Marca.apagadoPendiente);
    return apagado;
  }

  Future<Perfil?> _leerCopia(String usuario) async {
    final datos = await _copia.leer(usuario, ParteCopia.perfil);
    if (datos == null) return null;
    try {
      return Perfil.desde(datos);
    } on Object {
      // Guardada por otra versión de la app.
      return null;
    }
  }

  void _guardarCopia(Perfil perfil) =>
      unawaited(_copia.guardar(perfil.id, ParteCopia.perfil, perfil.aMapa()));

  void _poner(Perfil nuevo) {
    // Lo que diga el servidor de la ciudad no vale hasta que sepa la de ahora.
    final perfil = switch (_porSubir) {
      final p? => nuevo.conCiudad(p.ciudad),
      null => nuevo,
    };
    _cambios++;
    state = AsyncData(perfil);
    _guardarCopia(perfil);
  }

  /// El transporte propio: del servidor o, sin red, el guardado en el teléfono.
  Future<Vehiculo?> vehiculo() async {
    final r = ref;
    final id = r.read(usuarioProvider).value?.id;
    if (id == null) return null;
    try {
      final v = await r.read(perfilRepositorioProvider).leerVehiculo();
      if (v != null && r.mounted) _guardarVehiculo(id, v);
      return v;
    } on Exception {
      if (!r.mounted) return null;
      final datos = await _copia.leer(id, ParteCopia.vehiculo);
      return datos == null ? null : Vehiculo.desde(datos);
    }
  }

  void _guardarVehiculo(String id, Vehiculo v) {
    final r = ref;
    unawaited(
      _copia.guardar(id, ParteCopia.vehiculo, v.aMapa()).then((_) {
        // Por la caja: `r.invalidate` lo daría por circular, porque ese proveedor depende de este.
        if (r.mounted) r.container.invalidate(vehiculoGuardadoProvider);
      }),
    );
  }

  /// Guarda el alta; si falla, el perfil anterior se queda y se lanza [RegistroFallido].
  Future<void> completar({
    required Rol rol,
    String? telefono,
    bool telefonoVisible = false,
    Vehiculo? vehiculo,
  }) async {
    final perfil = await ref
        .read(perfilRepositorioProvider)
        .completarRegistro(
          rol: rol,
          telefono: telefono,
          telefonoVisible: telefonoVisible,
          vehiculo: vehiculo,
        );
    if (!ref.mounted) return;
    _poner(perfil);
    if (vehiculo != null) _guardarVehiculo(perfil.id, vehiculo);
  }

  /// Cliente: su teléfono; lanza [RegistroFallido].
  Future<void> guardarTelefono(String? telefono) async {
    final perfil = await ref
        .read(perfilRepositorioProvider)
        .guardarTelefono(telefono);
    if (ref.mounted) _poner(perfil);
  }

  /// Conductor: aparecer o no; lanza [RegistroFallido].
  Future<void> cambiarDisponible({required bool disponible}) async {
    final copia = _copia;
    final repo = ref.read(perfilRepositorioProvider);
    final id = state.value?.id;
    // Vuelve a ponerse disponible: lo que quedó por apagar ya no vale.
    final pendiente =
        disponible &&
        id != null &&
        await copia.marcado(id, Marca.apagadoPendiente);
    if (pendiente) await copia.desmarcar(Marca.apagadoPendiente);
    try {
      // Antes de aparecer: su punto y su ciudad de ahora.
      if (disponible) await _subirUbicacion(repo);
      final perfil = await repo.cambiarDisponible(disponible: disponible);
      if (ref.mounted) _poner(perfil);
    } on Object {
      if (pendiente) {
        await copia.marcar(id, Marca.apagadoPendiente, puesta: true);
      }
      rethrow;
    }
  }

  /// Conductor: ver domicilios o no. Si falla se queda como estaba y se lanza el error.
  Future<void> aceptarDomicilios({required bool acepta}) async {
    await ref.read(perfilRepositorioProvider).aceptarDomicilios(acepta: acepta);
    if (!ref.mounted) return;
    if (state.value case final perfil?) {
      _poner(perfil.conDomicilios(acepta: acepta));
    }
  }

  /// El servidor ya sabe si quiere ayudar a otros.
  void ponerAyudar({required bool si}) {
    if (state.value case final perfil?) _poner(perfil.conAyudar(si: si));
  }

  /// Conductor: deja de aparecer. Nunca falla: aquí es al momento y, si no hay red, el servidor se entera después.
  Future<void> dejarDeEstarDisponible() async {
    final r = ref;
    final perfil = state.value;
    final usuario = r.read(usuarioProvider).value;
    if (perfil == null || usuario == null || !perfil.disponible) return;
    final repo = r.read(perfilRepositorioProvider);
    final copia = _copia;
    _poner(perfil.sinDisponible());
    final antes = _cambios;
    await copia.marcar(perfil.id, Marca.apagadoPendiente, puesta: true);
    try {
      final nuevo = await repo
          .cambiarDisponible(disponible: false)
          .timeout(_plazoApagar);
      await copia.desmarcar(Marca.apagadoPendiente);
      if (r.mounted && antes == _cambios) _poner(nuevo);
    } on Exception {
      if (!r.mounted) return;
      final espera = Timer(
        reintentos.first,
        () => _ponerAlDia(r, repo, usuario, 1),
      );
      r.onDispose(espera.cancel);
    }
  }

  /// Guarda la ubicación confirmada; lanza [RegistroFallido]. Sin red queda en el teléfono y se sube al volver, salvo en el
  /// alta: sin ciudad en el servidor no se puede seguir.
  Future<void> guardarUbicacion(LatLng punto, String ciudad) async {
    final conCiudad = state.value?.ciudad != null;
    try {
      final perfil = await ref
          .read(perfilRepositorioProvider)
          .guardarUbicacion(punto, ciudad);
      if (!ref.mounted) return;
      await _olvidarPorSubir();
      if (ref.mounted) _poner(perfil);
    } on RegistroFallido catch (e) {
      if (!e.sinRed || !conCiudad || !ref.mounted) rethrow;
      _dejarPorSubir(punto, ciudad);
      _esperarRed();
    }
  }

  /// El GPS lo encontró en otra ciudad: aquí cambia ya, y el servidor se entera en cuanto se pueda.
  void mudarse(LatLng punto, String ciudad) {
    _dejarPorSubir(punto, ciudad);
    unawaited(_reintentarSubir());
  }

  void _dejarPorSubir(LatLng punto, String ciudad) {
    final perfil = state.value;
    if (perfil == null) return;
    _porSubir = (punto: punto, ciudad: ciudad);
    unawaited(
      _copia.guardar(perfil.id, ParteCopia.ubicacionPorSubir, {
        'punto': [punto.latitude, punto.longitude],
        'ciudad': ciudad,
      }),
    );
    _poner(perfil);
  }

  Future<void> _olvidarPorSubir() async {
    _porSubir = null;
    _espera?.dejar();
    await _copia.quitar(ParteCopia.ubicacionPorSubir);
  }

  /// null si no había nada por subir. Lanza [RegistroFallido].
  Future<Perfil?> _subirUbicacion(PerfilRepositorio repo) async {
    final p = _porSubir;
    if (p == null) return null;
    final perfil = await repo.guardarUbicacion(p.punto, p.ciudad);
    // Mientras tanto pudo cambiar otra vez.
    if (_porSubir == p) await _olvidarPorSubir();
    return perfil;
  }

  Future<void> _reintentarSubir() async {
    final r = ref;
    if (!r.mounted) return;
    try {
      final perfil = await _subirUbicacion(r.read(perfilRepositorioProvider));
      if (perfil != null && r.mounted) _poner(perfil);
    } on Exception {
      if (r.mounted) _esperarRed();
    }
  }

  void _esperarRed() => (_espera ??= EsperaRed(
    vuelve: () => ref.read(avisoRedProvider).vuelve,
    ahora: ref.read(relojProvider),
    intentar: () => unawaited(_reintentarSubir()),
  )).falto();

  Future<({LatLng punto, String ciudad})?> _leerPorSubir(String id) async {
    final datos = await _copia.leer(id, ParteCopia.ubicacionPorSubir);
    return switch (datos) {
      {'punto': [final num lat, final num lon], 'ciudad': final String c} => (
        punto: LatLng(lat.toDouble(), lon.toDouble()),
        ciudad: c,
      ),
      _ => null,
    };
  }
}

final perfilProvider = AsyncNotifierProvider<PerfilControl, Perfil?>(
  PerfilControl.new,
  // Sin reintentos solos: la pantalla de carga ofrece «Reintentar».
  retry: (_, _) => null,
);

/// Id del usuario con sesión cuando su perfil ya existe en el servidor (leído ahora o en otra ocasión); null mientras tanto.
/// Lo que cuelga del perfil (teléfono, licencia) espera a esto: en la primera entrada aún no hay fila.
final usuarioConPerfilProvider = Provider<String?>((ref) {
  final id = ref.watch(usuarioProvider.select((u) => u.value?.id));
  final perfil = ref.watch(perfilProvider.select((p) => p.value?.id));
  return id != null && id == perfil ? id : null;
});

/// El transporte propio que ya está en el teléfono, sin pedir nada; null si aún no se sabe.
final vehiculoGuardadoProvider = FutureProvider<Vehiculo?>((ref) async {
  final id = ref.watch(usuarioConPerfilProvider);
  if (id == null) return null;
  final datos = await ref
      .read(copiaLocalProvider)
      .leer(id, ParteCopia.vehiculo);
  if (datos == null) return null;
  try {
    return Vehiculo.desde(datos);
  } on Object {
    // Guardado por otra versión de la app.
    return null;
  }
}, retry: (_, _) => null);
