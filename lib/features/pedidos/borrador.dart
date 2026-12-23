import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/features/cerca/ficha.dart';
import 'package:soliciviajemoto/features/pedidos/formato.dart';
import 'package:soliciviajemoto/features/pedidos/pedido.dart';
import 'package:soliciviajemoto/features/pedidos/pedido_en_curso.dart';
import 'package:soliciviajemoto/features/pedidos/pedidos_repositorio.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';

/// Lo que se escribe en P06. Vive fuera de la pantalla: si falla la red o se sale un momento, no se pierde nada y el
/// reintento va con el mismo id.
class Borrador {
  new({
    required this._repositorio,
    required this._nuevoId,
    required this._ahora,
  });

  final PedidosRepositorio _repositorio;
  final String Function() _nuevoId;
  final DateTime Function() _ahora;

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
  bool _enviado = false;

  bool get hayEnvioSinRespuesta => _sinRespuesta != null;

  /// Al abrir P06: si lo anterior ya se envió, se empieza en blanco.
  void empezar() {
    if (_enviado) _vaciar();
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
    final punto = _enviado && destino == (s.destino ?? '')
        ? destinoPunto
        : null;
    _vaciar();
    referencia = s.referencia ?? '';
    destino = s.destino ?? '';
    destinoPunto = punto;
    final h = s.hora;
    hora = h != null && h.isAfter(_ahora()) ? h : null;
    tipo = s.tipo;
    nota = s.nota ?? '';
    _reemplaza = s.id;
  }

  static String? _texto(String t) => t.trim().isEmpty ? null : t.trim();

  static bool _largo(String t, int max) => t.trim().runes.length > max;

  String? get errorDestino => _texto(destino) == null
      ? 'Escribe a dónde vas: sin eso no te pueden decir un precio.'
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
    try {
      final creado = await _repositorio.pedirViaje(pedido);
      _olvidarEnvio();
      _enviado = true;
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
      if (e.dudoso) {
        _sinRespuesta = pedido;
        _primerIntento ??= _ahora();
        rethrow;
      }
      // El servidor lo rechazó: no existe con ese id.
      _olvidarEnvio();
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
      _reemplaza = null;
      await _cancelarSiExiste(otra.id);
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

/// El borrador del usuario con sesión: al cambiar de cuenta empieza otro.
final borradorProvider = Provider<Borrador>((ref) {
  ref.watch(usuarioConPerfilProvider);
  return Borrador(
    repositorio: ref.watch(pedidosRepositorioProvider),
    nuevoId: ref.watch(nuevoIdProvider),
    ahora: ref.watch(relojProvider),
  );
});
