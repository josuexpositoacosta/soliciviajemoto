import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:soliciviajemoto/core/fallos.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Usuario con sesión iniciada (datos que da Google a través de Supabase Auth).
@immutable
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

  // Supabase vuelve a emitir el usuario al abrir y al renovar la sesión: si es igual, nadie tiene que releer nada.
  @override
  bool operator ==(Object other) =>
      other is Usuario &&
      other.id == id &&
      other.nombre == nombre &&
      other.email == email &&
      other.fotoUrl == fotoUrl;

  @override
  int get hashCode => Object.hash(id, nombre, email, fotoUrl);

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

  /// Cierra la sesión en los demás teléfonos; aquí se sigue. Lanza si no se pudo.
  Future<void> cerrarEnOtros();
}

const _sinRed =
    'Sin conexión con el servidor. Activa los datos o el Wi-Fi e inténtalo de nuevo.';

String _deRed(Exception e) =>
    Fallo.de(e) == Fallo.fecha ? Fallo.fecha.mensaje : _sinRed;

/// Qué contar de un fallo de Google. Sin internet, Android también lo da como «cancelado», pero con un código entre
/// corchetes («[16] Account reauth failed.»); si de verdad lo cerró el usuario, el texto lo dice («…cancelled by the
/// user»).
Exception falloDeGoogle(GoogleSignInException e) {
  final detalle = e.description ?? '';
  if (e.code == GoogleSignInExceptionCode.canceled) {
    final conCodigo = RegExp(r'\[\d+\]').hasMatch(detalle);
    final porUsuario = detalle.toLowerCase().contains('cancel');
    if (!conCodigo || porUsuario) return const EntradaCancelada();
    return const EntradaFallida(
      'Google no pudo comprobar tu cuenta. Revisa que tengas internet (datos o Wi-Fi) e inténtalo de nuevo.',
    );
  }
  return EntradaFallida(
    'Google no pudo iniciar sesión. Revisa que tengas internet e inténtalo de nuevo '
    '(${e.code.name}${detalle.isEmpty ? '' : ': $detalle'}).',
  );
}

/// Implementación real: Google Sign-In nativo de Android + `signInWithIdToken` de Supabase.
class SupabaseAuthRepositorio implements AuthRepositorio {
  new(this._supabase, this._google);

  final SupabaseClient _supabase;
  final GoogleSignIn _google;

  @override
  Usuario? get actual => _usuarioDe(_supabase.auth.currentUser);

  @override
  Stream<Usuario?> get cambios => _supabase.auth.onAuthStateChange
      // No poder renovar la sesión sin red no es salir de ella.
      .handleError((Object _) {})
      .map((e) => _usuarioDe(e.session?.user));

  @override
  Future<Usuario> entrarConGoogle() async {
    final GoogleSignInAccount cuenta;
    try {
      cuenta = await _google.authenticate();
    } on GoogleSignInException catch (e) {
      // Queda en el registro del teléfono (adb logcat) para poder diagnosticar.
      debugPrint('Entrar con Google: ${e.code.name} · ${e.description}');
      throw falloDeGoogle(e);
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
    } on AuthRetryableFetchException catch (e) {
      throw EntradaFallida(_deRed(e));
    } on AuthException catch (e) {
      throw EntradaFallida('El servidor rechazó la entrada: ${e.message}');
    } on Exception catch (e) {
      throw EntradaFallida(_deRed(e));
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
    // Sin red se sale igual: la sesión del teléfono se borra antes de avisar al servidor.
    try {
      await _google.signOut();
    } on Exception catch (e) {
      debugPrint('Salir de Google: $e');
    }
    try {
      await _supabase.auth.signOut();
    } on Exception catch (e) {
      debugPrint('Salir del servidor: $e');
    }
  }

  @override
  Future<void> cerrarEnOtros() async {
    // Con la sesión caducada el servidor diría que no y `signOut` lo daría por hecho: primero se renueva, que sí lanza.
    await _supabase.auth.refreshSession();
    await _supabase.auth.signOut(scope: SignOutScope.others);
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
