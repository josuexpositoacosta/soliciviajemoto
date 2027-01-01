import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/core/copia_local.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/features/auth/auth_repositorio.dart';
import 'package:soliciviajemoto/features/cerca/ficha.dart';
import 'package:soliciviajemoto/features/lugares/lugar.dart';
import 'package:soliciviajemoto/features/lugares/mis_lugares.dart';
import 'package:soliciviajemoto/features/pedidos/domicilio.dart';
import 'package:soliciviajemoto/features/pedidos/domicilio_escrito.dart';
import 'package:soliciviajemoto/features/pedidos/domicilio_listas.dart';
import 'package:soliciviajemoto/features/pedidos/formato.dart';
import 'package:soliciviajemoto/features/pedidos/pedido.dart';
import 'package:soliciviajemoto/features/pedidos/pedido_en_curso.dart';
import 'package:soliciviajemoto/features/pedidos/pedidos_repositorio.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';
import 'package:soliciviajemoto/features/ubicacion/correccion.dart';

/// Dónde se recoge, con lo que se sabe del sitio. `de`: de cuándo es.
typedef Recogida = ({
  LatLng punto,
  bool enMapa,
  String? direccion,
  String? ciudad,
  DateTime? de,
});

/// Lo que se escribe en P06. Vive fuera de la pantalla: si falla la red o se sale un momento, no se pierde nada y el
/// reintento va con el mismo id.
///
/// Lo escrito y sin enviar se guarda en el teléfono: tras cambiar algo desde fuera de P06 hay que llamar a [anotar]. La copia
/// se borra al enviarlo, al descartarlo y al salir de la cuenta. Para enseñarlo, [pedidoSinEnviarProvider].
///
/// Mientras se envía ([enviando]) no se puede cambiar ni descartar, aunque se cierre la pantalla: el envío sigue solo.
class Borrador extends ChangeNotifier {
  new({
    required this._repositorio,
    required this._nuevoId,
    required this._ahora,
    this._guardar,
    this._alCrear,
    this._alCerrarAnterior,
    this._alDudar,
  });

  final PedidosRepositorio _repositorio;
  final String Function() _nuevoId;
  final DateTime Function() _ahora;

  /// Escribe la copia del teléfono; con null, la borra.
  final void Function(Map<String, dynamic>? copia)? _guardar;

  /// El envío acabó bien, esté o no la pantalla delante.
  final void Function(Enviado enviado, DestinoViaje destino)? _alCrear;

  /// Se canceló ese pedido para mandar este.
  final void Function(String id)? _alCerrarAnterior;

  /// Una cancelación se quedó sin respuesta: puede haber un pedido abierto que el teléfono no sabe.
  final void Function()? _alDudar;

  /// Mientras se escribe no se guarda a cada letra.
  static const _pausa = Duration(milliseconds: 400);

  /// Lo de otro día ya no sirve: aparecería sin venir a cuento.
  static const _copiaVale = Duration(hours: 24);

  static const maxTexto = 160;
  static const maxNota = 200;

  /// Pasado este rato, un envío sin respuesta puede haber caducado ya en el servidor: se pide de nuevo.
  static const _envioViejo = Duration(minutes: 25);

  LatLng? _recogida;
  LatLng? get recogida => _recogida;
  set recogida(LatLng? punto) {
    _recogida = punto;
    recogidaDe = _ahora();
  }

  /// De cuándo es [recogida]: de cuándo lo dijo él o el GPS. Al cambiarla es ahora.
  DateTime? recogidaDe;

  /// Es de hace horas y pudo irse a otra parte: no se pide sin que diga que sigue ahí ([confirmarRecogida]). Un envío que se
  /// quedó sin respuesta se repite tal cual.
  bool get recogidaPorConfirmar {
    final de = recogidaDe;
    return recogida != null &&
        !hayEnvioSinRespuesta &&
        de != null &&
        _ahora().difference(de).abs() > PuntoConfirmado.vale;
  }

