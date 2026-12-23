import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/core/copia_local.dart';
import 'package:soliciviajemoto/core/fallos.dart';
import 'package:soliciviajemoto/core/mapa/encuadre.dart';
import 'package:soliciviajemoto/core/mapa/mapa_cuba.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/barra.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/cabecera.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/core/ui/viaje.dart';
import 'package:soliciviajemoto/features/auth/auth_repositorio.dart';
import 'package:soliciviajemoto/features/cerca/cerca.dart';
import 'package:soliciviajemoto/features/cerca/cerca_control.dart';
import 'package:soliciviajemoto/features/inicio/accesos_rapidos.dart';
import 'package:soliciviajemoto/features/inicio/barra_buscar.dart';
import 'package:soliciviajemoto/features/inicio/cercania.dart';
import 'package:soliciviajemoto/features/inicio/lista_cerca.dart';
import 'package:soliciviajemoto/features/inicio/mapa_cerca.dart';
import 'package:soliciviajemoto/features/inicio/memoria_inicio.dart';
import 'package:soliciviajemoto/features/inicio/posicion_enviada.dart';
import 'package:soliciviajemoto/features/inicio/resumen_cerca.dart';
import 'package:soliciviajemoto/features/inicio/tarjetas_mapa.dart';
import 'package:soliciviajemoto/features/licencia/licencia_pantalla.dart';
import 'package:soliciviajemoto/features/lugares/guardar_lugar_pantalla.dart';
import 'package:soliciviajemoto/features/lugares/lugar.dart';
import 'package:soliciviajemoto/features/lugares/mis_lugares.dart';
import 'package:soliciviajemoto/features/lugares/pedir_a.dart';
import 'package:soliciviajemoto/features/pedidos/pedido_en_curso.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';
import 'package:soliciviajemoto/features/ubicacion/correccion.dart';
import 'package:soliciviajemoto/features/ubicacion/ubicacion.dart';

/// P05 · Inicio del cliente: el mapa con quién hay cerca y, en la hoja, a dónde va y pedir viaje. El mapa va en la app y
/// no gasta datos; quien prefiera la lista se queda con ella. Tocar el mapa es elegir un punto.
///
/// Consulta al abrir, al volver a la app y al tocar «Actualizar»: nunca sola cada cierto tiempo.
class ClienteInicio extends ConsumerStatefulWidget {
  const new({required this.alAbrirPerfil, super.key});

  final VoidCallback alAbrirPerfil;

  @override
  ConsumerState<ClienteInicio> createState() => _ClienteInicioState();
}

class _ClienteInicioState extends ConsumerState<ClienteInicio> {
  /// Al volver a la app antes de esto, no se consulta otra vez.
  static const _descanso = Duration(seconds: 60);

  /// Las posiciones más viejas no se pintan en el mapa.
  static const _caducidad = Duration(minutes: 30);

  late final AppLifecycleListener _ciclo;
  late final Timer _minutero;
  LatLng? _yo;
  GpsNoDisponible? _errorGps;
  CercaniaVista? _vista;
  Fallo? _fallo;
  bool _cargando = false;
  bool _posicionGuardada = false;

  /// null hasta leer lo que eligió la última vez: así no aparece un mapa que se cierra solo.
  bool? _mapaAbierto;
  final _mapa = ControlMapa();
  final _hoja = ControlHoja();
  final _claveCerca = GlobalKey();
  bool _verPista = false;

  /// El punto que tocó en el mapa y cómo se llama (null mientras se busca).
  LatLng? _punto;
  LugarMapa? _lugar;

  /// El transporte que tocó en el mapa o en la lista. Como mucho hay uno de los dos: una sola tarjeta a la vez.
  TransporteEnMapa? _elegido;
  DateTime? _ultimoIntento;

  /// Se volvió a la app con esta pantalla tapada: se consulta al enseñarla.
  bool _pendiente = false;
  bool _visible = true;

