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
import 'package:soliciviajemoto/core/ui/iconos.dart';
import 'package:soliciviajemoto/core/ui/lista_por_partes.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/core/ui/viaje.dart';
import 'package:soliciviajemoto/features/actividades/actividad.dart';
import 'package:soliciviajemoto/features/actividades/actividad_pantalla.dart';
import 'package:soliciviajemoto/features/actividades/actividades.dart';
import 'package:soliciviajemoto/features/auxilio/auxilio_control.dart';
import 'package:soliciviajemoto/features/auxilio/avisos_ayuda.dart';
import 'package:soliciviajemoto/features/auxilio/ayudar_pantalla.dart';
import 'package:soliciviajemoto/features/auxilio/piezas_auxilio.dart';
import 'package:soliciviajemoto/features/funciones/funciones.dart';
import 'package:soliciviajemoto/features/inicio/compartir_posicion.dart';
import 'package:soliciviajemoto/features/inicio/mapa_cerca.dart';
import 'package:soliciviajemoto/features/inicio/segundo_plano.dart';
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
import 'package:soliciviajemoto/features/pedidos/elegir_punto_pantalla.dart';
import 'package:soliciviajemoto/features/pedidos/entregas.dart';
import 'package:soliciviajemoto/features/pedidos/formato.dart';
import 'package:soliciviajemoto/features/pedidos/mirada.dart';
import 'package:soliciviajemoto/features/pedidos/pedido.dart';
import 'package:soliciviajemoto/features/pedidos/pedidos_repositorio.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_domicilio.dart';
import 'package:soliciviajemoto/features/pedidos/piezas_pedido.dart'
    show EtiquetaGrupo, Nota, TonoNota;
import 'package:soliciviajemoto/features/pedidos/piezas_viaje.dart'
    show letraMuyGrande;
import 'package:soliciviajemoto/features/pedidos/solicitudes_conductor.dart';
import 'package:soliciviajemoto/features/pedidos/solicitudes_mapa.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';
import 'package:soliciviajemoto/features/ubicacion/bajo_techo.dart';
import 'package:soliciviajemoto/features/ubicacion/boton_ubicarse.dart';
import 'package:soliciviajemoto/features/ubicacion/busqueda_gps.dart';
import 'package:soliciviajemoto/features/ubicacion/ciudad_gps.dart';
import 'package:soliciviajemoto/features/ubicacion/sitio_sabido.dart';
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

