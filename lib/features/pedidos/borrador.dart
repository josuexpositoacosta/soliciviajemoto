import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/core/copia_local.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/features/auth/auth_repositorio.dart';
import 'package:soliciviajemoto/features/cerca/ficha.dart';
import 'package:soliciviajemoto/features/pedidos/formato.dart';
import 'package:soliciviajemoto/features/pedidos/pedido.dart';
import 'package:soliciviajemoto/features/pedidos/pedido_en_curso.dart';
import 'package:soliciviajemoto/features/pedidos/pedidos_repositorio.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';

/// Lo que se escribe en P06. Vive fuera de la pantalla: si falla la red o se sale un momento, no se pierde nada y el
/// reintento va con el mismo id.
///
/// Lo escrito y sin enviar se guarda en el teléfono: tras cambiar algo desde fuera de P06 hay que llamar a [anotar]. La copia
/// se borra al enviarlo, al descartarlo y al salir de la cuenta. Para enseñarlo, [pedidoSinEnviarProvider].
class Borrador extends ChangeNotifier {
  new({
    required this._repositorio,
    required this._nuevoId,
    required this._ahora,
    this._guardar,
  });

  final PedidosRepositorio _repositorio;
  final String Function() _nuevoId;
  final DateTime Function() _ahora;

  /// Escribe la copia del teléfono; con null, la borra.
  final void Function(Map<String, dynamic>? copia)? _guardar;

  /// Mientras se escribe no se guarda a cada letra.
  static const _pausa = Duration(milliseconds: 400);

  /// Lo de otro día ya no sirve: aparecería sin venir a cuento.
  static const _copiaVale = Duration(hours: 24);

  static const maxTexto = 160;
  static const maxNota = 200;

  /// Pasado este rato, un envío sin respuesta puede haber caducado ya en el servidor: se pide de nuevo.
  static const _envioViejo = Duration(minutes: 25);

  LatLng? recogida;
  String? direccion;

  /// Ciudad de la recogida; si no se sabe, se usa la del perfil.
  String? ciudad;

  /// La recogida se eligió en el mapa: no se cambia sola por la del GPS.
  bool recogidaEnMapa = false;
  String referencia = '';
  String destino = '';
  LatLng? destinoPunto;

  /// null = ahora.
  DateTime? hora;

  /// null = cualquiera.
  TipoTransporte? tipo;
  String nota = '';

  /// A quién se le pide primero; null = a todos a la vez.
  Ficha? preferido;

  String? _id;

  /// El último envío, si se quedó sin respuesta: el servidor pudo guardarlo.
  NuevoPedido? _sinRespuesta;
  DateTime? _primerIntento;

  /// Pedido que este sustituye («Volver a pedir»): si el servidor aún lo tiene abierto, se cancela.
  String? _reemplaza;

  /// «Cambiar el pedido»: el de antes sigue abierto hasta que se envíe este.
  bool _cambiando = false;
  String? _cerrado;

  /// El que se está enviando ahora mismo.
  NuevoPedido? _enCamino;
  bool _enviado = false;
  String? _enviadoId;

  /// Ya se ha usado: la copia del teléfono, si llega después, no lo pisa.
  bool _tocado = false;

  /// Puede haber algo escrito en el teléfono.
  bool _hayCopia = true;
  bool _soltado = false;
  Timer? _espera;

  bool get hayEnvioSinRespuesta => _sinRespuesta != null;

  bool get cambiando => _cambiando;

  /// El pedido abierto que se canceló para enviar este, aunque este después no saliera.
  String? get cerrado => _cerrado;

  /// Hay algo que merece la pena recordar. Cambiar un pedido abierto no cuenta: ese pedido sigue ahí.
  bool get sinEnviar =>
      !_enviado &&
      !_cambiando &&
      (hayEnvioSinRespuesta ||
          hora != null ||
          [destino, referencia, nota].any((t) => t.trim().isNotEmpty));

  /// Al abrir P06: si lo anterior ya se envió, se empieza en blanco.
  void empezar() {
    _tocado = true;
    if (_enviado) _vaciar();
  }

