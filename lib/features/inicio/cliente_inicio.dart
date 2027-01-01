import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/core/ayuda/boton_ayuda.dart';
import 'package:soliciviajemoto/core/ayuda/pasos.dart';
import 'package:soliciviajemoto/core/copia_local.dart';
import 'package:soliciviajemoto/core/fallos.dart';
import 'package:soliciviajemoto/core/mapa/encuadre.dart';
import 'package:soliciviajemoto/core/mapa/mapa_cuba.dart';
import 'package:soliciviajemoto/core/mapa/motor_mapa.dart';
import 'package:soliciviajemoto/core/red/aviso_red.dart';
import 'package:soliciviajemoto/core/red/espera_red.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/core/router/rutas.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/core/ui/viaje.dart';
import 'package:soliciviajemoto/core/ui/iconos.dart'
    show claveOtros, iconoDeClave;
import 'package:soliciviajemoto/features/cerca/cerca.dart';
import 'package:soliciviajemoto/features/cerca/cerca_control.dart';
import 'package:soliciviajemoto/features/cerca/conductor_elegido.dart';
import 'package:soliciviajemoto/features/cerca/ficha.dart';
import 'package:soliciviajemoto/features/cerca/filtro_control.dart';
import 'package:soliciviajemoto/features/cerca/filtros_cerca.dart';
import 'package:soliciviajemoto/features/conductores/conductores_repositorio.dart'
    show ConductorGuardado;
import 'package:soliciviajemoto/features/conductores/contactar.dart';
import 'package:soliciviajemoto/features/conductores/mis_conductores.dart';
import 'package:soliciviajemoto/features/funciones/funciones.dart';
import 'package:soliciviajemoto/features/inicio/cercania.dart';
import 'package:soliciviajemoto/features/inicio/hojas_inicio.dart';
import 'package:soliciviajemoto/features/inicio/lista_cerca.dart';
import 'package:soliciviajemoto/features/inicio/mapa_cerca.dart';
import 'package:soliciviajemoto/features/inicio/memoria_inicio.dart';
import 'package:soliciviajemoto/features/inicio/piezas_inicio.dart';
import 'package:soliciviajemoto/features/inicio/posicion_enviada.dart';
import 'package:soliciviajemoto/features/inicio/refresco_mapa.dart';
import 'package:soliciviajemoto/features/inicio/resumen_cerca.dart';
import 'package:soliciviajemoto/features/inicio/tarjetas_mapa.dart';
import 'package:soliciviajemoto/features/lugares/guardar_lugar_pantalla.dart';
import 'package:soliciviajemoto/features/lugares/lugar.dart';
import 'package:soliciviajemoto/features/lugares/mis_lugares.dart';
import 'package:soliciviajemoto/features/lugares/pedir_a.dart';
import 'package:soliciviajemoto/features/negocios/negocio.dart';
import 'package:soliciviajemoto/features/negocios/negocio_hoja.dart';
import 'package:soliciviajemoto/features/negocios/negocios_repositorio.dart';
import 'package:soliciviajemoto/features/pedidos/borrador.dart';
import 'package:soliciviajemoto/features/pedidos/formato.dart'
    show primerNombre, unosMinutos;
import 'package:soliciviajemoto/features/pedidos/domicilio_listas.dart';
import 'package:soliciviajemoto/features/pedidos/pedir_domicilio.dart';
import 'package:soliciviajemoto/features/pedidos/pedido_en_curso.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart'
    show EnlaceAccion, Nota, NotaPrimero;
import 'package:soliciviajemoto/features/pedidos/piezas_viaje.dart'
    show letraMuyGrande;
import 'package:soliciviajemoto/features/perfil/perfil.dart';
import 'package:soliciviajemoto/features/rutas/camino.dart';
import 'package:soliciviajemoto/features/rutas/rutas.dart' show rutasProvider;
import 'package:soliciviajemoto/features/ubicacion/bajo_techo.dart';
import 'package:soliciviajemoto/features/ubicacion/boton_ubicarse.dart';
import 'package:soliciviajemoto/features/ubicacion/busqueda_gps.dart';
import 'package:soliciviajemoto/features/ubicacion/ciudad_gps.dart';
import 'package:soliciviajemoto/features/ubicacion/correccion.dart';
import 'package:soliciviajemoto/features/ubicacion/sitio_sabido.dart';
import 'package:soliciviajemoto/features/ubicacion/ubicacion.dart';
import 'package:soliciviajemoto/features/ubicacion/ubicacion_pantalla.dart'
    show ModoUbicacion;
import 'package:soliciviajemoto/features/ubicacion/vigia_ubicacion.dart';

part 'cliente_acciones.dart';
part 'cliente_camara.dart';
part 'cliente_consultas.dart';

/// P05 · Inicio del cliente: arriba, qué se pide; en el mapa, quién hay cerca; en la hoja, los tres primeros, «¿A dónde
/// vas?» y sus lugares. El mapa va en la app
/// y no gasta datos. La hoja abierta es la lista de los cercanos, y bajarla es volver al mapa; el teléfono recuerda cómo se
/// dejó. Tocar el mapa es elegir un punto.
///
/// Cuándo se consulta está en [_Consultas]; a dónde mira el mapa, en [_Camara]; lo que se toca, en [_Acciones].
class ClienteInicio extends ConsumerStatefulWidget {
  const new({this.alMostrar, super.key});

  /// Se abrió un conductor desde otro sitio: esta pestaña tiene que quedar delante.
  final VoidCallback? alMostrar;

  @override
  ConsumerState<ClienteInicio> createState() => _ClienteInicioState();
}