/// Lo que enseña la lista.
enum _Ver { todas, viajes, domicilios }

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

  /// La primera lectura tarda: se enseña que se busca y qué se puede hacer mientras.
  bool _leyendo = false;

  /// Deja de esperar esa lectura: con el punto que dijo él, o con null si canceló.
  Completer<PuntoElegido?>? _sinEsperar;

  /// El mapa de «Decir dónde estoy», mientras está abierto.
  Future<PuntoElegido?>? _mapa;

  /// La misma regla que el servidor.
  static const _sinTelefono =
      'Para estar disponible, tus clientes tienen que poder ver tu teléfono.';

  /// Por qué no se pudo cambiar.
  String? _error;

  /// Si fue por el GPS.
  GpsNoDisponible? _errorGps;

  /// Está viendo todas. Es una visita: el inicio siempre sirve una.
  bool _enLista = false;

  /// En la lista: solo viajes o solo domicilios. Al salir de ella se quita: ninguna solicitud queda escondida.
  _Ver _ver = _Ver.todas;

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
  }

  /// Al volver de los ajustes el aviso del GPS ya no vale. Si quería ponerse disponible y dio el permiso, se sigue solo.
  Future<void> _alVolver() async {
    // Pudo cambiar la batería en los ajustes.
    ref.invalidate(fondoProvider);
    final error = _errorGps;
    if (error == null || error.ajustes == AjustesGps.ninguno) return;
    if (error.ajustes == AjustesGps.app) {
      if (!await ref.read(gpsProvider).conPermiso() || !mounted) return;
      final disponible = ref.read(perfilProvider).value?.disponible ?? false;
      if (!disponible) return await _cambiar(disponible: true);
    }
    _avisar(null);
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
    // Antes de pedirle permisos o que diga dónde está.
    if (disponible && !_conTelefono) return _avisar(_sinTelefono);
    _ocupado = true;
    try {
      if (disponible) await _pedirNotificaciones();
      if (mounted) await _aplicar(disponible: disponible);
    } finally {
      _ocupado = false;
    }
  }

  bool get _conTelefono {
    final perfil = ref.read(perfilProvider).value;
    return perfil?.telefono != null && perfil!.telefonoVisible;
  }

  /// Donde se marca que lo vean y, al guardarlo, se sigue con lo que quería.
  Future<void> _ensenarTelefono() async {
    await context.push(Rutas.conductor);
    if (mounted && _conTelefono) await _cambiar(disponible: true);
  }

  Future<void> _aplicar({
    required bool disponible,
    LecturaGps? lectura,
    PuntoElegido? aMano,
  }) async {
    setState(() {
      _cambiando = true;
      _esperaGps = false;
      _enLista = false;
      _ver = _Ver.todas;
    });
    _avisar(null);
    final compartir = ref.read(compartirPosicionProvider.notifier);
    try {
      if (!disponible) return await compartir.dejar();
      // Antes de aparecer: permiso de GPS y una posición fresca, para que los clientes lo encuentren ya.
      final donde = aMano ?? lectura ?? await _primeraLectura();
      if (!mounted) return;
      final (l, suyo) = switch (donde) {
        // Con el mapa abierto, una buena manda y lo cierra; una mala espera a lo que diga él.
        final LecturaGps l when gpsFlojo(l.error()) => (l, await _mapa),
        final LecturaGps l => (l, null),
        final PuntoElegido p => (null, p),
        _ => (null, null),
      };
      if (!mounted) return;
      if (suyo != null) {
        ref.read(busquedaGpsProvider.notifier).parar();
        await compartir.ponerAMano(suyo.punto);
        final ciudad = suyo.lugar?.ciudad;
        if (ciudad != null &&
            ciudad != ref.read(perfilProvider).value?.ciudad) {
          ref.read(perfilProvider.notifier).mudarse(suyo.punto, ciudad);
        }
      } else if (l != null) {
        _cerrarMapa();
        // Antes de aparecer: que su perfil diga la ciudad en la que está.
        await ref.read(ciudadGpsProvider.notifier).mirar(l);
        await compartir.enviarAhora(l.punto);
      } else {
        return;
      }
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

  /// Una lectura, o lo que haga él mientras se espera: decir dónde está o cancelar (null).
  Future<Object?> _primeraLectura() async {
    final sinEsperar = _sinEsperar = Completer<PuntoElegido?>();
    // Si llega enseguida, no se enseña nada.
    final tarda = Timer(const Duration(seconds: 1), () {
      if (mounted) setState(() => _leyendo = true);
    });
    try {
      return await Future.any<Object?>([
        ref.read(busquedaGpsProvider.notifier).leer(pedir: true),
        sinEsperar.future,
      ]);
    } finally {
      tarda.cancel();
      _sinEsperar = null;
      if (mounted) setState(() => _leyendo = false);
    }
  }

  /// «Decir dónde estoy»: el mapa se abre en lo último que se sabe de él, y el GPS sigue buscando.
  Future<void> _decirDonde() async {
    if (_mapa != null) return;
    // Desde que se miró pudo moverse.
    ref.invalidate(sitioSabidoProvider);
    final mapa = _mapa = ElegirPuntoPantalla.abrir(
      context,
      titulo: 'Los clientes te verán aquí',
      boton: 'Estoy aquí',
    );
    final p = await mapa;
    _mapa = null;
    if (p == null || !mounted) return;
    if (_sinEsperar case final espera?) return espera.complete(p);
    if (ref.read(perfilProvider).value?.disponible ?? false) {
      _avisar(null);
      try {
        await ref.read(compartirPosicionProvider.notifier).ponerAMano(p.punto);
      } on RegistroFallido catch (e) {
        _avisar(e.mensaje);
      } on Exception catch (e) {
        _avisar(Fallo.de(e).mensaje);
      }
      return;
    }
    if (_ocupado) return;
    _ocupado = true;
    try {
      await _aplicar(disponible: true, aMano: p);
    } finally {
      _ocupado = false;
    }
  }

  /// Llegó el GPS: ya no hace falta que lo diga.
  void _cerrarMapa() {
    if (_mapa == null) return;
    final aqui = ModalRoute.of(context);
    Navigator.of(context).popUntil((r) => r == aqui);
    avisarGps(context, 'El GPS te encontró.');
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
    _sinEsperar?.complete();
    ref.read(busquedaGpsProvider.notifier).parar();
  }

  void _cambiarVista({required bool enLista}) {
    // La lista enseña la misma que se miraba en el mapa.
    if (enLista && ref.read(miradaProvider).actual != null) {
      unawaited(_irATarjeta());
    }
    setState(() {
      _enLista = enLista;
      _ver = _Ver.todas;
    });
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
        bajar ? math.min(p.pixels + p.viewportDimension, p.maxScrollExtent) : 0,
      );
      await WidgetsBinding.instance.endOfFrame;
    }
  }

  void _verNuevas() {
    ref.read(miradaProvider.notifier).verNuevas();
    if (!_enLista) return;
    setState(() => _ver = _Ver.todas);
    unawaited(_irATarjeta());
  }

  void _alElegido(String id) {
    HapticFeedback.vibrate().ignore();
    setState(() => _elegido = id);
  }

  /// La del aviso que tocó. Con un viaje delante el mapa es suyo: se ve en la lista.
  void _verTocada(String id) {
    ref.read(miradaProvider.notifier).ver(id);
    _cambiarVista(enLista: _hayViaje(ref.read(conductorProvider)));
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
    ref.listen(solicitudTocadaProvider, (_, tocada) {
      if (tocada.id case final id?) _verTocada(id);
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
    // Estando disponible también puede tener el mapa abierto.
    ref.listen(compartirPosicionProvider.select((e) => e.lectura), (_, l) {
      if (l != null &&
          !gpsFlojo(l.error()) &&
          !ref.read(compartirPosicionProvider).aMano) {
        _cerrarMapa();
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
          sinGps: e.sinGps,
          aMano: e.aMano,
          dejado: e.dejado,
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
    final enLista = _enLista && disponible;
    final aAyudar = switch (ref.watch(ayudaCercaProvider)) {
      final cerca? => FilaAyudar(cerca),
      null => null,
    };
    final avisos = <Widget>[
      // Con el viaje delante no se habla de pagos.
      if (enMarcha == null)
        if (franja != null)
          AvisoPago(franja)
        else if (porAvisar)
          const AvisoLicencia(),
      // Después del de pago, y tampoco con el viaje delante.
      if (porNumero && enMarcha == null) const AvisoNumero(),
      // Con el aviso de que cerró la app ya salen sus botones.
      if (disponible && enMarcha == null && !turno.cortado)
        if (ref.watch(fondoProvider).value case final f? when f.avisar)
          TarjetaFondo(f),
      for (final v in viajes)
        if (v != enMarcha) FilaViaje(viaje: v),
      for (final e in ref.watch(entregasProvider).values)
        if (e.porHacer) FilaEntrega(e),
      if (estado.falloViajes && estado.viajes == null) const SinSaberViajes(),
      // La última: si no cabe todo, las solicitudes van antes.
      ?aAyudar,
    ];

    // Lo que hay que contestar ocupa el sitio de la solicitud; al contestar, vuelve la que había.
    final pregunta = !disponible
        ? null
        : turno.aviso.pregunta != null
        ? _sigues(turno.aviso)
        : turno.cortado
        ? _cortado()
        : null;
    final suyo = enMarcha == null
        ? null
        : _viaje(enMarcha, mirada, disponible: disponible, enLista: enLista);
    final esperando = disponible && mirada.lista.isEmpty;
    final accesos = servicios
        ? _Accesos(negocios: negocios, actividades: actividades)
        : null;
    final sinLista = !disponible
        ? (_esperaGps || _leyendo
              ? _buscando()
              : _noDisponible(accesos, dejado: turno.dejado))
        : esperando
        ? _sinSolicitudes(estado)
        : null;

    final interruptor = _Disponible(
      cambiando: _cambiando,
      aviso: turno.aviso,
      aMano: turno.aMano,
      alApagar: () => _cambiar(disponible: false),
    );
    // La lista es el mismo inicio: se explica lo suyo y se recuerda como una.
    final guia = enLista ? guiaSolicitudes : guiaInicioConductor;
    final ayuda = BotonAyuda(
      key: ValueKey(guia.id),
      guia: guia,
      vidrio: !enLista,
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
    if (enLista) {
      final alFrente = Visibility.of(context);
      return PopScope(
        canPop: !alFrente,
        onPopInvokedWithResult: (salio, _) {
          if (!salio && alFrente) _cambiarVista(enLista: false);
        },
        child: _lista(
          ayuda,
          [
            if (conAyuda) const AccesoAyuda(),
            ?aviso,
            for (final panel in [?pregunta, ?suyo, ?sinLista])
              Tarjeta(child: _enColumna(panel)),
            ?aAyudar,
          ],
          mirada,
          estado,
          // Con el viaje delante el mapa es suyo: va derecho a dar el precio.
          alAbrir: (id) {
            ref.read(miradaProvider.notifier).ver(id);
            if (suyo == null) return _cambiarVista(enLista: false);
            context.push(Rutas.ofertar(id)).ignore();
          },
        ),
      );
    }
    // Lo de al lado, solo mientras no hay nada que contestar.
    final sirve = esperando && pregunta == null && suyo == null;
    final gente = sirve ? _genteHoy(ahora) : null;
    final panel = pregunta != null && suyo != null
        ? _Panel(
            [...pregunta.contenido, ...suyo.contenido],
            [...pregunta.pie, ...suyo.pie],
          )
        : pregunta ??
              suyo ??
              (sirve
                  ? _Panel([
                      ...avisos,
                      ...sinLista!.contenido,
                      if (gente case (final a, final metros))
                        _DondeHayGente(
                          a,
                          metros: metros,
                          empezo: !a.empieza.isAfter(ahora),
                        ),
                      ?accesos,
                    ], sinLista.pie)
                  : sinLista) ??
              (mirada.perdida
                  ? _yaNoEsta(mirada, estado)
                  : _solicitud(mirada, estado));
    final arriba = Row(
      children: [
        Expanded(child: disponible ? interruptor : const SizedBox.shrink()),
        const SizedBox(width: Medidas.s),
        ayuda,
      ],
    );
    return SolicitudesMapa(
      // La ayuda abierta va antes que nada, también antes que las solicitudes.
      fijo: ayudaAbierta
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const FranjaAyuda(),
                const SizedBox(height: Medidas.s),
                arriba,
              ],
            )
          : arriba,
      auxilio: conAyuda && !ayudaAbierta ? const PildoraAyuda() : null,
      // Con un viaje delante el mapa es suyo; sin solicitudes, van en la hoja.
      servicios:
          servicios && enMarcha == null && !sirve && (disponible || _esperaGps)
          ? PildoraMapa(
              key: const Key('mas-servicios'),
              texto: 'Servicios',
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
      gente: gente?.$1,
      antes: sirve ? const [] : avisos,
      contenido: panel.contenido,
      recogidos: panel.recogidos,
      minimo: panel.minimo,
      pie: panel.pie,
      alActualizar: panel.recogidos == null
          ? null
          : ref.read(miradaProvider.notifier).actualizar,
      alPasar: panel.recogidos == null || mirada.lista.length < 2
          ? null
          : ref.read(miradaProvider.notifier).pasar,
    );
  }

  /// La actividad de hoy más cercana que no ha acabado, de lo que ya hay en el teléfono: no pide nada.
  (Actividad, int?)? _genteHoy(DateTime ahora) {
    final filas = ref.watch(
      actividadesProvider.select((a) => a.encendida ? a.lista?.filas : null),
    );
    if (filas == null) return null;
    return ref.watch(
      aquiProvider.select((aqui) {
        (Actividad, int?)? mejor;
        for (final a in filas) {
          if (!a.esDeHoy(ahora) || a.pasada(ahora)) continue;
          final metros = aqui == null ? null : a.metrosDesde(aqui);
          // Sin saber dónde está, la primera que empieza: ya vienen así.
          if (mejor == null || metros != null && metros < mejor.$2!) {
            mejor = (a, metros);
          }
        }
        return mejor;
      }),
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
    if (_error == _sinTelefono) {
      return _nota(
        const Key('error-disponible'),
        _sinTelefono,
        'Mostrar mi teléfono',
        () => unawaited(_ensenarTelefono()),
        icono: Icons.call,
      );
    }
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
    VoidCallback alArreglar, {
    IconData icono = Icons.settings,
  }) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Nota(key: clave, texto: texto, icono: Icons.error, tono: TonoNota.error),
      if (arreglo != null) ...[
        const SizedBox(height: Medidas.s),
        ChipOpcion(
          texto: arreglo,
          icono: icono,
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
              '${busqueda.consejoConductor} En cuanto se sepa, estarás disponible.',
        ),
        const BotonBajoTecho(),
      ],
      [
        _botonDonde(),
        Boton(
          key: const Key('cancelar-busqueda'),
          texto: 'Cancelar',
          icono: Icons.close,
          tipo: TipoBoton.tonal,
          alto: Medidas.altoToque,
          alPulsar: _dejarDeEsperar,
        ),
      ],
      minimo: 1,
    );
  }

  Widget _botonDonde({TipoBoton tipo = TipoBoton.primario}) => Boton(
    key: const Key('decir-donde'),
    texto: 'Decir dónde estoy',
    icono: Icons.person_pin_circle,
    tipo: tipo,
    alto: tipo == TipoBoton.primario ? _altoPrincipal : Medidas.altoToque,
    alPulsar: () => unawaited(_decirDonde()),
  );

  _Panel _noDisponible(Widget? accesos, {required bool dejado}) {
    // Con la letra muy grande, los accesos van en la hoja: abajo taparían el mapa.
    final enHoja = letraMuyGrande(context);
    return _Panel(
      [
        Row(
          children: [
            Icon(
              Icons.visibility_off,
              size: 28,
              color: Paleta.de(context).primarioTexto,
            ),
            const SizedBox(width: Medidas.s),
            Expanded(
              child: Semantics(
                header: true,
                child: Text(
                  'Ahora no te ven',
                  key: const Key('titulo-disponible'),
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
            ),
          ],
        ),
        if (dejado && _error == null)
          const Nota(
            key: Key('dejado-solo'),
            texto: textoDejado,
            icono: Icons.info,
          ),
        if (enHoja) ?accesos,
      ],
      [
        if (_error != null) _notaError(),
        // Sin permiso no: con la app escondida, el teléfono no dejaría mandar nada.
        if (_errorGps?.apagada ?? false) _botonDonde(tipo: TipoBoton.tonal),
        Boton(
          // La misma que el interruptor: es el mismo control, y nunca están los dos.
          key: const Key('interruptor-disponible'),
          texto: 'Ponerme disponible',
          icono: Icons.check,
          alto: _altoPrincipal,
          cargando: _cambiando,
          alPulsar: () => _cambiar(disponible: true),
        ),
        if (!enHoja) ?accesos,
      ],
      minimo: 1,
    );
  }

  _Panel _sigues(AvisoTurno aviso) => _Panel(
    [
      _Texto(
        key: const Key('aviso-sigues'),
        titulo: aviso.duda!,
        texto: aviso.pregunta!,
      ),
    ],
    [
      if (aviso.seguir case final seguir?)
        Boton(
          key: const Key('sigo-aqui'),
          texto: seguir,
          icono: Icons.check,
          alto: _altoPrincipal,
          alPulsar: ref.read(compartirPosicionProvider.notifier).seguir,
        ),
      if (aviso != AvisoTurno.preguntando)
        _botonDonde(
          tipo: aviso.seguir == null ? TipoBoton.primario : TipoBoton.tonal,
        ),
    ],
  );

  _Panel _cortado() {
    final compartir = ref.read(compartirPosicionProvider.notifier);
    final fondo = ref.watch(fondoProvider).value;
    final abribles = fondo?.abribles ?? const <AjusteFondo>[];
    return _Panel(
      [
        _Texto(
          key: const Key('aviso-cortado'),
          titulo: 'El teléfono cerró la app',
          texto: [
            'Los clientes dejaron de verte un rato.',
            if (abribles.isEmpty)
              'Para evitarlo, pon la batería «Sin restricciones» en los ajustes de la app.'
            else
              for (final a in abribles) fondo!.frase(a),
          ].join(' '),
        ),
      ],
      [
        for (final a in abribles)
          Boton(
            key: Key('corte-${a.name}'),
            texto: fondo!.boton(a),
            icono: Icons.settings,
            alPulsar: () {
              // Con dos, el aviso se queda para poder tocar el otro.
              if (abribles.length == 1) compartir.olvidarCorte();
              abrirAjusteFondo(a).ignore();
            },
          ),
        if (abribles.isEmpty)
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

  _Panel _sinSolicitudes(ConductorEstado estado) {
    final actualizar = ref.read(miradaProvider.notifier).actualizar;
    final buscaLaSuya = ref.watch(
      solicitudTocadaProvider.select((t) => t.buscando),
    );
    if (estado.fallo case final fallo? when !buscaLaSuya) {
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
        [
          Boton(
            key: const Key('boton-actualizar-solicitudes'),
            texto: 'Reintentar',
            tipo: TipoBoton.tonal,
            icono: Icons.refresh,
            cargando: estado.consultando,
            alPulsar: actualizar,
          ),
        ],
      );
    }
    final (titulo, texto) = buscaLaSuya
        ? ('Buscando tu solicitud…', 'Un cliente te eligió.')
        : estado.sinPosicion
        ? (
            'Buscando tu ubicación…',
            'Sin ella no hay solicitudes. Si el GPS no llega, di dónde estás.',
          )
        : estado.solicitudes == null
        ? ('Buscando solicitudes…', 'Las que haya cerca salen aquí.')
        : ('Esperando viajes', 'Miramos cada minuto');
    final que = _Texto(
      key: const Key('sin-solicitudes'),
      titulo: titulo,
      texto: texto,
    );
    final mirar = ChipOpcion(
      key: const Key('boton-actualizar-solicitudes'),
      texto: 'Mirar',
      icono: Icons.refresh,
      seleccionado: false,
      alPulsar: estado.consultando ? null : actualizar,
    );
    return _Panel(
      [
        if (letraMuyGrande(context)) ...[
          que,
          Align(alignment: Alignment.centerLeft, child: mirar),
        ] else
          Row(
            children: [
              Expanded(child: que),
              const SizedBox(width: Medidas.s),
              mirar,
            ],
          ),
      ],
      [if (estado.sinPosicion) _botonDonde()],
    );
  }

  /// La que miraba se cerró. No se pone otra en su sitio: la pide él.
  _Panel _yaNoEsta(Mirada mirada, ConductorEstado estado) => _Panel(
    [
      _Texto(
        key: const Key('ya-no-esta'),
        titulo: 'Esa ya no está',
        texto:
            'La que mirabas se cerró o ya no está cerca. ${mirada.lista.length == 1 ? 'Queda' : 'Quedan'} '
            '${_cuantasCerca(mirada.lista.length, hayMas: estado.hayMas)}.',
      ),
    ],
    [
      Boton(
        key: const Key('ver-otra'),
        texto: 'Ver la siguiente',
        icono: Icons.arrow_forward,
        alto: _altoPrincipal,
        alPulsar: () => ref.read(miradaProvider.notifier).pasar(1),
      ),
    ],
    minimo: 1,
  );

  _Panel _solicitud(Mirada mirada, ConductorEstado estado) {
    final s = mirada.actual!;
    final p = Paleta.de(context);
    final d = s.domicilio;
    final muyGrande = letraMuyGrande(context);
    // «Paso» y «Siguiente» hacen lo mismo: enseñar otra. Ninguna se descarta: al dar la vuelta, sale otra vez.
    void pasar() => ref.read(miradaProvider.notifier).pasar(1);
    const clavePasar = Key('solicitud-siguiente');
    final dar = Boton(
      key: const Key('ofrecer-en-mapa'),
      texto: textoOfrecer(s),
      icono: s.oferta == null && !muyGrande ? Icons.sell : null,
      // El amarillo, para lo nuevo mientras lo haya.
      tipo: mirada.nuevas.isEmpty ? TipoBoton.primario : TipoBoton.tonal,
      alto: _altoPrincipal,
      margen: Medidas.sm,
      alPulsar: () => context.push(Rutas.ofertar(s.id)).ignore(),
    );
    // Con la letra muy grande, a lo ancho: al lado de «1 de 3» ocuparía demasiados renglones.
    final que = d == null
        ? LargoViaje(
            solicitud: s,
            porCalles: true,
            // Que es en línea recta lo dice la nota de abajo.
            como: (largo) =>
                '${largo.replaceFirst(' en línea recta', '')}'
                '${s.hora == null ? ' · ahora' : ''}',
          )
        : Text(
            d.resumen,
            key: const Key('que-se-lleva'),
            semanticsLabel: 'Domicilio: ${d.resumen}',
            style: TextStyle(fontSize: Letra.pequeno, color: p.tenue),
          );
    final etiquetas = _etiquetas(s);
    final cuentas = d == null ? null : cobroTexto(d);
    final aLaVista = [
      ?etiquetas,
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            key: Key('ficha-${s.id}'),
            children: [
              Icon(
                d == null ? Icons.hail : iconoDeClave(d.icono),
                size: 28,
                color: p.primarioTexto,
              ),
              const SizedBox(width: Medidas.s),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      distanciaTexto(s.distancia),
                      semanticsLabel:
                          'Recogida ${distanciaTexto(s.distancia)} de ti',
                      style: Letra.titular(
                        Letra.titulo,
                        color: p.primarioTexto,
                      ),
                    ),
                    if (!muyGrande) que,
                  ],
                ),
              ),
              const SizedBox(width: Medidas.s),
              _CualDeCuantas(
                cual: mirada.indice + 1,
                cuantas: '${mirada.lista.length}${estado.hayMas ? '+' : ''}',
                alPulsar: () => _cambiarVista(enLista: true),
              ),
            ],
          ),
          if (muyGrande) que,
        ],
      ),
      // Delante de la ruta: con la letra grande no cabe todo, y esto hay que saberlo antes de dar un precio.
      if (cuentas != null)
        Tarjeta(
          key: const Key('cobro-domicilio'),
          color: p.superficieAlta,
          relleno: const EdgeInsets.all(Medidas.sm),
          child: Row(
            children: [
              Icon(Icons.payments, size: 22, color: p.primarioTexto),
              const SizedBox(width: Medidas.sm),
              Expanded(
                child: Text(
                  cuentas,
                  style: const TextStyle(
                    fontSize: Letra.cuerpo,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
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
            recogidaEtiqueta: 'Recoger en',
            recogida: s.referencia ?? 'El cliente no dio referencia',
          ),
        ],
      ),
      if (s.aDonde case final destino?)
        _Destino(destino, etiqueta: d == null ? 'Llevar a' : 'Entregar en'),
      if (s.nota case final nota?)
        Nota(texto: nota, icono: Icons.sticky_note_2),
    ];
    return _Panel(
      [
        ...aLaVista,
        if (d != null) ...[
          CuentasDomicilio(d),
          LargoViaje(solicitud: s, porCalles: true),
        ],
        if (estado.fallo case final fallo?) FalloSolicitudes(fallo),
        const Nota(
          texto: 'Las distancias son en línea recta. El punto exacto lo verás si te eligen.',
          icono: Icons.info,
        ),
      ],
      [
        // Sin otra a la que pasar no haría nada.
        if (mirada.lista.length < 2)
          dar
        else
          Row(
            children: [
              // «Siguiente» no cabe al lado con la letra muy grande; «Paso», sí.
              if (d == null && muyGrande)
                BotonRedondo(
                  key: clavePasar,
                  icono: Icons.arrow_forward,
                  descripcion: 'Siguiente',
                  grande: true,
                  alPulsar: pasar,
                )
              else
                // Lo que mide su palabra; el resto es de «Dar precio».
                IntrinsicWidth(
                  child: Boton(
                    key: clavePasar,
                    texto: d == null ? 'Siguiente' : 'Paso',
                    tipo: TipoBoton.tonal,
                    alto: _altoPrincipal,
                    margen: Medidas.sm,
                    alPulsar: pasar,
                  ),
                ),
              const SizedBox(width: Medidas.sm),
              Expanded(child: dar),
            ],
          ),
      ],
      recogidos: aLaVista.length,
      // La distancia y, de un domicilio, qué es y cuánto cobra.
      minimo: [?etiquetas, s, ?cuentas].length,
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

  /// Todas a la vez, para comparar. El mapa no se monta.
  Widget _lista(
    Widget ayuda,
    List<Widget> avisos,
    Mirada mirada,
    ConductorEstado estado, {
    required ValueChanged<String> alAbrir,
  }) {
    final lista = mirada.lista;
    bool sale(SolicitudCercana s) => switch (_ver) {
      _Ver.todas => true,
      _Ver.viajes => s.domicilio == null,
      _Ver.domicilios => s.domicilio != null,
    };
    final cuantas = lista.where(sale).length;
    final conDomicilios =
        lista.any((s) => s.domicilio != null) ||
        ref.watch(funcionesProvider.select((f) => f.domicilio != null)) &&
            ref.watch(
              perfilProvider.select((p) => p.value?.aceptaDomicilios ?? true),
            );
    const hueco = SizedBox(height: Medidas.sm);
    final arriba = Padding(
      padding: const EdgeInsets.fromLTRB(
        Medidas.m,
        Medidas.m,
        Medidas.m,
        Medidas.s,
      ),
      child: Row(
        children: [
          BotonRedondo(
            key: const Key('ver-mapa'),
            icono: Icons.arrow_back,
            descripcion: 'Volver al mapa',
            alPulsar: () => _cambiarVista(enLista: false),
          ),
          const SizedBox(width: Medidas.sm),
          Expanded(
            child: Semantics(
              header: true,
              child: Text(
                lista.isEmpty
                    ? 'Solicitudes'
                    : '$cuantas${estado.hayMas ? '+' : ''} cerca',
                key: const Key('titulo-lista'),
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
          ),
          if (lista.isNotEmpty) ...[
            BotonRedondo(
              key: const Key('boton-actualizar-solicitudes'),
              icono: Icons.refresh,
              descripcion: 'Actualizar las solicitudes',
              alPulsar: ref.read(miradaProvider.notifier).actualizar,
            ),
            const SizedBox(width: Medidas.s),
          ],
          ayuda,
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
                            if (conDomicilios && lista.isNotEmpty) ...[
                              Segmentado<_Ver>(
                                key: const Key('filtro-solicitudes'),
                                opciones: const [
                                  (
                                    valor: _Ver.todas,
                                    texto: 'Todas',
                                    icono: null,
                                  ),
                                  (
                                    valor: _Ver.viajes,
                                    texto: 'Viajes',
                                    icono: null,
                                  ),
                                  (
                                    valor: _Ver.domicilios,
                                    texto: 'Domicilios',
                                    icono: null,
                                  ),
                                ],
                                valor: _ver,
                                alCambiar: (v) => setState(() => _ver = v),
                              ),
                              hueco,
                            ],
                            if (estado.fallo case final fallo?
                                when lista.isNotEmpty) ...[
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
                        Medidas.m,
                      ),
                      sliver: ListaPorPartes<SolicitudCercana>(
                        // Todas, también las que el filtro esconde: así al acabarse las que se ven se piden las siguientes.
                        filas: lista,
                        clave: (s) => s.id,
                        hayMas: estado.hayMas,
                        pedirMas: (_) => unawaited(
                          ref.read(miradaProvider.notifier).pedirMas(),
                        ),
                        pidiendoMas: estado.pidiendoMas,
                        refrescando: estado.consultando,
                        fallo: estado.falloMas?.mensaje,
                        fin: cuantas > 0
                            ? null
                            : Nota(
                                key: const Key('filtro-vacio'),
                                texto: _ver == _Ver.viajes
                                    ? 'Ahora no hay viajes cerca.'
                                    : 'Ahora no hay domicilios cerca.',
                                icono: Icons.info,
                              ),
                        fila: (context, s, i) => !sale(s)
                            ? const SizedBox.shrink()
                            : Padding(
                                key: s.id == mirada.elegida
                                    ? _tarjetaElegida
                                    : null,
                                padding: const EdgeInsets.only(
                                  bottom: Medidas.sm,
                                ),
                                child: FilaSolicitud(
                                  key: Key('solicitud-${s.id}'),
                                  solicitud: s,
                                  primera: i == 0,
                                  alPulsar: () => alAbrir(s.id),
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

/// «Disponible», siempre arriba mientras lo está. Apagado no sale: lo dice la hoja, con su botón.
class _Disponible extends StatelessWidget {
  const new({
    required this.cambiando,
    required this.aviso,
    required this.aMano,
    required this.alApagar,
  });

  final bool cambiando;

  /// Está donde dijo él, no donde dice el GPS.
  final bool aMano;
  final AvisoTurno aviso;
  final VoidCallback alApagar;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    final radio = BorderRadius.circular(Medidas.radioTarjeta);
    final detalle = switch (aviso) {
      AvisoTurno.sinConexion => 'Sin conexión: pueden dejar de verte',
      AvisoTurno.preguntando => 'Llevas 12 horas',
      AvisoTurno.sinGps || AvisoTurno.sinSitio => 'No nos llega tu ubicación',
      _ => aMano ? 'En el punto que pusiste' : null,
    };
    return DecoratedBox(
      decoration: BoxDecoration(
        color: p.superficie,
        borderRadius: radio,
        border: Border.all(color: p.exito, width: 2),
        boxShadow: p.sombraElevada,
      ),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: radio,
          // El lector ya tiene el interruptor.
          excludeFromSemantics: true,
          onTap: cambiando ? null : alApagar,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              Medidas.m,
              Medidas.xs,
              Medidas.sm,
              Medidas.xs,
            ),
            child: MergeSemantics(
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Disponible',
                          key: const Key('titulo-disponible'),
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        if (detalle != null) ...[
                          const SizedBox(height: Medidas.xxs),
                          Text(
                            detalle,
                            style: TextStyle(
                              fontSize: Letra.pequeno,
                              color: p.tenue,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: Medidas.sm),
                  if (cambiando)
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
    );
  }
}

/// «1 de 3»: cuál mira y, al tocarlo, todas.
class _CualDeCuantas extends StatelessWidget {
  const new({
    required this.cual,
    required this.cuantas,
    required this.alPulsar,
  });

  final int cual;
  final String cuantas;
  final VoidCallback alPulsar;

  @override
  Widget build(BuildContext context) {
    final color = Paleta.de(context).primarioTexto;
    return Semantics(
      button: true,
      hint: 'Ver la lista',
      child: InkWell(
        key: const Key('ver-lista'),
        borderRadius: BorderRadius.circular(Medidas.radioS),
        onTap: alPulsar,
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            minHeight: Medidas.altoToque,
            minWidth: Medidas.altoToque,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '$cual de $cuantas',
                style: TextStyle(
                  fontSize: Letra.cuerpo,
                  fontWeight: FontWeight.w700,
                  color: color,
                ),
              ),
              const SizedBox(width: Medidas.xs),
              Icon(Icons.list, size: 22, color: color),
            ],
          ),
        ),
      ),
    );
  }
}

/// «Actividades» y «Negocios», a un toque mientras no hay solicitudes. Solo los encendidos.
class _Accesos extends StatelessWidget {
  const new({required this.negocios, required this.actividades});

  final bool negocios;
  final bool actividades;

  @override
  Widget build(BuildContext context) {
    const hueco = SizedBox(width: Medidas.sm, height: Medidas.sm);
    const actividad = _Acceso(
      key: Key('ir-actividades'),
      texto: 'Actividades',
      icono: Icons.celebration,
      ruta: Rutas.actividades,
    );
    const negocio = _Acceso(
      key: Key('ir-negocios'),
      texto: 'Negocios',
      icono: Icons.storefront,
      ruta: Rutas.negocios,
    );
    if (letraMuyGrande(context)) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (actividades) actividad,
          if (actividades && negocios) hueco,
          if (negocios) negocio,
        ],
      );
    }
    return Row(
      children: [
        if (actividades) const Expanded(child: actividad),
        if (actividades && negocios) hueco,
        if (negocios) const Expanded(child: negocio),
      ],
    );
  }
}

class _Acceso extends StatelessWidget {
  const new({
    required this.texto,
    required this.icono,
    required this.ruta,
    super.key,
  });

  final String texto;
  final IconData icono;
  final String ruta;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    final radio = BorderRadius.circular(Medidas.radioControl);
    return Semantics(
      button: true,
      child: Material(
        color: p.superficieAlta,
        borderRadius: radio,
        child: InkWell(
          borderRadius: radio,
          onTap: () => context.push(ruta).ignore(),
          child: Padding(
            padding: const EdgeInsets.all(Medidas.s),
            child: Column(
              children: [
                Icon(icono, size: 24, color: p.primarioTexto),
                const SizedBox(height: Medidas.xs),
                Text(
                  texto,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: Letra.cuerpo,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Un sitio con gente hoy, para acercarse mientras espera. Dice lo que hay, no que vaya a salir un viaje.
class _DondeHayGente extends StatelessWidget {
  const new(this.actividad, {required this.metros, required this.empezo});

  final Actividad actividad;
  final bool empezo;

  /// null: no se sabe dónde está él.
  final int? metros;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    final a = actividad;
    final radio = BorderRadius.circular(Medidas.radioControl);
    final de24 = MediaQuery.alwaysUse24HourFormatOf(context);
    return Material(
      color: p.superficieAlta,
      borderRadius: radio,
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              button: true,
              child: InkWell(
                key: const Key('gente-hoy'),
                borderRadius: radio,
                onTap: () => ActividadPantalla.abrir(context, a),
                child: Padding(
                  padding: const EdgeInsets.all(Medidas.sm),
                  child: Row(
                    children: [
                      Icon(
                        iconoDeClave(a.icono),
                        size: 28,
                        color: p.primarioTexto,
                      ),
                      const SizedBox(width: Medidas.sm),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const EtiquetaGrupo('Hoy, dónde hay gente'),
                            Text(
                              a.nombre,
                              style: const TextStyle(
                                fontSize: Letra.cuerpo,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              [
                                horaEntera(
                                  empezo
                                      ? 'Termina ${horaTexto(a.acaba, de24: de24)}'
                                      : 'Empieza ${horaTexto(a.empieza, de24: de24)}',
                                ),
                                if (metros case final m?) distanciaTexto(m),
                              ].join(' · '),
                              style: TextStyle(
                                fontSize: Letra.pequeno,
                                color: p.tenue,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          BotonRedondo(
            key: const Key('como-llegar-gente'),
            icono: Icons.directions,
            descripcion: 'Cómo llegar',
            tono: TonoRedondo.primario,
            alPulsar: () => ActividadPantalla.abrir(context, a, yendo: true),
          ),
          const SizedBox(width: Medidas.sm),
        ],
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
