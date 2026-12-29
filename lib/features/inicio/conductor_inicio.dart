import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/core/ayuda/boton_ayuda.dart';
import 'package:soliciviajemoto/core/ayuda/pasos.dart';
import 'package:soliciviajemoto/core/copia_local.dart';
import 'package:soliciviajemoto/core/fallos.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/core/router/rutas.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/cabecera.dart';
import 'package:soliciviajemoto/core/ui/estado_viaje.dart';
import 'package:soliciviajemoto/core/ui/lista_por_partes.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/core/ui/viaje.dart';
import 'package:soliciviajemoto/features/auxilio/auxilio_control.dart';
import 'package:soliciviajemoto/features/auxilio/avisos_ayuda.dart';
import 'package:soliciviajemoto/features/auxilio/ayudar_pantalla.dart';
import 'package:soliciviajemoto/features/auxilio/piezas_auxilio.dart';
import 'package:soliciviajemoto/features/funciones/funciones.dart';
import 'package:soliciviajemoto/features/inicio/compartir_posicion.dart';
import 'package:soliciviajemoto/features/inicio/mapa_cerca.dart';
import 'package:soliciviajemoto/features/inicio/servicio_turno.dart';
import 'package:soliciviajemoto/features/inicio/turno.dart';
import 'package:soliciviajemoto/features/licencia/licencia.dart';
import 'package:soliciviajemoto/features/licencia/licencia_pantalla.dart';
import 'package:soliciviajemoto/features/negocios/mas_servicios.dart';
import 'package:soliciviajemoto/features/numero/numero.dart';
import 'package:soliciviajemoto/features/numero/numero_avisos.dart';
import 'package:soliciviajemoto/features/pago/aviso_pago.dart';
import 'package:soliciviajemoto/features/pago/pago_guardado.dart';
import 'package:soliciviajemoto/features/pedidos/conductor_control.dart';
import 'package:soliciviajemoto/features/pedidos/domicilio_conductor.dart';
import 'package:soliciviajemoto/features/pedidos/entregas.dart';
import 'package:soliciviajemoto/features/pedidos/formato.dart';
import 'package:soliciviajemoto/features/pedidos/mirada.dart';
import 'package:soliciviajemoto/features/pedidos/pedido.dart';
import 'package:soliciviajemoto/features/pedidos/pedidos_repositorio.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_domicilio.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart'
    show EnlaceAccion, Nota, TonoNota;
import 'package:soliciviajemoto/features/pedidos/solicitudes_conductor.dart';
import 'package:soliciviajemoto/features/pedidos/solicitudes_mapa.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';
import 'package:soliciviajemoto/features/ubicacion/bajo_techo.dart';
import 'package:soliciviajemoto/features/ubicacion/busqueda_gps.dart';
import 'package:soliciviajemoto/features/ubicacion/ciudad_gps.dart';
import 'package:soliciviajemoto/features/ubicacion/ubicacion.dart';
import 'package:soliciviajemoto/features/ubicacion/vigia_ubicacion.dart';

/// El botón principal del conductor: se toca en marcha y con guantes.
const _altoPrincipal = 64.0;

/// P10 · Inicio del conductor: «Disponible» y las solicitudes cerca, de una en una sobre el mapa o todas en lista.
class ConductorInicio extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<ConductorInicio> createState() => _ConductorInicioState();
}

/// Lo que va en la hoja del mapa, o en la lista: qué pasa y, en [pie], qué se puede hacer.
class _Panel {
  const new(this.contenido, this.pie, {this.recogidos, this.minimo});

  final List<Widget> contenido;
  final List<Widget> pie;
  final int? recogidos;

  /// Lo que se ve siempre, aunque el teléfono sea bajo y la letra grande.
  final int? minimo;
}

class _ConductorInicioState extends ConsumerState<ConductorInicio> {
  /// Un viaje para más tarde que esto aún deja ver solicitudes.
  static const _enBreve = Duration(hours: 1);

  bool _cambiando = false;

  /// Desde el toque hasta el final, también mientras se le pregunta algo: un segundo toque no cuenta.
  bool _ocupado = false;

  /// Quiere ponerse disponible y falta la primera posición.
  bool _esperaGps = false;

  /// Por qué no se pudo cambiar.
  String? _error;

  /// Si fue por el GPS.
  GpsNoDisponible? _errorGps;

  /// La vista que eligió la última vez; null = aún se está leyendo.
  bool? _enLista;

  /// Le acaban de elegir para este viaje y aún no lo ha abierto.
  String? _elegido;
  final _tarjetaElegida = GlobalKey();
  final _desplaza = ScrollController();
  late final AppLifecycleListener _ciclo;
  late final _vigia = VigiaUbicacion(
    gps: () => ref.read(gpsProvider),
    alEncender: () => unawaited(_alVolver()),
  );

  @override
  void initState() {
    super.initState();
    _ciclo = AppLifecycleListener(onResume: () => unawaited(_alVolver()));
    unawaited(_recordarVista());
  }

  /// Al volver de los ajustes el aviso del GPS ya no vale. Si quería ponerse disponible y dio el permiso, se sigue solo.
  Future<void> _alVolver() async {
    final error = _errorGps;
    if (error == null || error.ajustes == AjustesGps.ninguno) return;
    if (error.ajustes == AjustesGps.app) {
      if (!await ref.read(gpsProvider).conPermiso() || !mounted) return;
      final disponible = ref.read(perfilProvider).value?.disponible ?? false;
      if (!disponible) return await _cambiar(disponible: true);
    }
    _avisar(null);
  }

  Future<void> _recordarVista() async {
    final enLista = await ref.read(memoriaVistaProvider).enLista();
    if (mounted && _enLista == null) setState(() => _enLista = enLista);
  }

  @override
  void dispose() {
    _ciclo.dispose();
    _desplaza.dispose();
    _vigia.mirar(si: false);
    super.dispose();
  }

