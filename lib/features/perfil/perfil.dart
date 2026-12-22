import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/features/auth/auth_repositorio.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Tipo de usuario (el enum `rol_usuario` de la base).
enum Rol { cliente, motorista }

/// La moto de un motorista: lo que el cliente busca en la calle.
class Moto {
  const new({required this.marca, required this.chapa, required this.color});

  factory desde(Map<String, dynamic> fila) => Moto(
    marca: fila['marca'] as String,
    chapa: fila['chapa'] as String,
    color: fila['color'] as String,
  );

  final String marca;
  final String chapa;
  final String color;
}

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
  );

  final String id;
  final String nombre;
  final Rol rol;
  final String? telefono;
  final bool telefonoVisible;
  final bool registroCompleto;
  final String? ciudad;
  final bool disponible;
}

/// No se pudo guardar el registro; [mensaje] se enseña tal cual.
class RegistroFallido implements Exception {
  const new(this.mensaje);

  final String mensaje;

  @override
  String toString() => mensaje;
}

/// Leer y guardar el perfil propio. En las pruebas se sustituye por uno falso.
abstract class PerfilRepositorio {
  /// El perfil del usuario; si aún no existe (la primera entrada falló sin red), lo crea.
  Future<Perfil> leer(Usuario usuario);

  /// La moto propia, si la hay.
  Future<Moto?> leerMoto();

  /// Alta en una llamada (función `completar_registro` del servidor). Lanza [RegistroFallido].
  Future<Perfil> completarRegistro({
    required Rol rol,
    String? telefono,
    bool telefonoVisible = false,
    Moto? moto,
  });

  /// Guarda dónde está el usuario y su ciudad (P04). Lanza [RegistroFallido].
  Future<Perfil> guardarUbicacion(LatLng punto, String ciudad);

  /// Posición al día (motorista disponible o cliente al abrir el inicio). Sin red no pasa nada.
  Future<void> actualizarPosicion(LatLng punto);

  /// Motorista: aparecer o no a los clientes. Lanza [RegistroFallido] (p. ej. sin moto o sin teléfono).
  Future<Perfil> cambiarDisponible({required bool disponible});
}

class SupabasePerfilRepositorio implements PerfilRepositorio {
  new(this._supabase);

  final SupabaseClient _supabase;

  static const _columnas =
      'id, nombre, rol, telefono, telefono_visible, registro_completo, ciudad, disponible';

  @override
  Future<Perfil> leer(Usuario usuario) async {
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
  Future<Moto?> leerMoto() async {
    final id = _supabase.auth.currentUser?.id;
    if (id == null) return null;
    final fila = await _supabase
        .from('motos')
        .select('marca, chapa, color')
        .eq('motorista_id', id)
        .maybeSingle();
    return fila == null ? null : Moto.desde(fila);
  }

  @override
  Future<Perfil> completarRegistro({
    required Rol rol,
    String? telefono,
    bool telefonoVisible = false,
    Moto? moto,
  }) async {
    try {
      final r = await _supabase.rpc<dynamic>(
        'completar_registro',
        params: {
          'p_rol': rol.name,
          'p_telefono': telefono,
          'p_telefono_visible': telefonoVisible,
          'p_marca': moto?.marca,
          'p_chapa': moto?.chapa,
          'p_color': moto?.color,
        },
      );
      final fila = r is List ? r.first : r;
      return Perfil.desde(Map<String, dynamic>.from(fila as Map));
    } on PostgrestException catch (e) {
      // Los motivos de completar_registro ya vienen en español para el usuario.
      throw RegistroFallido(
        e.code == '23514' && e.message.contains('_check')
            ? 'Revisa los datos: alguno no tiene el formato correcto.'
            : e.message,
      );
    } on Exception {
      throw const RegistroFallido(
        'Sin conexión con el servidor. Inténtalo de nuevo.',
      );
    }
  }

  @override
  Future<Perfil> guardarUbicacion(LatLng punto, String ciudad) async {
    final id = _supabase.auth.currentUser?.id;
    if (id == null) throw const RegistroFallido('Vuelve a entrar.');
    try {
      return Perfil.desde(
        await _supabase
            .from('perfiles')
            .update({
              'ubicacion': puntoPostgis(punto),
              'ubicacion_en': DateTime.now().toUtc().toIso8601String(),
              'ciudad': ciudad,
            })
            .eq('id', id)
            .select(_columnas)
            .single(),
      );
    } on PostgrestException catch (e) {
      throw RegistroFallido('No se pudo guardar la ubicación: ${e.message}');
    } on Exception {
      throw const RegistroFallido(
        'Sin conexión con el servidor. Inténtalo de nuevo.',
      );
    }
  }

  @override
  Future<void> actualizarPosicion(LatLng punto) async {
    final id = _supabase.auth.currentUser?.id;
    if (id == null) return;
    await _supabase
        .from('perfiles')
        .update({
          'ubicacion': puntoPostgis(punto),
          'ubicacion_en': DateTime.now().toUtc().toIso8601String(),
        })
        .eq('id', id);
  }

  @override
  Future<Perfil> cambiarDisponible({required bool disponible}) async {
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
    } on PostgrestException catch (e) {
      throw RegistroFallido(e.message);
    } on Exception {
      throw const RegistroFallido(
        'Sin conexión con el servidor. Inténtalo de nuevo.',
      );
    }
  }
}

