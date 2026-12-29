/// Los avisos de la ayuda entre conductores con la app escondida: qué dice la notificación, cuándo sale y cuándo se quita.
/// Kotlin solo la pinta.
library;

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/core/router/rutas.dart';
import 'package:soliciviajemoto/features/auxilio/auxilio.dart';
import 'package:soliciviajemoto/features/auxilio/auxilio_control.dart';
import 'package:soliciviajemoto/features/inicio/compartir_posicion.dart';
import 'package:soliciviajemoto/features/inicio/ritmo_envio.dart';
import 'package:soliciviajemoto/features/inicio/servicio_turno.dart';
import 'package:soliciviajemoto/features/pedidos/formato.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';

/// La de otro a la que puede ir. Lo mismo que mira el servidor: disponible, quiere ayudar y sin un viaje de ahora, que manda.
Auxilio? ayudaCerca(
  AuxilioEstado e,
  Perfil? perfil,
  List<DateTime> recogidas,
  DateTime ahora,
) {
  final puede =
      (perfil?.disponible ?? false) &&
      quiereAyudar(e, perfil) &&
      !recogidas.any(
        (r) =>
            r.isAfter(ahora.subtract(const Duration(hours: 12))) &&
            r.isBefore(ahora.add(Cadencia.margenRecogida)),
      );
  return puede ? e.cerca : null;
}

/// Para las pantallas.
final ayudaCercaProvider = Provider<Auxilio?>(
  (ref) => ayudaCerca(
    ref.watch(auxilioProvider),
    ref.watch(perfilProvider).value,
    ref.watch(recogidasProvider),
    ref.read(relojProvider)(),
  ),
);

/// «Ponche a 1,2 km».
String queYDonde(Auxilio f) => switch (f.metros) {
  final m? => '${f.tipo} ${distanciaTexto(m)}',
  null => f.tipo,
};

/// Lo que merece una notificación ahora mismo; null si nada. Nunca lleva la nota: la escribe una persona y puede traer un
/// teléfono o una dirección.
AvisoAyuda? avisoAyuda(AuxilioEstado e, {required Auxilio? cerca}) {
  if (cerca != null) {
    return (
      clave: cerca.id,
      titulo: queYDonde(cerca),
      texto:
          'Un conductor necesita ayuda${cerca.pago ? ' y paga, a acordar' : ''}. Toca para ver si puedes ir.',
    );
  }
  final f = e.actual;
  if (f == null) return null;
  final otro = f.con == null ? null : primerNombre(f.con!.nombre);
  final textos = switch ((f.soy, f.estado)) {
    (SoyAuxilio.pide, EstadoAuxilio.enCamino) when otro == null => (
      'Nadie va ya a ayudarte',
      'Toca para pedir otra vez.',
    ),
    (SoyAuxilio.pide, EstadoAuxilio.enCamino) when f.llegadaEn != null => (
      '$otro ya llegó',
      'Dice que está donde pediste la ayuda.',
    ),
    (SoyAuxilio.pide, EstadoAuxilio.enCamino) => (
      '$otro va a ayudarte',
      'Toca para ver por dónde viene.',
    ),
    (SoyAuxilio.pide, EstadoAuxilio.buscando) when e.seFue != null => (
      '${primerNombre(e.seFue!)} ya no puede ir',
      'Avisamos otra vez a los demás.',
    ),
    // Que no siga viajando para nada. Al llegar ya se lo dicen en persona.
    (
      SoyAuxilio.ayuda,
      EstadoAuxilio.cancelado || EstadoAuxilio.terminado,
    )
        when f.llegadaEn == null =>
      (
        '${otro ?? 'El conductor'} ya no necesita ayuda',
        'Se cerró su aviso. No hace falta que vayas.',
      ),
    _ => null,
  };
  if (textos == null) return null;
  final (titulo, texto) = textos;
  return (clave: '${f.id} $titulo', titulo: titulo, texto: texto);
}

/// Pone y quita la notificación. Su estado cuenta las veces que la tocaron: `SoliciViajeMotoApp` abre lo que toque.
///
/// Escucha en vez de recalcular, como [CompartirPosicion]: en segundo plano no hay pantallas que pidan el valor nuevo.
class AvisosAyuda extends Notifier<int> {
  /// Lo último de lo que se avisó o que se vio en la app.
  String? _clave;

  /// Las que ya se ofrecieron: si se va y vuelve, no suena otra vez.
  final _ofrecidas = <String>{};
  bool _puesta = false;

  @override
  int build() {
    final toques = ref.read(servicioTurnoProvider).sucesos.listen((s) {
      if (s == SucesoTurno.ayuda) state++;
    });
    final ciclo = AppLifecycleListener(onResume: _quitar);
    ref
      ..listen(auxilioProvider, (_, _) => _mirar())
      ..listen(perfilProvider, (_, _) => _mirar())
      ..listen(recogidasProvider, (_, _) => _mirar())
      ..onDispose(() {
        unawaited(toques.cancel());
        ciclo.dispose();
      });
    return 0;
  }

  Auxilio? get _cerca => ayudaCerca(
    ref.read(auxilioProvider),
    ref.read(perfilProvider).value,
    ref.read(recogidasProvider),
    ref.read(relojProvider)(),
  );

  void _quitar() {
    if (!_puesta) return;
    _puesta = false;
    unawaited(ref.read(servicioTurnoProvider).ayuda(null));
  }

  void _mirar() {
    final cerca = _cerca;
    final aviso = avisoAyuda(ref.read(auxilioProvider), cerca: cerca);
    if (aviso?.clave == _clave) return;
    _clave = aviso?.clave;
    if (aviso == null) return _quitar();
    final nueva = cerca == null || _ofrecidas.add(cerca.id);
    if (appALaVista) {
      _quitar();
      if (cerca != null && nueva) HapticFeedback.vibrate().ignore();
    } else if (nueva || _puesta) {
      _puesta = true;
      unawaited(ref.read(servicioTurnoProvider).ayuda(aviso, suena: nueva));
    }
  }

  /// A dónde lleva tocarla; null si lo que decía ya pasó.
  String? get destino => _cerca != null
      ? Rutas.ayudar
      : ref.read(auxilioProvider).hay
      ? Rutas.ayuda
      : null;
}

final avisosAyudaProvider = NotifierProvider<AvisosAyuda, int>(AvisosAyuda.new);