  void _avisar(String? error, [GpsNoDisponible? gps]) {
    if (!mounted) return;
    setState(() {
      _error = error;
      _errorGps = gps;
    });
  }

  /// La primera vez explica para qué es la notificación fija y pide el permiso (Android 13 o más). Diga lo que diga, se
  /// sigue: el servicio funciona igual sin ella.
  Future<void> _pedirNotificaciones() async {
    final servicio = ref.read(servicioTurnoProvider);
    final copia = ref.read(copiaLocalProvider);
    final id = ref.read(perfilProvider).value?.id;
    if (id == null ||
        await servicio.notificaciones() ||
        await copia.marcado(id, Marca.notificacionExplicada) ||
        !mounted) {
      return;
    }
    final si = await Navigator.of(context)
        .push<bool>(MaterialPageRoute(builder: (_) => const _ExplicarAviso()));
    await copia.marcar(id, Marca.notificacionExplicada, puesta: true);
    if (si ?? false) await servicio.pedirNotificaciones();
  }

  Future<void> _cambiar({required bool disponible}) async {
    if (_ocupado) return;
    _ocupado = true;
    try {
      if (disponible) await _pedirNotificaciones();
      if (mounted) await _aplicar(disponible: disponible);
    } finally {
      _ocupado = false;
    }
  }

  Future<void> _aplicar({required bool disponible, LecturaGps? lectura}) async {
    setState(() {
      _cambiando = true;
      _esperaGps = false;
    });
    _avisar(null);
    final compartir = ref.read(compartirPosicionProvider.notifier);
    try {
      if (!disponible) return await compartir.dejar();
      // Antes de aparecer: permiso de GPS y una posición fresca, para que los clientes lo encuentren ya.
      final l =
          lectura ??
          await ref.read(busquedaGpsProvider.notifier).leer(pedir: true);
      // Antes de aparecer: en la ciudad de antes no lo vería nadie de esta.
      await ref.read(ciudadGpsProvider.notifier).mirar(l);
      await compartir.enviarAhora(l.punto);
      await ref
          .read(perfilProvider.notifier)
          .cambiarDisponible(disponible: true);
    } on GpsNoDisponible catch (e) {
      if (e.sinLectura) {
        // Se sigue buscando: en cuanto llegue, disponible.
        if (mounted) setState(() => _esperaGps = true);
      } else {
        _avisar(e.mensaje, e);
      }
    } on RegistroFallido catch (e) {
      _avisar(e.mensaje);
    } on Exception catch (e) {
      _avisar(Fallo.de(e).mensaje);
    } finally {
      if (mounted) setState(() => _cambiando = false);
    }
  }

  /// Está disponible y el GPS no va: lo arregla quien lo toca, nunca la app sola.
  Future<void> _arreglarGps(GpsNoDisponible error) async {
    final gps = ref.read(gpsProvider);
    if (error.ajustes != AjustesGps.ninguno) {
      return await gps.abrirAjustes(error.ajustes);
    }
    try {
      await gps.leer(pedir: true);
    } on GpsNoDisponible {
      // Lo dice el turno, que lo prueba ahora.
    }
    if (mounted) ref.read(compartirPosicionProvider.notifier).probarGps();
  }

  Future<void> _alEncontrar(LecturaGps l) async {
    if (!_esperaGps || _ocupado || !mounted) return;
    _ocupado = true;
    try {
      await _aplicar(disponible: true, lectura: l);
    } finally {
      _ocupado = false;
    }
  }

  void _dejarDeEsperar() {
    // Antes: al parar se avisa a quien espera, y aquí ya nadie espera.
    setState(() => _esperaGps = false);
    ref.read(busquedaGpsProvider.notifier).parar();
  }

  void _cambiarVista({required bool enLista}) {
    // La lista enseña la misma que se miraba en el mapa.
    if (enLista) unawaited(_irATarjeta());
    setState(() => _enLista = enLista);
    unawaited(ref.read(memoriaVistaProvider).guardar(enLista: enLista));
  }

  /// Solo existen las tarjetas que se ven: si aún no está, se baja desde arriba pantalla a pantalla hasta dar con ella.
  Future<void> _irATarjeta() async {
    await WidgetsBinding.instance.endOfFrame;
    for (var bajar = false; mounted && _desplaza.hasClients; bajar = true) {
      final sitio = _tarjetaElegida.currentContext;
      if (sitio != null && sitio.mounted) {
        return await Scrollable.ensureVisible(sitio);
      }
      final p = _desplaza.position;
      if (bajar && p.pixels >= p.maxScrollExtent) return;
      _desplaza.jumpTo(
        bajar
            ? math.min(p.pixels + p.viewportDimension, p.maxScrollExtent)
            : 0,
      );
      await WidgetsBinding.instance.endOfFrame;
    }
  }

  void _verNuevas() {
    ref.read(miradaProvider.notifier).verNuevas();
    if (_enLista ?? false) unawaited(_irATarjeta());
  }

  void _alElegido(String id) {
    HapticFeedback.vibrate().ignore();
    setState(() => _elegido = id);
  }

  void _abrirViaje(String id) {
    if (_elegido != null) setState(() => _elegido = null);
    context.push(Rutas.viajeConductor(id)).ignore();
  }

  @override
  Widget build(BuildContext context) {
    _vigia.mirar(si: _errorGps?.apagada ?? false);
    // Solo si la pantalla está delante: es cuando se consulta.
    ref.listen(miradaProvider.select((m) => m.nuevas.length), (antes, ahora) {
      if (ahora > (antes ?? 0)) HapticFeedback.lightImpact().ignore();
    });
    ref.listen(busquedaGpsProvider, (_, b) {
      if (b.encontrada case final l?) {
        unawaited(_alEncontrar(l));
      } else if (_esperaGps && !b.buscando) {
        // Apagaron la ubicación a mitad.
        setState(() => _esperaGps = false);
        _avisar(sinPosicion.mensaje, sinPosicion);
      }
    });
    return ConsultasConductor(alElegido: _alElegido, child: _pantalla());
  }