  /// Cambió algo: se guarda en el teléfono al dejar de escribir, y se avisa a quien lo enseña.
  void anotar() {
    _tocado = true;
    _espera?.cancel();
    if (_soltado) return;
    _espera = Timer(_pausa, guardarYa);
    _avisar();
  }

  /// Sin esperar: al cerrar la pantalla o al enviar.
  void guardarYa() {
    _espera?.cancel();
    if (_soltado) return;
    if (sinEnviar) {
      _hayCopia = true;
      _guardar?.call(aCopia());
    } else if (_hayCopia) {
      _hayCopia = false;
      _guardar?.call(null);
    }
    _avisar();
  }

  /// Después: puede llamarse mientras se está dibujando.
  void _avisar() => scheduleMicrotask(() {
    if (!_soltado) notifyListeners();
  });

  /// El usuario no lo quiere. Si se quedó un envío sin respuesta, se intenta cancelar: el servidor pudo guardarlo.
  void descartar() {
    final dudoso = _sinRespuesta?.id;
    if (dudoso != null) {
      unawaited(
        _cancelarSiExiste(dudoso).onError<PedidoFallido>((_, _) {
          // Sin red: si existe, saldrá como pedido abierto.
        }),
      );
    }
    _tocado = true;
    _vaciar();
    guardarYa();
  }

  /// El servidor tiene abierto [solicitud]: si es el envío que se quedó sin respuesta, ya no está pendiente.
  void siYaExiste(String? solicitud) {
    if (solicitud == null || _enCamino != null) return;
    if (_sinRespuesta?.id != solicitud) return;
    _vaciar();
    guardarYa();
  }

  Map<String, dynamic> aCopia() => {
    'guardado': _ahora().millisecondsSinceEpoch,
    'recogida': ?_aMapa(recogida),
    'en_mapa': recogidaEnMapa,
    'direccion': ?direccion,
    'ciudad': ?ciudad,
    'referencia': referencia,
    'destino': destino,
    'destino_punto': ?_aMapa(destinoPunto),
    'hora': ?hora?.toUtc().toIso8601String(),
    'tipo': ?tipo?.name,
    'nota': nota,
    'preferido': ?preferido?.aMapa(),
    // Si la app se cierra a mitad del envío, al volver se reintenta con el mismo id: nunca salen dos.
    'envio': ?_envioAMapa(_enCamino ?? _sinRespuesta),
  };

  /// Lo que había al cerrar la app. No hace nada si ya se empezó otro.
  void recuperar(Map<String, dynamic> f) {
    if (_tocado || _soltado) return;
    _hayCopia = true;
    final guardado = DateTime.fromMillisecondsSinceEpoch(f['guardado'] as int);
    if (_ahora().difference(guardado).abs() > _copiaVale) return guardarYa();
    try {
      recogida = _dePunto(f['recogida']);
      recogidaEnMapa = f['en_mapa'] as bool;
      direccion = f['direccion'] as String?;
      ciudad = f['ciudad'] as String?;
      referencia = f['referencia'] as String;
      destino = f['destino'] as String;
      destinoPunto = _dePunto(f['destino_punto']);
      hora = _deHora(f['hora']);
      tipo = _deTipo(f['tipo']);
      nota = f['nota'] as String;
      preferido = switch (f['preferido']) {
        final Map<String, dynamic> p => Ficha.desde(p),
        _ => null,
      };
      if (f['envio'] case final Map<String, dynamic> e) {
        _sinRespuesta = _envioDe(e);
        _id = _sinRespuesta!.id;
        _primerIntento = DateTime.fromMillisecondsSinceEpoch(
          e['primer_intento'] as int,
        );
      }
    } on Object {
      // Guardado por otra versión de la app.
      _vaciar();
      return guardarYa();
    }
    _avisar();
  }

  static Map<String, dynamic>? _aMapa(LatLng? p) =>
      p == null ? null : {'lat': p.latitude, 'lon': p.longitude};

  static LatLng? _dePunto(Object? f) => switch (f) {
    final Map<String, dynamic> p => LatLng(
      (p['lat'] as num).toDouble(),
      (p['lon'] as num).toDouble(),
    ),
    _ => null,
  };

