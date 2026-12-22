import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soliciviajemoto/app.dart';
import 'package:soliciviajemoto/features/auth/auth_repositorio.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';

/// Sesión falsa: entra y sale sin Google ni red.
class AuthFalso implements AuthRepositorio {
  new({this.fallo, Usuario? conSesion}) : _actual = conSesion;

  /// Si no es null, entrarConGoogle lanza esto.
  final Exception? fallo;
  final _cambios = StreamController<Usuario?>.broadcast();
  Usuario? _actual;
  int entradas = 0;

  static const yunior = Usuario(
    id: 'u1',
    nombre: 'Yunior Pérez',
    email: 'yunior@prueba.test',
  );

  @override
  Usuario? get actual => _actual;

  @override
  Stream<Usuario?> get cambios => _cambios.stream;

  @override
  Future<Usuario> entrarConGoogle() async {
    entradas++;
    if (fallo != null) throw fallo!;
    _actual = yunior;
    _cambios.add(_actual);
    return yunior;
  }

  @override
  Future<void> salir() async {
    _actual = null;
    _cambios.add(null);
  }
}

/// Perfil falso en memoria. Por defecto, con el registro ya completo (cliente).
class PerfilFalso implements PerfilRepositorio {
  new({this.registroCompleto = true, this.falloLeer, this.falloGuardar});

  bool registroCompleto;
  Exception? falloLeer;
  final RegistroFallido? falloGuardar;
  Rol rol = Rol.cliente;
  String? telefono;
  bool telefonoVisible = false;
  Moto? moto;
  int guardados = 0;

  Perfil _perfil(String id, String nombre) => Perfil(
    id: id,
    nombre: nombre,
    rol: rol,
    telefono: telefono,
    telefonoVisible: telefonoVisible,
    registroCompleto: registroCompleto,
  );

  @override
  Future<Perfil> leer(Usuario usuario) async {
    if (falloLeer != null) throw falloLeer!;
    return _perfil(usuario.id, usuario.nombre);
  }

  @override
  Future<Moto?> leerMoto() async => moto;

  @override
  Future<Perfil> completarRegistro({
    required Rol rol,
    String? telefono,
    bool telefonoVisible = false,
    Moto? moto,
  }) async {
    if (falloGuardar != null) throw falloGuardar!;
    guardados++;
    this.rol = rol;
    this.telefono = telefono;
    this.telefonoVisible = telefonoVisible;
    this.moto = moto;
    registroCompleto = true;
    return _perfil(AuthFalso.yunior.id, AuthFalso.yunior.nombre);
  }
}

Future<void> arrancar(
  WidgetTester tester,
  AuthFalso auth, {
  PerfilFalso? perfil,
  double escalaTexto = 1,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        authRepositorioProvider.overrideWithValue(auth),
        perfilRepositorioProvider.overrideWithValue(perfil ?? PerfilFalso()),
      ],
      child: MediaQuery(
        data: MediaQueryData.fromView(tester.view)
            .copyWith(textScaler: TextScaler.linear(escalaTexto)),
        child: const SoliciViajeMotoApp(),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// Móvil de 360 dp de ancho (el más estrecho que se soporta).
void movil(WidgetTester tester, {double alto = 780}) {
  tester.view
    ..physicalSize = Size(360, alto)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}
