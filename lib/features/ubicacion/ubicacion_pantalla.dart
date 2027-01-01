import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/core/ayuda/boton_ayuda.dart';
import 'package:soliciviajemoto/core/ayuda/pasos.dart';
import 'package:soliciviajemoto/core/fallos.dart';
import 'package:soliciviajemoto/core/mapa/mapa_cuba.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/core/router/rutas.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/cabecera.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/core/ui/viaje.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart'
    show EnlaceAccion, Nota, TonoNota;
import 'package:soliciviajemoto/features/perfil/perfil.dart';
import 'package:soliciviajemoto/features/registro/paso.dart';
import 'package:soliciviajemoto/features/ubicacion/boton_ubicarse.dart';
import 'package:soliciviajemoto/features/ubicacion/busqueda_gps.dart';
import 'package:soliciviajemoto/features/ubicacion/correccion.dart';
import 'package:soliciviajemoto/features/ubicacion/escribir_calle_pantalla.dart';
import 'package:soliciviajemoto/features/ubicacion/sitio_sabido.dart';
import 'package:soliciviajemoto/features/ubicacion/ubicacion.dart';
import 'package:soliciviajemoto/features/ubicacion/vigia_ubicacion.dart';

/// Lo que se ve de P04.
/// Por dónde empieza [UbicacionPantalla].
enum ModoUbicacion {
  gps,

  /// Sin GPS: escribir la ciudad o la calle, o señalarla en el mapa.
  elegir,
  mapa,
}

enum _Vista {
  /// Mirando si ya hay permiso: un instante.
  comprobando,

  /// Para qué se quiere la ubicación, antes de que Android lo pregunte.
  explicar,

  /// No hay GPS y aún no se ha elegido un punto.
  sinGps,

  /// El punto, en el mapa.
  mapa,
}

/// P04 · Dónde está el usuario. El permiso se explica antes de pedirlo y, sin él, se puede escribir la calle o señalarla en
/// el mapa. El pin se queda en el centro y se mueve el mapa, que va en el teléfono y no gasta datos.
class UbicacionPantalla extends ConsumerStatefulWidget {
  const new({super.key, this.modo = ModoUbicacion.gps});

  final ModoUbicacion modo;

  @override
  ConsumerState<UbicacionPantalla> createState() => _UbicacionPantallaState();
}

class _UbicacionPantallaState extends ConsumerState<UbicacionPantalla> {
  /// Más lejos no se distingue la calle: no se pregunta qué hay ahí.
  static const _zoomCalle = 13.0;

  final _mapa = ControlMapa();
  _Vista _vista = _Vista.comprobando;

  /// Sin GPS, el mapa empieza viendo toda Cuba y el usuario busca su calle.
  LatLng _centro = MapaCuba.cuba;

  /// Donde se sabe que anda: ahí se ve el mapa mientras se lee el GPS, en vez de toda Cuba. No es el punto.
  ({LatLng centro, double zoom})? _mientras;
  LecturaGps? _gps;
  DateTime? _gpsEn;
  bool _enGps = false;
  bool _buscandoGps = false;

  /// Al elegir el punto a mano, la lectura que estuviera en camino ya no lo cambia.
  int _lectura = 0;
  GpsNoDisponible? _errorGps;

  /// El fallo del GPS es que falta el permiso.
  bool _sinPermiso = false;

  /// Falló con un punto ya puesto en el mapa: se dice ahí.
  bool _gpsFalloAqui = false;

  /// Lo último que se pidió al GPS fue sin contar lo corregido a mano.
  bool _soloGps = false;
  Lugar? _lugar;

  /// El nombre del sitio que escribió, mientras el punto sea ese.
  String? _nombre;
  bool _buscandoLugar = false;
  bool _lejos = false;
  Fallo? _fallo;
  String? _errorGuardar;
  bool _guardando = false;
  Timer? _espera;
  int _consulta = 0;
  late final AppLifecycleListener _ciclo;
  late final _vigia = VigiaUbicacion(
    gps: () => ref.read(gpsProvider),
    alEncender: () => unawaited(_alVolver()),
  );