  Widget _pantalla() {
    final estado = ref.watch(conductorProvider);
    final disponible = ref.watch(
      perfilProvider.select((x) => x.value?.disponible ?? false),
    );
    // Mientras está disponible, su posición se manda sola (y se para al salir o desactivarlo).
    // Solo lo que se enseña: con cada lectura del GPS cambia lo demás.
    final turno = ref.watch(
      compartirPosicionProvider.select(
        (e) => (
          aviso: e.aviso,
          cortado: e.cortado,
          precision: e.lectura?.precision.round(),
          sinGps: e.sinGps,
        ),
      ),
    );
    // Después de mirar el turno, que no se puede soltar: su posición se sigue mandando.
    if (_elegido case final id?) {
      if (estado.viaje(id) case final v?) {
        return _TeEligieron(viaje: v, alAbrir: () => _abrirViaje(id));
      }
    }
    final mirada = ref.watch(miradaProvider);
    final porAvisar = ref.watch(
      licenciaProvider.select((l) => l.value?.porAvisar ?? false),
    );
    final porNumero = ref.watch(numeroProvider.select((n) => n.value != null));
    final ahora = ref.read(relojProvider)();
    final franja = ref.watch(
      pagoGuardadoProvider.select((g) => FranjaPago.de(g, ahora)),
    );
    final viajes = [...?estado.viajes]
      ..sort((a, b) => a.recogidaEn.compareTo(b.recogidaEn));
    final enMarcha = viajes
        .where((v) => !v.recogidaEn.isAfter(ahora.add(_enBreve)))
        .firstOrNull;
    final conAyuda = AccesoAyuda.hay(ref);
    final (negocios, actividades) = ref.watch(
      funcionesProvider.select((f) => (f.negocios, f.actividades)),
    );
    final servicios = negocios || actividades;
    void abrirServicios() => unawaited(
      abrirServiciosConductor(
        context,
        negocios: negocios,
        actividades: actividades,
      ),
    );
    final ayudaAbierta = ref.watch(auxilioProvider.select((e) => e.hay));
    final enLista = _enLista ?? false;
    final avisos = <Widget>[
      // Con el viaje delante no se habla de pagos.
      if (enMarcha == null)
        if (franja != null)
          AvisoPago(franja)
        else if (porAvisar)
          const AvisoLicencia(),
      // Después del de pago, y tampoco con el viaje delante.
      if (porNumero && enMarcha == null) const AvisoNumero(),
      for (final v in viajes)
        if (v != enMarcha) FilaViaje(viaje: v),
      for (final e in ref.watch(entregasProvider).values)
        if (e.porHacer) FilaEntrega(e),
      if (estado.falloViajes && estado.viajes == null) const SinSaberViajes(),
      // La última: si no cabe todo, las solicitudes van antes.
      if (ref.watch(ayudaCercaProvider) case final cerca?) FilaAyudar(cerca),
    ];

    // Lo que hay que contestar ocupa el sitio de la solicitud; al contestar, vuelve la que había.
    final pregunta = !disponible
        ? null
        : turno.aviso.pregunta != null
        ? _sigues(turno.aviso.pregunta!)
        : turno.cortado
        ? _cortado()
        : null;
    final suyo = enMarcha == null
        ? null
        : _viaje(enMarcha, mirada, disponible: disponible, enLista: enLista);
    final sinLista = !disponible
        ? (_esperaGps ? _buscando() : _noDisponible())
        : mirada.actual == null
        ? _sinSolicitudes(estado)
        : null;

    final interruptor = _Disponible(
      disponible: disponible,
      cambiando: _cambiando,
      aviso: turno.aviso,
      precision: turno.precision,
      sobreMapa: !enLista,
      alApagar: () => _cambiar(disponible: false),
    );
    // La lista es el mismo inicio: se explica lo suyo y se recuerda como una.
    final guia = enLista ? guiaSolicitudes : guiaInicioConductor;
    final ayuda = BotonAyuda(
      key: ValueKey(guia.id),
      guia: guia,
      // Ni a medio ponerse disponible (se piden permisos) ni sin saber aún si tiene un viaje.
      puedeSola: () =>
          !_ocupado &&
          !_cambiando &&
          !_esperaGps &&
          (estado.viajes != null || estado.falloViajes),
      enViaje: () => mounted && _hayViaje(ref.read(conductorProvider)),
    );
    final aviso = _aviso(
      estado,
      mirada,
      disponible: disponible,
      // Con el viaje delante el mapa es suyo: las solicitudes se ven en la lista.
      conNuevas: enLista || (suyo == null && pregunta == null),
      sinGps: turno.sinGps,
    );
    if (_enLista == null) {
      return ColoredBox(color: Paleta.de(context).manzana);
    }
    if (enLista) {
      // Sin mapa no hay botones abajo: el «?» va junto al interruptor.
      return _lista(
        Row(
          children: [
            Expanded(child: interruptor),
            const SizedBox(width: Medidas.s),
            ayuda,
          ],
        ),
        aviso,
        [
          if (conAyuda) const AccesoAyuda(),
          ...avisos,
          if (servicios)
            FilaAbrir(
              key: const Key('mas-servicios'),
              icono: Icons.apps,
              titulo: 'Más servicios',
              detalle: [
                if (negocios) 'Negocios cerca',
                if (actividades) 'Dónde hay gente hoy',
              ].join(' · '),
              alPulsar: abrirServicios,
            ),
        ],
        [?pregunta, ?suyo],
        sinLista,
        mirada,
        estado,
      );
    }
    final panel = pregunta != null && suyo != null
        ? _Panel(
            [...pregunta.contenido, ...suyo.contenido],
            [...pregunta.pie, ...suyo.pie],
          )
        : pregunta ?? suyo ?? sinLista ?? _solicitud(mirada, estado);
    return SolicitudesMapa(
      // La ayuda abierta va antes que nada, también antes que las solicitudes.
      fijo: ayudaAbierta
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const FranjaAyuda(),
                const SizedBox(height: Medidas.s),
                interruptor,
              ],
            )
          : interruptor,
      ayuda: ayuda,
      auxilio: conAyuda && !ayudaAbierta ? const PildoraAyuda() : null,
      // Con un viaje delante el mapa es suyo.
      servicios: servicios && enMarcha == null
          ? PildoraMapa(
              key: const Key('mas-servicios'),
              texto: 'Más servicios',
              icono: Icons.apps,
              color: Paleta.de(context).primarioTexto,
              ayuda: !actividades
                  ? 'Ver los negocios cerca'
                  : !negocios
                  ? 'Ver las actividades cerca'
                  : 'Negocios y actividades',
              alPulsar: abrirServicios,
            )
          : null,
      aviso: aviso,
      viaje: enMarcha,
      antes: avisos,
      contenido: panel.contenido,
      recogidos: panel.recogidos,
      minimo: panel.minimo,
      pie: panel.pie,
      alActualizar: panel.recogidos == null
          ? null
          : ref.read(miradaProvider.notifier).actualizar,
    );
  }

  /// Con un viaje en marcha o a punto de empezar.
  bool _hayViaje(ConductorEstado estado) {
    final pronto = ref.read(relojProvider)().add(_enBreve);
    return estado.viajes?.any((v) => !v.recogidaEn.isAfter(pronto)) ?? false;
  }

  /// Una sola cosa sobre el mapa, la que más urge: con más no quedaría mapa.
  Widget? _aviso(
    ConductorEstado estado,
    Mirada mirada, {
    required bool disponible,
    required bool conNuevas,
    required GpsNoDisponible? sinGps,
  }) {
    if (_error != null && disponible) return _notaError();
    if (disponible && sinGps != null && sinGps.seArreglaFuera) {
      return _nota(
        const Key('turno-sin-gps'),
        sinGps.mensaje,
        sinGps.textoArreglo,
        () => unawaited(_arreglarGps(sinGps)),
      );
    }
    if (conNuevas && mirada.nuevas.isNotEmpty) {
      return _Nuevas(nuevas: mirada.nuevas, alVer: _verNuevas);
    }
    if (estado.noticia case final noticia?) return NoticiaConductor(noticia);
    if (disponible && estado.fallo?.motivo == MotivoFallo.sinRed) {
      return const _SinConexion();
    }
    return null;
  }

  Widget _notaError() {
    final ajustes = _errorGps?.ajustes ?? AjustesGps.ninguno;
    return _nota(
      const Key('error-disponible'),
      _error!,
      ajustes == AjustesGps.ninguno ? null : 'Abrir ajustes',
      () => ref.read(gpsProvider).abrirAjustes(ajustes),
    );
  }

  Widget _nota(
    Key clave,
    String texto,
    String? arreglo,
    VoidCallback alArreglar,
  ) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Nota(key: clave, texto: texto, icono: Icons.error, tono: TonoNota.error),
      if (arreglo != null) ...[
        const SizedBox(height: Medidas.s),
        ChipOpcion(
          texto: arreglo,
          icono: Icons.settings,
          seleccionado: false,
          alPulsar: alArreglar,
        ),
      ],
    ],
  );

  _Panel _buscando() {
    final busqueda = ref.watch(busquedaGpsProvider);
    return _Panel(
      [
        _Texto(
          key: const Key('buscando-satelites'),
          titulo: busqueda.titulo,
          texto:
              '${busqueda.consejoConductor} En cuanto llegue tu posición estarás disponible.',
        ),
        const BotonBajoTecho(),
      ],
      [
        Boton(
          key: const Key('cancelar-busqueda'),
          texto: 'Cancelar',
          icono: Icons.close,
          tipo: TipoBoton.tonal,
          alto: _altoPrincipal,
          alPulsar: _dejarDeEsperar,
        ),
      ],
    );
  }

  _Panel _noDisponible() => _Panel(
    const [
      _Texto(
        titulo: 'Ponte disponible para recibir solicitudes',
        texto: 'Los clientes cercanos te verán en el mapa, con tu posición aproximada.',
      ),
    ],
    [
      if (_error != null) _notaError(),
      Boton(
        // La misma que el interruptor: es el mismo control, y nunca están los dos.
        key: const Key('interruptor-disponible'),
        texto: 'Ponerme disponible',
        icono: Icons.check,
        alto: _altoPrincipal,
        cargando: _cambiando,
        alPulsar: () => _cambiar(disponible: true),
      ),
    ],
  );

  _Panel _sigues(String pregunta) => _Panel(
    [
      _Texto(
        key: const Key('aviso-sigues'),
        titulo: '¿Sigues trabajando?',
        texto: pregunta,
      ),
    ],
    [
      Boton(
        texto: 'Sigo trabajando',
        icono: Icons.check,
        alto: _altoPrincipal,
        alPulsar: ref.read(compartirPosicionProvider.notifier).seguir,
      ),
    ],
  );

  _Panel _cortado() {
    final compartir = ref.read(compartirPosicionProvider.notifier);
    return _Panel(
      const [
        _Texto(
          key: Key('aviso-cortado'),
          titulo: 'El teléfono cerró la app',
          texto: 'Los clientes dejaron de verte un rato. Para evitarlo, pon la batería «Sin restricciones» en los ajustes de la app.',
        ),
      ],
      [
        Boton(
          texto: 'Abrir ajustes',
          icono: Icons.settings,
          alPulsar: () {
            compartir.olvidarCorte();
            ref.read(gpsProvider).abrirAjustes(AjustesGps.app).ignore();
          },
        ),
        Boton(
          key: const Key('corte-ahora-no'),
          texto: 'Ahora no',
          tipo: TipoBoton.tonal,
          alto: Medidas.altoToque,
          alPulsar: compartir.olvidarCorte,
        ),
      ],
    );
  }

  _Panel _viaje(
    Viaje v,
    Mirada mirada, {
    required bool disponible,
    required bool enLista,
  }) {
    final cuantas = mirada.lista.length + mirada.nuevas.length;
    final ahora = ref.read(relojProvider)();
    return _Panel(
      [
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              child: Text(
                '${v.domicilio == null ? 'Tu viaje con' : 'Tu domicilio de'} ${primerNombre(v.nombre)}',
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
            if (v.recogidaEn.isAfter(ahora)) ...[
              const SizedBox(height: Medidas.xs),
              Nota(
                texto: cuandoTexto(context, v.recogidaEn, ahora),
                icono: Icons.schedule,
              ),
            ],
          ],
        ),
        if (v.domicilio case final d?)
          PasosViaje(
            paso: d.recogidoEn == null ? 0 : 1,
            pasos: const ['Recoger', 'En camino', 'Entrega'],
          )
        else
          PasosViaje(paso: v.llegadaEn == null ? 0 : 1),
      ],
      [
        Boton(
          key: Key('viaje-${v.id}'),
          texto: v.domicilio == null
              ? 'Volver al viaje'
              : 'Volver al domicilio',
          icono: Icons.navigation,
          alto: _altoPrincipal,
          alPulsar: () => _abrirViaje(v.id),
        ),
        if (!enLista && !disponible)
          Boton(
            key: const Key('interruptor-disponible'),
            texto: 'Ponerme disponible',
            tipo: TipoBoton.tonal,
            alto: Medidas.altoToque,
            cargando: _cambiando,
            alPulsar: () => _cambiar(disponible: true),
          )
        else if (!enLista && cuantas > 0)
          FilaAbrir(
            key: const Key('ver-lista'),
            icono: Icons.list,
            tono: Tono.neutro,
            titulo: _cuantasCerca(
              cuantas,
              hayMas: ref.read(conductorProvider).hayMas,
            ),
            detalle: 'Ver la lista',
            alPulsar: () => _cambiarVista(enLista: true),
          ),
        if (!enLista && !disponible && _error != null) _notaError(),
      ],
      minimo: 1,
    );
  }

  static String _cuantasCerca(int n, {required bool hayMas}) =>
      n == 1 ? '1 solicitud cerca' : '$n${hayMas ? '+' : ''} solicitudes cerca';

  Widget _actualizar(ConductorEstado estado, String texto) => Boton(
    key: const Key('boton-actualizar-solicitudes'),
    texto: texto,
    tipo: TipoBoton.tonal,
    icono: Icons.refresh,
    cargando: estado.consultando,
    alPulsar: ref.read(miradaProvider.notifier).actualizar,
  );

  _Panel _sinSolicitudes(ConductorEstado estado) {
    if (estado.fallo case final fallo?) {
      return _Panel(
        [
          _Texto(
            key: const Key('fallo-solicitudes'),
            titulo: 'No podemos traer solicitudes',
            texto: fallo.motivo == MotivoFallo.sinRed
                ? 'Sin conexión. Se vuelve a intentar cada minuto.'
                : fallo.mensaje,
          ),
        ],
        [_actualizar(estado, 'Reintentar')],
      );
    }
    final (titulo, texto) = estado.sinPosicion
        ? (
            'Buscando tu ubicación…',
            'Hace falta para ver las solicitudes de cerca.',
          )
        : estado.solicitudes == null
        ? ('Buscando solicitudes…', 'Las que haya cerca salen aquí.')
        : (
            'Aún no hay solicitudes cerca',
            'Se mira cada minuto con la app abierta. Con la pantalla apagada, te siguen viendo.',
          );
    return _Panel(
      [_Texto(key: const Key('sin-solicitudes'), titulo: titulo, texto: texto)],
      [_actualizar(estado, 'Actualizar')],
    );
  }

  _Panel _solicitud(Mirada mirada, ConductorEstado estado) {
    final s = mirada.actual!;
    // Sin otra a la que pasar no haría nada.
    final noMeInteresa = s.domicilio == null || mirada.lista.length < 2
        ? null
        : EnlaceAccion(
            key: const Key('no-me-interesa'),
            texto: 'No me interesa',
            icono: Icons.arrow_forward,
            alPulsar: () => ref.read(miradaProvider.notifier).pasar(1),
          );
    // En un teléfono bajo o con la letra grande taparía qué es: va al subir la hoja, y la flecha hace lo mismo.
    final cabe =
        MediaQuery.sizeOf(context).height /
            MediaQuery.textScalerOf(context).scale(1) >=
        520;
    final ficha = [
      ..._ficha(s, mirada, hayMas: estado.hayMas),
      if (!cabe) ?noMeInteresa,
    ];
    final previos = [
      if (mirada.perdida)
        const Nota(
          key: Key('ya-no-esta'),
          texto: 'La que mirabas ya no está. Esta es otra.',
          icono: Icons.info,
        ),
      if (_etiquetas(s) case final etiquetas?) etiquetas,
    ];
    return _Panel(
      [
        ...previos,
        ...ficha,
        if (estado.fallo case final fallo?) FalloSolicitudes(fallo),
        const Nota(
          texto: 'Las distancias son en línea recta. El punto exacto lo verás si te eligen.',
          icono: Icons.info,
        ),
      ],
      [
        Row(
          children: [
            Expanded(
              child: Boton(
                key: const Key('ofrecer-en-mapa'),
                texto: textoOfrecer(s),
                // El amarillo, para lo nuevo mientras lo haya.
                tipo: mirada.nuevas.isEmpty
                    ? TipoBoton.primario
                    : TipoBoton.tonal,
                alto: _altoPrincipal,
                alPulsar: () => context.push(Rutas.ofertar(s.id)).ignore(),
              ),
            ),
            const SizedBox(width: Medidas.sm),
            BotonRedondo(
              key: const Key('ver-lista'),
              icono: Icons.list,
              descripcion: 'Ver la lista',
              grande: true,
              alPulsar: () => _cambiarVista(enLista: true),
            ),
          ],
        ),
        if (cabe) ?noMeInteresa,
      ],
      recogidos: previos.length + ficha.length,
      // La distancia, con las flechas, y que es un domicilio.
      minimo: previos.length + (s.domicilio == null ? 1 : 2),
    );
  }

  /// «Ahora» es lo normal: solo se dice al lado de algo más, para no gastar hoja.
  Widget? _etiquetas(SolicitudCercana s) =>
      !s.paraTi && s.hora == null && s.oferta == null
      ? null
      : Wrap(
          spacing: Medidas.s,
          runSpacing: Medidas.xs,
          children: [
            if (s.paraTi)
              TeEligio(key: ValueKey(s.id), solicitud: s, corto: true),
            Etiqueta(
              texto: cuandoTexto(context, s.hora, ref.read(relojProvider)()),
              icono: s.hora == null ? Icons.bolt : Icons.schedule,
              tono: Tono.acento,
            ),
            if (s.oferta case final o?)
              EtiquetaOferta(key: Key('mi-oferta-${s.id}'), oferta: o),
          ],
        );

  /// La solicitud que mira, a trozos: con poco sitio se ven los primeros y los demás, al subir la hoja.
  List<Widget> _ficha(
    SolicitudCercana s,
    Mirada mirada, {
    required bool hayMas,
  }) {
    final p = Paleta.de(context);
    final cuantas = mirada.lista.length;
    return [
      Wrap(
        key: Key('ficha-${s.id}'),
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: Medidas.s,
        children: [
          Text(
            distanciaTexto(s.distancia),
            semanticsLabel: 'Recogida ${distanciaTexto(s.distancia)} de ti',
            style: Letra.titular(Letra.titulo, color: p.primarioTexto),
          ),
          // Pasar de una a otra sin acertar en el mapa: también con lector de pantalla.
          if (cuantas > 1)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                BotonRedondo(
                  key: const Key('solicitud-anterior'),
                  icono: Icons.chevron_left,
                  descripcion: 'Solicitud anterior',
                  alPulsar: () => ref.read(miradaProvider.notifier).pasar(-1),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: Medidas.s),
                  child: Text(
                    '${mirada.indice + 1} de $cuantas${hayMas ? '+' : ''}',
                    style: const TextStyle(
                      fontSize: Letra.pequeno,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                BotonRedondo(
                  key: const Key('solicitud-siguiente'),
                  icono: Icons.chevron_right,
                  descripcion: 'Solicitud siguiente',
                  alPulsar: () => ref.read(miradaProvider.notifier).pasar(1),
                ),
              ],
            ),
        ],
      ),
      if (s.domicilio case final d?) EtiquetasDomicilio(d),
      Stack(
        clipBehavior: Clip.none,
        children: [
          // La raya que une las dos paradas.
          if (s.aDonde != null)
            Positioned(
              left: 9,
              top: 22,
              bottom: -Medidas.s,
              width: 2,
              child: ColoredBox(color: p.borde),
            ),
          Ruta(
            recogidaEtiqueta: s.domicilio == null ? 'Recogida' : 'Recoger',
            recogida: s.referencia ?? 'El cliente no dio referencia',
          ),
        ],
      ),
      if (s.aDonde case final destino?)
        _Destino(
          destino,
          etiqueta: s.domicilio == null ? 'Destino' : 'Entregar',
        ),
      if (s.domicilio case final d?) CuentasDomicilio(d),
      if (s.recogida != null) LargoViaje(solicitud: s, porCalles: true),
      if (s.nota case final nota?)
        Nota(texto: nota, icono: Icons.sticky_note_2),
    ];
  }

  /// La otra vista: todas a la vez, para comparar. El mapa no se monta.
  Widget _lista(
    Widget interruptor,
    Widget? aviso,
    List<Widget> avisos,
    List<_Panel> primero,
    _Panel? sinLista,
    Mirada mirada,
    ConductorEstado estado,
  ) {
    final lista = sinLista == null ? mirada.lista : const <SolicitudCercana>[];
    final primera = primero.isEmpty && mirada.nuevas.isEmpty
        ? lista.where((s) => s.oferta == null).firstOrNull
        : null;
    const hueco = SizedBox(height: Medidas.sm);
    final arriba = Padding(
      padding: const EdgeInsets.fromLTRB(
        Medidas.m,
        Medidas.m,
        Medidas.m,
        Medidas.s,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          interruptor,
          if (aviso != null) ...[const SizedBox(height: Medidas.s), aviso],
        ],
      ),
    );
    // Con el teléfono tumbado se comería la lista: se desplaza con ella.
    final bajo = MediaQuery.sizeOf(context).height < 480;
    return SafeArea(
      bottom: false,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: Medidas.anchoMaximo),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (!bajo) arriba,
              Expanded(
                child: CustomScrollView(
                  key: const Key('lista-solicitudes'),
                  controller: _desplaza,
                  slivers: [
                    if (bajo) SliverToBoxAdapter(child: arriba),
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(
                        Medidas.m,
                        Medidas.xs,
                        Medidas.m,
                        0,
                      ),
                      sliver: SliverToBoxAdapter(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            for (final a in avisos) ...[a, hueco],
                            for (final panel in primero) ...[
                              Tarjeta(child: _enColumna(panel)),
                              hueco,
                            ],
                            Row(
                              children: [
                                Expanded(
                                  child: Semantics(
                                    header: true,
                                    child: Text(
                                      lista.isEmpty
                                          ? 'Solicitudes'
                                          : _cuantasCerca(
                                              lista.length,
                                              hayMas: estado.hayMas,
                                            ),
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleLarge,
                                    ),
                                  ),
                                ),
                                if (lista.isNotEmpty)
                                  BotonRedondo(
                                    key: const Key(
                                      'boton-actualizar-solicitudes',
                                    ),
                                    icono: Icons.refresh,
                                    descripcion: 'Actualizar las solicitudes',
                                    alPulsar: ref
                                        .read(miradaProvider.notifier)
                                        .actualizar,
                                  ),
                                const SizedBox(width: Medidas.s),
                                BotonRedondo(
                                  key: const Key('ver-mapa'),
                                  icono: Icons.map,
                                  descripcion: 'Ver el mapa',
                                  alPulsar: () => _cambiarVista(enLista: false),
                                ),
                              ],
                            ),
                            hueco,
                            if (sinLista != null)
                              Tarjeta(child: _enColumna(sinLista))
                            else if (estado.fallo case final fallo?) ...[
                              FalloSolicitudes(fallo),
                              hueco,
                            ],
                          ],
                        ),
                      ),
                    ),
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(
                        Medidas.m,
                        0,
                        Medidas.m,
                        Medidas.m + Medidas.sm,
                      ),
                      sliver: ListaPorPartes<SolicitudCercana>(
                        filas: lista,
                        clave: (s) => s.id,
                        separador: hueco,
                        hayMas: estado.hayMas,
                        pedirMas: (_) => unawaited(
                          ref.read(miradaProvider.notifier).pedirMas(),
                        ),
                        pidiendoMas: estado.pidiendoMas,
                        refrescando: estado.consultando,
                        fallo: estado.falloMas?.mensaje,
                        fila: (context, s, i) => KeyedSubtree(
                          key: s.id == mirada.elegida ? _tarjetaElegida : null,
                          child: TarjetaSolicitud(
                            key: Key('solicitud-${s.id}'),
                            solicitud: s,
                            principal: identical(s, primera),
                            primera: i == 0,
                            alOfrecer: () {
                              ref.read(miradaProvider.notifier).ver(s.id);
                              context.push(Rutas.ofertar(s.id)).ignore();
                            },
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static Widget _enColumna(_Panel panel) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final (i, w) in [...panel.contenido, ...panel.pie].indexed) ...[
        if (i > 0) const SizedBox(height: Medidas.sm),
        w,
      ],
    ],
  );
}