  @override
  void initState() {
    super.initState();
    _ciclo = AppLifecycleListener(onResume: _alVolver);
    // Solo repinta «hace N min»; no pide nada.
    _minutero = Timer.periodic(
      const Duration(minutes: 1),
      (_) => setState(() {}),
    );
    unawaited(_recordar());
    unawaited(_actualizar());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Tapada por otra pestaña (IndexedStack) o por otra pantalla encima.
    _visible = Visibility.of(context) && TickerMode.valuesOf(context).enabled;
    if (_visible && _pendiente) {
      _pendiente = false;
      unawaited(Future.microtask(_alVolver));
    }
  }

  @override
  void dispose() {
    _ciclo.dispose();
    _minutero.cancel();
    super.dispose();
  }

  String? get _ciudad => ref.read(perfilProvider).value?.ciudad;

  void _alVolver() {
    if (!mounted) return;
    if (!_visible) {
      _pendiente = true;
      return;
    }
    // Pudo activar la ubicación en los ajustes: se comprueba ya.
    final deAjustes =
        _errorGps != null && _errorGps!.ajustes != AjustesGps.ninguno;
    final ultimo = _ultimoIntento;
    if (!deAjustes &&
        ultimo != null &&
        ref.read(relojProvider)().difference(ultimo).abs() < _descanso) {
      return;
    }
    unawaited(_actualizar());
  }

  /// Lo guardado en el teléfono: la elección del mapa y el último resultado, para enseñar algo sin red.
  Future<void> _recordar() async {
    final memoria = ref.read(memoriaInicioProvider);
    final abierto = await memoria.mapaAbierto();
    final pistaVista = await memoria.pistaVista();
    if (!mounted) return;
    setState(() {
      _mapaAbierto ??= abierto;
      _verPista = !pistaVista;
    });
    final guardado = (await ref.read(cercaProvider.future)).guardado;
    if (!mounted || guardado?.ciudad != _ciudad) return;
    setState(() => _vista ??= guardado?.comoSiempre(yo: _yo));
  }

  Future<void> _actualizar() async {
    final ciudad = _ciudad;
    // Sin ciudad no hay perfil (p. ej. al cerrar la sesión): ni GPS ni red.
    final usuario = ref.read(perfilProvider).value?.id;
    if (_cargando || ciudad == null || usuario == null) return;
    setState(() {
      _cargando = true;
      _errorGps = null;
    });
    try {
      final l = await ref.read(gpsProvider).leer();
      if (!mounted) return;
      final corregido = await ref
          .read(correccionProvider.notifier)
          .puntoPara(usuario, l.punto);
      if (!mounted) return;
      final punto = corregido ?? l.punto;
      setState(() => _yo = punto);
      // El corregido ya se guardó al confirmarlo: el GPS no lo pisa.
      if (corregido == null && !_posicionGuardada) {
        unawaited(_guardarPosicion(punto, usuario));
      }
      await _consultar(punto, ciudad);
    } on GpsNoDisponible catch (e) {
      if (mounted) setState(() => _errorGps = e);
    } finally {
      if (mounted) {
        _ultimoIntento = ref.read(relojProvider)();
        setState(() => _cargando = false);
        // Cambió de ciudad mientras tanto: ese resultado ya no vale.
        if (_ciudad != ciudad) unawaited(_actualizar());
      }
    }
  }

  Future<void> _consultar(LatLng yo, String ciudad) async {
    await ref.read(cercaProvider.notifier).consultar(yo);
    if (!mounted || _ciudad != ciudad) return;
    final cerca = ref.read(cercaProvider).value;
    if (cerca == null) return;
    // Sin red también: lo guardado, con las distancias desde donde está ahora.
    final vista = cerca.guardado?.comoSiempre(yo: yo);
    setState(() {
      _vista = vista;
      _fallo = cerca.fallo;
      // Son otros objetos: sigue elegido el que está en el mismo sitio, si aún sale.
      final antes = _elegido;
      _elegido = antes == null
          ? null
          : vista?.transportes
                .where((t) => t.punto == antes.punto && t.tipo == antes.tipo)
                .firstOrNull;
    });
  }