  @override
  void initState() {
    super.initState();
    quitarAvisoAnterior(context);
    _ciclo = AppLifecycleListener(onResume: () => unawaited(_alVolver()));
    switch (widget.modo) {
      case ModoUbicacion.gps:
        unawaited(_empezar());
      case ModoUbicacion.elegir:
        _vista = _Vista.sinGps;
      case ModoUbicacion.mapa:
        _vista = _Vista.mapa;
        unawaited(Future.microtask(_enElMapa));
    }
  }

  @override
  void dispose() {
    _ciclo.dispose();
    _vigia.mirar(si: false);
    _espera?.cancel();
    super.dispose();
  }

  /// Con el permiso ya dado no se pregunta nada.
  Future<void> _empezar() async {
    final si = await ref.read(gpsProvider).conPermiso();
    if (!mounted) return;
    if (si) return await _irAMiPosicion();
    setState(() => _vista = _Vista.explicar);
  }

  /// Al volver de los ajustes, o al encender la ubicación, se comprueba el GPS, salvo que ya haya elegido un punto a mano. Con
  /// el aviso puesto, lo último que pidió fue que lo buscara el GPS: se sigue.
  Future<void> _alVolver() async {
    final error = _errorGps;
    if (error == null || !error.seArreglaFuera) return;
    if (_buscandoGps) return;
    if (!_gpsFalloAqui && (_lugar != null || _buscandoLugar)) return;
    if (error.sinPermiso && !await ref.read(gpsProvider).conPermiso()) {
      return;
    }
    // Mientras se miraba el permiso pudo elegir un punto.
    if (!mounted || _buscandoGps || _errorGps != error) return;
    if (!_gpsFalloAqui && (_lugar != null || _buscandoLugar)) return;
    await _irAMiPosicion(soloGps: _soloGps);
  }

  /// Con [soloGps] se olvida el punto que se hubiera corregido a mano.
  /// Con [pedir], por un toque: si falta el permiso, lo pide.
  Future<void> _irAMiPosicion({
    bool soloGps = false,
    bool pedir = false,
  }) async {
    final lectura = ++_lectura;
    _soloGps = soloGps;
    final gps = ref.read(gpsProvider);
    setState(() {
      _vista = _Vista.mapa;
      _buscandoGps = true;
      _errorGps = null;
      _gpsFalloAqui = false;
      if (ref.read(ultimaLecturaProvider) case final u?) {
        _mientras ??= (centro: u.lectura.punto, zoom: 17);
      }
    });
    if (_centro == MapaCuba.cuba && _mientras == null) {
      unawaited(_verMientras());
    }
    try {
      final leida = await ref
          .read(busquedaGpsProvider.notifier)
          .leer(pedir: pedir);
      await _conLectura(leida, lectura, soloGps: soloGps);
    } on GpsNoDisponible catch (e) {
      final sinPermiso = e.sinPermiso || !await gps.conPermiso();
      if (!mounted || lectura != _lectura) return;
      setState(() {
        _errorGps = e;
        _sinPermiso = sinPermiso;
        _buscandoGps = false;
        // Con un punto ya elegido, el mapa se queda.
        _gpsFalloAqui = _lugar != null || _buscandoLugar;
        if (!_gpsFalloAqui) _vista = _Vista.sinGps;
      });
    }
  }

  /// Sin lectura del inicio (se abre desde el perfil): su punto, dónde estuvo o su ciudad.
  Future<void> _verMientras() async {
    final sitio = await ref.read(sitioSabidoProvider.future);
    if (!mounted || !_buscandoGps || _centro != MapaCuba.cuba) return;
    if (sitio.centro == MapaCuba.cuba) return;
    setState(() => _mientras = (centro: sitio.centro, zoom: sitio.zoom));
    _mapa.mover(sitio.centro, zoom: sitio.zoom);
  }