  void confirmarRecogida() => recogidaDe = _ahora();

  /// null si no hay, o si es la de uno que ya se envió.
  Recogida? get recogidaPuesta => switch (_recogida) {
    final punto? when !_enviado => (
      punto: punto,
      enMapa: recogidaEnMapa,
      direccion: direccion,
      ciudad: ciudad,
      de: recogidaDe,
    ),
    _ => null,
  };

  /// La recogida que se vio en el buscador, tal cual.
  void recogerDonde(Recogida r) {
    if (_enviando) return;
    empezar();
    recogida = r.punto;
    recogidaDe = r.de ?? recogidaDe;
    recogidaEnMapa = r.enMapa;
    direccion = r.direccion;
    ciudad = r.ciudad;
  }

  /// En el buscador ya tocó «Pedir precios»: P06 lo manda al abrirse, si no falta nada.
  bool mandarAlAbrir = false;

  String? direccion;

  /// Ciudad de la recogida; si no se sabe, se usa la del perfil.
  String? ciudad;

  /// La recogida se eligió en el mapa: no se cambia sola por la del GPS.
  bool recogidaEnMapa = false;
  String referencia = '';
  String destino = '';
  LatLng? destinoPunto;

  /// Este teléfono no tiene mapa donde señalar el destino: un viaje se pide solo con lo escrito, como hacían las apps de antes.
  bool sinMapa = false;

  /// null = ahora.
  DateTime? hora;

  /// null = cualquiera.
  TipoTransporte? tipo;
  String nota = '';

  /// A quién se le pide primero; null = a todos a la vez.
  Ficha? preferido;

  /// true: lo que se pide es un domicilio, sin hora ni transporte. null: aún no lo ha dicho, y es un viaje.
  bool? pideDomicilio;
  bool get esDomicilio => pideDomicilio ?? false;

  /// Se conserva al pasar a «Viaje», por si vuelve.
  DomicilioEscrito domicilio = DomicilioEscrito();

  String? _id;

  /// El último envío, si se quedó sin respuesta: el servidor pudo guardarlo.
  NuevoPedido? _sinRespuesta;
  DateTime? _primerIntento;

  /// Pedido que este sustituye («Volver a pedir»): si el servidor aún lo tiene abierto, se cancela.
  String? _reemplaza;

  /// «Cambiar el pedido»: el de antes sigue abierto hasta que se envíe este.
  bool _cambiando = false;

  /// No se sabe dónde se recogía el pedido que se repite: el punto será el del GPS.
  bool _revisarRecogida = false;

  /// El que se está enviando ahora mismo.
  NuevoPedido? _enCamino;
  bool _enviando = false;
  Future<Enviado>? _envio;
  bool _enviado = false;

  /// Ya se ha usado: la copia del teléfono, si llega después, no lo pisa.
  bool _tocado = false;

  /// Puede haber algo escrito en el teléfono.
  bool _hayCopia = true;
  bool _soltado = false;
  Timer? _espera;

  bool get hayEnvioSinRespuesta => _sinRespuesta != null;

  /// El envío que se quedó sin respuesta es lo que hay escrito ahora: solo queda repetirlo.
  bool get porRepetir => switch (_sinRespuesta) {
    final p? => recogida != null && _igual(p, _pedido(p.id, p.ciudad)),
    null => false,
  };

  bool get cambiando => _cambiando;

  bool get enviando => _enviando;

  /// El envío en marcha. Quien vuelva a P06 a mitad espera a este mismo.
  Future<Enviado>? get envio => _envio;

  bool get revisarRecogida => _revisarRecogida && !recogidaEnMapa;

  /// Hay algo que merece la pena recordar. Un cambio que no se ha llegado a enviar no cuenta: el pedido abierto sigue ahí.
  bool get sinEnviar =>
      !_enviado &&
      (_enviando ||
          !_cambiando &&
              (hayEnvioSinRespuesta ||
                  esDomicilio && domicilio.algo ||
                  hora != null ||
                  [destino, referencia, nota].any((t) => t.trim().isNotEmpty)));