  static DateTime? _deHora(Object? f) =>
      f == null ? null : DateTime.parse(f as String).toLocal();

  static TipoTransporte? _deTipo(Object? f) =>
      f == null ? null : TipoTransporte.desde(f as String);

  Map<String, dynamic>? _envioAMapa(NuevoPedido? p) => p == null
      ? null
      : {
          'id': p.id,
          'primer_intento': _primerIntento!.millisecondsSinceEpoch,
          'recogida': _aMapa(p.recogida),
          'ciudad': p.ciudad,
          'referencia': ?p.referencia,
          'destino': ?p.destino,
          'destino_punto': ?_aMapa(p.destinoPunto),
          'hora': ?p.hora?.toUtc().toIso8601String(),
          'tipo': ?p.tipo?.name,
          'nota': ?p.nota,
          'ficha': ?p.ficha,
        };

  static NuevoPedido _envioDe(Map<String, dynamic> f) => NuevoPedido(
    id: f['id'] as String,
    recogida: _dePunto(f['recogida'])!,
    ciudad: f['ciudad'] as String,
    referencia: f['referencia'] as String?,
    destino: f['destino'] as String?,
    destinoPunto: _dePunto(f['destino_punto']),
    hora: _deHora(f['hora']),
    tipo: _deTipo(f['tipo']),
    nota: f['nota'] as String?,
    ficha: f['ficha'] as String?,
  );

  @override
  void dispose() {
    _soltado = true;
    _espera?.cancel();
    super.dispose();
  }

  void _vaciar() {
    _olvidarEnvio();
    recogida = null;
    direccion = null;
    ciudad = null;
    recogidaEnMapa = false;
    referencia = '';
    destino = '';
    destinoPunto = null;
    hora = null;
    tipo = null;
    nota = '';
    preferido = null;
    _reemplaza = null;
    _cambiando = false;
    _cerrado = null;
    _enviado = false;
  }

  void _olvidarEnvio() {
    _id = null;
    _sinRespuesta = null;
    _primerIntento = null;
  }

  /// Un destino elegido fuera de P06: en el mapa, en el buscador o en Mis lugares. Lo demás escrito se conserva.
  void irA(String texto, {LatLng? punto}) {
    empezar();
    destino = String.fromCharCodes(texto.runes.take(maxTexto));
    destinoPunto = punto;
  }

  /// La recogida, tocada en el mapa del inicio: el GPS no la cambia.
  void recogerEn(LatLng punto, {String? direccion}) {
    empezar();
    recogida = punto;
    recogidaEnMapa = true;
    this.direccion = direccion;
    ciudad = null;
  }

  /// «Volver a pedir» lo mismo que [s], con un id nuevo.
  void volverAPedir(Solicitud s) {
    // Los puntos no vienen en la solicitud: solo se saben si fue lo último que se envió desde aquí.
    final mismo = _enviado && _enviadoId == s.id;
    final punto = mismo ? destinoPunto : null;
    final (r, d, c) = (recogida, direccion, ciudad);
    final enMapa = mismo && recogidaEnMapa;
    _tocado = true;
    _vaciar();
    if (enMapa) {
      recogida = r;
      recogidaEnMapa = true;
      direccion = d;
      ciudad = c;
    }
    referencia = s.referencia ?? '';
    destino = s.destino ?? '';
    destinoPunto = punto;
    final h = s.hora;
    hora = h != null && h.isAfter(_ahora()) ? h : null;
    tipo = s.tipo;
    nota = s.nota ?? '';
    _reemplaza = s.id;
  }

  /// «Cambiar el pedido»: otro igual que [s], que sigue abierto hasta que se envíe este.
  void cambiar(Solicitud s) {
    volverAPedir(s);
    _cambiando = true;
  }

  static String? _texto(String t) => t.trim().isEmpty ? null : t.trim();

  static bool _largo(String t, int max) => t.trim().runes.length > max;

