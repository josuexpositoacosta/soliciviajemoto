import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:soliciviajemoto/core/fallos.dart';
import 'package:soliciviajemoto/core/reloj.dart';
import 'package:soliciviajemoto/core/theme/tema.dart';
import 'package:soliciviajemoto/core/ui/barra.dart';
import 'package:soliciviajemoto/core/ui/boton.dart';
import 'package:soliciviajemoto/core/ui/piezas.dart';
import 'package:soliciviajemoto/core/ui/viaje.dart';
import 'package:soliciviajemoto/features/auth/auth_repositorio.dart';
import 'package:soliciviajemoto/features/inicio/cercania.dart';
import 'package:soliciviajemoto/features/inicio/mapa_cerca.dart';
import 'package:soliciviajemoto/features/inicio/memoria_inicio.dart';
import 'package:soliciviajemoto/features/inicio/resumen_cerca.dart';
import 'package:soliciviajemoto/features/licencia/licencia_pantalla.dart';
import 'package:soliciviajemoto/features/pedidos/pedido_en_curso.dart';
import 'package:soliciviajemoto/features/perfil/perfil.dart';
import 'package:soliciviajemoto/features/ubicacion/correccion.dart';
import 'package:soliciviajemoto/features/ubicacion/ubicacion.dart';

/// P05 · Inicio del cliente: quién hay cerca, en texto, y pedir viaje. El mapa solo se abre si lo pide.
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
  static const _plazo = Duration(seconds: 20);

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
  bool _mapaAbierto = false;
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
    final ciudad = _ciudadSiSigue();
    final vista = ciudad == null ? null : await memoria.cercania(ciudad);
    if (!mounted) return;
    setState(() {
      _mapaAbierto = abierto;
      _vista ??= vista;
    });
  }

  String? _ciudadSiSigue() => mounted ? _ciudad : null;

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
        unawaited(_guardarPosicion(punto));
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
    try {
      final transportes = await ref
          .read(cercaniaProvider)
          .transportesEnMapa(yo, ciudad)
          .timeout(_plazo);
      if (!mounted || _ciudad != ciudad) return;
      final vista = CercaniaVista(
        transportes: transportes,
        hora: ref.read(relojProvider)(),
        ciudad: ciudad,
      );
      setState(() {
        _vista = vista;
        _fallo = null;
      });
      unawaited(ref.read(memoriaInicioProvider).guardarCercania(vista));
    } on Exception catch (e) {
      if (mounted) setState(() => _fallo = Fallo.de(e));
    }
  }

  /// Una vez al abrir. No es imprescindible: la búsqueda usa la posición que se manda al pedir.
  Future<void> _guardarPosicion(LatLng punto) async {
    try {
      await ref.read(perfilRepositorioProvider).actualizarPosicion(punto);
      _posicionGuardada = true;
    } on Exception {
      // Sin red: se manda la próxima vez que se actualice.
    }
  }

  void _cambiarMapa() {
    setState(() => _mapaAbierto = !_mapaAbierto);
    unawaited(
      ref.read(memoriaInicioProvider).guardarMapaAbierto(abierto: _mapaAbierto),
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(perfilProvider.select((p) => p.value?.ciudad), (_, ciudad) {
      if (ciudad == null) return;
      setState(() => _vista = null);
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
    if (_mapaAbierto) {
      return MapaConHoja(
        mapa: MapaCerca(
          yo: _yo,
          transportes: _transportesEnMapa(),
          edad: _edad,
          arriba: arriba,
        ),
        hoja: Hoja(
          children: [
            const AvisoLicencia(),
            const AvisoPedidoEnCurso(),
            _saludo(nombre),
            pedir,
            _cerca(),
          ],
        ),
      );
    }
    return SafeArea(
      bottom: false,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: Medidas.anchoMaximo),
          child: Column(
            children: [
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.all(Medidas.m),
                  children: [
                    arriba,
                    const SizedBox(height: Medidas.l),
                    const AvisoLicencia(),
                    const AvisoPedidoEnCurso(),
                    const SizedBox(height: Medidas.s),
                    _saludo(nombre),
                    const SizedBox(height: Medidas.m),
                    _cerca(),
                  ],
                ),
              ),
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

  Widget _saludo(String nombre) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        nombre.isEmpty ? saludo() : '${saludo()}, $nombre',
        style: TextStyle(
          fontSize: Letra.pequeno,
          fontWeight: FontWeight.w600,
          color: Paleta.de(context).tenue,
        ),
      ),
      const SizedBox(height: Medidas.xs),
      Semantics(
        header: true,
        child: Text(
          '¿A dónde vas?',
          style: Theme.of(context).textTheme.headlineSmall,
        ),
      ),
    ],
  );

  Widget _cerca() {
    final errorGps = _errorGps;
    final (titulo, detalle) = errorGps != null
        ? ('Sin GPS', errorGps.mensaje)
        : textosCerca(_vista, ahora: ref.read(relojProvider)(), fallo: _fallo);
    final primero = _vista?.transportes.firstOrNull;
    final (icono, tono) = errorGps != null
        ? (Icons.gps_off, Tono.peligro)
        : _fallo != null
        ? (Icons.cloud_off, Tono.peligro)
        : primero == null
        ? (Icons.commute, Tono.neutro)
        : (primero.tipo.icono, Tono.exito);
    return ResumenCerca(
      titulo: titulo,
      detalle: detalle,
      icono: icono,
      tono: tono,
      cargando: _cargando,
      mapaAbierto: _mapaAbierto,
      alActualizar: _actualizar,
      alCambiarMapa: _cambiarMapa,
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
