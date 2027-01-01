import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/core/ayuda/boton_ayuda.dart';
import 'package:soliciviajemoto/core/ayuda/pasos.dart';
import 'package:soliciviajemoto/core/copia_local.dart';
import 'package:soliciviajemoto/core/fallos.dart';
import 'package:soliciviajemoto/core/red/aviso_red.dart';
import 'package:soliciviajemoto/core/hora_cuba.dart';
import 'package:soliciviajemoto/core/mapa/archivo_mapa.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/core/router/rutas.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/cabecera.dart';
import 'package:soliciviajemoto/core/ui/fila.dart' show MensajeCentrado;
import 'package:soliciviajemoto/core/ui/iconos.dart';
import 'package:soliciviajemoto/core/ui/mapa_con_hoja.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/features/cerca/cerca_control.dart';
import 'package:soliciviajemoto/features/cerca/ficha.dart';
import 'package:soliciviajemoto/features/conductores/mis_conductores.dart';
import 'package:soliciviajemoto/features/conductores/mis_conductores_vista.dart';
import 'package:soliciviajemoto/features/funciones/funciones.dart';
import 'package:soliciviajemoto/features/inicio/resumen_cerca.dart'
    show puntoHace;
import 'package:soliciviajemoto/features/lugares/buscar_lugar_pantalla.dart';
import 'package:soliciviajemoto/features/lugares/lugar.dart'
    show buscadorLugaresProvider;
import 'package:soliciviajemoto/features/lugares/mis_lugares.dart';
import 'package:soliciviajemoto/features/lugares/pedir_a.dart'
    show lecturaReciente;
import 'package:soliciviajemoto/features/lugares/sitio.dart';
import 'package:soliciviajemoto/features/pedidos/borrador.dart';
import 'package:soliciviajemoto/features/pedidos/domicilio.dart';
import 'package:soliciviajemoto/features/pedidos/domicilio_listas.dart';
import 'package:soliciviajemoto/features/pedidos/elegir_punto_pantalla.dart';
import 'package:soliciviajemoto/features/pedidos/formato.dart';
import 'package:soliciviajemoto/features/pedidos/pedidos_repositorio.dart';
import 'package:soliciviajemoto/features/pedidos/pedir_domicilio.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedir.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_viaje.dart'
    show MapaViaje, marcadorDestino, marcadorRecogida;
import 'package:soliciviajemoto/features/pedidos/viajes_acordados.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';
import 'package:soliciviajemoto/features/rutas/camino.dart';
import 'package:soliciviajemoto/features/rutas/rutas.dart'
    show MarchaDeTransporte, rutasProvider;
import 'package:soliciviajemoto/features/ubicacion/bajo_techo.dart';
import 'package:soliciviajemoto/features/ubicacion/busqueda_gps.dart';
import 'package:soliciviajemoto/features/ubicacion/correccion.dart';
import 'package:soliciviajemoto/features/ubicacion/sitio_sabido.dart';
import 'package:soliciviajemoto/features/ubicacion/ubicacion.dart';
import 'package:soliciviajemoto/features/ubicacion/vigia_ubicacion.dart';

/// Lo que pide el botón amarillo de P06.
enum _Paso { tipo, destino, punto, que, tamano, quien, cobro, listo }

/// P06 · «Tu pedido»: el camino en el mapa y, en la hoja, de dónde a dónde y lo demás con su valor a la vista.
///
/// Con los domicilios encendidos, también DO1: el mismo trayecto y el mismo envío; el botón pide lo que falta de uno en uno.
class PedirPantalla extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<PedirPantalla> createState() => _PedirPantallaState();
}

class _PedirPantallaState extends ConsumerState<PedirPantalla> {
  late final Borrador _b = ref.read(borradorProvider)..empezar();
  late final _referencia = TextEditingController(text: _b.referencia);
  late final _nota = TextEditingController(text: _b.nota);
  late final _que = TextEditingController(text: _b.domicilio.que);
  late final _recibe = TextEditingController(text: _b.domicilio.recibe);
  late final _telefono = TextEditingController(text: _b.domicilio.telefono);
  late final _cobro = TextEditingController(text: _b.domicilio.cobro);

  /// El servidor acaba de decir que los domicilios están apagados.
  bool _apagada = false;

  late final _camino = Camino(
    ref.read(rutasProvider),
    reloj: ref.read(relojProvider),
  );

  /// El que se está pintando.
  Trayecto? _trazado;

  bool _localizando = false;
  bool _buscandoDireccion = false;
  double? _precision;
  GpsNoDisponible? _errorGps;

  /// Nadie pidió el GPS y hay de dónde partir: el aviso sobra.
  bool _errorCallado = false;

  /// Sin GPS, la recogida es el punto que confirmó. Cada vez que se abre se mira si ya lo hay.
  bool _enSuPunto = false;

  /// Las lecturas de antes de elegir un punto a mano ya no cambian nada.
  int _lectura = 0;
  late final AppLifecycleListener _ciclo;
  late final _vigia = VigiaUbicacion(
    gps: () => ref.read(gpsProvider),
    alEncender: () => unawaited(_alVolver()),
  );
  bool _intentado = false;
  bool _enviando = false;
  PedidoFallido? _fallo;

  /// Lo último que supo la app es que no hay internet. No se comprueba: lo dicen la consulta del inicio y Android.
  bool _sinInternet = false;
  StreamSubscription<void>? _vuelveRed;