  /// Una vez al abrir, y solo si el servidor tiene otra. No es imprescindible: al pedir se manda la de ese momento.
  Future<void> _guardarPosicion(LatLng punto, String usuario) async {
    final copia = ref.read(copiaLocalProvider);
    final perfiles = ref.read(perfilRepositorioProvider);
    final ahora = ref.read(relojProvider)();
    _posicionGuardada = true;
    try {
      final datos = await copia.leer(usuario, ParteCopia.posicion);
      if (datos != null &&
          !PosicionEnviada.desde(datos).tocaOtra(punto, ahora)) {
        return;
      }
      await perfiles.actualizarPosicion(punto);
      if (!mounted || ref.read(perfilProvider).value?.id != usuario) return;
      await copia.guardar(
        usuario,
        ParteCopia.posicion,
        PosicionEnviada(punto, ahora).aMapa(),
      );
    } on Exception {
      // Sin red: se manda la próxima vez que se actualice.
      _posicionGuardada = false;
    }
  }

  /// Entre mapa y lista. El transporte elegido sigue elegido; el punto solo tiene sentido en el mapa.
  // Lo llama el control segmentado, que da el valor suelto.
  // ignore: avoid_positional_boolean_parameters
  void _cambiarMapa(bool abierto) {
    if (abierto == _mapaAbierto) return;
    setState(() {
      _mapaAbierto = abierto;
      _punto = null;
      _lugar = null;
    });
    final elegido = _elegido;
    final centro = elegido?.punto ?? _yo;
    if (abierto && centro != null) {
      _mapa.mover(centro, zoom: MapaCuba.zoomInicial);
      if (elegido != null) unawaited(_verElegido(elegido));
    }
    unawaited(
      ref.read(memoriaInicioProvider).guardarMapaAbierto(abierto: abierto),
    );
  }

  Future<void> _tocarMapa(LatLng punto) async {
    // Fuera de Cuba el mapa está vacío: no hay a dónde ir.
    if (!MapaCuba.cubre(punto)) return;
    setState(() {
      _punto = punto;
      _lugar = null;
      _elegido = null;
    });
    // La tarjeta puede tapar donde tocó: se lleva al centro del hueco libre.
    _mapa.mover(punto);
    _hoja.ir(AlturaHoja.recogida);
    _quitarPista();
    final lugar = await nombrar(ref.read(buscadorLugaresProvider), punto);
    // Pudo tocar otro sitio mientras se buscaba.
    if (mounted && _punto == punto) setState(() => _lugar = lugar);
  }

  void _elegir(TransporteEnMapa? t) {
    setState(() {
      _elegido = t;
      _punto = null;
      _lugar = null;
    });
    if (t == null || !(_mapaAbierto ?? false)) return;
    _hoja.ir(AlturaHoja.recogida);
    unawaited(_verElegido(t));
  }

  /// Con menos ya no se distinguen las calles.
  static const _zoomMinimoAmbos = 13.0;

  /// Lo que ocupan los marcadores alrededor de su punto: «Tú» lleva el nombre debajo.
  static const _margenMarcadores = Size(80, 112);

  /// El transporte y «Tú» a la vez, alejando el mapa si hace falta. Si está demasiado lejos, solo él.
  Future<void> _verElegido(TransporteEnMapa t) async {
    // La tarjeta puede ser más alta que lo que había: hay que esperar a que se mida.
    final hueco = await _hoja.hueco();
    if (!mounted || _elegido != t || !(_mapaAbierto ?? false)) return;
    final yo = _yo;
    if (yo != null && hueco != null) {
      final v = encuadrar(
        [yo, t.punto],
        Size(
          hueco.width - _margenMarcadores.width,
          hueco.height - _margenMarcadores.height,
        ),
      );
      if (v.zoom >= _zoomMinimoAmbos) {
        _mapa.mover(v.centro, zoom: v.zoom);
        return;
      }
    }
    _mapa.mover(t.punto);
  }

