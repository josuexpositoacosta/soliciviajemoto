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
import 'package:soliciviajemoto/features/auth/auth_repositorio.dart';
import 'package:soliciviajemoto/features/cerca/cerca.dart';
import 'package:soliciviajemoto/features/cerca/cerca_control.dart';
import 'package:soliciviajemoto/features/cerca/conductor_elegido.dart';
import 'package:soliciviajemoto/features/cerca/ficha.dart';
import 'package:soliciviajemoto/features/cerca/filtro_control.dart';
import 'package:soliciviajemoto/features/cerca/filtros_cerca.dart';
import 'package:soliciviajemoto/features/funciones/funciones.dart';
import 'package:soliciviajemoto/features/inicio/accesos_rapidos.dart';
import 'package:soliciviajemoto/features/inicio/barra_buscar.dart';
import 'package:soliciviajemoto/features/inicio/cercania.dart';
import 'package:soliciviajemoto/features/inicio/hojas_inicio.dart';
import 'package:soliciviajemoto/features/inicio/lista_cerca.dart';
import 'package:soliciviajemoto/features/inicio/mapa_cerca.dart';
import 'package:soliciviajemoto/features/inicio/memoria_inicio.dart';
import 'package:soliciviajemoto/features/inicio/posicion_enviada.dart';
import 'package:soliciviajemoto/features/inicio/refresco_mapa.dart';
import 'package:soliciviajemoto/features/inicio/resumen_cerca.dart';
import 'package:soliciviajemoto/features/inicio/tarjetas_mapa.dart';
import 'package:soliciviajemoto/features/lugares/guardar_lugar_pantalla.dart';
import 'package:soliciviajemoto/features/lugares/lugar.dart';
import 'package:soliciviajemoto/features/lugares/mis_lugares.dart';
import 'package:soliciviajemoto/features/lugares/pedir_a.dart';
import 'package:soliciviajemoto/features/negocios/mas_servicios.dart';
import 'package:soliciviajemoto/features/pedidos/borrador.dart';
import 'package:soliciviajemoto/features/pedidos/formato.dart'
    show primerNombre;
import 'package:soliciviajemoto/features/pedidos/pedido_en_curso.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart'
    show EnlaceAccion, Nota, NotaPrimero;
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

/// P05 · Inicio del cliente: el mapa con quién hay cerca, a dónde va arriba y pedir viaje en la hoja. El mapa va en la app
/// y no gasta datos. La hoja abierta es la lista de los cercanos, y bajarla es volver al mapa; el teléfono recuerda cómo se
/// dejó. Tocar el mapa es elegir un punto.
///
/// Cuándo se consulta está en [_Consultas]; a dónde mira el mapa, en [_Camara]; lo que se toca, en [_Acciones].
class ClienteInicio extends ConsumerStatefulWidget {
  const new({required this.alAbrirPerfil, this.alMostrar, super.key});

