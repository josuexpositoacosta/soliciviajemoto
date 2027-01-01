/// «Avisarme antes»: solo vive en el teléfono y suena sin internet (`AvisoActividad.kt`).
library;

import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/core/hora_cuba.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/features/actividades/actividad.dart';
import 'package:soliciviajemoto/features/pedidos/formato.dart';

/// Uno puesto. La antelación se queda la que había al ponerlo, aunque control la cambie.
@immutable
class AvisoPuesto {
  const new({
    required this.actividad,
    required this.minutos,
    required this.metros,
  });

  static AvisoPuesto? leer(Object? f) {
    if (f is! Map) return null;
    final a = Actividad.leer(f['actividad']);
    return a == null
        ? null
        : AvisoPuesto(
            actividad: a,
            minutos: f['minutos'] is int ? f['minutos'] as int : 60,
            metros: f['metros'] is int ? f['metros'] as int : null,
          );
  }

  final Actividad actividad;
  final int minutos;

  /// Lo que quedaba del punto desde el que se pidió la lista; null si no se sabe.
  final int? metros;

  DateTime get cuando => actividad.empieza.subtract(Duration(minutes: minutos));

  AvisoPuesto con(Actividad a) =>
      AvisoPuesto(actividad: a, minutos: minutos, metros: metros);

  Map<String, dynamic> get json => {
    'minutos': minutos,
    'metros': ?metros,
    'actividad': {
      'id': actividad.id,
      'nombre': actividad.nombre,
      'sitio': actividad.sitio,
      'lat': actividad.punto.latitude,
      'lon': actividad.punto.longitude,
      'empieza': actividad.empieza.toUtc().toIso8601String(),
      'acaba': actividad.acaba.toUtc().toIso8601String(),
    },
  };
}

/// Lo que hay que alejarse para dudar de si una dejó de salir por eso.
const _seNota = 2000;

/// Los avisos, con la lista recién traída: el de una que cambió de hora se mueve y el de una que ya no está se quita. Solo se
/// decide sobre lo que se sabe: [completa] dice si no quedan páginas por traer y [desde], dónde se pidió.
List<AvisoPuesto> avisosAlDia(
  List<AvisoPuesto> avisos,
  List<Actividad> filas,
  DateTime ahora, {
  required bool completa,
  required LatLng? desde,
}) {
  final salen = <String, AvisoPuesto>{};
  final lejos = desde == null
      ? 0
      : filas.fold(0, (m, f) => math.max(m, f.metrosDesde(desde)));
  for (final aviso in avisos) {
    final a = aviso.actividad;
    if (!a.empieza.isAfter(ahora)) continue;
    final suyas = filas.where((f) => f.id == a.id && f.empieza.isAfter(ahora));
    final misma =
        suyas.where((f) => f.clave == a.clave).firstOrNull ?? suyas.firstOrNull;
    if (misma != null) {
      salen[misma.clave] = aviso.con(misma);
      continue;
    }
    final porTraer =
        !completa &&
        (filas.isEmpty || !a.empieza.isBefore(filas.last.empieza));
    // Se pidió desde más lejos que cuando se puso: puede seguir en pie y no salir solo por eso.
    final metros = desde == null ? null : a.metrosDesde(desde);
    final fuera =
        metros != null &&
        metros > math.max(lejos, aviso.metros ?? 0) + _seNota;
    if (porTraer || fuera) salen[a.clave] = aviso;
  }
  return salen.values.toList();
}

/// Lo que se le da al teléfono. [hasta]: después ya no se dice.
typedef AvisoTelefono = ({
  String clave,
  DateTime cuando,
  DateTime hasta,
  String titulo,
  String texto,
});

AvisoTelefono avisoTelefono(AvisoPuesto aviso, {required bool de24}) {
  final a = aviso.actividad;
  final otroDia =
      enCuba(aviso.cuando).fecha != enCuba(a.empieza).fecha;
  final dia = otroDia
      ? ' ${diaTexto(a.empieza, aviso.cuando).toLowerCase()}'
      : '';
  return (
    clave: a.clave,
    cuando: aviso.cuando,
    hasta: a.empieza,
    titulo: a.nombre,
    texto:
        sinPuntoDoble(
          'Empieza$dia ${aLasTexto(a.empieza, de24: de24)}${a.sitio.isEmpty ? '' : ' en ${a.sitio}'}.',
        ),
  );
}

/// Los pendientes pasan a ser estos; vacío, ninguno. No pide permiso de notificaciones: sin él no salen.
typedef AvisarActividades = Future<void> Function(List<AvisoTelefono> avisos);

final avisarActividadesProvider = Provider<AvisarActividades>(
  (ref) => _avisar('avisar'),
);

/// Lo mismo para la hora de los viajes acordados, aparte: ni se pisan ni se apagan juntos en los ajustes del teléfono.
final avisarViajesProvider = Provider<AvisarActividades>(
  (ref) => _avisar('avisarViajes'),
);

AvisarActividades _avisar(String metodo) =>
  (avisos) async {
    try {
      await const MethodChannel('soliciviajemoto/actividades')
          .invokeMethod<bool>(metodo, [
            for (final a in avisos)
              {
                'clave': a.clave,
                // La alarma salta cuando lo marca el reloj del teléfono, aunque vaya mal.
                'ms': delTelefono(a.cuando).millisecondsSinceEpoch,
                'hasta': delTelefono(a.hasta).millisecondsSinceEpoch,
                'titulo': a.titulo,
                'texto': a.texto,
              },
          ]);
    } on PlatformException catch (e) {
      debugPrint('No se pudieron poner los avisos ($metodo): $e');
    } on MissingPluginException {
      // En un navegador no hay alarmas.
    }
  };