  /// Además del trayecto hay algo escrito, o un envío sin respuesta: que lo vea antes de mandarlo.
  bool get conMas =>
      !_enviado &&
      (hayEnvioSinRespuesta ||
          hora != null ||
          tipo != null ||
          [referencia, nota].any((t) => t.trim().isNotEmpty));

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
    if (_enviando) return;
    final dudoso = _sinRespuesta?.id;
    if (dudoso != null) {
      unawaited(
        _cancelarSiExiste(dudoso).onError<PedidoFallido>((e, _) {
          // Si existe sigue abierto: que el cliente lo vea.
          if (!_soltado && e.dudoso) _alDudar?.call();
        }),
      );
    }
    _tocado = true;
    _vaciar();
    guardarYa();
  }

  /// El servidor tiene abierto [solicitud]: si es el envío que se quedó sin respuesta, ya no está pendiente.
  void siYaExiste(String? solicitud) {
    if (solicitud == null || _enviando) return;
    if (_sinRespuesta?.id != solicitud) return;
    _vaciar();
    guardarYa();
  }

  /// El pedido que se iba a cambiar ya tiene conductor: el cambio que no llegó a salir sobra.
  void yaTieneViaje(String solicitud) {
    if (_enviando || _reemplaza != solicitud) return;
    _vaciar();
    guardarYa();
  }

  Map<String, dynamic> aCopia() => {
    'guardado': _ahora().millisecondsSinceEpoch,
    'recogida': ?puntoAMapa(recogida),
    'recogida_de': ?recogidaDe?.millisecondsSinceEpoch,
    'en_mapa': recogidaEnMapa,
    'direccion': ?direccion,
    'ciudad': ?ciudad,
    'referencia': referencia,
    'destino': destino,
    'destino_punto': ?puntoAMapa(destinoPunto),
    'hora': ?hora?.toUtc().toIso8601String(),
    'tipo': ?tipo?.name,
    'nota': nota,
    'preferido': ?preferido?.aMapa(),
    'pide_domicilio': ?pideDomicilio,
    if (domicilio.algo) 'domicilio': domicilio.aCopia(),
    'reemplaza': ?_reemplaza,
    'revisar': _revisarRecogida,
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
      recogida = puntoDeMapa(f['recogida']);
      recogidaDe = switch (f['recogida_de']) {
        final int ms => DateTime.fromMillisecondsSinceEpoch(ms),
        _ => guardado,
      };
      recogidaEnMapa = f['en_mapa'] as bool;
      direccion = f['direccion'] as String?;
      ciudad = f['ciudad'] as String?;
      referencia = f['referencia'] as String;
      destino = f['destino'] as String;
      destinoPunto = puntoDeMapa(f['destino_punto']);
      hora = _deHora(f['hora']);
      tipo = _deTipo(f['tipo']);
      nota = f['nota'] as String;
      preferido = switch (f['preferido']) {
        final Map<String, dynamic> p => Ficha.desde(p),
        _ => null,
      };
      pideDomicilio = f['pide_domicilio'] as bool?;
      domicilio = DomicilioEscrito.desde(f['domicilio']);
      _reemplaza = f['reemplaza'] as String?;
      _revisarRecogida = f['revisar'] as bool? ?? false;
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

  static DateTime? _deHora(Object? f) =>
      f == null ? null : DateTime.parse(f as String).toLocal();

  static TipoTransporte? _deTipo(Object? f) =>
      f == null ? null : TipoTransporte.desde(f as String);

  Map<String, dynamic>? _envioAMapa(NuevoPedido? p) => p == null
      ? null
      : {
          'id': p.id,
          'primer_intento': _primerIntento!.millisecondsSinceEpoch,
          'recogida': puntoAMapa(p.recogida),
          'ciudad': p.ciudad,
          'referencia': ?p.referencia,
          'destino': ?p.destino,
          'destino_punto': ?puntoAMapa(p.destinoPunto),
          'hora': ?p.hora?.toUtc().toIso8601String(),
          'tipo': ?p.tipo?.name,
          'nota': ?p.nota,
          'ficha': ?p.ficha,
          'domicilio': ?p.domicilio?.aMapa(),
        };

  static NuevoPedido _envioDe(Map<String, dynamic> f) => NuevoPedido(
    id: f['id'] as String,
    recogida: puntoDeMapa(f['recogida'])!,
    ciudad: f['ciudad'] as String,
    referencia: f['referencia'] as String?,
    destino: f['destino'] as String?,
    destinoPunto: puntoDeMapa(f['destino_punto']),
    hora: _deHora(f['hora']),
    tipo: _deTipo(f['tipo']),
    nota: f['nota'] as String?,
    ficha: f['ficha'] as String?,
    domicilio: Domicilio.leer(f['domicilio']),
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
    pideDomicilio = null;
    domicilio = DomicilioEscrito();
    _reemplaza = null;
    _cambiando = false;
    _revisarRecogida = false;
    mandarAlAbrir = false;
    _enviado = false;
  }

  void _olvidarEnvio() {
    _id = null;
    _sinRespuesta = null;
    _primerIntento = null;
  }

  /// Un destino elegido fuera de P06: en el mapa, en el buscador o en Mis lugares. Lo demás escrito se conserva.
  void irA(String texto, {LatLng? punto}) {
    if (_enviando) return;
    empezar();
    destino = String.fromCharCodes(texto.runes.take(maxTexto));
    destinoPunto = punto;
  }

  /// La recogida, tocada en el mapa del inicio: el GPS no la cambia.
  void recogerEn(LatLng punto, {String? direccion}) {
    if (_enviando) return;
    empezar();
    recogida = punto;
    recogidaEnMapa = true;
    this.direccion = direccion;
    ciudad = null;
  }

  /// «Volver a pedir» lo mismo que [s], con un id nuevo. La solicitud no trae los puntos: van en [puntos], si se saben.
  void volverAPedir(Solicitud s, {PuntosPedido? puntos}) {
    if (_enviando) return;
    _tocado = true;
    _vaciar();
    if (puntos == null) {
      _revisarRecogida = true;
    } else {
      destinoPunto = puntos.destino;
      if (puntos.enMapa) {
        recogida = puntos.recogida;
        recogidaDe = s.caducaEn.subtract(duracionPedido);
        recogidaEnMapa = true;
        direccion = puntos.direccion;
        ciudad = puntos.ciudad;
      }
    }
    referencia = s.referencia ?? '';
    destino = s.destino ?? '';
    final h = s.hora;
    hora = h != null && h.isAfter(_ahora()) ? h : null;
    tipo = s.tipo;
    nota = s.nota ?? '';
    pideDomicilio = s.domicilio != null;
    if (s.domicilio case final d?) domicilio = DomicilioEscrito.de(d);
    _reemplaza = s.id;
  }

  /// «Cambiar el pedido»: otro igual que [s], que sigue abierto hasta que se envíe este. Si ya se intentó enviar un cambio y
  /// no salió, se sigue con él.
  void cambiar(Solicitud s, {PuntosPedido? puntos}) {
    if (_enviando || (_reemplaza == s.id && sinEnviar)) return;
    volverAPedir(s, puntos: puntos);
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

  /// El destino es el mismo punto donde se recoge.
  bool get sinTrayecto => mismoSitio(recogida, destinoPunto);

  /// Lo primero que falta, o null si se puede enviar.
  String? get falta => recogida == null
      ? 'Falta el punto de recogida.'
      : recogidaPorConfirmar
      ? 'Confirma dónde te recogen.'
      : errorDestino ??
            // Lo enviado sin punto por una versión anterior se repite tal cual.
            (destinoPunto == null && !porRepetir && !sinMapa
                ? 'Señala en el mapa a dónde vas.'
                : sinTrayecto && !porRepetir
                ? 'El destino es el mismo punto donde te recogen. Cambia uno.'
                : null) ??
            errorReferencia ??
            errorHora ??
            errorNota;

  /// Lo primero que falta de «qué y a dónde» en un domicilio.
  String? faltaQue(ListasDomicilio listas) => recogida == null
      ? 'Falta dónde se recoge.'
      : recogidaPorConfirmar
      ? 'Confirma dónde se recoge.'
      : _texto(destino) == null
      ? 'Falta dónde se entrega.'
      : destinoPunto == null
      ? 'Señala en el mapa dónde se entrega.'
      : sinTrayecto
      ? 'Se entrega en el mismo punto donde se recoge. Cambia uno.'
      : errorDestino ??
            domicilio.faltaQue(listas) ??
            errorNota ??
            errorReferencia;

  NuevoPedido _pedido(String id, String ciudadPerfil) => NuevoPedido(
    id: id,
    recogida: recogida!,
    ciudad: ciudad ?? ciudadPerfil,
    referencia: _texto(referencia),
    destino: _texto(destino),
    destinoPunto: destinoPunto,
    hora: esDomicilio ? null : hora,
    tipo: esDomicilio ? null : tipo,
    nota: _texto(nota),
    ficha: preferido?.id,
    domicilio: esDomicilio ? domicilio.listo : null,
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
      a.ficha == b.ficha &&
      mapEquals(a.domicilio?.aMapa(), b.domicilio?.aMapa());

  /// Manda el pedido tal como está ahora: lo que cambie después no va. Lanza [PedidoFallido]; tras un fallo de red, volver a
  /// llamar reintenta con el mismo id. Si ya se está enviando, es ese mismo envío.
  Future<Enviado> enviar(String ciudadPerfil) {
    if (_envio case final envio?) return envio;
    _enviando = true;
    _tocado = true;
    // Desde aquí ya no es un cambio del que arrepentirse saliendo: si no sale, queda guardado.
    _cambiando = false;
    return _envio = _enviar(ciudadPerfil).whenComplete(() {
      _enviando = false;
      _envio = null;
      guardarYa();
    });
  }

  Future<Enviado> _enviar(String ciudadPerfil) async {
    final elegido = preferido;
    final puntos = (
      recogida: recogida!,
      enMapa: recogidaEnMapa,
      direccion: direccion,
      ciudad: ciudad,
      destino: destinoPunto,
    );
    final viaje = DestinoViaje(
      texto: destino.trim(),
      punto: destinoPunto,
      tipo: tipo,
    );
    var pedido = _pedido(_id ??= _nuevoId(), ciudadPerfil);
    guardarYa();
    final anterior = _sinRespuesta;
    if (anterior != null) {
      final viejo = _ahora().difference(_primerIntento!) > _envioViejo;
      if (viejo || !_igual(anterior, pedido)) {
        // Cambió lo escrito y quizá el servidor guardó lo de antes: con el mismo id devolvería lo viejo.
        await _cancelarSiExiste(anterior.id);
        _olvidarEnvio();
        pedido = pedido.conId(_nuevoId());
      }
    }
    final enviado = await _crear(pedido, elegido, puntos);
    if (!_soltado) _alCrear?.call(enviado, viaje);
    return enviado;
  }

  Future<Enviado> _crear(
    NuevoPedido pedido,
    Ficha? elegido,
    PuntosPedido puntos,
  ) async {
    // Se salió de la cuenta a mitad: no se pide nada con la siguiente.
    if (_soltado) {
      throw const PedidoFallido(MotivoFallo.sinSesion, 'Vuelve a entrar.');
    }
    final reintento = _sinRespuesta != null;
    _id = pedido.id;
    _primerIntento ??= _ahora();
    _enCamino = pedido;
    guardarYa();
    final PedidoFallido rechazo;
    try {
      final creado = await _repositorio.pedirViaje(pedido);
      _enCamino = null;
      _olvidarEnvio();
      _enviado = true;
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
            domicilio: pedido.domicilio,
          ),
          caduca: reintento ? creado.caducaEn : _ahora().add(duracionPedido),
          conductoresCerca: creado.conductoresCerca,
          puntos: puntos,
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
      rechazo = e;
    }
    // Con el tope de viajes acordados no hay ninguno abierto que buscar.
    if (rechazo.campo == topeAcordados) throw rechazo;
    final otra = (await _repositorio.solicitudesEnCurso())
        .where((s) => s.estado == EstadoSolicitud.abierta)
        .firstOrNull;
    if (otra == null) throw rechazo;
    if (otra.id != _reemplaza) {
      return (
        enCurso: EnCurso(solicitud: otra, caduca: otra.caducaEn),
        yaHabia: true,
      );
    }
    // El que se cambia, o uno que para el teléfono ya había caducado.
    try {
      await _cancelarSiExiste(otra.id);
    } on PedidoFallido catch (e) {
      if (!_soltado && e.dudoso) _alDudar?.call();
      rethrow;
    }
    _reemplaza = null;
    if (!_soltado) _alCerrarAnterior?.call(otra.id);
    return await _crear(pedido, elegido, puntos);
  }

  Future<void> _cancelarSiExiste(String id) async {
    try {
      await _repositorio.cancelarSolicitud(id);
    } on PedidoFallido catch (e) {
      if (!e.cambioDeEstado) rethrow;
    }
  }
}

/// Cómo acabó un envío. `yaHabia`: el cliente ya tenía otro abierto y es ese.
typedef Enviado = ({EnCurso enCurso, bool yaHabia});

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
    alCrear: (enviado, destino) {
      if (!ref.mounted) return;
      ref.read(pedidoEnCursoProvider.notifier).poner(enviado.enCurso);
      // La casa de quien recibe no es un destino suyo.
      if (enviado.yaHabia || enviado.enCurso.solicitud.domicilio != null) {
        return;
      }
      unawaited(ref.read(misLugaresProvider.notifier).usado(destino));
    },
    alCerrarAnterior: (id) {
      if (!ref.mounted) return;
      ref.read(pedidoEnCursoProvider.notifier).quitar(id);
    },
    alDudar: () {
      if (!ref.mounted) return;
      ref.read(pedidoEnCursoProvider.notifier).comprobarAlVolverLaRed();
    },
  );
  ref
    ..onDispose(b.dispose)
    ..listen(todoEnCursoProvider, (_, todo) {
      for (final e in todo) {
        b.siYaExiste(e.solicitud.id);
        if (e.asignada) b.yaTieneViaje(e.solicitud.id);
      }
    });
  if (usuario != null) {
    unawaited(
      copia.leer(usuario, ParteCopia.borrador).then((datos) {
        if (datos == null || !ref.mounted) return;
        b.recuperar(datos);
        for (final e in ref.read(todoEnCursoProvider)) {
          b.siYaExiste(e.solicitud.id);
        }
      }),
    );
  }
  return b;
});

/// Lo que el inicio enseña de un pedido a medias. `dudoso`: se intentó enviar y no se sabe si llegó.
/// `enviando`: se está enviando ahora mismo, aunque se cerrara la pantalla.
typedef PedidoSinEnviar = ({
  String? destino,
  DateTime? hora,
  String? para,
  bool dudoso,
  bool enviando,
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
      hora: b.esDomicilio ? null : b.hora,
      para: preferido == null ? null : primerNombre(preferido.nombre),
      dudoso: b.hayEnvioSinRespuesta,
      enviando: b.enviando,
    );
  }
}

final pedidoSinEnviarProvider =
    NotifierProvider<PedidoSinEnviarControl, PedidoSinEnviar?>(
      PedidoSinEnviarControl.new,
    );