  final VoidCallback alAbrirPerfil;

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
    // «Atrás» quita la tarjeta, la lista o los filtros antes de salir. En otra pestaña manda InicioPantalla.
    canPop:
        !_visible ||
        _vista == null ||
        (_vista == _Vista.mapa && _punto == null && _elegido == null),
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
        ? 'Ver la oferta'
        : 'Ver las $ofertas ofertas';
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
    if (vista == _Vista.mapa) {
      _ponerCamino(punto, elegido?.transporte);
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
      _Vista.filtros => _hojaFiltros(todos, conductores, filtro),
      _Vista.mapa when punto != null => _hojaPunto(punto, conPedido: conPedido),
      _Vista.mapa when _elegido != null => _hojaElegido(
        elegido,
        conPedido: conPedido,
      ),
      _Vista.mapa => _hojaNormal(
        todos,
        conductores,
        filtro,
        conPedido: conPedido,
      ),
    };
    final pie = _tumbado
        ? null
        : _pie(conductores, conPedido: conPedido, elegido: elegido);
    return Column(
      children: [
        Expanded(
          child: NotificationListener<DraggableScrollableNotification>(
            onNotification: _alMoverHoja,
            child: MapaConHoja(
              control: _hoja,
              inicial: vista == _Vista.lista
                  ? AlturaHoja.media
                  : AlturaHoja.recogida,
              altoPin: punto == null ? 0 : PinRecogida.alto,
              mapa: MapaCerca(
                yo: yo,
                precision: _corregido ? null : _lectura?.precision,
                corregido: _corregido,
                conductores: conductores,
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
              arriba: _arriba(filtro, conductores, conPedido: conPedido),
              abajo: PieMapa(
                control: _mapa,
                yo: yo,
                ubicado: _ubicado,
                sinGps: _errorGps != null,
                buscando: _afinando ? true : null,
                alUbicarse: _ubicarse,
                pildora: conPedido ? null : _pildora(conductores),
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

  /// El buscador con los accesos o, en su lugar, lo que pasa. Con una tarjeta o la lista delante no hace falta nada.
  Widget _arriba(
    FiltroCerca filtro,
    List<ConductorCerca> conductores, {
    required bool conPedido,
  }) {
    final enMapa = _vista == _Vista.mapa && _elegido == null;
    final pausa = _refresco.pausado ? _pildoraPausa() : null;
    final usuario = ref.watch(usuarioProvider).value;
    final accesos = AccesosRapidos(
      cerca: _yo,
      filtrando: !filtro.todo,
      alFiltrar: _abrirFiltros,
    );
    final linea = !enMapa || _punto != null
        ? pausa
        : pausa ??
              _pildoraProblema() ??
              (conPedido ? _pildora(conductores) : accesos);
    return Padding(
      padding: const EdgeInsets.all(Medidas.m),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (enMapa && !conPedido) ...[
            Row(
              children: [
                Expanded(
                  child: BarraBuscar(
                    iniciales: usuario?.iniciales ?? '?',
                    alAbrirPerfil: widget.alAbrirPerfil,
                    alPulsar: () => buscarYPedir(context, ref, cerca: _yo),
                  ),
                ),
                const SizedBox(width: Medidas.s),
                _botonAyuda(),
              ],
            ),
            if (linea != null) const SizedBox(height: Medidas.s),
          ],
          // Sin el buscador, el «?» va igualmente arriba a la derecha.
          if (enMapa && !conPedido)
            ?linea
          else
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Align(alignment: Alignment.topLeft, child: linea),
                ),
                const SizedBox(width: Medidas.s),
                _botonAyuda(),
              ],
            ),
          if (enMapa && !conPedido && _punto == null && pausa == null)
            // Desde su punto se puede hacer lo mismo. Con la letra muy grande solo cabe una línea.
            if (!_ubicado && linea != null && !_apretado)
              if (_fallo != null || _confirmado != null) ...[
                const SizedBox(height: Medidas.s),
                if (_fallo != null) _pildoraFallo() else accesos,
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
      _Vista.filtros => guiaFiltros,
      _ when _punto != null => guiaPunto,
      _ when _elegido != null => guiaConductor,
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

  /// Quién hay cerca, en una línea que abre la lista. La primera vez, en su lugar, la pista.
  Widget? _pildora(List<ConductorCerca> conductores) {
    if (_vista != _Vista.mapa || _elegido != null || _punto != null) {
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
    if (_sinSitio || _fallo != null) return null;
    if (_verPista && _yo != null) {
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
    // Que no hay nadie ya lo dice la hoja.
    if (_cerca != null && conductores.isEmpty) return null;
    // Con la hoja subida, su título ya lo dice, y la píldora taparía a «Tú».
    return SoloRecogida(
      child: PildoraMapa(
        key: const Key('pildora-cerca'),
        texto: lineaCerca(
          _contados(conductores),
          ahora: _ahora,
          desdePunto: _confirmado != null,
        ),
        icono: conductores.firstOrNull?.transporte.tipo.icono ?? Icons.commute,
        color: p.exito,
        ayuda: 'Ver la lista',
        alPulsar: () => _abrirLista(recordar: true),
      ),
    );
  }

  // La hoja.

  Hoja _hojaNormal(
    List<ConductorCerca> todos,
    List<ConductorCerca> conductores,
    FiltroCerca filtro, {
    required bool conPedido,
  }) {
    final sinRed = _fallo == Fallo.red;
    final sinEnviar = conPedido ? null : ref.watch(pedidoSinEnviarProvider);
    final aMedias = sinEnviar != null;
    final ultimo = ref.watch(
      misLugaresProvider.select((m) => m.value?.recientes.firstOrNull),
    );
    final resumen = _resumen(todos, conductores, filtro);
    // Sin nadie o sin GPS, lo que pasa y cómo arreglarlo van con el botón.
    final delante =
        _sinSitio || (_fallo == null && _cerca != null && conductores.isEmpty);
    final confirmado = _confirmado;
    final preguntar = confirmado != null && confirmado.viejo(_ahora)
        ? confirmado
        : null;
    final bloque = conPedido
        ? null
        : aMedias
        ? TarjetaSinEnviar(
            detalle: sinEnviar.dudoso
                ? 'No sabemos si llegó: ábrelo para volver a intentarlo.'
                : [
                    if (sinEnviar.destino case final destino?)
                      'A $destino'
                    else
                      'Falta decir a dónde vas',
                    if (sinEnviar.para case final para?) 'para $para',
                  ].join(' · '),
            alBorrar: () => ref.read(borradorProvider).descartar(),
          )
        : preguntar != null
        ? PreguntaPunto(
            punto: preguntar,
            ahora: _ahora,
            alSeguir: _sigoAqui,
            alCambiar: () => _decirDonde(ModoUbicacion.elegir),
          )
        : sinRed
        ? LlamarSinRed(maximo: MediaQuery.sizeOf(context).height < 700 ? 1 : 2)
        : delante
        ? resumen
        : ultimo != null && OtraVez.aMano(ultimo, _yo)
        ? OtraVez(destino: ultimo)
        : null;
    final apretado = _apretado && bloque != null;
    // Los que pueden ser más altos que la hoja recogida van tras el botón: encima lo empujaban bajo la barra.
    final trasBoton = bloque is ResumenCerca || bloque is PreguntaPunto;
    final pedir = conPedido
        ? Boton(
            key: const Key('boton-pedir'),
            texto: _verPedido,
            icono: Icons.sell,
            alPulsar: () => abrirPedido(context, ref),
          )
        : Boton(
            key: const Key('boton-pedir'),
            texto: sinEnviar?.enviando ?? false
                ? 'Ver el envío'
                : aMedias
                ? 'Seguir con el pedido'
                : sinRed
                ? 'Preparar un viaje'
                : 'Pedir viaje',
            icono: aMedias ? Icons.arrow_forward : Icons.hail,
            alPulsar: () => aMedias
                ? abrirPedido(context, ref)
                : buscarYPedir(context, ref, cerca: _yo),
          );
    final negocios = ref.watch(funcionesProvider.select((f) => f.negocios));
    final domicilios = ref.watch(
      funcionesProvider.select((f) => f.domicilio != null),
    );
    return Hoja(
      separacion: Medidas.s,
      recogidos: 1,
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Siempre puesto: es quien vuelve a las ofertas al abrir la app.
            const AvisoPedidoEnCurso(),
            if (conPedido) const SizedBox(height: Medidas.s),
            if (!apretado && !trasBoton && bloque != null) ...[
              const SizedBox(height: Medidas.s),
              bloque,
              const SizedBox(height: Medidas.sm),
            ],
            if (negocios)
              Row(
                children: [
                  Expanded(child: pedir),
                  const SizedBox(width: Medidas.sm),
                  const SizedBox(width: 88, child: BotonServicios()),
                ],
              )
            else
              pedir,
            if (domicilios && !conPedido) ...[
              const SizedBox(height: Medidas.sm),
              PedirDomicilio(cerca: _yo),
            ],
            if (!apretado && trasBoton) ...[
              const SizedBox(height: Medidas.sm),
              ?bloque,
            ],
            if (bloque == null && !conPedido) ...[
              const SizedBox(height: Medidas.sm),
              const Nota(
                texto: 'Di a dónde vas y te mandan precios.',
                icono: Icons.sell,
              ),
            ],
          ],
        ),
        if (apretado) bloque,
        if (aMedias)
          Boton(
            key: const Key('pedir-otro'),
            texto: 'Pedir otro viaje',
            icono: Icons.hail,
            tipo: TipoBoton.tonal,
            alto: Medidas.altoToque,
            alPulsar: () => buscarYPedir(context, ref, cerca: _yo),
          ),
        KeyedSubtree(
          key: _claveCerca,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (bloque != resumen) ...[
                resumen,
                const SizedBox(height: Medidas.sm),
              ],
              Wrap(
                spacing: Medidas.s,
                runSpacing: Medidas.s,
                children: [
                  ChipOpcion(
                    key: const Key('boton-actualizar'),
                    texto: _cargando ? 'Actualizando…' : 'Actualizar',
                    icono: Icons.refresh,
                    seleccionado: false,
                    alPulsar: _cargando ? null : _actualizar,
                  ),
                  ChipOpcion(
                    key: const Key('ver-lista'),
                    texto: 'Ver la lista',
                    icono: Icons.list,
                    seleccionado: false,
                    alPulsar: () => _abrirLista(recordar: true),
                  ),
                ],
              ),
            ],
          ),
        ),
        _buscarConductor(),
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
              filtro: filtro,
              cargando: _cargando,
              alActualizar: _actualizar,
              alFiltrar: _abrirFiltros,
              alCerrar: _cerrarLista,
            ),
            // Sin pedido no ocupa, pero tiene que estar: es quien vuelve a las ofertas al abrir la app.
            const AvisoPedidoEnCurso(),
          ],
        ),
        if (_tumbado) ?_pie(conductores, conPedido: conPedido),
        if (_gpsFlojo != null || conductores.isEmpty || _errorGps != null)
          _resumen(todos, conductores, filtro, conTitulo: false),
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
        _buscarConductor(),
      ],
    );
  }

  Hoja _hojaFiltros(
    List<ConductorCerca> todos,
    List<ConductorCerca> conductores,
    FiltroCerca filtro,
  ) => Hoja(
    separacion: Medidas.sm,
    recogidos: 1,
    children: [
      CabezaFiltros(alCerrar: _cerrarFiltros),
      if (_tumbado) ?_pie(conductores, conPedido: false),
      FiltrosCerca(
        filtro: filtro,
        hay: {for (final c in todos) c.transporte.tipo},
        alCambiar: _filtrar,
      ),
    ],
  );

  /// El botón de la lista, el de los filtros y, con poco sitio, el de la tarjeta: fijo, porque lo de encima se desplaza.
  Widget? _pie(
    List<ConductorCerca> conductores, {
    required bool conPedido,
    ConductorCerca? elegido,
  }) {
    final n = conductores.length;
    final boton = switch (_vista) {
      _Vista.lista => Boton(
        key: const Key('boton-pedir'),
        texto: conPedido ? _verPedido : 'Pedir viaje a todos',
        icono: conPedido ? Icons.sell : Icons.campaign,
        alPulsar: () => conPedido
            ? abrirPedido(context, ref)
            : buscarYPedir(context, ref, cerca: _yo),
      ),
      _Vista.filtros => Boton(
        key: const Key('ver-filtrados'),
        texto: n == 0
            ? 'No hay nadie así: ver el mapa'
            : n == 1
            ? 'Ver 1 conductor'
            : 'Ver $n conductores',
        icono: n == 0 ? Icons.map : Icons.check,
        alPulsar: () {
          if (n > 0) return unawaited(_abrirLista());
          _filtrosDeLista = false;
          _cerrarFiltros();
        },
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
        texto: 'Pedir a ${primerNombre(ficha.nombre)}',
        icono: Icons.hail,
        alPulsar: () => pedirAConductor(context, ref, ficha),
      );
    }
    return Boton(
      key: const Key('boton-pedir'),
      texto: conPedido ? _verPedido : 'Pedir a todos',
      icono: conPedido ? Icons.sell : Icons.campaign,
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
      recogidos: _apretado ? 1 : 2,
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
    ),
  };

  /// Quién hay cerca y qué hacer si no se ve a nadie. [conductores]: los de [todos] que pasan los filtros.
  ResumenCerca _resumen(
    List<ConductorCerca> todos,
    List<ConductorCerca> conductores,
    FiltroCerca filtro, {
    bool conTitulo = true,
  }) {
    final arreglar = _porArreglar;
    final busqueda = _busqueda;
    final (titulo, detalle) = _textos(todos, conductores, filtro);
    final ampliado = conductores.isEmpty ? filtro.ampliado(todos) : null;
    final yaDicho = _vista == _Vista.mapa && (arreglar?.apagada ?? false);
    return ResumenCerca(
      titulo: conTitulo ? titulo : null,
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
      cambiarPunto: _confirmado == null
          ? null
          : () => _decirDonde(ModoUbicacion.elegir),
      ampliar: ampliado == null
          ? null
          : (
              texto: ampliado.metros == filtro.metros
                  ? 'Ver todos los tipos'
                  : 'Ver hasta ${distanciaCorta(ampliado.metros)}'
                        '${ampliado.tipos.length == filtro.tipos.length ? '' : ', de cualquier tipo'}',
              alPulsar: () => _filtrar(ampliado),
            ),
    );
  }

  Widget _buscarConductor() => EnlaceAccion(
    key: const Key('inicio-buscar-conductor'),
    texto: 'Buscar un conductor por nombre, teléfono o chapa',
    icono: Icons.person_search,
    alPulsar: () => context.push(Rutas.buscarConductor).ignore(),
  );
}