  void _cerrarTarjeta() => _elegir(null);

  /// Sube la hoja hasta que se ven enteros los detalles de quién hay cerca.
  Future<void> _verDetalles() async {
    if (_punto != null || _elegido != null) {
      _cerrarTarjeta();
      // La hoja tiene que medir lo que vuelve a enseñar antes de saber hasta dónde sube.
      await WidgetsBinding.instance.endOfFrame;
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
    }
    await _hoja.ensenar(_claveCerca);
  }

  void _quitarPista() {
    if (!_verPista) return;
    setState(() => _verPista = false);
    unawaited(ref.read(memoriaInicioProvider).guardarPistaVista());
  }

  /// El punto tocado, aunque aún no se sepa cómo se llama.
  LugarMapa _lugarDe(LatLng punto) =>
      _lugar ?? LugarMapa(nombre: sinNombre, punto: punto);

  void _irAlPunto(LatLng punto) {
    final lugar = _lugarDe(punto);
    _cerrarTarjeta();
    pedirA(context, ref, DestinoViaje(texto: lugar.completo, punto: punto));
  }

  void _recogerEnPunto(LatLng punto) {
    final lugar = _lugarDe(punto);
    _cerrarTarjeta();
    pedirCon(
      context,
      ref,
      (b) => b.recogerEn(
        punto,
        direccion: lugar.conNombre ? lugar.completo : null,
      ),
    );
  }

  Future<void> _guardarPunto(LatLng punto) async {
    final guardado = await GuardarLugarPantalla.abrir(
      context,
      lugar: _lugarDe(punto),
      cerca: _yo,
    );
    if (!guardado || !mounted) return;
    _cerrarTarjeta();
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Guardado en Mis lugares.')));
  }

  @override
  Widget build(BuildContext context) => PopScope(
    // «Atrás» quita la tarjeta antes de salir. En otra pestaña manda InicioPantalla.
    canPop: !_visible || (_punto == null && _elegido == null),
    onPopInvokedWithResult: (salio, _) {
      if (!salio && _visible) _cerrarTarjeta();
    },
    child: _contenido(context),
  );