class _ClienteInicioState extends _Base
    with SingleTickerProviderStateMixin, _Consultas, _Camara, _Acciones {
  late final AppLifecycleListener _ciclo;
  late final Timer _minutero;
  late final Timer _esperaGps;

  /// Hasta el lugar tocado, o el del conductor elegido hasta aquí. Al avanzar solo se repintan la línea y su texto.
  late final Camino _camino;

  /// Lo que dice el botón con un pedido abierto. El número sale de la última vez que se miraron sus ofertas.
  String _verPedido = '';

  @override
  void initState() {
    super.initState();
    _camino = Camino(ref.read(rutasProvider), reloj: ref.read(relojProvider));
    _prepararCamara();
    _ciclo = AppLifecycleListener(
      onResume: _alTenerFoco,
      onShow: _alMostrar,
      onHide: _alEsconder,
    );
    // Solo repinta «hace N min»; no pide nada. Tapada no hace falta: al volver a verse se reconstruye igual.
    _minutero = Timer.periodic(const Duration(minutes: 1), (_) {
      if (_visible && _delante) setState(() {});
    });
    _esperaGps = Timer(_Consultas._tardaGps, _ensenarSabido);
    unawaited(_recordar());
    unawaited(_ensenarPunto());
    unawaited(_actualizar());
    _oyeApagar = ref
        .read(gpsProvider)
        .apagada()
        // Sin aviso queda como antes: se sabe al tocar «Actualizar».
        .listen((_) => unawaited(_alApagar()), onError: (Object _) {});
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
    if (_visible) {
      unawaited(Future.microtask(_abrirDeFuera));
    } else if (_fallo == Fallo.red) {
      _espera.dejar();
      _pendiente = true;
    }
    _ajustarVivo();
  }

  @override
  void dispose() {
    _ciclo.dispose();
    _alejar.dispose();
    _camino.cerrar();
    _minutero.cancel();
    _esperaGps.cancel();
    _refresco.cerrar();
    _vigia.mirar(si: false);
    unawaited(_oyeApagar?.cancel());
    unawaited(_pasos?.cancel());
    _espera.dejar();
    super.dispose();
  }

  void _alMostrar() {
    _delante = true;
    _ajustarVivo();
    setState(() {});
  }

  void _alEsconder() {
    _delante = false;
    _salio = true;
    _espera.dejar();
    _ajustarVivo();
  }

  @override
  Widget build(BuildContext context) => PopScope(
    // «Atrás» quita la tarjeta o la lista antes de salir. En otra pestaña manda InicioPantalla.
    canPop:
        !_visible ||
        _vista == null ||
        (_vista == _Vista.mapa &&
            _punto == null &&
            _elegido == null &&
            _negocio == null),
    onPopInvokedWithResult: (salio, _) {
      if (!salio && _visible) _atras();
    },
    // Cualquier toque cuenta, también sobre el mapa o la hoja.
    child: Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) {
        _dejarQuieto();
        _refresco.tocar();
      },
      child: _contenido(context),
    ),
  );

  /// Solo hay camino con algo elegido y el mapa delante; al cerrar la tarjeta se quita y lo que se calculaba se descarta.
  void _ponerCamino(LatLng? punto, TransporteEnMapa? conductor) {
    final yo = _yo;
    final precision = _corregido ? 15.0 : _lectura?.precision ?? 15.0;
    final viene = punto == null && yo != null ? conductor : null;
    final quien = viene == null ? null : _elegido;
    // Después: avisa a otros widgets, y no se puede mientras se construyen.
    scheduleMicrotask(() {
      if (!mounted) return;
      if (viene != null) {
        return _camino.ir(
          desde: viene.punto,
          hasta: yo,
          tipo: viene.tipo,
          // La suya es aproximada.
          precision: math.max(50, precision),
          quien: quien,
        );
      }
      _camino.ir(
        desde: punto == null ? null : yo,
        hasta: punto,
        tipo: TipoTransporte.moto,
        precision: precision,
      );
    });
  }

  Widget _contenido(BuildContext context) {
    _vigia.mirar(si: _errorGps?.apagada ?? false);
    ref
      ..watch(cercaProvider)
      ..listen(conductorElegidoProvider, (_, ficha) {
        // No se puede cambiar un proveedor mientras avisa.
        if (ficha != null) unawaited(Future.microtask(_abrirDeFuera));
      })
      ..listen(perfilProvider.select((p) => p.value?.ciudad), (_, ciudad) {
        if (ciudad == null) return;
        _siguiendo = true;
        // Lo tocado en el mapa era de la otra ciudad.
        _quitarTarjeta();
        if (_yo case final yo? when _ubicado) _mapa.mover(yo);
        unawaited(_actualizar());
      })
      ..listen(busquedaGpsProvider, (_, b) {
        if (b.encontrada case final l?) unawaited(_alEncontrar(l));
        // Lo que se dice de la búsqueda cambia.
        if (!_ubicado) setState(() {});
      })
      // Dijo que sigue en su punto.
      ..listen(puntoRenovadoProvider, (_, _) => unawaited(_releerPunto()))
      // Corrigió el punto sin cambiar de ciudad.
      ..listen(correccionProvider, (_, _) {
        _siguiendo = true;
        unawaited(_alCorregir());
      });
    ref.listen(
      pedidoEnCursoProvider.select((e) => e.value?.abierta ?? false),
      // Lo que enseña la hoja es otra cosa: se ve desde el principio.
      (_, _) {
        if (_vista == _Vista.mapa) _hoja.ir(AlturaHoja.recogida);
      },
    );
    final filtro = ref.watch(filtroCercaProvider);
    // Con uno abierto no se puede pedir otro: se va a ese.
    final (conPedido, caduca, ofertas) = ref.watch(
      pedidoEnCursoProvider.select(
        (e) => (
          e.value?.abierta ?? false,
          e.value?.caduca,
          e.value?.ofertas?.cuantas ?? 0,
        ),
      ),
    );
    _verPedido = ofertas == 0 || caduca == null || !caduca.isAfter(_ahora)
        ? 'Ir a tu pedido'
        : ofertas == 1
        ? 'Ver el precio'
        : 'Ver los $ofertas precios';
    final vista = _vista;
    // Un instante, al abrir la app.
    if (vista == null) return const SizedBox.shrink();
    final todos = _todos();
    final elegido = _elegidoDe(todos);
    // El elegido sale aunque no entre en los filtros: se pudo abrir desde fuera.
    final conductores = [
      for (final c in todos)
        if (c.indice == elegido?.indice ||
            filtro.deja(c.transporte.tipo, c.distancia))
          c,
    ];
    final punto = _punto;
    final yo = _yo;
    final servicios = _servicios(conPedido: conPedido);
    // Uno solo, o el que se recordaba está apagado: un viaje.
    final servicio = servicios.contains(_servicio) ? _servicio : Servicio.viaje;
    // Si el servidor no dice quién los lleva, salen todos.
    final llevan = servicio == Servicio.domicilio
        ? conductores.where((c) => c.transporte.lleva).length
        : 0;
    final enElMapa = [
      for (final c in conductores)
        if (vista == _Vista.lista ||
            c.indice == elegido?.indice ||
            servicio != Servicio.negocios &&
                (llevan == 0 || c.transporte.lleva))
          c,
    ];
    final negocios = servicio == Servicio.negocios
        ? _negociosCerca()
        : const <Negocio>[];
    // Con «Negocios» apagado mientras tanto, no cuenta.
    final negocio = servicio == Servicio.negocios ? _negocio : null;
    if (vista == _Vista.mapa) {
      _ponerCamino(punto ?? negocio?.punto, elegido?.transporte);
    } else {
      _ponerCamino(null, null);
    }
    final hoja = switch (vista) {
      _Vista.lista => _hojaLista(
        todos,
        conductores,
        filtro,
        elegido,
        conPedido: conPedido,
      ),
      _Vista.mapa when punto != null => _hojaPunto(punto, conPedido: conPedido),
      _Vista.mapa when _elegido != null => _hojaElegido(
        elegido,
        conPedido: conPedido,
      ),
      _Vista.mapa when servicio == Servicio.domicilio => _hojaDomicilio(llevan),
      _Vista.mapa when negocio != null => Hoja(
        recogidos: 1,
        children: [
          TarjetaNegocio(
            key: ValueKey('tarjeta-${negocio.id}'),
            negocio: negocio,
            desde: _desdeNegocios,
            puedePedir: !conPedido,
            alCerrar: _cerrarTarjeta,
          ),
        ],
      ),
      _Vista.mapa when servicio == Servicio.negocios => _hojaNegocios(
        negocios,
        conPedido: conPedido,
      ),
      _Vista.mapa => _hojaViaje(
        todos,
        conductores,
        filtro,
        conPedido: conPedido,
      ),
    };
    final pie = _tumbado ? null : _pie(conPedido: conPedido, elegido: elegido);
    return Column(
      children: [
        Expanded(
          child: NotificationListener<DraggableScrollableNotification>(
            onNotification: _alMoverHoja,
            child: MapaConHoja(
              control: _hoja,
              inicial: vista == _Vista.lista
                  ? _alturaLista
                  : AlturaHoja.recogida,
              altoPin: punto == null ? 0 : PinRecogida.alto,
              // Hasta los lugares, también con la letra al 140 %. Con un aviso sobre el mapa hace falta más sitio arriba.
              topeRecogida:
                  vista == _Vista.mapa &&
                      punto == null &&
                      !_refresco.pausado &&
                      _pildoraProblema() == null &&
                      _confirmado == null
                  ? 0.6
                  : 0.5,
              mapa: MapaCerca(
                yo: yo,
                precision: _corregido ? null : _lectura?.precision,
                corregido: _corregido,
                conductores: enElMapa,
                otros: _marcadoresNegocios(negocios),
                control: _mapa,
                confirmado: _confirmado,
                sabido: _sabido,
                punto: punto,
                elegido: elegido,
                trazo: _camino.trazo,
                alTocar: _tocarMapa,
                alElegir: _elegir,
                alMover: (_, {required conGesto}) {
                  if (conGesto) _siguiendo = _irAYo = false;
                },
              ),
              arriba: _arriba(servicios, servicio, conPedido: conPedido),
              abajo: PieMapa(
                control: _mapa,
                yo: yo,
                ubicado: _ubicado,
                sinGps: _errorGps != null,
                buscando: _afinando ? true : null,
                alUbicarse: _ubicarse,
                pildora: _pildora(),
              ),
              hoja: hoja,
            ),
          ),
        ),
        ?pie,
      ],
    );
  }

  bool get _tumbado {
    final ventana = View.of(context).physicalSize;
    return ventana.width > ventana.height;
  }

  /// Poco alto para la letra que hay: en la hoja recogida solo cabe lo principal, y lo demás va debajo.
  bool get _apretado {
    final alto = MediaQuery.sizeOf(context).height;
    final escala = MediaQuery.textScalerOf(context).scale(10) / 10;
    return !_tumbado && (escala > 1.5 || alto / escala < 500);
  }

  // Sobre el mapa.

  /// Lo que se puede pedir. Con un pedido abierto no se manda otro.
  List<Servicio> _servicios({required bool conPedido}) {
    final (domicilio, negocios) = ref.watch(
      funcionesProvider.select((f) => (f.domicilio != null, f.negocios)),
    );
    return [
      Servicio.viaje,
      if (domicilio && !conPedido) Servicio.domicilio,
      if (negocios) Servicio.negocios,
    ];
  }

  /// Qué se pide, si hay más de una cosa, y lo que pasa. Con una tarjeta o la lista delante no hace falta nada.
  Widget _arriba(
    List<Servicio> servicios,
    Servicio servicio, {
    required bool conPedido,
  }) {
    final enMapa = _vista == _Vista.mapa && _elegido == null && _punto == null;
    final pausa = _refresco.pausado ? _pildoraPausa() : null;
    final confirmado = _confirmado;
    final pregunta =
        enMapa && !conPedido && confirmado != null && confirmado.viejo(_ahora)
        ? PreguntaPunto(
            punto: confirmado,
            ahora: _ahora,
            alSeguir: _sigoAqui,
            alCambiar: () => _decirDonde(ModoUbicacion.elegir),
          )
        : null;
    // Con la letra muy grande solo cabe una cosa.
    final linea = pregunta != null && _apretado
        ? null
        : pausa ?? (enMapa ? _pildoraProblema() : null);
    final selector = enMapa && servicios.length > 1
        ? SelectorServicio(
            key: const Key('selector-servicio'),
            servicios: servicios,
            elegido: servicio,
            alElegir: (s) => unawaited(_cambiarServicio(s)),
          )
        : null;
    return Padding(
      padding: const EdgeInsets.all(Medidas.m),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child:
                    selector ??
                    Align(alignment: Alignment.topLeft, child: linea),
              ),
              const SizedBox(width: Medidas.s),
              _botonAyuda(),
            ],
          ),
          if (selector != null && linea != null) ...[
            const SizedBox(height: Medidas.s),
            linea,
          ],
          if (pregunta != null) ...[
            const SizedBox(height: Medidas.s),
            pregunta,
          ] else if (enMapa &&
              !conPedido &&
              pausa == null &&
              !_ubicado &&
              linea != null &&
              !_apretado &&
              _fallo != null) ...[
            const SizedBox(height: Medidas.s),
            _pildoraFallo(),
          ],
        ],
      ),
    );
  }

  /// El «?». Solo sale solo con el mapa sin nada encima, sabiendo que no tiene ningún pedido y con un punto: antes faltan
  /// partes que explicar.
  Widget _botonAyuda() {
    final guia = switch (_vista) {
      _Vista.lista => guiaCerca,
      _ when _punto != null => guiaPunto,
      _ when _elegido != null => guiaConductor,
      _ when _negocio != null => guiaNegocio,
      _ when ref.read(pedidoEnCursoProvider).value != null =>
        guiaInicioConPedido,
      _ => guiaInicioCliente,
    };
    return BotonAyuda(
      key: ValueKey(guia.id),
      guia: guia,
      // Solo el inicio sale solo.
      puedeSola: guia != guiaInicioCliente
          ? null
          : () {
              final pedido = ref.read(pedidoEnCursoProvider);
              return pedido.hasValue &&
                  _yo != null &&
                  _punto == null &&
                  _delante;
            },
      enViaje: () =>
          mounted &&
          (ref.read(pedidoEnCursoProvider).value != null ||
              ref.read(pedidoSinEnviarProvider) != null),
    );
  }

  /// La búsqueda en marcha, si aún no se sabe dónde está.
  EstadoBusqueda? get _busqueda {
    if (_ubicado) return null;
    final busqueda = ref.read(busquedaGpsProvider);
    return busqueda.ocupada ||
            busqueda.apagada && (_errorGps?.sinLectura ?? false)
        ? busqueda
        : null;
  }

  /// Lo que hay que arreglar para tener GPS; null si no falta nada o se está buscando.
  GpsNoDisponible? get _porArreglar => switch (_busqueda) {
    null => _errorGps,
    final b => b.apagada ? gpsApagado : null,
  };

  /// Tocó «Sí» aquí o en el pedido.
  Future<void> _releerPunto() async {
    final usuario = ref.read(perfilProvider).value?.id;
    if (usuario == null) return;
    // Solo el punto: el sitio entero se quedaría cargando sin nadie que lo escuche.
    final punto = await ref
        .read(correccionProvider.notifier)
        .confirmado(usuario, _ciudad);
    if (mounted && _confirmado != null) {
      setState(() => _confirmado = punto ?? _confirmado);
    }
  }

  Widget _pildoraPausa() => PildoraMapa(
    key: const Key('mapa-en-pausa'),
    texto: 'En pausa · actualizar',
    icono: Icons.pause_circle,
    color: Paleta.de(context).primarioTexto,
    ayuda: 'Volver a actualizar los conductores',
    // Con el dedo ya se reanudó al apoyarlo; esto es para el lector de pantalla.
    alPulsar: _refresco.tocar,
  );

  Widget _pildoraFallo() => PildoraMapa(
    key: const Key('pildora-red'),
    texto: _fallo == Fallo.red
        ? _sinConexion().replaceFirst('Sin conexión', 'Sin red')
        : _fallo == Fallo.fecha
        ? 'Mira la fecha y la hora'
        : 'El servidor no responde',
    icono: Icons.cloud_off,
    color: Paleta.de(context).peligro,
    ayuda: 'Ver los detalles',
    alPulsar: _verDetalles,
  );

  static String _tituloSinGps(GpsNoDisponible e) => e.sinPermiso
      ? 'Sin permiso de ubicación'
      : e.ajustes == AjustesGps.ubicacion
      ? 'La ubicación está apagada'
      : 'Sin GPS';

  /// Lo que impide ver bien quién hay cerca, o null.
  Widget? _pildoraProblema() {
    final p = Paleta.de(context);
    final busca = _busqueda?.ocupada ?? false;
    final arreglar = _porArreglar;
    // Lo del GPS primero: sin él, lo demás se cuenta desde un punto que puede no ser el suyo.
    if (busca || arreglar != null) {
      return PildoraMapa(
        key: const Key('pildora-problema'),
        texto: busca ? _busqueda!.corto : _tituloSinGps(arreglar!),
        icono: busca ? Icons.satellite_alt : Icons.gps_off,
        color: busca ? p.primarioTexto : p.peligro,
        ayuda: 'Ver los detalles',
        alPulsar: _verDetalles,
      );
    }
    if (_fallo != null) return _pildoraFallo();
    if (_gpsFlojo == null || _yo == null) return null;
    return PildoraMapa(
      key: const Key('pildora-gps'),
      texto: _afinando
          ? 'Buscando una posición mejor…'
          : 'Punto impreciso · corregir',
      icono: Icons.gps_not_fixed,
      color: p.primarioTexto,
      ayuda: 'Poner a mano dónde estás',
      alPulsar: () => context.push(Rutas.ubicacion).ignore(),
    );
  }

  /// Lo que se puede hacer con el mapa: decir dónde está o, la primera vez, tocarlo. Con poco sitio no sale: taparía el
  /// selector de arriba.
  Widget? _pildora() {
    if (_vista != _Vista.mapa ||
        _elegido != null ||
        _punto != null ||
        _negocio != null ||
        _apretado) {
      return null;
    }
    final p = Paleta.de(context);
    // Nada se cuenta hasta saber dónde está, y sin satélites solo lo sabe él.
    if (_yo == null && _sabido != null) {
      return PildoraMapa(
        key: const Key('di-donde-estas'),
        texto: 'Toca en el mapa dónde estás',
        icono: Icons.touch_app,
        color: p.exito,
        ayuda: 'Elegir dónde estás',
        alPulsar: () => _decirDonde(ModoUbicacion.elegir),
      );
    }
    if (_sinSitio || _fallo != null || !_verPista || _yo == null) return null;
    return PildoraMapa(
      key: const Key('cerrar-pista'),
      texto: 'Toca el mapa para elegir un punto',
      icono: Icons.touch_app,
      color: p.exito,
      ayuda: 'Quitar este aviso',
      cerrable: true,
      alPulsar: _quitarPista,
    );
  }

  // La hoja.

  /// Quién hay cerca, a dónde va y sus lugares. Pase lo que pase tiene la misma forma: título, tres cuadros y el botón.
  Hoja _hojaViaje(
    List<ConductorCerca> todos,
    List<ConductorCerca> conductores,
    FiltroCerca filtro, {
    required bool conPedido,
  }) {
    final sinRed = _fallo == Fallo.red;
    final sinEnviar = conPedido ? null : ref.watch(pedidoSinEnviarProvider);
    final buscando =
        !sinRed &&
        ((_yo == null || _sinSitio) && (_busqueda?.ocupada ?? false) ||
            !_sinSitio && _cerca == null && _fallo == null);
    // Falta la ubicación: lo que hay que arreglar va tras el botón. Encima, con la letra grande, lo sacaría de la vista.
    final sinSitio = _sinSitio && !buscando && !sinRed;
    final cuantos = letraMuyGrande(context) ? 2 : 3;
    // Si no se ve a nadie, lo que queda es llamar a los suyos.
    final mios = sinRed || !buscando && !sinSitio && conductores.isEmpty
        ? [
            ...?ref
                .watch(misConductoresProvider.select((e) => e.visibles))
                ?.where((c) => c.telefono != null)
                .take(cuantos),
          ]
        : const <ConductorGuardado>[];
    final (titulo, detalle) = _textos(todos, conductores, filtro);
    final cabeza = CabezaHoja(
      titulo: buscando
          ? 'Mirando quién hay…'
          : sinRed && mios.isNotEmpty
          ? 'Llama a los tuyos'
          : titulo,
      accion: buscando || sinSitio ? null : _accionCerca(todos, filtro),
    );
    final resumen = KeyedSubtree(
      key: _claveCerca,
      child: _resumen(detalle: detalle),
    );
    final Widget? cuadros = buscando
        ? const HuecosCuadros()
        : mios.isNotEmpty
        ? Cuadros([
            for (final c in mios)
              Cuadro(
                clave: 'llamar-${c.id}',
                icono: Icons.call,
                tono: Tono.exito,
                cifra: 'Llamar',
                verde: true,
                texto: primerNombre(c.nombre),
                alPulsar: () => contactar(
                  context,
                  ref,
                  Medio.llamada,
                  c.telefono!,
                  origen: Origen.guardado(c.id),
                ),
              ),
          ])
        : sinSitio || conductores.isEmpty
        ? null
        : Cuadros([
            for (final (i, c) in conductores.take(cuantos).indexed)
              Cuadro(
                clave: 'bandeja-$i',
                icono: c.transporte.tipo.icono,
                tono: c.estado == EdadPosicion.haceRato
                    ? Tono.neutro
                    : Tono.primario,
                cifra: '${c.transporte.minutos} min',
                cifraDicha: unosMinutos(c.transporte.minutos),
                texto: switch (c.ficha) {
                  final ficha? => primerNombre(ficha.nombre),
                  null => c.transporte.tipo.nombre,
                },
                ayuda: 'Ver quién es',
                alPulsar: () => _elegir(c),
              ),
          ]);
    final boton = Boton(
      key: const Key('boton-pedir'),
      texto: letraMuyGrande(context) ? '¿A dónde?' : '¿A dónde vas?',
      icono: Icons.search,
      alPulsar: () => buscarYPedir(context, ref, cerca: _yo),
    );
    final acordados = ref.watch(
      todoEnCursoProvider.select(
        (todo) => todo.where((e) => e.asignada).length,
      ),
    );
    final botonPrimero = _apretado || acordados > 1;
    final principal = conPedido
        ? [
            Boton(
              key: const Key('boton-pedir'),
              texto: _verPedido,
              icono: Icons.sell,
              alPulsar: () => abrirPedido(context, ref),
            ),
            cabeza,
          ]
        : sinEnviar != null
        ? [..._sinEnviar(sinEnviar), cabeza]
        : [
            // Con poco sitio, el botón primero: debajo se saldría de la vista.
            if (botonPrimero) boton,
            cabeza,
            if (!sinSitio) ?cuadros,
            if (!botonPrimero) boton,
            if (sinSitio) resumen,
            Atajos(cerca: _yo),
          ];
    return Hoja(
      separacion: Medidas.s,
      recogidos: 1,
      children: [
        _juntos(
          principal,
          separado: conPedido || botonPrimero && acordados > 0,
        ),
        if (!sinSitio || conPedido || sinEnviar != null) resumen,
        if (sinRed) const LlamarSinRed(maximo: 2),
        _buscarConductor(),
      ],
    );
  }

  /// Lo de la hoja recogida, con el pedido abierto encima. Siempre puesto: es quien vuelve a las ofertas al abrir la app.
  Widget _juntos(List<Widget> piezas, {bool separado = false}) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const AvisoPedidoEnCurso(),
      for (final (i, pieza) in piezas.indexed) ...[
        if (i > 0 || separado) const SizedBox(height: Medidas.s),
        pieza,
      ],
    ],
  );

  /// A la derecha de cuántos hay: probar otra vez, mirar más lejos o verlos todos.
  Widget _accionCerca(List<ConductorCerca> todos, FiltroCerca filtro) {
    final cerca = _cerca;
    if (_fallo != null || cerca == null || cerca.edad(_ahora) > cercaAhora) {
      return EnlaceCorto(
        key: const Key('boton-actualizar'),
        texto: _cargando ? 'Probando…' : 'Probar',
        icono: Icons.refresh,
        alPulsar: _cargando ? null : _actualizar,
      );
    }
    final ampliar = _ampliar(todos, filtro);
    if (ampliar != null) return ampliar;
    return EnlaceCorto(
      key: const Key('ver-lista'),
      texto: 'Todos',
      alPulsar: () => _abrirLista(recordar: true),
    );
  }

  /// Si los filtros no dejan a nadie y hay alguien más allá: abrirlos lo justo.
  Widget? _ampliar(List<ConductorCerca> todos, FiltroCerca filtro) {
    final ampliado = filtro.ampliado(todos);
    return ampliado == null
        ? null
        : EnlaceCorto(
            key: const Key('ampliar-filtro'),
            texto: ampliado.metros == filtro.metros
                ? 'De todos los tipos'
                : 'Hasta ${distanciaCorta(ampliado.metros)}',
            alPulsar: () => _filtrar(ampliado),
          );
  }

  /// El pedido a medias, y seguir con él o empezar otro.
  List<Widget> _sinEnviar(PedidoSinEnviar pedido) => [
    TarjetaSinEnviar(
      detalle: pedido.dudoso
          ? 'No sabemos si llegó: ábrelo para volver a intentarlo.'
          : [
              if (pedido.destino case final destino?)
                'A $destino'
              else
                'Falta decir a dónde vas',
              if (pedido.para case final para?) 'para $para',
            ].join(' · '),
      alBorrar: () => ref.read(borradorProvider).descartar(),
    ),
    Boton(
      key: const Key('boton-pedir'),
      texto: pedido.enviando ? 'Ver el envío' : 'Seguir con el pedido',
      icono: Icons.arrow_forward,
      alPulsar: () => abrirPedido(context, ref),
    ),
    Boton(
      key: const Key('pedir-otro'),
      texto: 'Pedir otro viaje',
      icono: Icons.search,
      tipo: TipoBoton.tonal,
      alto: Medidas.altoToque,
      alPulsar: () => buscarYPedir(context, ref, cerca: _yo),
    ),
  ];

  /// Tocar qué manda ya abre el pedido. Las listas son las del teléfono: aquí no se piden.
  Hoja _hojaDomicilio(int llevan) {
    final listas = ref.watch(listasDomicilioProvider);
    final sinEnviar = ref.watch(pedidoSinEnviarProvider);
    return Hoja(
      separacion: Medidas.s,
      recogidos: 1,
      children: [
        _juntos([
          CabezaHoja(
            titulo: '¿Qué mandas?',
            accion: llevan == 0
                ? null
                : Text(
                    llevan == 1 ? '1 lo lleva' : '$llevan lo llevan',
                    key: const Key('lo-llevan'),
                    style: TextStyle(
                      fontSize: Letra.pequeno,
                      color: Paleta.de(context).tenue,
                    ),
                  ),
          ),
          Cuadros([
            for (final t in listas.tipos)
              Cuadro(
                clave: 'manda-${t.nombre}',
                icono: iconoDeClave(t.icono),
                texto: t.nombre,
                ayuda: 'Pedir un domicilio',
                alPulsar: () => _mandar(t),
              ),
          ]),
          EnlaceAccion(
            key: const Key('que-no-se-lleva'),
            texto: 'Qué no se puede llevar',
            icono: Icons.block,
            alPulsar: () => NoSeLlevaPantalla.abrir(context, listas.noSeLleva),
          ),
        ]),
        if (sinEnviar != null) ..._sinEnviar(sinEnviar),
      ],
    );
  }

  IconData _iconoDe(Negocio n) =>
      switch (ref.watch(listasNegociosProvider).categoria(n.categoria)?.icono) {
        final clave? => iconoDeClave(clave),
        null => Icons.storefront,
      };

  List<MarcadorMapa> _marcadoresNegocios(List<Negocio> negocios) => [
    for (final n in negocios)
      MarcadorMapa(
        punto: n.punto,
        tamano: const Size.square(Medidas.altoToque),
        hijo: Semantics(
          container: true,
          button: true,
          selected: n.id == _negocio?.id,
          label: n.nombre,
          excludeSemantics: true,
          onTap: () => _abrirNegocio(n),
          child: GestureDetector(
            key: Key('marca-${n.id}'),
            behavior: HitTestBehavior.opaque,
            onTap: () => _abrirNegocio(n),
            child: Center(
              child: MarcadorTransporte(
                icono: _iconoDe(n),
                elegido: n.id == _negocio?.id,
              ),
            ),
          ),
        ),
      ),
  ];

  /// Lo que ya hay en el teléfono de la última búsqueda; buscar otra cosa y verlos todos, en su pantalla.
  Hoja _hojaNegocios(List<Negocio> negocios, {required bool conPedido}) {
    final abiertos = [
      for (final n in negocios)
        if (n.horario.abierto(_ahora)) n,
    ];
    final desde = _desdeNegocios;
    final categorias = ref.watch(listasNegociosProvider).categorias.take(2);
    final en = _negocios?.en;
    final sinEnviar = conPedido ? null : ref.watch(pedidoSinEnviarProvider);
    return Hoja(
      separacion: Medidas.s,
      recogidos: 1,
      children: [
        _juntos([
          CabezaHoja(
            titulo: switch (abiertos.length) {
              0 => 'Ninguno abierto ahora',
              1 => '1 abierto cerca',
              final n => '$n abiertos cerca',
            },
            accion: EnlaceCorto(
              key: const Key('todos-negocios'),
              texto: 'Todos',
              alPulsar: _abrirNegocios,
            ),
          ),
          if (abiertos.isNotEmpty)
            Cuadros([
              for (final n in abiertos.take(letraMuyGrande(context) ? 2 : 3))
                Cuadro(
                  clave: 'cerca-${n.id}',
                  icono: _iconoDe(n),
                  tono: Tono.primario,
                  cifra: desde == null
                      ? null
                      : distanciaTexto(
                          (const Distance()(desde, n.punto) / 100).round() *
                              100.0,
                        ).replaceFirst('menos de', '<'),
                  texto: n.nombre,
                  dicho: n.nombre,
                  ayuda: 'Ver el negocio',
                  alPulsar: () => _abrirNegocio(n),
                ),
            ]),
          Boton(
            key: const Key('buscar-negocio'),
            texto: '¿Qué buscas?',
            icono: Icons.search,
            alPulsar: _abrirNegocios,
          ),
          Cuadros([
            for (final c in categorias)
              Cuadro(
                clave: 'categoria-${c.id}',
                icono: iconoDeClave(c.icono),
                texto: c.nombre,
                ayuda: 'Buscar los de cerca',
                alPulsar: () => _abrirNegocios(categoria: c.id),
              ),
            Cuadro(
              clave: 'inicio-mi-negocio',
              icono: Icons.store,
              texto: 'Mi negocio',
              alPulsar: () => _abrirNegocios(ruta: Rutas.miNegocio),
            ),
          ]),
        ], separado: conPedido),
        if (en != null)
          Nota(
            texto:
                'Es lo de tu última búsqueda, de ${haceTexto(_ahora.difference(en))}.',
            icono: Icons.history,
          ),
        if (conPedido)
          Boton(
            key: const Key('boton-pedir'),
            texto: _verPedido,
            icono: Icons.sell,
            tipo: TipoBoton.tonal,
            alPulsar: () => abrirPedido(context, ref),
          )
        else if (sinEnviar != null)
          ..._sinEnviar(sinEnviar),
      ],
    );
  }

  Hoja _hojaPunto(LatLng punto, {required bool conPedido}) => Hoja(
    recogidos: 1,
    children: [
      TarjetaPunto(
        lugar: _lugar,
        metros: switch (_yo) {
          final yo? => const Distance()(yo, punto),
          null => null,
        },
        desdePunto: _confirmado != null,
        alEstar: _puedeEstar(conPedido: conPedido)
            ? () => unawaited(_estoyAqui(punto))
            : null,
        camino: _camino.resumen,
        conPedido: conPedido,
        alIr: () => _irAlPunto(punto),
        alRecoger: () => _recogerEnPunto(punto),
        alGuardar: () => _guardarPunto(punto),
        alCerrar: _cerrarTarjeta,
      ),
    ],
  );

  /// La lista de los cercanos: la hoja abierta. El botón va debajo, fijo ([_pie]).
  Hoja _hojaLista(
    List<ConductorCerca> todos,
    List<ConductorCerca> conductores,
    FiltroCerca filtro,
    ConductorCerca? elegido, {
    required bool conPedido,
  }) {
    final (titulo, detalle) = _textos(todos, conductores, filtro);
    return Hoja(
      separacion: Medidas.sm,
      recogidos: 1,
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            CabezaLista(
              titulo: titulo,
              detalle: detalle,
              filtros: FiltrosCerca(
                filtro: filtro,
                hay: {for (final c in todos) c.transporte.tipo},
                alCambiar: _filtrar,
              ),
              cargando: _cargando,
              alActualizar: _actualizar,
              alBuscar: _irABuscar,
              alCerrar: _cerrarLista,
            ),
            // Sin pedido no ocupa, pero tiene que estar: es quien vuelve a las ofertas al abrir la app.
            const AvisoPedidoEnCurso(),
          ],
        ),
        if (_tumbado) ?_pie(conPedido: conPedido),
        if (_gpsFlojo != null || conductores.isEmpty || _errorGps != null)
          _resumen(),
        ?_ampliar(todos, filtro),
        if (conductores.isNotEmpty) ...[
          FilasDeHoja(
            child: ListaCerca(
              conductores: conductores,
              elegido: elegido,
              claveElegido: _claveFila,
              alElegir: _elegir,
            ),
          ),
          const NotaParaTodos(),
        ],
      ],
    );
  }

  /// El botón de la lista y, con poco sitio, el de la tarjeta: fijo, porque lo de encima se desplaza.
  Widget? _pie({required bool conPedido, ConductorCerca? elegido}) {
    final boton = switch (_vista) {
      _Vista.lista => Boton(
        key: const Key('boton-pedir'),
        texto: conPedido ? _verPedido : '¿A dónde vas?',
        icono: conPedido ? Icons.sell : Icons.search,
        alPulsar: () => conPedido
            ? abrirPedido(context, ref)
            : buscarYPedir(context, ref, cerca: _yo),
      ),
      _Vista.mapa when _elegido != null && _apretado => _botonElegido(
        elegido,
        conPedido: conPedido,
      ),
      _ => null,
    };
    if (boton == null || _tumbado) return boton;
    return ColoredBox(
      color: Paleta.de(context).superficie,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          Medidas.m,
          Medidas.s,
          Medidas.m,
          Medidas.sm,
        ),
        child: boton,
      ),
    );
  }

  /// Con ficha y visto hace poco, primero a él.
  bool _primero(ConductorCerca? c, {required bool conPedido}) {
    final ficha = _fichaDe(c);
    return !conPedido &&
        ficha != null &&
        (c == null ? ficha.disponible : c.estado == EdadPosicion.reciente);
  }

  Widget _botonElegido(ConductorCerca? c, {required bool conPedido}) {
    final ficha = _fichaDe(c);
    if (ficha != null && _primero(c, conPedido: conPedido)) {
      return Boton(
        key: const Key('pedir-a'),
        texto: '¿A dónde te lleva?',
        icono: Icons.search,
        alPulsar: () =>
            buscarYPedir(context, ref, cerca: _yo, conductor: ficha),
      );
    }
    return Boton(
      key: const Key('boton-pedir'),
      texto: conPedido ? _verPedido : '¿A dónde vas?',
      icono: conPedido ? Icons.sell : Icons.search,
      alPulsar: () => conPedido
          ? abrirPedido(context, ref)
          : buscarYPedir(context, ref, cerca: _yo),
    );
  }

  /// La tarjeta del elegido. Con ficha y visto hace poco se le puede pedir a él antes que a los demás.
  Hoja _hojaElegido(ConductorCerca? c, {required bool conPedido}) {
    final ficha = _fichaDe(c);
    final cerca = _cerca;
    // Los que da el servidor están disponibles, pero eso solo vale recién consultado.
    final disponible = c == null
        ? (_fallo == null ? ficha?.disponible : null)
        : cerca != null &&
              _fallo == null &&
              cerca.edad(_ahora) <= cercaAhora &&
              c.estado == EdadPosicion.reciente
        ? true
        : null;
    final primero = _primero(c, conPedido: conPedido);
    // Con poco sitio, el contacto va debajo del botón: encima lo sacaría de la vista.
    final alto = MediaQuery.sizeOf(context).height;
    final escala = MediaQuery.textScalerOf(context).scale(10) / 10;
    final abajo = alto / escala < 700;
    return Hoja(
      separacion: Medidas.sm,
      recogidos: _apretado
          ? 1
          : conPedido
          ? 2
          : 3,
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TarjetaTransporte(
              tipo: c?.transporte.tipo ?? _elegido!.tipo,
              conductor: c,
              desdePunto: _confirmado != null,
              camino: _camino.resumen,
              ficha: ficha,
              disponible: disponible,
              sinFicha: ficha != null || c?.transporte.ficha == null
                  ? null
                  : _fallo == Fallo.red
                  ? 'Tiene ficha, pero hace falta conexión para verla.'
                  : _fichaFallo
                  ? 'Tiene ficha, pero no se pudo cargar.'
                  : 'Cargando quién es…',
              alCerrar: _cerrarTarjeta,
            ),
            if (!abajo && ficha != null) ...[
              const SizedBox(height: Medidas.sm),
              ContactoFicha(ficha: ficha),
            ],
          ],
        ),
        if (!_apretado) _botonElegido(c, conPedido: conPedido),
        if (!conPedido) Atajos(cerca: _yo, conductor: primero ? ficha : null),
        if (abajo && ficha != null) ContactoFicha(ficha: ficha),
        if (primero && ficha != null)
          NotaPrimero(nombre: ficha.nombre)
        else
          const NotaParaTodos(),
        if (ficha != null) TelefonoFicha(ficha: ficha.id),
        if (c != null)
          EnlaceAccion(
            key: const Key('ver-en-lista'),
            texto: 'Verlo en la lista',
            icono: Icons.list,
            alPulsar: _abrirLista,
          ),
      ],
    );
  }

  // Textos.

  /// Los que se enseñan, para contarlos. null si aún no se sabe nada.
  CercaniaVista? _contados(List<ConductorCerca> conductores) {
    final cerca = _cerca;
    return cerca == null
        ? null
        : CercaniaVista(
            transportes: [for (final c in conductores) c.transporte],
            hora: cerca.hora,
            ciudad: cerca.ciudad,
          );
  }

  String _sinConexion() {
    final desde = _estado?.sinConexionDesde;
    return desde == null
        ? 'Sin conexión'
        : sinConexionTexto(
            desde,
            _ahora,
            de24: MediaQuery.alwaysUse24HourFormatOf(context),
          );
  }

  (String, String) _textos(
    List<ConductorCerca> todos,
    List<ConductorCerca> conductores,
    FiltroCerca filtro,
  ) => switch (_yo == null || _sinSitio ? _porArreglar : null) {
    _ when (_yo == null || _sinSitio) && (_busqueda?.ocupada ?? false) => (
      _busqueda!.titulo,
      _busqueda!.consejo,
    ),
    // Sobre el mapa ya lo dice la píldora; en la lista no la hay.
    final error? when error.apagada => (
      _vista == _Vista.lista
          ? _tituloSinGps(error)
          // El mapa sigue enseñando «Tú» en el último sitio.
          : _yo != null
          ? 'No sabemos si sigues ahí'
          : 'No sabemos dónde estás',
      'Enciende la ubicación para ver quién tienes cerca. También puedes pedir sin ella.',
    ),
    final error? when error.sinPermiso => (
      _tituloSinGps(error),
      'Dalo para ver quién tienes cerca. También puedes pedir sin él.',
    ),
    final error? => (_tituloSinGps(error), error.mensaje),
    null => textosCerca(
      _contados(conductores),
      ahora: _ahora,
      fallo: _fallo,
      sinConexion: _sinConexion(),
      filtro: filtro,
      ocultos: todos.length - conductores.length,
      viejos: todos.isEmpty && (_cerca?.transportes.isNotEmpty ?? false),
      desdePunto: _confirmado != null,
    ),
  };

  /// Desde dónde se cuenta y qué hay que arreglar para verlos bien.
  ResumenCerca _resumen({String? detalle}) {
    final arreglar = _porArreglar;
    final busqueda = _busqueda;
    final yaDicho = _vista == _Vista.mapa && (arreglar?.apagada ?? false);
    return ResumenCerca(
      detalle: detalle,
      aviso: switch (_confirmado) {
        final punto? =>
          'Contamos desde tu punto${punto.nombre == null ? '' : ', ${punto.nombre}'}. ${yaDicho
                  ? ''
                  : busqueda == null
                  ? arreglar?.mensaje ?? ''
                  : busqueda.apagada
                  ? '${busqueda.titulo}. ${busqueda.consejo}'
                  : '${busqueda.titulo} ${busqueda.consejo}'}'
              .trim(),
        null when _gpsFlojo != null && _errorGps == null => avisoGpsFlojo(
          _gpsFlojo!,
        ),
        null => null,
      },
      arreglarGps:
          arreglar == null || !(arreglar.seArreglaFuera || arreglar.sinLectura)
          ? null
          : (
              texto: arreglar.textoArreglo,
              alPulsar: () => _arreglarGps(arreglar),
            ),
      cambiarPunto: _ubicado ? null : () => _decirDonde(ModoUbicacion.elegir),
      conPunto: _confirmado != null,
    );
  }

  void _irABuscar() => context.push(Rutas.buscarConductor).ignore();

  Widget _buscarConductor() => EnlaceAccion(
    key: const Key('inicio-buscar-conductor'),
    texto: 'Buscar un conductor por nombre, teléfono o chapa',
    icono: Icons.person_search,
    alPulsar: _irABuscar,
  );
}
