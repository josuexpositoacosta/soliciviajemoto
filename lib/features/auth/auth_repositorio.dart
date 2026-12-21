import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Usuario con sesión iniciada (datos que da Google a través de Supabase Auth).
class Usuario {
  const new({
    required this.id,
    required this.nombre,
    required this.email,
    this.fotoUrl,
  });

  final String id;
  final String nombre;
  final String email;
  final String? fotoUrl;

  /// Iniciales para el círculo cuando no hay foto («Yunior Pérez» → «YP»).
  String get iniciales {
    final partes = nombre
        .trim()
        .split(RegExp(r'\s+'))
        .where((p) => p.isNotEmpty);
    final letras = partes.take(2).map((p) => p[0].toUpperCase()).join();
    return letras.isEmpty ? '?' : letras;
  }
}

/// El usuario cerró el selector de cuentas de Google: no es un error que haya que enseñar.
class EntradaCancelada implements Exception {
  const new();
}

/// No se pudo entrar; [mensaje] se muestra al usuario tal cual.
class EntradaFallida implements Exception {
  const new(this.mensaje);

  final String mensaje;

  @override
  String toString() => mensaje;
}

/// Entrar y salir. Las pantallas solo conocen esto (en las pruebas se sustituye por uno falso).
abstract class AuthRepositorio {
  Usuario? get actual;

  /// Emite el usuario cada vez que se entra o se sale (null = sin sesión).
  Stream<Usuario?> get cambios;

  /// Abre el selector de cuentas de Google del teléfono y entra en Supabase con la cuenta elegida.
  /// Lanza [EntradaCancelada] o [EntradaFallida].
  Future<Usuario> entrarConGoogle();

  Future<void> salir();
}

/// Implementación real: Google Sign-In nativo de Android + `signInWithIdToken` de Supabase.
class SupabaseAuthRepositorio implements AuthRepositorio {
  new(this._supabase, this._google);

  final SupabaseClient _supabase;
  final GoogleSignIn _google;

  @override
  Usuario? get actual => _usuarioDe(_supabase.auth.currentUser);

  @override
  Stream<Usuario?> get cambios =>
      _supabase.auth.onAuthStateChange.map((e) => _usuarioDe(e.session?.user));

  @override
  Future<Usuario> entrarConGoogle() async {
    final GoogleSignInAccount cuenta;
    try {
      cuenta = await _google.authenticate();
    } on GoogleSignInException catch (e) {
      // Queda en el registro del teléfono (adb logcat) para poder diagnosticar.
      debugPrint('Entrar con Google: ${e.code.name} · ${e.description}');
      if (e.code == GoogleSignInExceptionCode.canceled) {
        throw const EntradaCancelada();
      }
      final detalle = e.description == null ? '' : ': ${e.description}';
      throw EntradaFallida(
        'Google no pudo iniciar sesión (${e.code.name}$detalle).',
      );
    }

    final idToken = cuenta.authentication.idToken;
    if (idToken == null) {
      throw const EntradaFallida(
        'Google no devolvió la identificación de la cuenta.',
      );
    }

    final User usuario;
    try {
      final respuesta = await _supabase.auth.signInWithIdToken(
        provider: OAuthProvider.google,
        idToken: idToken,
      );
      usuario =
          respuesta.user ??
          (throw const EntradaFallida('El servidor no devolvió el usuario.'));
    } on AuthException catch (e) {
      throw EntradaFallida('El servidor rechazó la entrada: ${e.message}');
    } on Exception {
      throw const EntradaFallida(
        'Sin conexión con el servidor. Inténtalo de nuevo.',
      );
    }

    final resultado = _usuarioDe(usuario)!;
    await _crearPerfilSiFalta(resultado);
    return resultado;
  }

  /// Primera entrada: crea la fila en `perfiles` (rol cliente por defecto; el tipo se elige en la fase 1).
  /// Si ya existe no la toca. Un fallo aquí no impide entrar: se reintenta en la próxima entrada.
  Future<void> _crearPerfilSiFalta(Usuario u) async {
    try {
      await _supabase
          .from('perfiles')
          .upsert(
            {
              'id': u.id,
              'nombre': u.nombre.length > 80
                  ? u.nombre.substring(0, 80)
                  : u.nombre,
              'email': u.email,
              'foto_url': u.fotoUrl,
            },
            onConflict: 'id',
            ignoreDuplicates: true,
          );
    } on Exception {
      // Sin red o fallo puntual: el perfil se crea la próxima vez.
    }
  }

  @override
  Future<void> salir() async {
    await _google.signOut();
    await _supabase.auth.signOut();
  }

  static Usuario? _usuarioDe(User? u) {
    if (u == null) return null;
    final meta = u.userMetadata ?? const {};
    final email = u.email ?? '';
    final nombre = (meta['full_name'] ?? meta['name'] ?? email.split('@').first)
        .toString();
    final foto = (meta['avatar_url'] ?? meta['picture'])?.toString();
    return Usuario(id: u.id, nombre: nombre, email: email, fotoUrl: foto);
  }
}

/// Se sobrescribe en main.dart con la implementación real y en las pruebas con una falsa.
final authRepositorioProvider = Provider<AuthRepositorio>(
  (ref) => throw UnimplementedError('authRepositorioProvider sin configurar'),
);

/// Usuario actual, al día con cada entrada y salida.
final usuarioProvider = StreamProvider<Usuario?>((ref) async* {
  final repo = ref.watch(authRepositorioProvider);
  yield repo.actual;
  yield* repo.cambios;
});
