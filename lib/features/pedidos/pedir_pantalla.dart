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
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/core/router/rutas.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/cabecera.dart';
import 'package:soliciviajemoto/core/ui/estado_viaje.dart' show PasosViaje;
import 'package:soliciviajemoto/core/ui/fila.dart' show MensajeCentrado;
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
import 'package:soliciviajemoto/features/lugares/sitio.dart';
import 'package:soliciviajemoto/features/pedidos/borrador.dart';
import 'package:soliciviajemoto/features/pedidos/domicilio_listas.dart';
import 'package:soliciviajemoto/features/pedidos/elegir_punto_pantalla.dart';
import 'package:soliciviajemoto/features/pedidos/formato.dart';
import 'package:soliciviajemoto/features/pedidos/pedidos_repositorio.dart';
import 'package:soliciviajemoto/features/pedidos/pedir_domicilio.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';
import 'package:soliciviajemoto/features/rutas/camino.dart';
import 'package:soliciviajemoto/features/rutas/rutas.dart'
    show MarchaDeTransporte;
import 'package:soliciviajemoto/features/ubicacion/bajo_techo.dart';
import 'package:soliciviajemoto/features/ubicacion/busqueda_gps.dart';
import 'package:soliciviajemoto/features/ubicacion/correccion.dart';
import 'package:soliciviajemoto/features/ubicacion/sitio_sabido.dart';
import 'package:soliciviajemoto/features/ubicacion/ubicacion.dart';
import 'package:soliciviajemoto/features/ubicacion/vigia_ubicacion.dart';

/// P06 · «Tu pedido»: de dónde a dónde, y lo demás con su valor a la vista. El mapa solo se abre si se pide.
///
/// Con los domicilios encendidos, también DO1: el mismo trayecto y el mismo envío, en tres pasos.
class PedirPantalla extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<PedirPantalla> createState() => _PedirPantallaState();
}

class _PedirPantallaState extends ConsumerState<PedirPantalla> {
  late final Borrador _b = ref.read(borradorProvider)..empezar();
  late final _referencia = TextEditingController(text: _b.referencia);
  late final _nota = TextEditingController(text: _b.nota);
  late final _recibe = TextEditingController(text: _b.domicilio.recibe);
  late final _telefono = TextEditingController(text: _b.domicilio.telefono);
  late final _cobro = TextEditingController(text: _b.domicilio.cobro);

  /// De un domicilio: 0, qué y a dónde; 1, quién recibe; 2, revisar.
  int _paso = 0;