  Future<void> _conLectura(
    LecturaGps leida,
    int lectura, {
    bool soloGps = false,
  }) async {
    if (!mounted || lectura != _lectura) return;
    final usuario = ref.read(perfilProvider).value?.id;
    final corregido = soloGps || usuario == null
        ? null
        : await ref
              .read(correccionProvider.notifier)
              .puntoPara(usuario, leida.punto, precision: leida.precision);
    if (!mounted || lectura != _lectura) return;
    _espera?.cancel();
    setState(() {
      _vista = _Vista.mapa;
      _errorGps = null;
      _gpsFalloAqui = false;
      _gps = leida;
      _gpsEn = ref.read(relojProvider)();
      _enGps = corregido == null;
      _nombre = null;
      _buscandoGps = false;
      _lejos = false;
      _centro = corregido ?? leida.punto;
    });
    _mapa.mover(_centro, zoom: 17);
    unawaited(_buscarLugar(_centro));
  }

  /// La posición que se siguió buscando ([BusquedaGps]) ya está. Si puso el punto a mano mientras tanto, manda ese.
  void _alEncontrar(LecturaGps l) {
    if (_buscandoGps || !(_errorGps?.sinLectura ?? false)) return;
    unawaited(_conLectura(l, _lectura, soloGps: _soloGps));
  }

  /// El punto lo pone el usuario, sin esperar al GPS.
  void _aMano() {
    _lectura++;
    _buscandoGps = false;
    _enGps = false;
    _gpsFalloAqui = false;
    _nombre = null;
    if (_errorGps?.sinLectura ?? false) _errorGps = null;
  }

  Future<void> _enElMapa() async {
    setState(() {
      _aMano();
      _vista = _Vista.mapa;
    });
    if (_centro != MapaCuba.cuba) return;
    // De lo que ya se sepa: solo quien se registra empieza por toda Cuba.
    final sitio = await ref.read(sitioSabidoProvider.future);
    if (!mounted || _centro != MapaCuba.cuba || _gps != null) return;
    if (sitio.centro == MapaCuba.cuba) return;
    setState(() => _centro = sitio.centro);
    _mapa.mover(sitio.centro, zoom: sitio.zoom);
    await _buscarLugar(sitio.centro);
  }

  Future<void> _escribirCalle() async {
    final elegida = await EscribirCallePantalla.abrir(
      context,
      cerca: _gps?.punto,
    );
    if (elegida == null || !mounted) return;
    final punto = elegida.lugar?.puntoConocido;
    if (punto == null) return await _enElMapa();
    _espera?.cancel();
    setState(() {
      _aMano();
      _nombre = elegida.lugar?.nombre;
      _lejos = false;
      _centro = punto;
      _vista = _Vista.mapa;
    });
    _mapa.mover(punto, zoom: 17);
    await _buscarLugar(punto);
  }

  /// Al moverse el mapa: espera a que se quede quieto (Nominatim admite 1 consulta por segundo).
  void _alMover(LatLng centro, {required bool conGesto}) {
    if (!conGesto) return;
    _centro = centro;
    // El punto ya es otro: ni la ciudad de antes ni una respuesta en camino valen.
    _consulta++;
    _espera?.cancel();
    final lejos = (_mapa.zoom ?? _zoomCalle) < _zoomCalle;
    if (_enGps ||
        _buscandoGps ||
        _gpsFalloAqui ||
        lejos != _lejos ||
        _buscandoLugar == lejos) {
      setState(() {
        _aMano();
        _lejos = lejos;
        _buscandoLugar = !lejos;
        if (lejos) {
          _lugar = null;
          _fallo = null;
        }
      });
    }
    if (lejos) return;
    _espera = Timer(
      const Duration(milliseconds: 900),
      () => unawaited(_buscarLugar(centro)),
    );
  }

  Future<void> _buscarLugar(LatLng punto) async {
    final consulta = ++_consulta;
    setState(() {
      _buscandoLugar = true;
      _fallo = null;
    });
    Lugar? lugar;
    Fallo? fallo;
    try {
      lugar = await ref.read(geocodificadorProvider).inverso(punto);
    } on Exception catch (e) {
      fallo = Fallo.de(e);
    }
    // Si el mapa se movió otra vez mientras tanto, esta respuesta ya no vale.
    if (!mounted || consulta != _consulta) return;
    setState(() {
      _lugar = lugar;
      _fallo = fallo;
      _buscandoLugar = false;
    });
  }