/// Título y explicación de lo que pasa ahora.
class _Texto extends StatelessWidget {
  const new({required this.titulo, required this.texto, super.key});

  final String titulo;
  final String texto;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    liveRegion: true,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(titulo, style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: Medidas.xs),
        Text(
          texto,
          style: TextStyle(
            fontSize: Letra.cuerpo,
            color: Paleta.de(context).tenue,
          ),
        ),
      ],
    ),
  );
}

/// El destino como en [Ruta], en un trozo aparte.
class _Destino extends StatelessWidget {
  const new(this.destino, {required this.etiqueta});

  final String destino;
  final String etiqueta;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const Icon(Icons.location_on, color: Colores.primario, size: 20),
      const SizedBox(width: Medidas.sm),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              etiqueta,
              style: TextStyle(
                fontSize: Letra.mini,
                fontWeight: FontWeight.w600,
                color: Paleta.de(context).tenue,
              ),
            ),
            const SizedBox(height: Medidas.xxs),
            Text(
              destino,
              style: const TextStyle(
                fontSize: Letra.cuerpo,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    ],
  );
}

/// «Nueva a 400 m · ver». No cambia lo que se está mirando hasta tocarlo.
class _Nuevas extends StatelessWidget {
  const new({required this.nuevas, required this.alVer});

