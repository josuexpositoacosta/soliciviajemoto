import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/core/copia_local.dart';
import 'package:soliciviajemoto/core/fallos.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/features/cerca/cerca.dart';
import 'package:soliciviajemoto/features/inicio/cercania.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';

/// Lo guardado de los conductores cerca y cómo fue la última consulta.
class EstadoCerca {
  const new({this.guardado, this.fallo, this.sinConexionDesde});

  factory desde(Map<String, dynamic> f) => EstadoCerca(
    guardado: f['cerca'] == null
        ? null
        : Cerca.desde(f['cerca'] as Map<String, dynamic>),
    sinConexionDesde: f['sin_conexion_desde'] == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(f['sin_conexion_desde'] as int),
  );

  /// null si nunca se ha podido consultar en esta ciudad.
  final Cerca? guardado;

  /// Por qué falló la última consulta de esta vez que se abrió la app; null si fue bien o aún no se ha hecho.
  final Fallo? fallo;

  /// La primera consulta que falló por la red desde la última que fue bien. Se recuerda al cerrar la app.
  final DateTime? sinConexionDesde;

  Map<String, dynamic> aMapa() => {
    'cerca': ?guardado?.aMapa(),
    'sin_conexion_desde': ?sinConexionDesde?.millisecondsSinceEpoch,
  };
}

/// Los conductores cerca del cliente: al momento los guardados en el teléfono y, con [consultar], los del servidor. Solo
/// consulta cuando se lo piden. La copia es de su usuario y se borra al salir de la cuenta.
class CercaControl extends AsyncNotifier<EstadoCerca> {
  static const plazo = Duration(seconds: 20);

  bool _pidiendoFichas = false;

  String? _ciudad(Ref r) => r.read(perfilProvider).value?.ciudad;

  @override
  Future<EstadoCerca> build() async {
    final id = ref.watch(usuarioConPerfilProvider);
    final ciudad = ref.watch(perfilProvider.select((p) => p.value?.ciudad));
    final copia = ref.read(copiaLocalProvider);
    if (id == null || ciudad == null) return const EstadoCerca();
    await copia.borrarViejas();
    final datos = await copia.leer(id, ParteCopia.cerca);
    if (datos == null) return const EstadoCerca();
    try {
      final e = EstadoCerca.desde(datos);
      return e.guardado?.ciudad == ciudad
          ? e
          : EstadoCerca(sinConexionDesde: e.sinConexionDesde);
    } on Object {
      // Guardado por otra versión de la app o estropeado: como si no hubiera nada.
      return const EstadoCerca();
    }
  }

  /// Pregunta quién hay hasta [Cerca.radio] metros de [yo]. No lanza nada: lo que pasó queda en el estado.
  Future<void> consultar(LatLng yo) async {
    final r = ref;
    final id = r.read(usuarioConPerfilProvider);
    final ciudad = _ciudad(r);
    if (id == null || ciudad == null) return;
    await future;
    bool vale() =>
        r.mounted &&
        r.read(usuarioConPerfilProvider) == id &&
        _ciudad(r) == ciudad;
    if (!vale()) return;
    EstadoCerca nuevo;
    try {
      final transportes = await r
          .read(cercaniaProvider)
          .transportesEnMapa(yo, ciudad, radio: Cerca.radio)
          .timeout(plazo);
      if (!vale()) return;
      final hora = r.read(relojProvider)();
      final antes = state.value?.guardado;
      nuevo = EstadoCerca(
        guardado: antes == null
            ? Cerca(
                transportes: transportes,
                hora: hora,
                ciudad: ciudad,
                desdePunto: yo,
              )
            : antes.con(transportes: transportes, hora: hora, desdePunto: yo),
      );
    } on Exception catch (e) {
      if (!vale()) return;
      final antes = state.value;
      final fallo = Fallo.de(e);
      nuevo = EstadoCerca(
        guardado: antes?.guardado,
        fallo: fallo,
        // Si contesta mal, conexión hay.
        sinConexionDesde: fallo == Fallo.red
            ? antes?.sinConexionDesde ?? r.read(relojProvider)()
            : null,
      );
    }
    _poner(id, nuevo);
  }

  /// Trae las fichas que faltan de los guardados. Aparte de [consultar] a propósito: solo se piden cuando la pantalla las
  /// enseña, y lo que falta suele ser nada. Si falla, se sigue con tipo y distancia.
  Future<void> pedirFichas() async {
    final r = ref;
    final id = r.read(usuarioConPerfilProvider);
    await future;
    if (_pidiendoFichas || id == null || !r.mounted) return;
    final faltan =
        state.value?.guardado?.fichasQueFaltan(r.read(relojProvider)()) ??
        const [];
    if (faltan.isEmpty) return;
    _pidiendoFichas = true;
    try {
      final llegadas = await r
          .read(cercaniaProvider)
          .fichas(faltan)
          .timeout(plazo);
      if (!r.mounted || r.read(usuarioConPerfilProvider) != id) return;
      final e = state.value;
      final guardado = e?.guardado;
      if (e == null || guardado == null) return;
      _poner(
        id,
        EstadoCerca(
          guardado: guardado.conFichas(
            faltan,
            llegadas,
            r.read(relojProvider)(),
          ),
          fallo: e.fallo,
          sinConexionDesde: e.sinConexionDesde,
        ),
      );
    } on Exception {
      // Se piden la próxima vez.
    } finally {
      _pidiendoFichas = false;
    }
  }

  void _poner(String id, EstadoCerca nuevo) {
    state = AsyncData(nuevo);
    unawaited(
      ref.read(copiaLocalProvider).guardar(id, ParteCopia.cerca, nuevo.aMapa()),
    );
  }
}

final cercaProvider = AsyncNotifierProvider<CercaControl, EstadoCerca>(
  CercaControl.new,
  retry: (_, _) => null,
);