  /// La del inicio vale para saber desde dónde se corrigió, si es de hace poco.
  static const _valeLectura = Duration(minutes: 5);

  /// Dónde decía el GPS que estaba: sin lectura aquí, la que tuviera el inicio.
  LatLng? get _dondeDeciaElGps {
    if (_gps case final gps?) return gps.punto;
    final u = ref.read(ultimaLecturaProvider);
    return u != null &&
            ref.read(relojProvider)().difference(u.en).abs() < _valeLectura
        ? u.lectura.punto
        : null;
  }

  Future<void> _confirmar() async {
    final lugar = _lugar;
    if (lugar == null) return;
    final usuario = ref.read(perfilProvider).value?.id;
    final ciudad = ref.read(perfilProvider).value?.ciudad;
    final correccion = ref.read(correccionProvider.notifier);
    PuntoConfirmado? antes;
    setState(() {
      _guardando = true;
      _errorGuardar = null;
    });
    try {
      // Antes que el perfil: al guardarlo puede abrirse el inicio, que ya lo necesita.
      if (usuario != null) {
        antes = await correccion.confirmado(usuario, ciudad);
        await correccion.confirmar(
          usuario: usuario,
          punto: _centro,
          nombre: _nombre ?? lugar.direccion,
          ciudad: lugar.ciudad,
        );
      }
      if (_enGps || usuario == null) {
        await correccion.borrar();
      } else {
        await correccion.guardar(
          usuario: usuario,
          punto: _centro,
          gps: _dondeDeciaElGps,
        );
      }
      if (!mounted) return;
      await ref
          .read(perfilProvider.notifier)
          .guardarUbicacion(_centro, lugar.ciudad);
      // Con la que se corrigió, y no con una de antes: el inicio y el pedido parten de ella.
      if ((_gps, _gpsEn) case (final gps?, final en?) when !_enGps) {
        ref.read(ultimaLecturaProvider.notifier).poner(gps, en);
      }
      correccion.avisar();
      // En el alta el router sigue solo; si se vino a corregirla, se vuelve.
      if (!mounted) return;
      if (context.canPop()) {
        context.pop();
      } else {
        context.go(Rutas.inicio);
      }
    } on RegistroFallido catch (e) {
      await correccion.borrar();
      if (usuario != null) await correccion.deshacer(usuario, antes);
      if (mounted) setState(() => _errorGuardar = e.mensaje);
    } finally {
      if (mounted) setState(() => _guardando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    _vigia.mirar(si: _errorGps?.apagada ?? false);
    ref.listen(busquedaGpsProvider, (_, b) {
      if (b.encontrada case final l?) _alEncontrar(l);
    });
    return switch (_vista) {
      _Vista.comprobando => const Scaffold(body: SizedBox.expand()),
      _Vista.explicar => _explicar(context),
      _Vista.sinGps => _sinGps(context),
      _Vista.mapa => _enMapa(context),
    };
  }

  bool get _conductor =>
      ref.watch(perfilProvider.select((v) => v.value?.rol)) == Rol.conductor;

  /// En el alta es el último paso; desde el perfil no hay pasos.
  Widget? get _paso {
    if (context.canPop()) return null;
    final total = _conductor ? 3 : 2;
    return PasoRegistro(paso: total, total: total);
  }

  Widget _ayuda(GuiaAyuda guia, {bool vidrio = false}) =>
      BotonAyuda(key: ValueKey(guia.id), guia: guia, vidrio: vidrio);

  Widget? get _cabecera => context.canPop()
      ? Cabecera(titulo: 'Mi ubicación', accion: _ayuda(guiaUbicacionSinMapa))
      : null;

  /// En el alta no hay cabecera: el «?» va junto a los pasos.
  List<Widget> get _pasosYAyuda => [
    if (_paso case final paso?) ...[
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: paso),
          const SizedBox(width: Medidas.s),
          _ayuda(guiaUbicacionSinMapa),
        ],
      ),
      const SizedBox(height: Medidas.m),
    ],
  ];

  Widget _boton(
    String clave,
    String texto,
    IconData icono,
    VoidCallback alPulsar, {
    TipoBoton tipo = TipoBoton.primario,
  }) => Boton(
    key: Key(clave),
    texto: texto,
    icono: icono,
    tipo: tipo,
    alPulsar: alPulsar,
  );

  Widget _botonEscribir({TipoBoton tipo = TipoBoton.tonal}) => _boton(
    'boton-escribir-calle',
    'Escribir mi calle',
    Icons.search,
    _escribirCalle,
    tipo: tipo,
  );

  Widget _explicar(BuildContext context) {
    final conductor = _conductor;
    return PantallaConPie(
      cabecera: _cabecera,
      cuerpo: [
        ..._pasosYAyuda,
        Semantics(
          header: true,
          child: Text(
            '¿Dónde estás?',
            style: Theme.of(context).textTheme.headlineSmall,
          ),
        ),
        const SizedBox(height: Medidas.sm),
        Text(
          'Usamos tu ubicación para:',
          style: TextStyle(
            fontSize: Letra.cuerpo,
            fontWeight: FontWeight.w500,
            color: Paleta.de(context).tenue,
          ),
        ),
        const SizedBox(height: Medidas.sm),
        for (final (icono, texto) in [
          (
            Icons.near_me,
            conductor
                ? 'Enseñarte las solicitudes cerca'
                : 'Enseñarte los conductores cerca',
          ),
          (
            Icons.hail,
            conductor
                ? 'Decir a los clientes a qué distancia estás'
                : 'Decir dónde recogerte al pedir',
          ),
          (
            Icons.lock,
            conductor
                ? 'Tu punto exacto solo lo ve el cliente con el que viajas'
                : 'El punto exacto solo lo ve el conductor que elijas',
          ),
        ]) ...[
          Row(
            children: [
              IconoCirculo(icono: icono, tono: Tono.acento),
              const SizedBox(width: Medidas.sm),
              Expanded(
                child: Text(
                  texto,
                  style: const TextStyle(
                    fontSize: Letra.cuerpo,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: Medidas.m),
        ],
      ],
      pie: [
        _boton(
          'boton-usar-ubicacion',
          'Usar mi ubicación',
          Icons.my_location,
          () => _irAMiPosicion(pedir: true),
        ),
        const SizedBox(height: Medidas.sm),
        _botonEscribir(),
      ],
    );
  }

  /// Sin GPS se puede seguir: que nadie se quede atascado en el permiso.
  Widget _sinGps(BuildContext context) {
    final error = _errorGps;
    final ajustes = error?.ajustes ?? AjustesGps.ninguno;
    final busqueda = ref.watch(busquedaGpsProvider);
    final buscando = busqueda.buscando && (error?.sinLectura ?? false);
    final titulo = error == null
        ? '¿Dónde estás?'
        : buscando
        ? busqueda.titulo
        : ajustes == AjustesGps.ubicacion
        ? 'La ubicación está apagada'
        : _sinPermiso
        ? 'Sin permiso de ubicación'
        : 'No encontramos tu posición';
    // El motivo solo si añade algo al título.
    final yaDicho =
        ajustes == AjustesGps.ubicacion ||
        _sinPermiso && ajustes == AjustesGps.ninguno;
    TextStyle estilo(Color c) => TextStyle(
      fontSize: Letra.cuerpo,
      fontWeight: FontWeight.w500,
      color: c,
    );
    final p = Paleta.de(context);
    return PantallaConPie(
      cabecera: _cabecera,
      cuerpo: [
        ..._pasosYAyuda,
        const Align(
          alignment: Alignment.centerLeft,
          child: IconoCirculo(
            icono: Icons.location_off,
            tono: Tono.neutro,
            grande: true,
          ),
        ),
        const SizedBox(height: Medidas.m),
        Semantics(
          header: true,
          liveRegion: true,
          child: Text(titulo, style: Theme.of(context).textTheme.headlineSmall),
        ),
        const SizedBox(height: Medidas.s),
        if (error != null && !yaDicho) ...[
          Text(
            buscando ? busqueda.consejo : error.mensaje,
            key: const Key('error-gps'),
            style: estilo(p.texto),
          ),
          const SizedBox(height: Medidas.s),
        ],
        Text(
          '${error == null ? 'E' : 'Puedes seguir: e'}scribe tu ciudad, tu calle o tu barrio y lo marcamos en el mapa. ${_conductor ? 'Para recibir solicitudes sí hará falta el GPS.' : 'Al pedir, eliges tú dónde te recogen.'}',
          style: estilo(p.tenue),
        ),
        const SizedBox(height: Medidas.sm),
        if (ajustes != AjustesGps.ninguno) _enlaceAjustes(ajustes),
        if (!buscando)
          EnlaceAccion(
            key: const Key('boton-reintentar-gps'),
            texto: error == null
                ? 'Buscar con el GPS'
                : _sinPermiso && ajustes == AjustesGps.ninguno
                ? 'Dar permiso'
                : 'Reintentar',
            icono: Icons.refresh,
            alPulsar: () => _irAMiPosicion(pedir: true),
          ),
      ],
      pie: [
        _botonEscribir(tipo: TipoBoton.primario),
        const SizedBox(height: Medidas.sm),
        _boton(
          'boton-elegir-mapa',
          'Elegir en el mapa',
          Icons.map,
          _enElMapa,
          tipo: TipoBoton.tonal,
        ),
      ],
    );
  }

  Widget _enlaceAjustes(AjustesGps ajustes) => EnlaceAccion(
    key: const Key('boton-ajustes-gps'),
    texto: _errorGps!.textoArreglo,
    icono: Icons.settings,
    alPulsar: () => ref.read(gpsProvider).abrirAjustes(ajustes),
  );

  /// Con qué se abre el mapa.
  ({LatLng centro, double zoom}) get _vistaMapa => _centro != MapaCuba.cuba
      ? (centro: _centro, zoom: 17)
      : (_buscandoGps ? _mientras : null) ??
            (centro: _centro, zoom: MapaCuba.zoomCuba);

  Widget _enMapa(BuildContext context) => Scaffold(
    body: MapaConHoja(
      altoPin: PinRecogida.alto,
      // Con el aviso del GPS, los dos botones siguen a la vista aunque quede menos mapa.
      topeRecogida: _gpsFalloAqui ? 0.72 : 0.5,
      mapa: MapaCuba(
        centro: _vistaMapa.centro,
        zoom: _vistaMapa.zoom,
        control: _mapa,
        atribucion: false,
        alMover: _alMover,
        // La punta del pin marca el centro del mapa.
        enCentro: Transform.translate(
          offset: const Offset(0, -29),
          child: const PinRecogida(),
        ),
      ),
      arriba: Padding(
        padding: const EdgeInsets.all(Medidas.m),
        child: Row(
          children: [
            if (context.canPop())
              BotonRedondo(
                icono: Icons.arrow_back,
                descripcion: 'Volver',
                tono: TonoRedondo.vidrio,
                alPulsar: () => context.pop(),
              ),
            const Spacer(),
            _ayuda(guiaUbicacion, vidrio: true),
          ],
        ),
      ),
      abajo: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Medidas.m),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            const Expanded(
              child: Align(
                alignment: Alignment.bottomLeft,
                child: AtribucionOsm(),
              ),
            ),
            const SizedBox(width: Medidas.s),
            BotonUbicarse(
              key: const Key('boton-mi-ubicacion'),
              ubicado: _enGps,
              descripcion: 'Ir a mi ubicación',
              alPulsar: _buscandoGps
                  ? () =>
                        explicarBusqueda(context, ref.read(busquedaGpsProvider))
                  : () => _irAMiPosicion(soloGps: true, pedir: true),
            ),
          ],
        ),
      ),
      hoja: Hoja(
        separacion: Medidas.sm,
        // Dónde está y los botones, a la vista; lo demás, al subir la hoja.
        recogidos: 2,
        children: [_textoLugar(context), _botones(), _estadoGps(), _nota()],
      ),
    ),
  );

  Widget _nota() => Text(
    '${_conductor ? 'Recibirás solicitudes' : 'Verás conductores'} de tu ciudad. Si el pin no está bien, mueve el mapa.',
    style: TextStyle(
      fontSize: Letra.cuerpo,
      fontWeight: FontWeight.w500,
      color: Paleta.de(context).tenue,
    ),
  );

  Widget _botones() {
    final buscando = _buscandoGps || _buscandoLugar;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_errorGuardar case final error?) ...[
          Nota(
            key: const Key('error-guardar-ubicacion'),
            texto: error,
            icono: Icons.error,
            tono: TonoNota.error,
          ),
          const SizedBox(height: Medidas.s),
        ],
        if (_fallo != null && !buscando)
          _boton(
            'boton-reintentar-direccion',
            'Reintentar',
            Icons.refresh,
            () => _buscarLugar(_centro),
          )
        else
          Boton(
            key: const Key('boton-confirmar-ubicacion'),
            texto: buscando
                ? 'Buscando…'
                : _errorGuardar != null
                ? 'Reintentar'
                : 'Confirmar',
            icono: buscando
                ? null
                : _errorGuardar != null
                ? Icons.refresh
                : Icons.check,
            cargando: _guardando,
            alPulsar: _lugar == null || buscando ? null : _confirmar,
          ),
        const SizedBox(height: Medidas.sm),
        _botonEscribir(),
      ],
    );
  }

  Widget _estadoGps() {
    final gps = _gps;
    return Align(
      alignment: Alignment.centerLeft,
      child: _buscandoGps
          ? const Etiqueta(
              texto: 'Buscando tu posición…',
              icono: Icons.gps_not_fixed,
              tono: Tono.neutro,
            )
          : _enGps && gps != null
          ? Etiqueta(
              texto: 'Ubicación activa · precisión ${gps.precision.round()} m',
              icono: Icons.gps_fixed,
            )
          : const Etiqueta(
              texto: 'Punto elegido en el mapa',
              icono: Icons.touch_app,
              tono: Tono.neutro,
            ),
    );
  }

  Widget _textoLugar(BuildContext context) {
    final p = Paleta.de(context);
    final lugar = _lugar;
    final (titulo, detalle) = _buscandoGps
        ? ('Buscando dónde estás…', 'Tarda unos segundos.')
        : _buscandoLugar
        ? ('Buscando la dirección…', 'Tarda unos segundos.')
        : _fallo == Fallo.servidor
        ? (
            'No podemos saber tu ciudad',
            'El servicio de direcciones no responde, no es tu conexión. Prueba en un rato.',
          )
        : _fallo == Fallo.red
        ? (
            'Sin conexión',
            'Tu punto ya está. Falta internet un momento para saber tu ciudad.',
          )
        : _fallo == Fallo.fecha
        ? ('No podemos saber tu ciudad', Fallo.fecha.mensaje)
        : lugar != null
        ? ('Estás en ${lugar.ciudad}', lugar.direccion)
        : _lejos || _centro == MapaCuba.cuba
        ? ('¿Dónde estás?', 'Acerca el mapa hasta tu calle.')
        : ('Aquí no hay una ciudad', 'Mueve el mapa hasta tu calle.');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Con letra muy grande, antes el botón que los pasos.
        if (_paso case final paso?
            when MediaQuery.textScalerOf(context).scale(10) <= 15) ...[
          paso,
          const SizedBox(height: Medidas.s),
        ],
        Semantics(
          liveRegion: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                titulo,
                key: const Key('titulo-lugar'),
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: Medidas.xs),
              Text(
                detalle,
                style: TextStyle(fontSize: Letra.cuerpo, color: p.tenue),
              ),
            ],
          ),
        ),
        if (_errorGps case final error? when _gpsFalloAqui) ...[
          const SizedBox(height: Medidas.s),
          // Con letra muy grande no cabe todo: el enlace ya dice qué pasa. Sin enlace, el aviso se queda.
          if (error.ajustes == AjustesGps.ninguno ||
              MediaQuery.textScalerOf(context).scale(10) <= 15)
            Nota(
              key: const Key('error-gps'),
              texto: error.mensaje,
              icono: Icons.location_off,
              tono: TonoNota.error,
            ),
          if (error.ajustes != AjustesGps.ninguno)
            _enlaceAjustes(error.ajustes),
        ],
      ],
    );
  }
}