  String? get errorDestino => _texto(destino) == null
      ? 'Di a dónde vas: sin eso no te pueden decir un precio.'
      : _largo(destino, maxTexto)
      ? 'Como mucho $maxTexto letras.'
      : null;

  String? get errorReferencia =>
      _largo(referencia, maxTexto) ? 'Como mucho $maxTexto letras.' : null;

  String? get errorNota =>
      _largo(nota, maxNota) ? 'Como mucho $maxNota letras.' : null;

  String? get errorHora {
    final h = hora;
    if (h == null) return null;
    final ahora = _ahora();
    return h.isBefore(ahora)
        ? 'Esa hora ya pasó: elige otra o pide para ahora.'
        : h.isAfter(ahora.add(const Duration(days: 7)))
        ? 'Como mucho para dentro de 7 días.'
        : null;
  }

  /// Lo primero que falta, o null si se puede enviar.
  String? get falta => recogida == null
      ? 'Falta el punto de recogida.'
      : errorDestino ?? errorReferencia ?? errorHora ?? errorNota;

  NuevoPedido _pedido(String id, String ciudadPerfil) => NuevoPedido(
    id: id,
    recogida: recogida!,
    ciudad: ciudad ?? ciudadPerfil,
    referencia: _texto(referencia),
    destino: _texto(destino),
    destinoPunto: destinoPunto,
    hora: hora,
    tipo: tipo,
    nota: _texto(nota),
    ficha: preferido?.id,
  );

  /// La ciudad no cuenta: puede llegar después, y es la del mismo punto.
  static bool _igual(NuevoPedido a, NuevoPedido b) =>
      a.recogida == b.recogida &&
      a.referencia == b.referencia &&
      a.destino == b.destino &&
      a.destinoPunto == b.destinoPunto &&
      a.hora == b.hora &&
      a.tipo == b.tipo &&
      a.nota == b.nota &&
      a.ficha == b.ficha;

  /// Manda el pedido. `yaHabia` = el cliente ya tenía otro abierto y se devuelve ese. Lanza [PedidoFallido]; tras un
  /// fallo de red, volver a llamar reintenta con el mismo id.
  Future<({EnCurso enCurso, bool yaHabia})> enviar(String ciudadPerfil) async {
    final anterior = _sinRespuesta;
    if (anterior != null) {
      final viejo = _ahora().difference(_primerIntento!) > _envioViejo;
      if (viejo || !_igual(anterior, _pedido(anterior.id, ciudadPerfil))) {
        // Cambió lo escrito y quizá el servidor guardó lo de antes: con el mismo id devolvería lo viejo.
        await _cancelarSiExiste(anterior.id);
        _olvidarEnvio();
      }
    }
    final pedido = _pedido(_id ??= _nuevoId(), ciudadPerfil);
    final elegido = preferido;
    final reintento = _sinRespuesta != null;
    _primerIntento ??= _ahora();
    _enCamino = pedido;
    guardarYa();
    try {
      final creado = await _repositorio.pedirViaje(pedido);
      _enCamino = null;
      _olvidarEnvio();
      _enviado = true;
      _enviadoId = pedido.id;
      _cambiando = false;
      guardarYa();
      return (
        enCurso: EnCurso(
          solicitud: Solicitud(
            id: creado.id,
            estado: EstadoSolicitud.abierta,
            caducaEn: creado.caducaEn,
            referencia: pedido.referencia,
            destino: pedido.destino,
            hora: pedido.hora,
            tipo: pedido.tipo,
            nota: pedido.nota,
          ),
          caduca: reintento ? creado.caducaEn : _ahora().add(duracionPedido),
          conductoresCerca: creado.conductoresCerca,
          preferente: elegido == null
              ? null
              : Preferente(
                  nombre: primerNombre(elegido.nombre),
                  // Como lo que tarda en caducar: recién pedido se cuenta con el reloj del teléfono.
                  hasta: creado.preferenteHasta == null || reintento
                      ? creado.preferenteHasta
                      : _ahora().add(Preferente.ventaja),
                ),
        ),
        yaHabia: false,
      );
    } on PedidoFallido catch (e) {
      _enCamino = null;
      if (e.dudoso) {
        _sinRespuesta = pedido;
        guardarYa();
        rethrow;
      }
      // El servidor lo rechazó: no existe con ese id.
      _olvidarEnvio();
      guardarYa();
      if (e.motivo != MotivoFallo.yaNoSePuede) rethrow;
      final otra = await _repositorio.solicitudEnCurso();
      if (otra == null || otra.estado != EstadoSolicitud.abierta) rethrow;
      if (otra.id != _reemplaza) {
        return (
          enCurso: EnCurso(solicitud: otra, caduca: otra.caducaEn),
          yaHabia: true,
        );
      }
      // Para el teléfono ya había caducado, pero el servidor aún la tenía abierta.
      await _cancelarSiExiste(otra.id);
      _reemplaza = null;
      _cambiando = false;
      _cerrado = otra.id;
      return await enviar(ciudadPerfil);
    }
  }