  /// El servidor acaba de decir que los domicilios están apagados.
  bool _apagada = false;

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
    // Lo que ya se intentó mandar está completo: solo queda repetirlo.
    if (_b.esDomicilio && (_b.enviando || _b.porRepetir)) _paso = 2;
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
    // Con un envío sin respuesta se conserva el mismo punto: el reintento tiene que ser el mismo pedido.
    if (_b.recogida == null ||
        !(_b.recogidaEnMapa || _b.hayEnvioSinRespuesta)) {
      if (_reciente case final u?) {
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
      _paso = 0;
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

  /// Lo primero que falta: en un domicilio, de su paso. Lo que solo se repite ya se comprobó.
  String? get _falta {
    if (!_b.esDomicilio) return _b.falta;
    if (_b.porRepetir) return null;
    final que = _b.faltaQue(ref.read(listasDomicilioProvider));
    if (_paso == 0) return que;
    final quien = _b.domicilio.faltaQuien(_ajustes?.cobroMax);
    return _paso == 1 ? quien : que ?? quien;
  }

  Future<void> _seguirPaso() async {
    FocusScope.of(context).unfocus();
    setState(() {
      _intentado = true;
      _fallo = null;
      // Ya no se puede cobrar, y el interruptor no se ve.
      if (_ajustes?.cobroMax == 0) _b.domicilio.cobrar = false;
    });
    if (_falta != null) {
      unawaited(HapticFeedback.mediumImpact());
      return;
    }
    final revisar = _paso == 1;
    String? cerca;
    if (revisar) {
      cerca = await cercaDe(
        ref.read(buscadorLugaresProvider),
        _b.destinoPunto!,
      );
      if (!mounted || _paso != 1) return;
    }
    _anotar(() {
      if (revisar) _b.domicilio.cerca = cerca;
      _paso = revisar ? 2 : 1;
      _intentado = false;
    });
  }

  void _pasoAtras() => setState(() {
    _paso--;
    _intentado = false;
    _fallo = null;
  });

  /// El servidor no quiso el domicilio: se vuelve a donde se arregla.
  void _alRechazar(PedidoFallido e) {
    if (e.motivo == MotivoFallo.apagada) _apagada = true;
    switch (e.campo) {
      case 'tipo' || 'tamano':
        _paso = 0;
        _pedirListas(otraVez: true);
      case 'destino':
        _paso = 0;
      case 'recibe' || 'telefono' || 'cobro' || 'paga':
        _paso = 1;
    }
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

  /// Una lectura más vieja puede quedar lejos: se espera a la nueva.
  static const _vale = Duration(minutes: 5);

  /// La posición que ya tiene el inicio, si sirve para empezar.
  ({LecturaGps lectura, DateTime en})? get _reciente {
    final u = ref.read(ultimaLecturaProvider);
    return u != null && ref.read(relojProvider)().difference(u.en).abs() < _vale
        ? u
        : null;
  }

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
    final elegido = await BuscarLugarPantalla.abrir(
      context,
      titulo: _b.esDomicilio ? '¿Dónde se entrega?' : '¿A dónde vas?',
      cerca: _b.recogida,
      texto: _b.destino.trim().isEmpty ? null : _b.destino.trim(),
      sugeridos: mios.sugeridos,
    );
    if (elegido == null || !mounted) return;
    final destino = mios.destinoDe(elegido);
    _anotar(() => _b.irA(destino.texto, punto: destino.punto));
    // Escrito a mano no tiene punto, y un domicilio lo necesita.
    if (!_b.esDomicilio || destino.punto != null) return;
    final marcado = await ElegirPuntoPantalla.abrir(
      context,
      titulo: '¿Dónde se entrega?',
      boton: 'Usar este punto',
      inicial: _b.recogida,
    );
    if (marcado == null || !mounted) return;
    _anotar(() => _b.irA(destino.texto, punto: marcado.punto));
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

  /// Abre una hoja que cambia el borrador; al cerrarla, como sea, vale lo que se ve en ella.
  Future<void> _hoja({
    required String titulo,
    required Widget Function(BuildContext context, StateSetter poner) cuerpo,
    String Function()? boton,
  }) async {
    FocusScope.of(context).unfocus();
    await abrirHoja<void>(
      context,
      titulo: titulo,
      cuerpo: cuerpo,
      pie: (context) => [
        Boton(
          key: const Key('listo'),
          texto: boton?.call() ?? 'Listo',
          icono: Icons.check,
          alPulsar: () => Navigator.of(context).pop(),
        ),
      ],
    );
    if (mounted) _anotar(() {});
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

  Future<void> _cambiarNota() => _hoja(
    titulo: 'Nota para el conductor',
    cuerpo: (context, poner) => Campo(
      claveCampo: const Key('campo-nota'),
      etiqueta: 'Opcional, hasta ${Borrador.maxNota} letras',
      controlador: _nota,
      icono: Icons.edit_note,
      pista: 'Llevo una maleta',
      mayusculas: TextCapitalization.sentences,
      conFoco: true,
      error: _b.errorNota,
      alCambiar: (t) => poner(() {
        _b
          ..nota = t
          ..anotar();
      }),
    ),
  );

  String _aLas(DateTime hora) =>
      aLasTexto(hora, de24: MediaQuery.alwaysUse24HourFormatOf(context));

  Future<void> _enviar() async {
    if (_enviando) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _intentado = true;
      _fallo = null;
    });
    if (_falta != null) {
      unawaited(HapticFeedback.mediumImpact());
      if (_b.esDomicilio) {
        final listas = ref.read(listasDomicilioProvider);
        setState(() => _paso = _b.faltaQue(listas) != null ? 0 : 1);
      }
      return;
    }
    await _seguir(_b.enviar(ref.read(perfilProvider).value?.ciudad ?? ''));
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
    const hueco = SizedBox(height: Medidas.sm);
    final hayDomicilios =
        ref.watch(funcionesProvider.select((f) => f.domicilio != null)) &&
        !_apagada;
    if (_b.esDomicilio) {
      // Uno que quizá llegó se puede repetir aunque se apague.
      return hayDomicilios || _enviando || _b.hayEnvioSinRespuesta
          ? _domicilio(conClase: hayDomicilios)
          : _domicilioApagado();
    }
    final teclado = MediaQuery.viewInsetsOf(context).bottom > 0;
    final esperando = _sinInternet && _fallo == null && !_enviando;
    final reintentar = _fallo?.dudoso ?? false;
    final para = _paraEl;
    final guardados =
        ref.watch(misConductoresProvider.select((e) => e.visibles)) ?? const [];
    return PantallaConPie(
      enBarra: true,
      cabecera: const Cabecera(
        titulo: 'Tu pedido',
        icono: Icons.close,
        descripcion: 'Cerrar',
        accion: BotonAyuda(guia: guiaPedido, vidrio: false),
      ),
      cuerpo: [
        if (esperando) ..._avisoSinInternet(),
        // Mientras se envía no se cambia lo que se está enviando.
        IgnorePointer(
          ignoring: _enviando,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (hayDomicilios) ...[_clase(), hueco],
              if (_b.preferido case final f?) ...[_preferido(f), hueco],
              _trayecto(),
              hueco,
              Campo(
                claveCampo: const Key('campo-referencia'),
                etiqueta: '¿Cómo te encuentra? (opcional)',
                controlador: _referencia,
                icono: Icons.place,
                pista: 'Frente a la farmacia',
                mayusculas: TextCapitalization.sentences,
                error: _intentado ? _b.errorReferencia : null,
                alCambiar: (t) => _anotar(() => _b.referencia = t),
              ),
              hueco,
              const EtiquetaGrupo('Toca para cambiarlo'),
              const SizedBox(height: Medidas.s),
              _opciones(),
              if (_b.errorHora ?? (_intentado ? _b.errorNota : null)
                  case final error?) ...[
                const SizedBox(height: Medidas.s),
                Nota(texto: error, icono: Icons.error, error: true),
              ],
            ],
          ),
        ),
      ],
      pie: [
        // Con el teclado abierto manda el campo: el aviso vuelve al cerrarlo.
        if (!teclado && !esperando) ...[
          _avisoPie(),
          const SizedBox(height: Medidas.sm),
        ],
        Boton(
          key: const Key('boton-pedir-ofertas'),
          texto: _enviando
              ? 'Enviando…'
              : esperando
              ? 'Esperando internet…'
              : reintentar
              ? 'Reintentar'
              : para != null
              ? 'Pedir a ${primerNombre(para.nombre)}'
              : 'Pedir ofertas',
          icono: esperando
              ? null
              : reintentar
              ? Icons.refresh
              : para != null
              ? Icons.hail
              : Icons.arrow_forward,
          cargando: _enviando,
          alPulsar: esperando ? null : _enviar,
        ),
        if (esperando && guardados.isNotEmpty) ...[
          const SizedBox(height: Medidas.sm),
          Boton(
            key: const Key('llamar-conductor'),
            texto: 'Llamar a un conductor',
            icono: Icons.call,
            tipo: TipoBoton.tonal,
            alPulsar: () => ConductoresSoloVer.abrir(context, guardados),
          ),
        ],
      ],
    );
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

  Widget _domicilio({required bool conClase}) {
    const hueco = SizedBox(height: Medidas.m);
    final listas = ref.watch(listasDomicilioProvider);
    final cobroMax = ref.watch(
      funcionesProvider.select((f) => f.domicilio?.cobroMax),
    );
    final d = _b.domicilio;
    final sinRed = _sinInternet && _fallo == null && !_enviando;
    final teclado = MediaQuery.viewInsetsOf(context).bottom > 0;
    final pasa = _paso == 1 && cobroMax != 0 && d.pasa(cobroMax);
    final aviso = teclado ? null : _aviso();
    return PopScope(
      canPop: _paso == 0 || _enviando,
      onPopInvokedWithResult: (salio, _) {
        if (!salio) _pasoAtras();
      },
      child: PantallaConPie(
        // Cada paso empieza arriba.
        key: ValueKey(_paso),
        enBarra: true,
        cabecera: Cabecera(
          titulo: switch (_paso) {
            0 => 'Pedir domicilio',
            1 => 'Quién recibe',
            _ => 'Revisar el pedido',
          },
          accion: const BotonAyuda(guia: guiaDomicilio, vidrio: false),
        ),
        cuerpo: [
          if (sinRed) ..._avisoSinInternet(),
          IgnorePointer(
            ignoring: _enviando,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_paso == 0 && conClase) ...[_clase(), hueco],
                PasosViaje(
                  paso: _paso,
                  pasos: const ['Pedido', 'Quién', 'Revisar'],
                ),
                hueco,
                if (_paso == 0) ...[
                  if (_b.preferido case final f?) ...[_preferido(f), hueco],
                  _trayecto(),
                  hueco,
                  PasoQue(
                    borrador: _b,
                    listas: listas,
                    nota: _nota,
                    referencia: _referencia,
                    conErrores: _intentado,
                    alCambiar: _anotar,
                  ),
                ] else if (_paso == 1)
                  PasoQuien(
                    domicilio: d,
                    recibe: _recibe,
                    telefono: _telefono,
                    cobro: _cobro,
                    cobroMax: cobroMax,
                    conErrores: _intentado,
                    alCambiar: _anotar,
                  )
                else
                  PasoRevisar(borrador: _b, listas: listas),
              ],
            ),
          ),
        ],
        pie: [
          if (aviso != null) ...[aviso, const SizedBox(height: Medidas.sm)],
          if (pasa)
            Boton(
              key: const Key('seguir-sin-cobro'),
              texto: 'Seguir sin cobro',
              icono: Icons.arrow_forward,
              alPulsar: () {
                _anotar(() => d.cobrar = false);
                unawaited(_seguirPaso());
              },
            )
          else if (_paso < 2)
            Boton(
              key: const Key('seguir-domicilio'),
              texto: _paso == 0 ? 'Seguir: quién recibe' : 'Revisar el pedido',
              icono: Icons.arrow_forward,
              alPulsar: _seguirPaso,
            )
          else
            Boton(
              key: const Key('boton-pedir-ofertas'),
              texto: _enviando
                  ? 'Enviando…'
                  : sinRed
                  ? 'Esperando internet…'
                  : _fallo?.dudoso ?? false
                  ? 'Mandar otra vez'
                  : 'Mandar el pedido',
              icono: sinRed
                  ? null
                  : _fallo?.dudoso ?? false
                  ? Icons.refresh
                  : Icons.send,
              cargando: _enviando,
              alPulsar: sinRed ? null : _enviar,
            ),
        ],
      ),
    );
  }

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
        texto: 'Al pedirlo se cierra el de antes, con sus ofertas.',
        icono: Icons.info,
      );
    }
    return null;
  }

  Widget _avisoPie() {
    if (_aviso() case final aviso?) return aviso;
    if (_b.preferido case final f?) {
      return _paraEl == null
          ? Nota(
              key: const Key('otro-transporte'),
              texto:
                  '${primerNombre(f.nombre)} no lleva ${_b.tipo!.nombre.toLowerCase()}: así tu pedido sale para todos a la vez.',
              icono: Icons.info,
            )
          : const Nota(
              key: Key('lo-ve-primero'),
              texto: 'Los demás, 1 min después. Te mandan precios y tú eliges.',
              icono: Icons.timer,
            );
    }
    return const Nota(
      texto: 'Te mandan precios y tú eliges.',
      icono: Icons.timer,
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

  Widget _trayecto() {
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
    final destino = _b.destino.trim();
    return Tarjeta(
      relleno: const EdgeInsets.all(Medidas.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Parada(
            icono: Icons.radio_button_checked,
            color: p.acento,
            etiqueta: domicilio
                ? 'Se recoge en'
                : _enSuPunto && !_localizando
                ? 'Te recogen en tu punto'
                : 'Te recogen en',
            valor: recogida,
            punto: _localizando ? null : punto,
            boton: BotonRedondo(
              key: const Key('corregir-recogida'),
              icono: Icons.map,
              descripcion: 'Corregir la recogida en el mapa',
              alPulsar: _corregirRecogida,
            ),
          ),
          if (buscando) ...[
            const SizedBox(height: Medidas.s),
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
            const SizedBox(height: Medidas.s),
            Nota(texto: error.mensaje, icono: Icons.gps_off, error: true),
            const SizedBox(height: Medidas.s),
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
              gpsFlojo(precision)) ...[
            const SizedBox(height: Medidas.s),
            Nota(texto: avisoGpsFlojo(precision), icono: Icons.gps_not_fixed),
          ],
          if (_b.recogidaPorConfirmar && !_localizando) ...[
            const SizedBox(height: Medidas.s),
            Nota(
              key: const Key('recogida-vieja'),
              texto:
                  '${puntoHace(_b.recogidaDe!, ref.read(relojProvider)())} ¿${domicilio ? 'Se recoge' : 'Te recogen'} ahí?',
              icono: Icons.help,
              tono: TonoNota.aviso,
            ),
            const SizedBox(height: Medidas.s),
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
          if (_b.revisarRecogida) ...[
            const SizedBox(height: Medidas.s),
            const Nota(
              key: Key('revisar-recogida'),
              texto: 'Revisa la recogida: no sabemos cuál tenía tu pedido.',
              icono: Icons.info,
              tono: TonoNota.error,
            ),
          ],
          // Buscándolo ya, en su punto no hay nada que tocar.
          if ((_b.recogidaEnMapa || _enSuPunto && !buscando) && !_localizando)
            EnlaceAccion(
              key: const Key('recogida-gps'),
              texto: domicilio
                  ? 'Se recoge donde estoy'
                  : 'Recogerme donde estoy',
              icono: Icons.my_location,
              alPulsar: () => _localizar(pedir: true),
            ),
          const Divider(height: Medidas.m),
          _Parada(
            icono: Icons.location_on,
            color: p.primarioTexto,
            etiqueta: domicilio ? 'Se entrega en' : 'Vas a',
            valor: destino.isNotEmpty
                ? destino
                : domicilio
                ? '¿Dónde se entrega?'
                : '¿A dónde vas?',
            punto: destino.isEmpty ? null : _b.destinoPunto,
            falta: destino.isEmpty,
            alPulsar: _buscarDestino,
            boton: BotonRedondo(
              key: const Key('buscar-destino'),
              icono: destino.isEmpty ? Icons.search : Icons.edit,
              descripcion: domicilio
                  ? 'Elegir dónde se entrega'
                  : destino.isEmpty
                  ? 'Buscar a dónde vas'
                  : 'Cambiar el destino',
              alPulsar: _buscarDestino,
            ),
          ),
          if (domicilio && destino.isNotEmpty && _b.destinoPunto == null) ...[
            const SizedBox(height: Medidas.s),
            const Nota(
              key: Key('falta-punto-entrega'),
              texto: 'Falta señalarlo en el mapa. Toca el lápiz.',
              icono: Icons.location_off,
              tono: TonoNota.aviso,
            ),
          ],
          if ((punto, _b.destinoPunto) case (final desde?, final hasta?)
              when destino.isNotEmpty)
            _Largo((
              desde: desde,
              hasta: hasta,
              tipo: _b.tipo ?? _b.preferido?.tipo ?? TipoTransporte.moto,
            )),
        ],
      ),
    );
  }

  /// Cuándo, en qué y la nota: cada una con su valor.
  Widget _opciones() {
    final hora = _b.hora;
    final cuando = hora == null
        ? 'Ahora'
        : '${diaCorto(hora, ref.read(relojProvider)())} ${horaTexto(hora, de24: MediaQuery.alwaysUse24HourFormatOf(context))}';
    final tipo = _b.tipo?.nombre ?? 'Cualquiera';
    final nota = _b.nota.trim();
    final letras = nota.runes;
    return Wrap(
      spacing: Medidas.s,
      runSpacing: Medidas.s,
      children: [
        ChipOpcion(
          key: const Key('opcion-cuando'),
          texto: cuando,
          descripcion: 'Cuándo: $cuando. Cambiar',
          seleccionado: false,
          alPulsar: _cambiarCuando,
        ),
        ChipOpcion(
          key: const Key('opcion-tipo'),
          texto: tipo,
          descripcion: 'En qué: $tipo. Cambiar',
          seleccionado: false,
          alPulsar: _cambiarTipo,
        ),
        ChipOpcion(
          key: const Key('opcion-nota'),
          texto: nota.isEmpty
              ? 'Nota'
              : 'Nota: ${letras.length > 24 ? '${String.fromCharCodes(letras.take(23)).trim()}…' : nota}',
          descripcion: nota.isEmpty
              ? 'Añadir una nota para el conductor'
              : 'Nota: $nota. Cambiar',
          seleccionado: false,
          alPulsar: _cambiarNota,
        ),
      ],
    );
  }

  Widget _cuando(BuildContext context, StateSetter poner) {
    final hora = _b.hora;
    final ahora = ref.read(relojProvider)();
    final hoy = enCuba(ahora);
    final dias = [
      for (var i = 0; i < 7; i++)
        momentoEnCuba(hoy.ano, hoy.mes, hoy.dia + i),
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
        texto: 'Cualquiera',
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

/// La recogida o el destino, con su botón para cambiarlo.
class _Parada extends StatelessWidget {
  const new({
    required this.icono,
    required this.color,
    required this.etiqueta,
    required this.valor,
    required this.boton,
    this.falta = false,
    this.alPulsar,
    this.punto,
  });

  /// El de [valor], para decir debajo dónde queda.
  final LatLng? punto;

  final IconData icono;
  final Color color;
  final String etiqueta;
  final String valor;
  final Widget boton;

  /// Aún no se ha elegido: [valor] es la pregunta.
  final bool falta;

  /// Tocar el texto hace lo mismo que el botón; el lector solo tiene el botón.
  final VoidCallback? alPulsar;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    return Row(
      children: [
        Icon(icono, size: 22, color: color),
        const SizedBox(width: Medidas.sm),
        Expanded(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            excludeFromSemantics: true,
            onTap: alPulsar,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: Medidas.altoToque),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    etiqueta,
                    style: TextStyle(
                      fontSize: Letra.mini,
                      fontWeight: FontWeight.w600,
                      color: p.tenue,
                    ),
                  ),
                  const SizedBox(height: Medidas.xxs),
                  Text(
                    valor,
                    style: TextStyle(
                      fontSize: Letra.grande,
                      fontWeight: FontWeight.w700,
                      color: falta ? p.primarioTexto : p.texto,
                    ),
                  ),
                  LineaSitio(punto, ya: valor),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(width: Medidas.s),
        boton,
      ],
    );
  }
}

/// «9 min · en moto · unos 3,2 km» por las calles. Mientras se calcula, o si no hay camino, la línea recta, y lo dice.
class _Largo extends ConsumerWidget {
  const new(this.trayecto);

  final Trayecto trayecto;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = Paleta.de(context);
    final tipo = trayecto.tipo;
    final r = ref.watch(largoPorCallesProvider(trayecto)).value;
    final calles = r != null && r.porCalles ? r : null;
    final recta = const Distance()(trayecto.desde, trayecto.hasta);
    final minutos = calles?.minutos ?? tipo.minutosEnRecta(recta);
    return Padding(
      key: const Key('largo-viaje'),
      padding: const EdgeInsets.only(top: Medidas.s),
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: Medidas.sm,
        runSpacing: Medidas.xxs,
        children: [
          Text(
            '$minutos min',
            semanticsLabel: unosMinutos(minutos),
            style: Letra.titular(Letra.subtitulo, color: p.primarioTexto),
          ),
          Text(
            [
              if (tipo != TipoTransporte.otro)
                'en ${tipo.nombre.toLowerCase()}',
              if (calles == null)
                rectaTexto(recta)
              else
                'unos ${metrosTexto(calles.metros)}',
            ].join(' · '),
            style: TextStyle(
              fontSize: Letra.pequeno,
              fontWeight: FontWeight.w600,
              color: p.tenue,
            ),
          ),
        ],
      ),
    );
  }
}