/// Punto en el formato que entiende PostGIS (longitud primero).
String puntoPostgis(LatLng p) =>
    'SRID=4326;POINT(${p.longitude.toStringAsFixed(6)} ${p.latitude.toStringAsFixed(6)})';

/// Se sobrescribe en main.dart con la implementación real y en las pruebas con una falsa.
final perfilRepositorioProvider = Provider<PerfilRepositorio>(
  (ref) => throw UnimplementedError('perfilRepositorioProvider sin configurar'),
);

/// El perfil del usuario con sesión (null sin sesión). Al completar el registro se actualiza solo.
class PerfilControl extends AsyncNotifier<Perfil?> {
  @override
  Future<Perfil?> build() async {
    final usuario = ref.watch(usuarioProvider).value;
    if (usuario == null) return null;
    return await ref.watch(perfilRepositorioProvider).leer(usuario);
  }

  /// Guarda el alta; si falla, el perfil anterior se queda y se lanza [RegistroFallido].
  Future<void> completar({
    required Rol rol,
    String? telefono,
    bool telefonoVisible = false,
    Moto? moto,
  }) async {
    final perfil = await ref
        .read(perfilRepositorioProvider)
        .completarRegistro(
          rol: rol,
          telefono: telefono,
          telefonoVisible: telefonoVisible,
          moto: moto,
        );
    if (ref.mounted) state = AsyncData(perfil);
  }

  /// Motorista: aparecer o no; lanza [RegistroFallido].
  Future<void> cambiarDisponible({required bool disponible}) async {
    final perfil = await ref
        .read(perfilRepositorioProvider)
        .cambiarDisponible(disponible: disponible);
    if (ref.mounted) state = AsyncData(perfil);
  }

  /// Guarda la ubicación confirmada; lanza [RegistroFallido].
  Future<void> guardarUbicacion(LatLng punto, String ciudad) async {
    final perfil = await ref
        .read(perfilRepositorioProvider)
        .guardarUbicacion(punto, ciudad);
    if (ref.mounted) state = AsyncData(perfil);
  }
}

final perfilProvider = AsyncNotifierProvider<PerfilControl, Perfil?>(
  PerfilControl.new,
  // Sin reintentos solos: la pantalla de carga ofrece «Reintentar».
  retry: (_, _) => null,
);

/// Id del usuario con sesión cuando su perfil ya existe en el servidor; null mientras tanto.
/// Lo que cuelga del perfil (teléfono, licencia) espera a esto: en la primera entrada aún no hay fila.
final usuarioConPerfilProvider = Provider<String?>((ref) {
  final id = ref.watch(usuarioProvider.select((u) => u.value?.id));
  final perfil = ref.watch(perfilProvider.select((p) => p.value?.id));
  return id != null && id == perfil ? id : null;
});