  Future<void> _cancelarSiExiste(String id) async {
    try {
      await _repositorio.cancelarSolicitud(id);
    } on PedidoFallido catch (e) {
      if (!e.cambioDeEstado) rethrow;
    }
  }
}

/// El borrador del usuario con sesión: al cambiar de cuenta empieza otro. Al leerlo por primera vez recupera lo que quedó
/// guardado en el teléfono.
final borradorProvider = Provider<Borrador>((ref) {
  final usuario = ref.watch(usuarioConPerfilProvider);
  final copia = ref.watch(copiaLocalProvider);
  final b = Borrador(
    repositorio: ref.watch(pedidosRepositorioProvider),
    nuevoId: ref.watch(nuevoIdProvider),
    ahora: ref.watch(relojProvider),
    guardar: (datos) {
      // Al salir de la cuenta la copia ya se borró: no se vuelve a escribir.
      if (usuario == null ||
          !ref.mounted ||
          ref.read(usuarioProvider).value?.id != usuario) {
        return;
      }
      unawaited(
        datos == null
            ? copia.quitar(ParteCopia.borrador)
            : copia.guardar(usuario, ParteCopia.borrador, datos),
      );
    },
  );
  ref
    ..onDispose(b.dispose)
    ..listen(
      pedidoEnCursoProvider.select((e) => e.value?.solicitud.id),
      (_, id) => b.siYaExiste(id),
    );
  if (usuario != null) {
    unawaited(
      copia.leer(usuario, ParteCopia.borrador).then((datos) {
        if (datos == null || !ref.mounted) return;
        b
          ..recuperar(datos)
          ..siYaExiste(ref.read(pedidoEnCursoProvider).value?.solicitud.id);
      }),
    );
  }
  return b;
});

/// Lo que el inicio enseña de un pedido a medias. `dudoso`: se intentó enviar y no se sabe si llegó.
typedef PedidoSinEnviar = ({
  String? destino,
  DateTime? hora,
  String? para,
  bool dudoso,
});

/// «Pedido sin enviar»: null si no hay nada a medias, o si ya hay un pedido abierto. «Seguir» es [abrirPedido] y la X,
/// [Borrador.descartar].
class PedidoSinEnviarControl extends Notifier<PedidoSinEnviar?> {
  @override
  PedidoSinEnviar? build() {
    final b = ref.watch(borradorProvider);
    final abierta = ref.watch(
      pedidoEnCursoProvider.select((e) => e.value?.abierta ?? false),
    );
    void mirar() => state = abierta ? null : _de(b);
    b.addListener(mirar);
    ref.onDispose(() => b.removeListener(mirar));
    return abierta ? null : _de(b);
  }

  static PedidoSinEnviar? _de(Borrador b) {
    if (!b.sinEnviar) return null;
    final destino = b.destino.trim();
    final preferido = b.preferido;
    return (
      destino: destino.isEmpty ? null : destino,
      hora: b.hora,
      para: preferido == null ? null : primerNombre(preferido.nombre),
      dudoso: b.hayEnvioSinRespuesta,
    );
  }
}

final pedidoSinEnviarProvider =
    NotifierProvider<PedidoSinEnviarControl, PedidoSinEnviar?>(
      PedidoSinEnviarControl.new,
    );
