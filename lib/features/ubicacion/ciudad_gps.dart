import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/core/copia_local.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/features/auth/auth_repositorio.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';
import 'package:soliciviajemoto/features/ubicacion/correccion.dart';
import 'package:soliciviajemoto/features/ubicacion/ubicacion.dart';

/// El GPS dice en qué ciudad está: si no es la del perfil, la cambia. Se enseña y sirve para buscar conductores por nombre; quién
/// está cerca lo dice la distancia.
///
/// La ciudad sale del índice del teléfono, sin datos. Solo si no la sabe (en el campo) se pregunta a Nominatim, una vez cada
/// [_cerca] metros. El estado es la última a la que se cambió, para avisar.
class CiudadGps extends Notifier<({String ciudad, DateTime en})?> {
  /// Sin alejarse más que esto, sigue siendo la misma: ni se vuelve a mirar.
  static const _cerca = 3000.0;

  /// Con una precisión peor no se cambia nada.
  static const _precisionMinima = 1000.0;

  /// Tras no poder preguntar, lo que se espera para otra vez.
  static const _descanso = Duration(minutes: 10);

  ({LatLng punto, String ciudad})? _vista;
  DateTime? _fallo;
  bool _preguntando = false;

  @override
  ({String ciudad, DateTime en})? build() {
    ref.watch(usuarioProvider.select((u) => u.value?.id));
    _vista = null;
    _fallo = null;
    return null;
  }

  /// Al acabar, el perfil ya tiene la ciudad de [l] si la sabe el teléfono. Si hay que preguntarla, no se espera por ella:
  /// cambiará cuando conteste. Con [preguntar] en false no se gastan datos.
  Future<void> mirar(LecturaGps l, {bool preguntar = true}) async {
    final usuario = ref.read(perfilProvider).value;
    if (usuario?.ciudad == null || l.error() > _precisionMinima) return;
    final id = usuario!.id;
    final corregido = await ref
        .read(correccionProvider.notifier)
        .puntoPara(id, l.punto, precision: l.precision);
    if (corregido != null || !ref.mounted) return;
    final vista = _vista ??= await _leerVista(id);
    if (!ref.mounted) return;
    if (vista != null && const Distance()(vista.punto, l.punto) < _cerca) {
      return await _poner(id, l.punto, vista.ciudad);
    }
    final geo = ref.read(geocodificadorProvider);
    String? ciudad;
    try {
      ciudad = await geo.ciudadSinRed(l.punto);
    } on Object {
      // Sin el índice, se pregunta.
    }
    if (!ref.mounted) return;
    if (ciudad != null) return await _saber(id, l.punto, ciudad);
    if (preguntar) unawaited(_preguntar(id, l.punto));
  }

  /// Dijo él que está en [punto]: la ciudad de ahí, sin gastar datos, o null si el teléfono no la sabe.
  Future<String?> deMano(LatLng punto) async {
    try {
      return await ref.read(geocodificadorProvider).ciudadSinRed(punto);
    } on Object {
      return null;
    }
  }

  /// El teléfono no sabe de qué ciudad es el [punto] que dijo él: se pregunta. Sin red, otra vez será.
  Future<void> preguntarDeMano(LatLng punto) async {
    final id = ref.read(perfilProvider).value?.id;
    if (id != null) await _preguntar(id, punto, deMano: true);
  }

  Future<void> _preguntar(
    String id,
    LatLng punto, {
    bool deMano = false,
  }) async {
    final ahora = ref.read(relojProvider);
    final fallo = _fallo;
    if (_preguntando ||
        fallo != null && ahora().difference(fallo).abs() < _descanso) {
      return;
    }
    _preguntando = true;
    try {
      final lugar = await ref.read(geocodificadorProvider).inverso(punto);
      if (!ref.mounted) return;
      _fallo = null;
      if (lugar == null) return;
      if (!deMano) return await _saber(id, punto, lugar.ciudad);
      await ref
          .read(correccionProvider.notifier)
          .ponerCiudad(id, punto, lugar.ciudad);
      if (!ref.mounted) return;
      if (ref.read(perfilProvider).value?.ciudad == lugar.ciudad) return;
      ref.read(perfilProvider.notifier).mudarse(punto, lugar.ciudad);
      state = (ciudad: lugar.ciudad, en: ahora());
    } on Exception {
      _fallo = ahora();
    } finally {
      _preguntando = false;
    }
  }

  Future<void> _saber(String id, LatLng punto, String ciudad) async {
    _vista = (punto: punto, ciudad: ciudad);
    unawaited(
      ref.read(copiaLocalProvider).guardar(id, ParteCopia.ciudadVista, {
        'punto': [punto.latitude, punto.longitude],
        'ciudad': ciudad,
      }),
    );
    await _poner(id, punto, ciudad);
  }

  Future<void> _poner(String id, LatLng punto, String ciudad) async {
    bool toca() {
      if (!ref.mounted) return false;
      final perfil = ref.read(perfilProvider).value;
      return perfil?.id == id && perfil?.ciudad != ciudad;
    }

    if (!toca()) return;
    // El punto confirmado era de la otra.
    await ref.read(copiaLocalProvider).quitar(ParteCopia.punto);
    await ref.read(correccionProvider.notifier).borrar();
    if (!toca()) return;
    ref.read(perfilProvider.notifier).mudarse(punto, ciudad);
    state = (ciudad: ciudad, en: ref.read(relojProvider)());
  }

  Future<({LatLng punto, String ciudad})?> _leerVista(String id) async {
    final datos = await ref
        .read(copiaLocalProvider)
        .leer(id, ParteCopia.ciudadVista);
    return switch (datos) {
      {'punto': [final num lat, final num lon], 'ciudad': final String c} => (
        punto: LatLng(lat.toDouble(), lon.toDouble()),
        ciudad: c,
      ),
      _ => null,
    };
  }
}

final ciudadGpsProvider =
    NotifierProvider<CiudadGps, ({String ciudad, DateTime en})?>(CiudadGps.new);