  Widget _contenido(BuildContext context) {
    // Solo para tenerlo vivo mientras se ve el inicio: se lee al consultar.
    ref.listen(cercaProvider, (_, _) {});
    ref.listen(perfilProvider.select((p) => p.value?.ciudad), (_, ciudad) {
      if (ciudad == null) return;
      setState(() {
        _vista = null;
        _elegido = null;
      });
      unawaited(_actualizar());
    });
    // Corrigió el punto sin cambiar de ciudad.
    ref.listen(correccionProvider, (_, _) => unawaited(_actualizar()));
    final usuario = ref.watch(usuarioProvider).value;
    final ciudad = ref.watch(perfilProvider).value?.ciudad ?? '';
    final nombre = usuario?.nombre.trim().split(RegExp(r'\s+')).first ?? '';
    final arriba = Row(
      children: [
        Expanded(
          child: Align(
            alignment: Alignment.centerLeft,
            child: _ChipCiudad(ciudad: ciudad),
          ),
        ),
        const SizedBox(width: Medidas.s),
        Semantics(
          button: true,
          label: 'Tu perfil',
          child: GestureDetector(
            onTap: widget.alAbrirPerfil,
            child: Avatar(iniciales: usuario?.iniciales ?? '?'),
          ),
        ),
      ],
    );
    // Con uno abierto no se puede pedir otro: el botón lleva a ese.
    final conPedido = ref.watch(
      pedidoEnCursoProvider.select((e) => e.value?.abierta ?? false),
    );
    final pedir = Boton(
      key: const Key('boton-pedir'),
      texto: conPedido ? 'Ir a tu pedido' : 'Pedir viaje aquí',
      icono: conPedido ? Icons.sell : Icons.hail,
      alPulsar: () => abrirPedido(context, ref),
    );
    final mapaAbierto = _mapaAbierto;
    // Un instante, al abrir la app.
    if (mapaAbierto == null) return const SizedBox.shrink();
    final buscar = BarraBuscar(
      key: const Key('buscar-inicio'),
      alPulsar: () => buscarYPedir(context, ref, cerca: _yo),
    );
    if (mapaAbierto) {
      final punto = _punto;
      final elegido = _elegido;
      // Un viaje acordado no tiene otro botón que lleve a él: su tarjeta se ve siempre.
      final acordado = ref.watch(
        pedidoEnCursoProvider.select((e) => e.value?.asignada ?? false),
      );
      final yo = _yo;
      final letraGrande = MediaQuery.textScalerOf(context).scale(10) > 15;
      return MapaConHoja(
        control: _hoja,
        altoPin: punto == null ? 0 : PinRecogida.alto,
        mapa: MapaCerca(
          yo: yo,
          transportes: _transportesEnMapa(),
          edad: _edad,
          control: _mapa,
          sinGps: _errorGps != null,
          punto: punto,
          elegido: elegido,
          alTocar: _tocarMapa,
          alElegir: _elegir,
        ),
        arriba: Padding(
          padding: const EdgeInsets.all(Medidas.m),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              arriba,
              const SizedBox(height: Medidas.s),
              // Una sola línea sobre el mapa. La primera vez es la pista; al tocar el mapa o quitarla, quién hay cerca.
              if (_verPista && yo != null)
                PildoraMapa(
                  key: const Key('cerrar-pista'),
                  texto: 'Toca el mapa para elegir un punto',
                  icono: Icons.touch_app,
                  ayuda: 'Quitar este aviso',
                  cerrable: true,
                  alPulsar: _quitarPista,
                )
              else
                PildoraMapa(
                  key: const Key('pildora-cerca'),
                  texto: _errorGps != null
                      ? 'Sin GPS'
                      : lineaCerca(
                          _vista,
                          ahora: ref.read(relojProvider)(),
                          fallo: _fallo,
                        ),
                  icono: _aspectoCerca().$1,
                  ayuda: 'Ver los detalles',
                  alPulsar: _verDetalles,
                ),
            ],
          ),
        ),
        abajo: PieMapa(
          alCentrar: yo == null
              ? null
              : () => _mapa.mover(yo, zoom: MapaCuba.zoomInicial),
        ),
        // Una sola tarjeta a la vez: la de lo que se tocó sustituye a lo demás.
        hoja: punto != null
            ? Hoja(
                recogidos: 1,
                children: [
                  TarjetaPunto(
                    lugar: _lugar,
                    metros: yo == null ? null : const Distance()(yo, punto),
                    conPedido: conPedido,
                    alIr: () => _irAlPunto(punto),
                    alRecoger: () => _recogerEnPunto(punto),
                    alGuardar: () => _guardarPunto(punto),
                    alCerrar: _cerrarTarjeta,
                  ),
                ],
              )
            : elegido != null
            ? Hoja(
                separacion: Medidas.sm,
                recogidos: 2,
                children: [
                  TarjetaTransporte(
                    transporte: elegido,
                    edad: _edad,
                    alCerrar: _cerrarTarjeta,
                  ),
                  pedir,
                ],
              )
            : Hoja(
                separacion: Medidas.s,
                // Con la letra muy grande, los dos juntos se comerían más de medio mapa: recogida, solo el principal.
                recogidos: (letraGrande ? 1 : 2) + (acordado ? 1 : 0),
                children: [
                  if (!letraGrande) buscar,
                  pedir,
                  const AvisoPedidoEnCurso(),
                  if (letraGrande) buscar,
                  const AvisoLicencia(),
                  if (!conPedido) AccesosRapidos(cerca: yo, enFila: true),
                  KeyedSubtree(
                    key: _claveCerca,
                    child: _cerca(mapaAbierto: true),
                  ),
                ],
              ),
      );
    }
    // En horizontal no queda alto para un botón fijo: va antes de los detalles.
    final baja = PantallaConPie.esBaja(context);
    return SafeArea(
      bottom: false,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: Medidas.anchoMaximo),
          child: Column(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(Medidas.m),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      arriba,
                      const SizedBox(height: Medidas.l),
                      const AvisoLicencia(),
                      const AvisoPedidoEnCurso(),
                      const SizedBox(height: Medidas.s),
                      _saludo(nombre),
                      const SizedBox(height: Medidas.s),
                      buscar,
                      if (!conPedido) ...[
                        const SizedBox(height: Medidas.s),
                        AccesosRapidos(cerca: _yo),
                      ],
                      const SizedBox(height: Medidas.m),
                      if (baja) ...[pedir, const SizedBox(height: Medidas.m)],
                      _cerca(mapaAbierto: false),
                    ],
                  ),
                ),
              ),
              if (!baja)
                Padding(padding: const EdgeInsets.all(Medidas.m), child: pedir),
            ],
          ),
        ),
      ),
    );
  }

  Duration get _edad {
    final vista = _vista;
    return vista == null
        ? Duration.zero
        : ref.read(relojProvider)().difference(vista.hora);
  }

  List<TransporteEnMapa> _transportesEnMapa() => [
    for (final t in _vista?.transportes ?? const <TransporteEnMapa>[])
      if (_edad + Duration(minutes: t.haceMin) <= _caducidad) t,
  ];

  Widget _saludo(String nombre) => Text(
    nombre.isEmpty ? saludo() : '${saludo()}, $nombre',
    style: TextStyle(
      fontSize: Letra.pequeno,
      fontWeight: FontWeight.w600,
      color: Paleta.de(context).tenue,
    ),
  );

  (IconData, Tono) _aspectoCerca() {
    final primero = _vista?.transportes.firstOrNull;
    return _errorGps != null
        ? (Icons.gps_off, Tono.peligro)
        : _fallo != null
        ? (Icons.cloud_off, Tono.peligro)
        : primero == null
        ? (Icons.commute, Tono.neutro)
        : (primero.tipo.icono, Tono.exito);
  }

  Widget _cerca({required bool mapaAbierto}) {
    final errorGps = _errorGps;
    final (titulo, detalle) = errorGps != null
        ? ('Sin GPS', errorGps.mensaje)
        : textosCerca(_vista, ahora: ref.read(relojProvider)(), fallo: _fallo);
    final (icono, tono) = _aspectoCerca();
    final transportes = _transportesEnMapa();
    return ResumenCerca(
      titulo: titulo,
      detalle: detalle,
      icono: icono,
      tono: tono,
      cargando: _cargando,
      mapaAbierto: mapaAbierto,
      alActualizar: _actualizar,
      alCambiarMapa: _cambiarMapa,
      hayCerca: transportes.isNotEmpty,
      alActivarGps: errorGps == null || errorGps.ajustes == AjustesGps.ninguno
          ? null
          : () => ref.read(gpsProvider).abrirAjustes(errorGps.ajustes),
      lista: mapaAbierto || transportes.isEmpty
          ? null
          : ListaCerca(
              transportes: transportes,
              edad: _edad,
              elegido: _elegido,
              alElegir: _elegir,
              alVerEnMapa: () => _cambiarMapa(true),
            ),
    );
  }
}

class _ChipCiudad extends StatelessWidget {
  const new({required this.ciudad});

  final String ciudad;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    return Container(
      constraints: const BoxConstraints(minHeight: 48),
      padding: const EdgeInsets.symmetric(
        horizontal: Medidas.m,
        vertical: Medidas.xs,
      ),
      decoration: BoxDecoration(
        color: p.vidrio,
        borderRadius: BorderRadius.circular(Medidas.radioPildora),
        border: Border.all(color: p.borde),
        boxShadow: p.sombraElevada,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.location_on, size: 20, color: p.acento),
          const SizedBox(width: Medidas.s),
          Flexible(
            child: Text(
              ciudad,
              // Con letra grande, «Santiago de Cuba» pasa a dos líneas en vez de cortarse.
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: Letra.cuerpo,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