  final List<SolicitudCercana> nuevas;
  final VoidCallback alVer;

  @override
  Widget build(BuildContext context) {
    final s = nuevas.first;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 200),
      builder: (_, cuanto, hijo) => Opacity(opacity: cuanto, child: hijo),
      child: Semantics(
        liveRegion: true,
        child: Boton(
          key: const Key('ver-nuevas'),
          texto: s.paraTi
              ? 'Te eligió a ti, ${distanciaTexto(s.distancia)} · ver'
              : nuevas.length == 1
              ? 'Nueva ${distanciaTexto(s.distancia)} · ver'
              : '${nuevas.length} nuevas · ver',
          icono: s.paraTi ? Icons.star : Icons.arrow_upward,
          alPulsar: alVer,
        ),
      ),
    );
  }
}

class _SinConexion extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        key: const Key('sin-conexion'),
        padding: const EdgeInsets.symmetric(
          horizontal: Medidas.m,
          vertical: Medidas.sm,
        ),
        decoration: BoxDecoration(
          color: p.superficie,
          borderRadius: BorderRadius.circular(Medidas.radioControl),
          border: Border.all(color: p.borde),
          boxShadow: p.sombraElevada,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.cloud_off, size: 20, color: p.peligro),
            const SizedBox(width: Medidas.s),
            const Flexible(
              child: Text(
                'Sin conexión',
                style: TextStyle(
                  fontSize: Letra.cuerpo,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// «Disponible», siempre arriba. Apagado solo informa: se enciende con el botón grande de abajo.
class _Disponible extends StatelessWidget {
  const new({
    required this.disponible,
    required this.cambiando,
    required this.aviso,
    required this.precision,
    required this.sobreMapa,
    required this.alApagar,
  });

  final bool disponible;
  final bool cambiando;
  final AvisoTurno aviso;
  final int? precision;
  final bool sobreMapa;
  final VoidCallback alApagar;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    final radio = BorderRadius.circular(Medidas.radioTarjeta);
    final detalle = !disponible
        ? 'Los clientes no te ven'
        : aviso == AvisoTurno.sinConexion
        ? 'Sin conexión: pueden dejar de verte'
        : aviso == AvisoTurno.preguntando
        ? 'Llevas 12 horas'
        : precision == null
        ? 'Te ven en el mapa'
        : 'Te ven en el mapa · ±$precision m';
    final apagable = disponible && !cambiando;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: p.superficie,
        borderRadius: radio,
        boxShadow: sobreMapa ? p.sombraElevada : null,
      ),
      child: AnimatedContainer(
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 200),
        decoration: BoxDecoration(
          color: disponible && !sobreMapa ? p.exitoSuave : null,
          borderRadius: radio,
          border: Border.all(color: disponible ? p.exito : p.borde),
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: radio,
            // El lector ya tiene el interruptor.
            excludeFromSemantics: true,
            onTap: apagable ? alApagar : null,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                Medidas.m,
                Medidas.s,
                Medidas.sm,
                Medidas.s,
              ),
              child: MergeSemantics(
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            disponible ? 'Estás disponible' : 'No disponible',
                            key: const Key('titulo-disponible'),
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          const SizedBox(height: Medidas.xxs),
                          Text(
                            detalle,
                            style: TextStyle(
                              fontSize: Letra.pequeno,
                              color: p.tenue,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: Medidas.sm),
                    if (!disponible)
                      SizedBox.square(
                        dimension: Medidas.altoToque,
                        child: Icon(Icons.visibility_off, color: p.tenue),
                      )
                    else if (cambiando)
                      const SizedBox.square(
                        dimension: Medidas.altoToque,
                        child: Padding(
                          padding: EdgeInsets.all(Medidas.sm),
                          child: CircularProgressIndicator(strokeWidth: 3),
                        ),
                      )
                    else
                      Switch(
                        key: const Key('interruptor-disponible'),
                        value: true,
                        onChanged: (_) => alApagar(),
                        activeThumbColor: Colores.blanco,
                        activeTrackColor: p.exito,
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Un cliente aceptó su precio: manda sobre todo lo demás hasta que lo abre.
class _TeEligieron extends ConsumerWidget {
  const new({required this.viaje, required this.alAbrir});

  final Viaje viaje;
  final VoidCallback alAbrir;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = Paleta.de(context);
    final v = viaje;
    final nombre = primerNombre(v.nombre);
    final ahora = ref.read(relojProvider)();
    final yo = ref.read(compartirPosicionProvider).lectura?.punto;
    final metros = yo == null
        ? null
        : (const Distance()(yo, v.recogida) / 100).round() * 100;
    return PantallaConPie(
      key: const Key('te-eligieron'),
      cuerpo: [
        Tarjeta(
          borde: p.exito,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                liveRegion: true,
                header: true,
                child: Row(
                  children: [
                    Icon(Icons.check_circle, size: 32, color: p.exito),
                    const SizedBox(width: Medidas.s),
                    Expanded(
                      child: Text(
                        '$nombre te eligió',
                        style: Theme.of(context).textTheme.headlineSmall,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: Medidas.sm),
              if (v.domicilio case final d?) ...[
                // El cobro va abajo, con el total.
                EtiquetasDomicilio(d, conCobro: false),
                const SizedBox(height: Medidas.sm),
              ],
              Text(
                importeTexto(v.precio, v.moneda),
                style: Letra.titular(
                  v.precio == null ? Letra.titulo : Letra.display,
                  color: p.primarioTexto,
                ),
              ),
              if (v.precio == null)
                Text(
                  v.domicilio == null
                      ? 'Acuérdalo con $nombre antes de que suba.'
                      : 'Acuérdalo con $nombre antes de llevártelo.',
                  style: TextStyle(fontSize: Letra.cuerpo, color: p.tenue),
                ),
              if (v.domicilio != null) ...[
                const SizedBox(height: Medidas.sm),
                QueHacerAlEntregar(v, key: const Key('elegido-cobro')),
              ],
              if (v.recogidaEn.isAfter(ahora)) ...[
                const SizedBox(height: Medidas.sm),
                Nota(
                  texto: cuandoTexto(context, v.recogidaEn, ahora),
                  icono: Icons.schedule,
                ),
              ],
              const SizedBox(height: Medidas.sm),
              Ruta(
                recogidaEtiqueta: metros == null
                    ? 'Recogida'
                    : 'Recogida · ${distanciaTexto(metros)} en línea recta',
                recogida: v.referencia ?? 'El cliente no dio referencia',
                destino: v.destino,
              ),
            ],
          ),
        ),
        const SizedBox(height: Medidas.sm),
        const Nota(
          texto: 'Las demás solicitudes siguen en la lista.',
          icono: Icons.info,
        ),
      ],
      pie: [
        Boton(
          key: const Key('abrir-elegido'),
          texto: v.domicilio != null
              ? v.recogidaEn.isAfter(ahora)
                    ? 'Ver el domicilio'
                    : 'Ir a recogerlo'
              : v.recogidaEn.isAfter(ahora)
              ? 'Ver el viaje'
              : 'Ir a por $nombre',
          icono: Icons.navigation,
          alto: _altoPrincipal,
          alPulsar: alAbrir,
        ),
      ],
    );
  }
}

/// La primera vez: para qué es la notificación fija, antes de que Android pida el permiso. true = que lo pida.
class _ExplicarAviso extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) => PantallaConPie(
    cuerpo: const [
      SizedBox(height: Medidas.l),
      Vacio(
        icono: Icons.notifications,
        tono: Tono.primario,
        titulo: 'Un aviso mientras estés disponible',
        texto:
            'Tu ubicación se envía aunque apagues la pantalla o cierres la app, solo si hay internet. Android te '
            'pedirá permiso para enseñar un aviso fijo: con él lo sabes y puedes pararlo.\n\n'
            'Cuando un cliente acepta tu precio, te ve venir en su mapa hasta que avisas de que llegaste.',
      ),
    ],
    pie: [
      Boton(
        key: const Key('confirmar-si'),
        texto: 'Continuar',
        icono: Icons.arrow_forward,
        alto: _altoPrincipal,
        alPulsar: () => Navigator.of(context).pop(true),
      ),
      const SizedBox(height: Medidas.sm),
      Boton(
        key: const Key('confirmar-no'),
        texto: 'Seguir sin el aviso',
        tipo: TipoBoton.tonal,
        alto: Medidas.altoToque,
        alPulsar: () => Navigator.of(context).pop(false),
      ),
    ],
  );
}