  @override
  void initState() {
    super.initState();
    _ciclo = AppLifecycleListener(onResume: () => unawaited(_alVolver()));
    final red = ref.read(avisoRedProvider);
    // Sin quien avise de que vuelve, el botón se quedaría esperando para siempre.
    if (red is! SinAvisoRed &&
        ref.read(cercaProvider).value?.fallo == Fallo.red) {
      _sinInternet = true;
      _vuelveRed = red.vuelve.listen((_) => _hayInternet());
    }
    if (_b.esDomicilio) {
      _pedirListas();
    } else {
      unawaited(_comoLaUltimaVez());
    }
    if (_b.envio case final envio?) {
      // Se salió a mitad de un envío y se ha vuelto: se espera a ese mismo.
      _intentado = true;
      unawaited(_seguir(envio));
      return;
    }
    final mandar = _b.mandarAlAbrir;
    _b.mandarAlAbrir = false;
    if (mandar && !_sinInternet && _falta == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_mandarYa());
      });
      return;
    }
    // Con un envío sin respuesta se conserva el mismo punto: el reintento tiene que ser el mismo pedido.
    if (_b.recogida == null ||
        !(_b.recogidaEnMapa || _b.hayEnvioSinRespuesta)) {
      if (lecturaReciente(ref) case final u?) {
        unawaited(_partirDe(u.lectura));
      } else {
        unawaited(_localizar());
      }
    } else if (_b.ciudad == null && !_b.hayEnvioSinRespuesta) {
      // Tocada en el mapa del inicio: falta saber de qué ciudad es.
      unawaited(_buscarDireccion(_b.recogida!));
    }
  }

  @override
  void dispose() {
    _ciclo.dispose();
    _camino.cerrar();
    _vigia.mirar(si: false);
    unawaited(_vuelveRed?.cancel());
    // Cambiar un pedido y arrepentirse no deja nada a medias: el de antes sigue abierto. Un envío en marcha sigue solo.
    if (_b.cambiando) {
      _b.descartar();
    } else {
      _b.guardarYa();
    }
    _referencia.dispose();
    _nota.dispose();
    _que.dispose();
    _recibe.dispose();
    _telefono.dispose();
    _cobro.dispose();
    super.dispose();
  }

  AjustesDomicilio? get _ajustes => ref.read(funcionesProvider).domicilio;

  void _pedirListas({bool otraVez = false}) {
    // Apagada no se consulta.
    if (_ajustes == null) return;
    unawaited(
      ref.read(listasDomicilioProvider.notifier).pedir(otraVez: otraVez),
    );
  }

  /// Si aún no ha dicho qué pide, lo mismo que la última vez.
  Future<void> _comoLaUltimaVez() async {
    final usuario = ref.read(perfilProvider).value?.id;
    // Con el destino ya elegido en el inicio, es un viaje.
    if (usuario == null ||
        _ajustes == null ||
        _b.preferido != null ||
        _b.destino.isNotEmpty) {
      return;
    }
    final si = await ref
        .read(copiaLocalProvider)
        .marcado(usuario, Marca.pideDomicilio);
    if (!mounted || !si || _b.pideDomicilio != null || _b.enviando) return;
    if (_b.hayEnvioSinRespuesta) return;
    _pedirListas();
    _anotar(() => _b.pideDomicilio = true);
  }

  void _elegirClase({required bool domicilio}) {
    FocusScope.of(context).unfocus();
    _anotar(() {
      _b.pideDomicilio = domicilio;
      _intentado = false;
      _fallo = null;
    });
    if (domicilio) _pedirListas();
    final usuario = ref.read(perfilProvider).value?.id;
    if (usuario == null) return;
    unawaited(
      ref
          .read(copiaLocalProvider)
          .marcar(usuario, Marca.pideDomicilio, puesta: domicilio),
    );
  }

  /// Lo primero que falta. Lo que solo se repite ya se comprobó.
  String? get _falta => !_b.esDomicilio
      ? _b.falta
      : _b.porRepetir
      ? null
      : _b.faltaQue(ref.read(listasDomicilioProvider)) ??
            _b.domicilio.faltaQuien(_ajustes?.cobroMax);

  /// El servidor no quiso el domicilio: se mira qué cambió, y el botón vuelve a pedir lo que ya no vale.
  void _alRechazar(PedidoFallido e) {
    if (e.motivo == MotivoFallo.apagada) _apagada = true;
    if (e.campo case 'tipo' || 'tamano') _pedirListas(otraVez: true);
    if (_apagada || e.campo == 'cobro') {
      unawaited(ref.read(funcionesProvider.notifier).volverAPedir());
    }
  }

  /// Pudo encender la ubicación o dar el permiso en los ajustes: se mira otra vez, sin pedir nada.
  Future<void> _alVolver() async {
    final error = _errorGps;
    if (error == null || !error.seArreglaFuera || _localizando) return;
    if (error.sinPermiso && !await ref.read(gpsProvider).conPermiso()) return;
    if (mounted && !_localizando && _errorGps != null) await _localizar();
  }

  void _hayInternet() {
    if (mounted && _sinInternet) setState(() => _sinInternet = false);
  }

  /// Cambia lo escrito y lo deja guardado.
  void _anotar(VoidCallback cambio) => setState(() {
    cambio();
    _b.anotar();
  });

  /// Menos que esto no cambia el punto: la calle es la misma.
  static const _seNota = 25.0;

  /// Empieza en [antes], sin esperar, y se afina por detrás: si la nueva es mejor y está en otro sitio, manda ella. Lo que
  /// elija a mano mientras tanto no se toca.
  Future<void> _partirDe(LecturaGps antes) async {
    final lectura = ++_lectura;
    // Aún se está construyendo la pantalla.
    await null;
    if (!mounted || lectura != _lectura) return;
    unawaited(_conLectura(antes, lectura));
    final desde = ref.read(relojProvider)();
    try {
      final l = await ref.read(gpsProvider).leer();
      if (!mounted || lectura != _lectura) return;
      final pasado = ref.read(relojProvider)().difference(desde).abs();
      if (!l.mejorQue(antes, pasado)) return;
      if (const Distance()(l.punto, antes.punto) > _seNota) {
        await _conLectura(l, lectura);
      } else {
        setState(() => _precision = l.precision);
      }
    } on GpsNoDisponible {
      // Sigue la del inicio, de hace un momento.
    }
  }

  /// Con [pedir], por un toque: si falta el permiso, lo pide.
  Future<void> _localizar({bool pedir = false}) async {
    final lectura = ++_lectura;
    setState(() {
      _localizando = true;
      _errorGps = null;
    });
    try {
      final leer = ref.read(busquedaGpsProvider.notifier).leer(pedir: pedir);
      // Ya dijo dónde está: se empieza por ahí en vez de esperar al GPS, que mandará cuando llegue.
      if (!pedir) unawaited(_porSuPunto(lectura));
      final l = await leer;
      if (!mounted || lectura != _lectura) return;
      await _conLectura(l, lectura);
    } on GpsNoDisponible catch (e) {
      final sitio = await ref.read(sitioSabidoProvider.future);
      if (!mounted || lectura != _lectura) return;
      final suyo = sitio.confirmado;
      final usar = suyo != null && _mandaSuPunto(suyo);
      setState(() {
        _localizando = false;
        _errorGps = e;
        _enSuPunto = usar;
        _errorCallado = usar && !pedir;
        if (!usar) return;
        _recogerEnSuPunto(suyo);
      });
      if (usar && _b.ciudad == null) unawaited(_buscarDireccion(suyo.punto));
    }
  }

  /// Entre su punto y la recogida que ya había, vale lo último que se supo.
  bool _mandaSuPunto(PuntoConfirmado suyo) =>
      _b.recogida == null ||
      _b.recogida == suyo.punto ||
      (_b.recogidaDe?.isBefore(suyo.en) ?? false);

  void _recogerEnSuPunto(PuntoConfirmado suyo) {
    _precision = null;
    final PuntoConfirmado(:nombre, :ciudad) = suyo;
    _ponerRecogida(
      suyo.punto,
      enMapa: false,
      lugar: nombre == null || ciudad == null
          ? null
          : Lugar(ciudad: ciudad, direccion: nombre),
    );
    if (!_b.enviando) _b.recogidaDe = suyo.en;
  }

  Future<void> _porSuPunto(int lectura) async {
    final suyo = (await ref.read(sitioSabidoProvider.future)).confirmado;
    if (!mounted || lectura != _lectura || !_localizando) return;
    if (suyo == null ||
        suyo.viejo(ref.read(relojProvider)()) ||
        !_mandaSuPunto(suyo)) {
      return;
    }
    setState(() {
      _localizando = false;
      _enSuPunto = true;
      _recogerEnSuPunto(suyo);
    });
    if (_b.ciudad == null) unawaited(_buscarDireccion(suyo.punto));
  }

  Future<void> _conLectura(LecturaGps l, int lectura) async {
    // El punto que corrigió a mano en Inicio también manda aquí.
    final usuario = ref.read(perfilProvider).value?.id;
    final corregido = usuario == null
        ? null
        : await ref
              .read(correccionProvider.notifier)
              .puntoPara(usuario, l.punto, precision: l.precision);
    if (!mounted || lectura != _lectura) return;
    final punto = corregido ?? l.punto;
    setState(() {
      _localizando = false;
      _errorGps = null;
      _precision = l.precision;
      _enSuPunto = false;
      _ponerRecogida(punto, enMapa: corregido != null);
    });
    unawaited(_buscarDireccion(punto));
  }

  /// La posición que se siguió buscando ([BusquedaGps]) ya está. Lo elegido a mano mientras tanto no se toca.
  void _alEncontrar(LecturaGps l) {
    if (_localizando || !(_errorGps?.sinLectura ?? false)) return;
    unawaited(_conLectura(l, ++_lectura));
  }

  void _ponerRecogida(LatLng punto, {required bool enMapa, Lugar? lugar}) {
    // El GPS contestó tarde: ya va con el punto de antes.
    if (_b.enviando) return;
    _b
      ..recogida = punto
      ..recogidaEnMapa = enMapa
      ..direccion = lugar?.direccion
      ..ciudad = lugar?.ciudad;
  }

  Future<void> _buscarDireccion(LatLng punto) async {
    setState(() => _buscandoDireccion = true);
    Lugar? lugar;
    try {
      lugar = await ref.read(geocodificadorProvider).inverso(punto);
    } on Exception {
      // Sin dirección se pide igual: el punto es el del GPS.
    }
    if (!mounted) return;
    setState(() {
      _buscandoDireccion = false;
      if (lugar != null && _b.recogida == punto) {
        _b
          ..direccion ??= lugar.direccion
          ..ciudad = lugar.ciudad;
      }
    });
  }

  Future<void> _confirmarRecogida() async {
    _anotar(_b.confirmarRecogida);
    final usuario = ref.read(perfilProvider).value?.id;
    if (!_enSuPunto || usuario == null) return;
    // Que el inicio no se lo pregunte otra vez.
    final suyo = (await ref.read(sitioSabidoProvider.future)).confirmado;
    if (suyo == null || !mounted) return;
    await ref.read(correccionProvider.notifier).renovar(usuario, suyo);
  }

  Future<void> _corregirRecogida() async {
    final elegido = await ElegirPuntoPantalla.abrir(
      context,
      titulo: _b.esDomicilio ? '¿Dónde se recoge?' : '¿Dónde te recogen?',
      boton: 'Usar este punto',
      inicial: _b.recogida,
    );
    if (elegido == null || !mounted) return;
    _lectura++;
    _anotar(() {
      _localizando = false;
      _enSuPunto = false;
      _errorGps = null;
      _ponerRecogida(elegido.punto, enMapa: true, lugar: elegido.lugar);
    });
  }

  Future<void> _buscarDestino() async {
    FocusScope.of(context).unfocus();
    final mios = ref.read(misLugaresProvider).value ?? const MisLugares();
    final domicilio = _b.esDomicilio;
    final precision = _precision;
    final pedir = domicilio
        ? null
        : PedirAlBuscar(
            recogida: Future.value(_b.recogidaPuesta),
            para: switch (_paraEl) {
              final f? => primerNombre(f.nombre),
              null => null,
            },
            tipo: _tipoDelCamino,
            // Hay algo aquí que tiene que ver antes.
            seguir:
                _b.conMas ||
                _b.cambiando ||
                _b.recogidaPorConfirmar ||
                _b.revisarRecogida ||
                _sinInternet ||
                !_b.recogidaEnMapa && precision != null && gpsFlojo(precision),
          );
    final puesta = _b.recogidaPuesta;
    final elegido = await BuscarLugarPantalla.abrir(
      context,
      titulo: domicilio ? '¿Dónde se entrega?' : '¿A dónde vas?',
      cerca: _b.recogida,
      texto: _b.destino.trim().isEmpty ? null : _b.destino.trim(),
      sugeridos: mios.sugeridos,
      pedir: pedir,
    );
    if (elegido == null || !mounted) return;
    // Pudo añadir o cambiar un lugar mientras buscaba.
    final ahora = ref.read(misLugaresProvider).value ?? mios;
    if (pedir?.puesta case final r? when pedir!.mandar || r != puesta) {
      // Va la que se vio, aunque el GPS haya dicho otra mientras tanto.
      _lectura++;
      _localizando = false;
      if (r != puesta) {
        _enSuPunto = false;
        _errorGps = null;
      }
      _b.recogerDonde(r);
    }
    _irA(ahora.destinoDe(elegido));
    if (pedir?.mandar ?? false) return await _mandarYa();
    if (_b.destinoPunto == null) await _senalarDestino();
  }

  void _irA(DestinoViaje destino) =>
      _anotar(() => _b.irA(destino.texto, punto: destino.punto));

  /// Escrito a mano no tiene punto: sin él, el conductor no sabría por dónde cae al poner su precio.
  Future<void> _senalarDestino() async {
    if (!_b.esDomicilio &&
        await ref.read(archivoMapaProvider).buscar() == null) {
      if (mounted) _anotar(() => _b.sinMapa = true);
      return;
    }
    if (!mounted) return;
    final marcado = await ElegirPuntoPantalla.abrir(
      context,
      titulo: _b.esDomicilio ? '¿Dónde se entrega?' : '¿A dónde vas?',
      boton: 'Usar este punto',
      inicial: _b.destinoPunto ?? _b.recogida,
      recogida: _b.recogida,
    );
    if (marcado == null || !mounted) return;
    _anotar(() => _b.irA(_b.destino, punto: marcado.punto));
  }

  /// La próxima hora en punto o cuarto que deje al menos 30 min.
  DateTime _horaPropuesta() {
    final t = enCuba(
      ref.read(relojProvider)().add(const Duration(minutes: 30)),
    );
    return momentoEnCuba(
      t.ano,
      t.mes,
      t.dia,
      t.hora,
      (t.minuto / 15).ceil() * 15,
    );
  }

  Future<void> _elegirHora() async {
    final actual = enCuba(_b.hora!);
    final elegida = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: actual.hora, minute: actual.minuto),
      helpText: 'Hora de recogida',
      cancelText: 'Cancelar',
      confirmText: 'Aceptar',
      hourLabelText: 'Hora',
      minuteLabelText: 'Minutos',
      errorInvalidText: 'Escribe una hora correcta',
    );
    if (elegida == null) return;
    _b.hora = momentoEnCuba(
      actual.ano,
      actual.mes,
      actual.dia,
      elegida.hour,
      elegida.minute,
    );
  }

  /// Abre una hoja que cambia el borrador; al cerrarla, como sea, vale lo que se ve en ella. Con [alListo], «Listo» solo la
  /// cierra si contesta que sí. [pie] cambia el botón por otro.
  Future<void> _hoja({
    required String titulo,
    required Widget Function(BuildContext context, StateSetter poner) cuerpo,
    String Function()? boton,
    bool Function()? alListo,
    Widget? Function(BuildContext context, StateSetter poner)? pie,
  }) async {
    FocusScope.of(context).unfocus();
    late StateSetter repintar;
    await abrirHoja<void>(
      context,
      titulo: titulo,
      cuerpo: (context, poner) {
        repintar = poner;
        return cuerpo(context, poner);
      },
      pie: (context) => [
        pie?.call(context, repintar) ??
            Boton(
              key: const Key('listo'),
              texto: boton?.call() ?? 'Listo',
              icono: Icons.check,
              alPulsar: () {
                if (alListo?.call() ?? true) {
                  Navigator.of(context).pop();
                } else {
                  unawaited(HapticFeedback.mediumImpact());
                  repintar(() {});
                }
              },
            ),
      ],
    );
    if (!mounted) return;
    _anotar(() {
      // Lo que no quiso el servidor pudo arreglarse. Lo que quizá llegó se sigue pudiendo repetir.
      if (!(_fallo?.dudoso ?? false)) _fallo = null;
    });
  }

  Future<void> _cambiarCuando() => _hoja(
    titulo: '¿Cuándo te recogen?',
    boton: () => switch (_b.hora) {
      null => 'Ahora',
      final h => '${diaCorto(h, ref.read(relojProvider)())} ${_aLas(h)}',
    },
    cuerpo: _cuando,
  );

  Future<void> _cambiarTipo() =>
      _hoja(titulo: '¿En qué quieres ir?', cuerpo: _transporte);

  Future<void> _cambiarReferencia() => _hoja(
    titulo: 'Referencia',
    alListo: () => _b.errorReferencia == null,
    cuerpo: (context, poner) => _paraEscribir(
      Campo(
        claveCampo: const Key('campo-referencia'),
        etiqueta: _b.esDomicilio
            ? '¿Cómo se llega a la recogida? (opcional)'
            : '¿Cómo te encuentra? (opcional)',
        controlador: _referencia,
        icono: Icons.flag,
        pista: 'Frente a la farmacia',
        mayusculas: TextCapitalization.sentences,
        conFoco: true,
        error: _b.errorReferencia,
        alCambiar: (t) => poner(() {
          _b
            ..referencia = t
            ..anotar();
        }),
      ),
    ),
  );

  Future<void> _cambiarNota() => _hoja(
    titulo:
        _b.esDomicilio &&
            !_b.domicilio.pideQue(ref.read(listasDomicilioProvider))
        ? 'Di qué es'
        : 'Nota para el conductor',
    alListo: () => _b.errorNota == null,
    cuerpo: (context, poner) => _paraEscribir(
      Campo(
        claveCampo: const Key('campo-nota'),
        etiqueta: 'Opcional, hasta ${Borrador.maxNota} letras',
        controlador: _nota,
        icono: Icons.edit_note,
        pista: _b.esDomicilio ? 'Dos pares de zapatos' : 'Llevo una maleta',
        mayusculas: TextCapitalization.sentences,
        conFoco: true,
        error: _b.errorNota,
        alCambiar: (t) => poner(() {
          _b
            ..nota = t
            ..anotar();
        }),
      ),
    ),
  );

  Widget _paraEscribir(Widget campo) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: Medidas.sm,
    children: [
      campo,
      const Nota(
        key: Key('quien-lo-ve'),
        texto: 'Solo lo ve el conductor que elijas.',
        icono: Icons.lock,
      ),
    ],
  );

  Future<void> _cambiarQue() => _hoja(
    titulo: '¿Qué mandas?',
    cuerpo: (context, poner) =>
        _tiposDomicilio(ref.read(listasDomicilioProvider), (t) {
          _ponerTipo(t);
          Navigator.of(context).pop();
        }),
  );

  /// Solo si el tipo no lo dice: el conductor tiene que saberlo para poner su precio.
  Future<void> _cambiarQueEs() {
    final d = _b.domicilio;
    final listas = ref.read(listasDomicilioProvider);
    var conErrores = false;
    return _hoja(
      titulo: '¿Qué es?',
      alListo: () {
        conErrores = true;
        return d.errorQue(listas) == null;
      },
      cuerpo: (context, poner) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: Medidas.sm,
        children: [
          Campo(
            claveCampo: const Key('campo-que'),
            etiqueta: 'En pocas palabras',
            controlador: _que,
            icono: Icons.inventory_2,
            pista: 'Un ventilador',
            mayusculas: TextCapitalization.sentences,
            conFoco: true,
            error: conErrores ? d.errorQue(listas) : null,
            alCambiar: (t) => poner(() {
              d.que = t;
              _b.anotar();
            }),
          ),
          const Nota(
            texto: 'Lo ven todos los conductores. Sin nombres ni teléfonos.',
            icono: Icons.visibility,
          ),
        ],
      ),
    );
  }

  Future<void> _cambiarTamano() => _hoja(
    titulo: '¿Cuánto ocupa?',
    cuerpo: (context, poner) {
      final listas = ref.read(listasDomicilioProvider);
      final d = _b.domicilio;
      return Wrap(
        spacing: Medidas.s,
        runSpacing: Medidas.s,
        children: [
          for (final t in listas.tamanos)
            ChipOpcion(
              key: Key('ocupa-$t'),
              texto: t,
              icono: d.ocupa(listas) == t ? Icons.check : null,
              seleccionado: d.ocupa(listas) == t,
              alPulsar: () => poner(() => d.tamano = t),
            ),
        ],
      );
    },
  );

  Future<void> _cambiarPaga() => _hoja(
    titulo: '¿Quién paga el envío al conductor?',
    cuerpo: (context, poner) => Segmentado<PagaEnvio>(
      key: const Key('quien-paga'),
      valor: _b.domicilio.paga,
      opciones: const [
        (valor: PagaEnvio.manda, texto: 'Yo', icono: Icons.person),
        (valor: PagaEnvio.recibe, texto: 'Quien recibe', icono: Icons.group),
      ],
      alCambiar: (p) => poner(() => _b.domicilio.paga = p),
    ),
  );

  Future<void> _cambiarQuien() {
    final d = _b.domicilio;
    var conErrores = false;
    return _hoja(
      titulo: '¿Quién recibe?',
      alListo: () {
        conErrores = true;
        return (d.errorRecibe ?? d.errorTelefono) == null;
      },
      cuerpo: (context, poner) => DatosDeQuien(
        domicilio: d,
        recibe: _recibe,
        telefono: _telefono,
        conErrores: conErrores,
        alCambiar: (cambio) => poner(() {
          cambio();
          _b.anotar();
        }),
      ),
    );
  }

  Future<void> _cambiarCobro() {
    final d = _b.domicilio;
    final max = _ajustes?.cobroMax;
    var conErrores = false;
    return _hoja(
      titulo: '¿Le cobra algo a ${d.recibe.trim()}?',
      boton: () => d.cobrar ? 'Listo' : 'No le cobra nada',
      alListo: () {
        conErrores = true;
        return d.cobroDicho = d.errorCobro(max) == null;
      },
      pie: (context, poner) => !d.pasa(max)
          ? null
          : Boton(
              key: const Key('seguir-sin-cobro'),
              texto: 'Seguir sin cobro',
              icono: Icons.arrow_forward,
              alPulsar: () {
                d
                  ..cobrar = false
                  ..cobroDicho = true;
                Navigator.of(context).pop();
              },
            ),
      cuerpo: (context, poner) => DatosDeCobro(
        domicilio: d,
        cobro: _cobro,
        cobroMax: max,
        conErrores: conErrores,
        alCambiar: (cambio) => poner(() {
          cambio();
          _b.anotar();
        }),
      ),
    );
  }

  String _aLas(DateTime hora) =>
      aLasTexto(hora, de24: MediaQuery.alwaysUse24HourFormatOf(context));

  Future<void> _enviar() async {
    if (_enviando) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _intentado = true;
      _fallo = null;
    });
    final d = _b.domicilio;
    final repetir = _b.porRepetir;
    if (_b.esDomicilio && !repetir) {
      // Ya no se puede cobrar, y no se ve.
      if (_ajustes?.cobroMax == 0) d.cobrar = false;
      // El que se ve en su cuadro.
      d.tamano = d.ocupa(ref.read(listasDomicilioProvider));
    }
    if (_falta != null) {
      unawaited(HapticFeedback.mediumImpact());
      return;
    }
    if (_b.esDomicilio && !repetir) {
      setState(() => _enviando = true);
      d.cerca = await cercaDe(
        ref.read(buscadorLugaresProvider),
        _b.destinoPunto!,
      );
      if (!mounted) return;
    }
    await _seguir(_b.enviar(ref.read(perfilProvider).value?.ciudad ?? ''));
  }

  /// Ya tocó «Pedir precios» en el buscador, con el trayecto delante.
  Future<void> _mandarYa() async {
    if (_b.ciudad == null) {
      // Por ella se empareja con los conductores: se espera un momento a saberla.
      setState(() => _enviando = true);
      await _buscarDireccion(_b.recogida!)
          .timeout(const Duration(seconds: 6), onTimeout: () {});
      if (!mounted) return;
      _enviando = false;
    }
    await _enviar();
  }

  /// Espera a que acabe el envío. Si se sale antes sigue solo: lo que pase lo enseña el inicio.
  Future<void> _seguir(Future<Enviado> envio) async {
    setState(() => _enviando = true);
    var pedido = false;
    try {
      final r = await envio;
      pedido = true;
      if (!mounted) return;
      if (r.yaHabia) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Ya tenías este pedido abierto. Cancélalo si quieres pedir otro.',
            ),
          ),
        );
      }
      context.pushReplacement(Rutas.ofertas);
    } on PedidoFallido catch (e) {
      if (!mounted) return;
      unawaited(HapticFeedback.mediumImpact());
      setState(() {
        _fallo = e;
        if (_b.esDomicilio) _alRechazar(e);
      });
      if (e.campo == topeAcordados) {
        unawaited(ensenarAcordados(context, ref, e.mensaje));
      }
    } finally {
      // Ya pedido, el botón sigue bloqueado hasta cambiar de pantalla: otro toque haría otro pedido.
      if (mounted && !pedido) setState(() => _enviando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    _vigia.mirar(si: _errorGps?.apagada ?? false);
    // La consulta del inicio, si se repite sola, también dice que ya hay.
    ref.listen(busquedaGpsProvider, (_, b) {
      if (b.encontrada case final l?) _alEncontrar(l);
    });
    ref.listen(cercaProvider.select((e) => e.value?.fallo), (_, fallo) {
      if (fallo != Fallo.red) _hayInternet();
    });
    final hayDomicilios =
        ref.watch(funcionesProvider.select((f) => f.domicilio != null)) &&
        !_apagada;
    final domicilio = _b.esDomicilio;
    // Uno que quizá llegó se puede repetir aunque se apague.
    if (domicilio && !hayDomicilios && !_enviando && !_b.hayEnvioSinRespuesta) {
      return _domicilioApagado();
    }
    final listas = ref.watch(listasDomicilioProvider);
    final paso = _pasoDe(
      listas,
      ref.watch(funcionesProvider.select((f) => f.domicilio?.cobroMax)),
    );
    final trayecto = _trayecto;
    _trazar(trayecto);
    final p = Paleta.de(context);
    final pantalla = MediaQuery.sizeOf(context);
    // De lado, la hoja va junto al mapa y no queda alto para un pie fijo.
    final alLado =
        pantalla.width > pantalla.height || PantallaConPie.esBaja(context);
    // Con la letra muy grande el pie se comería la pantalla: solo queda el botón.
    final grande = MediaQuery.textScalerOf(context).scale(10) > 15;
    final conDestino = _b.destino.trim().isNotEmpty;
    final escrito = _b.conMas;
    final rapidos = !conDestino && paso != _Paso.tipo
        ? _destinosRapidos()
        : null;
    final debajo =
        rapidos ??
        (_aviso() == null && !_esperando && paso == _Paso.listo
            ? _comoVa()
            : null);
    final destino = conDestino ? _destino() : null;
    // Pegado al botón y no en la hoja, que solo sube hasta media pantalla: con un aviso encima quedaba tapado.
    final destinoFijo = alLado ? null : destino;
    final pie = _pie(
      paso,
      destino: destinoFijo,
      debajo: grande ? null : debajo,
    );
    final contenido = [
      if (_esperando) ..._avisoSinInternet(),
      if (paso == _Paso.tipo)
        _titulo('¿Qué mandas?')
      else if (domicilio)
        _tituloDomicilio()
      else if (trayecto == null)
        _titulo('Tu pedido')
      else
        _tituloViaje(trayecto),
      // Mientras se envía no se cambia lo que se está enviando, pero se puede salir.
      IgnorePointer(
        ignoring: _enviando,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: Medidas.sm,
          children: [
            if (paso == _Paso.tipo) ...[
              _tiposDomicilio(listas, (t) => _anotar(() => _ponerTipo(t))),
              ?_loQueNo(listas),
            ],
            if (_b.preferido case final f?) _preferido(f),
            // Antes de decir qué, solo si ya viene con algo puesto: un negocio, un artículo.
            if (paso != _Paso.tipo ||
                _b.recogidaEnMapa ||
                conDestino ||
                escrito)
              ..._recogida(destino: alLado ? destino : null),
            if (conDestino && domicilio) ..._quienYCobro(),
            if (conDestino || escrito)
              Cuadros(domicilio ? _cuadrosDomicilio(listas) : _cuadros()),
            if (!domicilio)
              if (_b.errorHora case final error?)
                Nota(texto: error, icono: Icons.error, error: true),
            if (domicilio && paso == _Paso.listo) ...[
              AntesDeMandar(entrega: _b.destinoPunto!),
              ?_loQueNo(listas),
            ],
            if (grande) ?debajo,
          ],
        ),
      ),
      if (alLado) ?pie,
    ];
    final mapa = MapaViaje(
      puntos: [?_b.recogida, ?_b.destinoPunto],
      encuadre: (_b.recogida, _b.destinoPunto),
      arribaALaVista: true,
      trazo: _camino.trazo,
      marcadores: [
        if (_b.recogida case final punto?)
          marcadorRecogida(punto, paquete: domicilio),
        if (_b.destinoPunto case final punto?) marcadorDestino(punto),
      ],
      arriba: Row(
        spacing: Medidas.s,
        children: [
          Expanded(
            child: hayDomicilios
                ? IgnorePointer(ignoring: _enviando, child: _clase())
                : const SizedBox.shrink(),
          ),
          if (domicilio)
            const BotonAyuda(
              key: ValueKey('ayuda-domicilio'),
              guia: guiaDomicilio,
            )
          else
            const BotonAyuda(key: ValueKey('ayuda-pedido'), guia: guiaPedido),
        ],
      ),
      hoja: Hoja(
        separacion: Medidas.sm,
        recogidos: contenido.length,
        children: contenido,
      ),
    );
    return Scaffold(
      backgroundColor: p.superficie,
      // Se escribe en hojas que ya suben con el teclado.
      resizeToAvoidBottomInset: false,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: MediaQuery.removePadding(
              context: context,
              removeBottom: !alLado && pie != null,
              child: mapa,
            ),
          ),
          if (!alLado && pie != null)
            DecoratedBox(
              decoration: BoxDecoration(
                color: p.superficie,
                border: destinoFijo == null
                    ? null
                    : Border(top: BorderSide(color: p.borde)),
              ),
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(
                    Medidas.m,
                    Medidas.s,
                    Medidas.m,
                    Medidas.sm,
                  ),
                  child: Center(
                    heightFactor: 1,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(
                        maxWidth: Medidas.anchoMaximo,
                      ),
                      child: pie,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// Sin internet, y aún no se ha probado: el botón espera.
  bool get _esperando => _sinInternet && _fallo == null && !_enviando;

  Trayecto? get _trayecto => switch ((_b.recogida, _b.destinoPunto)) {
    (final desde?, final hasta?) when _b.destino.trim().isNotEmpty => (
      desde: desde,
      hasta: hasta,
      tipo: _tipoDelCamino,
    ),
    _ => null,
  };

  TipoTransporte get _tipoDelCamino => _b.esDomicilio
      ? TipoTransporte.moto
      : _b.tipo ?? _b.preferido?.tipo ?? TipoTransporte.moto;

  /// Pinta el camino de [t]. Después: avisa a otros widgets, y no se puede mientras se construyen.
  void _trazar(Trayecto? t) {
    if (t == _trazado) return;
    _trazado = t;
    scheduleMicrotask(() {
      if (!mounted || t != _trazado) return;
      // De cero: si solo cambia la recogida, seguiría el camino de antes.
      _camino.ir(desde: null, hasta: null, tipo: TipoTransporte.moto);
      if (t != null) _camino.ir(desde: t.desde, hasta: t.hasta, tipo: t.tipo);
    });
  }

  /// Qué pide ahora el botón amarillo. En un domicilio, lo que falta, de uno en uno.
  _Paso _pasoDe(ListasDomicilio listas, int? cobroMax) {
    final domicilio = _b.esDomicilio;
    // Lo que se está enviando o solo se repite ya está completo.
    if (_enviando || _b.porRepetir) return _Paso.listo;
    final d = _b.domicilio;
    if (domicilio && !listas.tipos.any((t) => t.nombre == d.tipo)) {
      return _Paso.tipo;
    }
    if (_b.destino.trim().isEmpty) return _Paso.destino;
    if (_b.destinoPunto == null && (domicilio || !_b.sinMapa) ||
        _b.sinTrayecto) {
      return _Paso.punto;
    }
    if (!domicilio) return _Paso.listo;
    if (d.errorQue(listas) != null) return _Paso.que;
    if (d.faltaQue(listas) != null) return _Paso.tamano;
    if ((d.errorRecibe ?? d.errorTelefono) != null) return _Paso.quien;
    if (cobroMax != 0 && (!d.cobroDicho || d.errorCobro(cobroMax) != null)) {
      return _Paso.cobro;
    }
    return _Paso.listo;
  }

  /// A dónde va, lo que hay que saber y el botón; null si no hay nada que poner.
  Widget? _pie(
    _Paso paso, {
    required Widget? destino,
    required Widget? debajo,
  }) {
    final aviso = _esperando ? null : _aviso();
    final boton = _boton(paso);
    final guardados =
        ref.watch(misConductoresProvider.select((e) => e.visibles)) ?? const [];
    final hijos = [
      if (destino != null) IgnorePointer(ignoring: _enviando, child: destino),
      ?aviso,
      ?boton,
      if (_esperando && !_b.esDomicilio && guardados.isNotEmpty)
        Boton(
          key: const Key('llamar-conductor'),
          texto: 'Llamar a un conductor',
          icono: Icons.call,
          tipo: TipoBoton.tonal,
          alPulsar: () => ConductoresSoloVer.abrir(context, guardados),
        ),
      if (debajo != null) IgnorePointer(ignoring: _enviando, child: debajo),
    ];
    return hijos.isEmpty
        ? null
        : Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: Medidas.s,
            children: hijos,
          );
  }

  Widget? _boton(_Paso paso) {
    final domicilio = _b.esDomicilio;
    Widget pregunta(
      String texto,
      VoidCallback alPulsar, {
      String clave = 'seguir-domicilio',
      IconData icono = Icons.arrow_forward,
    }) =>
        Boton(key: Key(clave), texto: texto, icono: icono, alPulsar: alPulsar);
    switch (paso) {
      case _Paso.tipo:
        return null;
      case _Paso.destino:
        return pregunta(
          domicilio
              ? '¿Dónde se entrega?'
              : _b.preferido == null
              ? '¿A dónde vas?'
              : '¿A dónde te lleva?',
          _buscarDestino,
          clave: 'buscar-destino',
          icono: Icons.search,
        );
      case _Paso.punto:
        return pregunta(
          domicilio ? 'Señalar dónde se entrega' : 'Señalar a dónde vas',
          _senalarDestino,
          clave: domicilio ? 'seguir-domicilio' : 'senalar-destino',
          icono: Icons.map,
        );
      case _Paso.que:
        return pregunta('¿Qué es?', _cambiarQueEs, icono: Icons.inventory_2);
      case _Paso.tamano:
        return pregunta('¿Cuánto ocupa?', _cambiarTamano);
      case _Paso.quien:
        return pregunta('¿Quién recibe?', _cambiarQuien, icono: Icons.person);
      case _Paso.cobro:
        return pregunta(
          '¿Le cobra algo?',
          _cambiarCobro,
          icono: Icons.payments,
        );
      case _Paso.listo:
    }
    final reintentar = _fallo?.dudoso ?? false;
    final para = _paraEl;
    return Boton(
      key: const Key('boton-pedir-ofertas'),
      texto: _enviando
          ? 'Enviando…'
          : _esperando
          ? 'Esperando internet…'
          : reintentar
          ? 'Reintentar'
          : para != null
          ? 'Pedir a ${primerNombre(para.nombre)}'
          : 'Pedir precios',
      icono: _esperando
          ? null
          : reintentar
          ? Icons.refresh
          : para != null
          ? Icons.hail
          : Icons.sell,
      cargando: _enviando,
      alPulsar: _esperando ? null : _enviar,
    );
  }

  /// Casa, Trabajo y el último destino; null si no hay ninguno.
  Widget? _destinosRapidos() {
    final mios = ref.watch(misLugaresProvider).value ?? const MisLugares();
    final ultimo = mios.recientes
        .where((r) => !mios.guardados.any((g) => g.lugar.punto == r.punto))
        .firstOrNull;
    final cuadros = <Cuadro>[
      for (final clase in [ClaseLugar.casa, ClaseLugar.trabajo])
        if (mios.de(clase) case final g?)
          (
            clave: 'ir-${clase.name}',
            icono: clase.icono,
            texto: clase.nombre,
            descripcion: null,
            suyo: false,
            alPulsar: () => _irA(g.destino),
          ),
      if (ultimo != null)
        (
          clave: 'ir-ultimo',
          icono: Icons.replay,
          texto: ultimo.texto.split(',').first,
          descripcion: 'Otra vez a ${ultimo.texto}',
          suyo: true,
          alPulsar: () => _irA(ultimo),
        ),
    ];
    return cuadros.isEmpty ? null : Cuadros(cuadros);
  }

  Widget _titulo(String texto) => Row(
    children: [
      Expanded(
        child: Semantics(
          header: true,
          child: Text(
            texto,
            style: Letra.titular(
              Letra.subtitulo,
              color: Paleta.de(context).texto,
            ),
          ),
        ),
      ),
      const SizedBox(width: Medidas.s),
      _cerrar(),
    ],
  );

  /// Sale del todo, aunque la hoja esté subida: «Atrás» antes la recoge.
  Widget _cerrar() => BotonRedondo(
    key: const Key('boton-volver'),
    icono: Icons.close,
    descripcion: 'Cerrar',
    alPulsar: () {
      final navegador = Navigator.of(context);
      if (navegador.canPop()) navegador.pop();
    },
  );

  /// «9 min» y «de viaje en moto · 2,4 km». Sin camino, la línea recta, y lo dice.
  Widget _tituloViaje(Trayecto t) => Row(
    children: [
      Expanded(child: _largo(t)),
      const SizedBox(width: Medidas.s),
      _cerrar(),
    ],
  );

  Widget _largo(Trayecto t) => ValueListenableBuilder(
    valueListenable: _camino.resumen,
    builder: (context, r, _) {
      final p = Paleta.de(context);
      final recta = const Distance()(t.desde, t.hasta);
      final minutos = r?.minutos ?? t.tipo.minutosEnRecta(recta);
      return Column(
        key: const Key('largo-viaje'),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '$minutos min',
            semanticsLabel: unosMinutos(minutos),
            style: Letra.titular(Letra.titulo, color: p.primarioTexto),
          ),
          Text(
            [
              if (t.tipo == TipoTransporte.otro)
                'de viaje'
              else
                'de viaje en ${t.tipo.nombre.toLowerCase()}',
              if (r != null && r.porCalles)
                metrosTexto(r.metros)
              else
                rectaTexto(recta),
            ].join(' · '),
            style: TextStyle(
              fontSize: Letra.pequeno,
              fontWeight: FontWeight.w600,
              color: p.tenue,
            ),
          ),
        ],
      );
    },
  );

  /// «Mandas comida»: tocarlo cambia qué se manda.
  Widget _tituloDomicilio() {
    final d = _b.domicilio;
    return Row(
      children: [
        Expanded(
          child: Semantics(
            key: const Key('cambiar-que'),
            button: true,
            child: InkWell(
              borderRadius: BorderRadius.circular(Medidas.radioS),
              onTap: _enviando ? null : _cambiarQue,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: Medidas.altoToque),
                child: Row(
                  children: [
                    Icon(
                      iconoDeClave(d.icono),
                      size: 28,
                      color: Paleta.de(context).primarioTexto,
                    ),
                    const SizedBox(width: Medidas.sm),
                    Flexible(
                      child: Text(
                        mandasTexto(d.tipo),
                        style: Letra.titular(
                          Letra.subtitulo,
                          color: Paleta.de(context).texto,
                        ),
                      ),
                    ),
                    Icon(Icons.chevron_right, color: Paleta.de(context).tenue),
                  ],
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: Medidas.s),
        _cerrar(),
      ],
    );
  }

  Widget _tiposDomicilio(
    ListasDomicilio listas,
    ValueChanged<FichaDomicilio> alElegir,
  ) => KeyedSubtree(
    key: const Key('fichas-tipo'),
    child: Cuadros([
      for (final t in listas.tipos)
        (
          clave: 'que-${t.nombre}',
          icono: iconoDeClave(t.icono),
          texto: t.nombre,
          descripcion: null,
          suyo: false,
          alPulsar: () => alElegir(t),
        ),
    ]),
  );

  void _ponerTipo(FichaDomicilio t) => _b.domicilio
    ..tipo = t.nombre
    ..icono = t.icono ?? claveOtros;

  Widget? _loQueNo(ListasDomicilio listas) => listas.noSeLleva.isEmpty
      ? null
      : EnlaceAccion(
          key: const Key('lo-que-no'),
          texto: 'Qué no se puede llevar',
          icono: Icons.block,
          alPulsar: () => NoSeLlevaPantalla.abrir(context, listas.noSeLleva),
        );

  /// Quién recibe y qué se le cobra, cuando ya se dijo.
  List<Widget> _quienYCobro() {
    final d = _b.domicilio;
    final nombre = d.recibe.trim();
    final cobro = d.importe;
    final p = Paleta.de(context);
    return [
      if (nombre.isNotEmpty)
        FilaPuesta(
          key: const Key('cambiar-quien'),
          icono: Icons.person,
          color: p.tenue,
          etiqueta: 'Recibe',
          valor: [
            nombre,
            if (d.telefono.trim() case final t when t.isNotEmpty) t,
          ].join(' · '),
          alPulsar: _cambiarQuien,
        ),
      if (d.cobroDicho && _ajustes?.cobroMax != 0)
        FilaPuesta(
          key: const Key('cambiar-cobro'),
          icono: Icons.payments,
          etiqueta: nombre.isEmpty ? 'Le cobra' : 'Le cobra a $nombre',
          valor: cobro == null
              ? 'Nada'
              : '${precioTexto(cobro.toDouble())} CUP, y te los trae',
          alPulsar: _cambiarCobro,
        ),
    ];
  }

  List<Widget> _avisoSinInternet() => [
    const Nota(
      key: Key('sin-internet'),
      texto: 'Sin conexión. Queda guardado.',
      icono: Icons.cloud_off,
      tono: TonoNota.error,
    ),
    // Por si el teléfono se equivoca.
    EnlaceAccion(
      key: const Key('probar-igualmente'),
      texto: 'Probar igualmente',
      icono: Icons.refresh,
      alPulsar: _hayInternet,
    ),
  ];

  /// «Viaje» o «Domicilio». Solo sale con los domicilios encendidos.
  Widget _clase() => Segmentado<bool>(
    key: const Key('viaje-o-domicilio'),
    valor: _b.esDomicilio,
    opciones: const [
      (valor: false, texto: 'Viaje', icono: Icons.hail),
      (valor: true, texto: 'Domicilio', icono: Icons.inventory_2),
    ],
    alCambiar: (domicilio) => _elegirClase(domicilio: domicilio),
  );

  /// Se apagaron con uno a medio pedir: se dice, y el recorrido vale para un viaje.
  Widget _domicilioApagado() => PantallaConPie(
    enBarra: true,
    cabecera: const Cabecera(
      titulo: 'Pedir domicilio',
      icono: Icons.close,
      descripcion: 'Cerrar',
    ),
    cuerpo: const [
      MensajeCentrado(
        icono: Icons.inventory_2,
        titulo: yaNoEsta,
        claveTitulo: Key('domicilio-apagado'),
        detalle: 'Ahora no se pueden pedir domicilios. Este no salió: no tienes que cancelar nada.',
      ),
    ],
    pie: [
      Boton(
        key: const Key('pedir-un-viaje'),
        texto: 'Pedir un viaje',
        icono: Icons.hail,
        alPulsar: () => _elegirClase(domicilio: false),
      ),
    ],
  );

  /// A quien se le pide primero, si lleva lo que se pide: si no, sale para todos.
  Ficha? get _paraEl {
    final f = _b.preferido;
    // Un domicilio no pide transporte.
    return f == null || !_b.esDomicilio && (_b.tipo ?? f.tipo) != f.tipo
        ? null
        : f;
  }

  /// Cómo va el envío o qué falta; null si no hay nada que decir.
  Widget? _aviso() {
    if (_enviando) {
      return const Nota(
        texto: 'No cierres la app: tarda unos segundos.',
        icono: Icons.sync,
      );
    }
    final fallo = _fallo;
    if (fallo != null) {
      return Nota(
        key: const Key('error-pedir'),
        texto: fallo.dudoso
            ? _b.esDomicilio
                  ? 'No se pudo enviar. Está guardado: puedes salir y mandarlo después. No se pedirá dos veces.'
                  : 'No se pudo enviar. Está guardado: no se pedirá dos veces.'
            : fallo.mensaje,
        icono: fallo.motivo == MotivoFallo.sinRed
            ? Icons.cloud_off
            : Icons.error,
        tono: TonoNota.error,
      );
    }
    final falta = _intentado ? _falta : null;
    if (falta != null) {
      return Nota(
        key: const Key('falta-pedir'),
        texto: falta,
        icono: Icons.error,
        tono: TonoNota.error,
      );
    }
    if (_b.cambiando) {
      return const Nota(
        key: Key('se-cierra-el-de-antes'),
        texto: 'Al pedirlo se cierra el de antes, con sus precios.',
        icono: Icons.info,
      );
    }
    return null;
  }

  /// Un renglón bajo el botón, si no hay nada más urgente que decir.
  Widget _comoVa() {
    if (!_b.esDomicilio) {
      if (_b.preferido case final f? when _paraEl == null) {
        return Nota(
          key: const Key('otro-transporte'),
          texto:
              '${primerNombre(f.nombre)} no lleva ${_b.tipo!.nombre.toLowerCase()}: así tu pedido sale para todos a la vez.',
          icono: Icons.info,
        );
      }
    }
    final primero = _paraEl != null;
    return Text(
      primero
          ? 'Los demás, 1 min después. Te mandan precios y tú eliges.'
          : 'Te mandan precios y tú eliges.',
      key: primero ? const Key('lo-ve-primero') : null,
      textAlign: TextAlign.center,
      style: TextStyle(
        fontSize: Letra.pequeno,
        fontWeight: FontWeight.w600,
        color: Paleta.de(context).tenue,
      ),
    );
  }

  /// A quién se le pide primero, y cómo dejar de hacerlo.
  Widget _preferido(Ficha f) {
    final tenue = TextStyle(
      fontSize: Letra.pequeno,
      color: Paleta.de(context).tenue,
    );
    return Tarjeta(
      key: const Key('pides-a'),
      relleno: const EdgeInsets.all(Medidas.sm),
      child: Row(
        children: [
          Avatar(iniciales: inicialesDe(f.nombre)),
          const SizedBox(width: Medidas.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  primerNombre(f.nombre),
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                Text(
                  _paraEl == null ? 'No lo verá primero' : 'Lo ve primero',
                  style: tenue,
                ),
                Text(
                  [
                    f.tipo.nombre,
                    ?f.marca,
                    ?f.color?.toLowerCase(),
                  ].join(' · '),
                  style: tenue,
                ),
              ],
            ),
          ),
          const SizedBox(width: Medidas.s),
          ChipOpcion(
            key: const Key('pedir-a-todos'),
            texto: 'A todos',
            descripcion: 'Mejor a todos a la vez',
            seleccionado: false,
            alPulsar: () => _anotar(() => _b.preferido = null),
          ),
        ],
      ),
    );
  }

  /// Dónde se recoge, lo que haya que saber o arreglar y, en horizontal, [destino] antes de la ayuda del GPS.
  List<Widget> _recogida({Widget? destino}) {
    final p = Paleta.de(context);
    final domicilio = _b.esDomicilio;
    final busqueda = ref.watch(busquedaGpsProvider);
    // El GPS no contesta todavía, pero se le sigue escuchando.
    final buscando =
        busqueda.buscando && (_errorGps?.sinLectura ?? false) ||
        busqueda.ocupada && _enSuPunto && !_localizando;
    final error = _errorCallado || buscando ? null : _errorGps;
    final punto = _b.recogida;
    final recogida = _localizando
        ? 'Buscando tu posición…'
        : punto == null
        ? 'Sin ubicación'
        : _b.direccion ??
              (_buscandoDireccion
                  ? 'Buscando la dirección…'
                  : _b.recogidaEnMapa || _enSuPunto
                  ? 'Punto elegido en el mapa'
                  : 'Tu ubicación actual');
    final precision = _precision;
    return [
      FilaPuesta(
        key: const Key('corregir-recogida'),
        icono: Icons.my_location,
        color: p.acento,
        etiqueta: domicilio
            ? 'Se recoge en'
            : _enSuPunto && !_localizando
            ? 'Te recogen en tu punto'
            : 'Te recogen en',
        valor: recogida,
        debajo: LineaSitio(_localizando ? null : punto, ya: recogida),
        alPulsar: _corregirRecogida,
      ),
      if (_b.recogidaPorConfirmar && !_localizando) ...[
        Nota(
          key: const Key('recogida-vieja'),
          texto:
              '${puntoHace(_b.recogidaDe!, ref.read(relojProvider)())} ¿${domicilio ? 'Se recoge' : 'Te recogen'} ahí?',
          icono: Icons.help,
          tono: TonoNota.aviso,
        ),
        Wrap(
          spacing: Medidas.s,
          runSpacing: Medidas.s,
          children: [
            ChipOpcion(
              key: const Key('confirmar-recogida'),
              texto: 'Sí, ahí',
              icono: Icons.check,
              seleccionado: false,
              alPulsar: _confirmarRecogida,
            ),
            ChipOpcion(
              key: const Key('otra-recogida'),
              texto: 'Elegir otro',
              icono: Icons.map,
              seleccionado: false,
              alPulsar: _corregirRecogida,
            ),
          ],
        ),
      ],
      if (_b.revisarRecogida)
        const Nota(
          key: Key('revisar-recogida'),
          texto: 'Revisa la recogida: no sabemos cuál tenía tu pedido.',
          icono: Icons.info,
          tono: TonoNota.error,
        ),
      // Buscándolo ya, en su punto no hay nada que tocar.
      if ((_b.recogidaEnMapa || _enSuPunto && !buscando) && !_localizando)
        EnlaceAccion(
          key: const Key('recogida-gps'),
          texto: domicilio ? 'Se recoge donde estoy' : 'Recogerme donde estoy',
          icono: Icons.my_location,
          alPulsar: () => _localizar(pedir: true),
        ),
      ?destino,
      if (buscando) ...[
        Nota(
          key: const Key('buscando-satelites'),
          texto: busqueda.apagada
              ? '${busqueda.titulo}. ${busqueda.consejo}'
              : _enSuPunto
              ? 'Seguimos buscándote: si estás en otro sitio, cambiamos la recogida y te avisamos.'
              : '${busqueda.titulo} ${busqueda.consejo}',
          icono: Icons.satellite_alt,
        ),
        const BotonBajoTecho(guardarSitio: true),
      ] else if (error != null) ...[
        Nota(texto: error.mensaje, icono: Icons.gps_off, error: true),
        Wrap(
          spacing: Medidas.s,
          runSpacing: Medidas.s,
          children: [
            if (error.ajustes != AjustesGps.ninguno)
              ChipOpcion(
                texto: error.ajustes == AjustesGps.ubicacion
                    ? 'Activar ubicación'
                    : 'Abrir ajustes',
                icono: Icons.settings,
                seleccionado: false,
                alPulsar: () =>
                    ref.read(gpsProvider).abrirAjustes(error.ajustes),
              ),
            ChipOpcion(
              key: const Key('reintentar-gps'),
              texto: error.ajustes == AjustesGps.ninguno
                  ? error.textoArreglo
                  : 'Reintentar',
              icono: Icons.refresh,
              seleccionado: false,
              alPulsar: () => _localizar(pedir: true),
            ),
          ],
        ),
      ] else if (punto != null &&
          !_b.recogidaEnMapa &&
          precision != null &&
          gpsFlojo(precision))
        Nota(texto: avisoGpsFlojo(precision), icono: Icons.gps_not_fixed),
    ];
  }

  Widget _destino() {
    final destino = _b.destino.trim();
    return FilaPuesta(
      key: const Key('buscar-destino'),
      icono: Icons.location_on,
      etiqueta: _b.esDomicilio ? 'Se entrega en' : 'Vas a',
      valor: destino,
      debajo: LineaSitio(_b.destinoPunto, ya: destino),
      alPulsar: _buscarDestino,
    );
  }

  /// Cuándo y en qué, con lo elegido.
  List<Cuadro> _cuadros() {
    final hora = _b.hora;
    final cuando = hora == null
        ? 'Ahora'
        : '${diaCorto(hora, ref.read(relojProvider)())} ${horaTexto(hora, de24: MediaQuery.alwaysUse24HourFormatOf(context))}';
    final tipo = _b.tipo?.nombre ?? 'Todos';
    return [
      (
        clave: 'opcion-cuando',
        icono: hora == null ? Icons.bolt : Icons.schedule,
        texto: cuando,
        descripcion: 'Cuándo: $cuando. Cambiar',
        suyo: false,
        alPulsar: _cambiarCuando,
      ),
      (
        clave: 'opcion-tipo',
        icono: _b.tipo?.icono ?? Icons.commute,
        texto: tipo,
        descripcion: 'En qué: $tipo. Cambiar',
        suyo: false,
        alPulsar: _cambiarTipo,
      ),
      ..._referenciaYNota(),
    ];
  }

  List<Cuadro> _cuadrosDomicilio(ListasDomicilio listas) {
    final d = _b.domicilio;
    final ocupa = d.ocupa(listas);
    final paga = d.paga == PagaEnvio.manda ? 'Pago yo' : 'Paga quien recibe';
    return [
      if (d.pideQue(listas) && d.que.trim().isNotEmpty)
        (
          clave: 'opcion-que',
          icono: Icons.inventory_2,
          texto: d.que.trim(),
          descripcion: 'Qué es: ${d.que.trim()}. Cambiar',
          suyo: true,
          alPulsar: _cambiarQueEs,
        ),
      (
        clave: 'opcion-tamano',
        icono: Icons.backpack,
        texto: ocupa,
        descripcion: 'Cuánto ocupa: $ocupa. Cambiar',
        suyo: false,
        alPulsar: _cambiarTamano,
      ),
      (
        clave: 'opcion-paga',
        icono: Icons.account_balance_wallet,
        texto: paga,
        descripcion: 'El envío: $paga. Cambiar',
        suyo: false,
        alPulsar: _cambiarPaga,
      ),
      ..._referenciaYNota(),
    ];
  }

  List<Cuadro> _referenciaYNota() {
    final referencia = _b.referencia.trim();
    final nota = _b.nota.trim();
    return [
      (
        clave: 'opcion-referencia',
        icono: Icons.flag,
        texto: referencia.isEmpty ? 'Referencia' : referencia,
        descripcion: referencia.isEmpty
            ? 'Añadir una referencia de la recogida'
            : 'Referencia: $referencia. Cambiar',
        suyo: referencia.isNotEmpty,
        alPulsar: _cambiarReferencia,
      ),
      (
        clave: 'opcion-nota',
        icono: Icons.edit_note,
        texto: nota.isEmpty ? 'Nota' : nota,
        descripcion: nota.isEmpty
            ? 'Añadir una nota para el conductor'
            : 'Nota: $nota. Cambiar',
        suyo: nota.isNotEmpty,
        alPulsar: _cambiarNota,
      ),
    ];
  }

  Widget _cuando(BuildContext context, StateSetter poner) {
    final hora = _b.hora;
    final ahora = ref.read(relojProvider)();
    final hoy = enCuba(ahora);
    final dias = [
      for (var i = 0; i < 7; i++) momentoEnCuba(hoy.ano, hoy.mes, hoy.dia + i),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Segmentado<bool>(
          valor: hora != null,
          opciones: const [
            (valor: false, texto: 'Ahora', icono: Icons.bolt),
            (valor: true, texto: 'Más tarde', icono: Icons.schedule),
          ],
          alCambiar: (luego) =>
              poner(() => _b.hora = luego ? _b.hora ?? _horaPropuesta() : null),
        ),
        if (hora != null) ...[
          const SizedBox(height: Medidas.sm),
          Wrap(
            spacing: Medidas.s,
            runSpacing: Medidas.s,
            children: [
              for (final (i, dia) in dias.indexed)
                ChipOpcion(
                  key: Key('dia-$i'),
                  texto: diaCorto(dia, ahora),
                  descripcion: diaTexto(dia, ahora),
                  seleccionado: enCuba(dia).fecha == enCuba(hora).fecha,
                  alPulsar: () => poner(
                    () => _b.hora = momentoEnCuba(
                      enCuba(dia).ano,
                      enCuba(dia).mes,
                      enCuba(dia).dia,
                      enCuba(hora).hora,
                      enCuba(hora).minuto,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: Medidas.sm),
          Boton(
            key: const Key('boton-hora'),
            texto: 'Cambiar la hora',
            tipo: TipoBoton.tonal,
            icono: Icons.schedule,
            alto: Medidas.altoToque,
            alPulsar: () async {
              await _elegirHora();
              if (context.mounted) poner(() {});
            },
          ),
          if (notaHoraCuba(ahora) case final nota?) ...[
            const SizedBox(height: Medidas.s),
            nota,
          ],
          if (_b.errorHora case final error?) ...[
            const SizedBox(height: Medidas.s),
            Nota(texto: error, icono: Icons.error, error: true),
          ],
        ],
      ],
    );
  }

  Widget _transporte(BuildContext context, StateSetter poner) => Wrap(
    spacing: Medidas.s,
    runSpacing: Medidas.s,
    children: [
      ChipOpcion(
        key: const Key('tipo-cualquiera'),
        texto: 'Todos',
        seleccionado: _b.tipo == null,
        alPulsar: () => poner(() => _b.tipo = null),
      ),
      for (final t in TipoTransporte.values)
        ChipOpcion(
          key: Key('tipo-${t.name}'),
          texto: t.nombre,
          seleccionado: _b.tipo == t,
          alPulsar: () => poner(() => _b.tipo = t),
        ),
    ],
  );
}
